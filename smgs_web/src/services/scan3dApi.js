/**
 * 3D Scan Integration Service
 * Connects to SMGS 3D Photogrammetry Scan Service (Port 8002 / 8012)
 * Orchestrates multi-photo COLMAP reconstruction to 3D GLB models with curator approval gate.
 */

import { getAuthToken } from './auth.js';
import { backend } from './backend.js';

const SCAN_BASE = (import.meta.env?.VITE_SCAN_API_URL ?? '/ai-scan').replace(/\/+$/, '');
const DEFAULT_SERVICE_KEY = import.meta.env?.VITE_SCAN_SERVICE_API_KEY || 'dev-only-change-this-key';

function reportScanEvent(artifactId, action, status, latencyMs, summary, detail = null) {
  try {
    if (typeof localStorage === 'undefined' || !getAuthToken() || !artifactId) return;
    void backend('monitoring/scan-events', {
      method: 'POST',
      body: {
        artifactId: Number(artifactId),
        action,
        status,
        latencyMs: Math.max(0, Math.round(latencyMs || 0)),
        summary,
        detail
      }
    }).catch(() => {});
  } catch (_) {}
}

/**
 * Check if the 3D Scan service is available
 * @returns {Promise<{ ok: boolean, status: string, colmapAvailable?: boolean }>}
 */
export async function checkScanHealthApi() {
  try {
    const response = await fetch(`${SCAN_BASE}/health`, {
      method: 'GET',
      headers: { 'Accept': 'application/json' },
      signal: AbortSignal.timeout(4000)
    });
    if (!response.ok) {
      return { ok: false, status: `HTTP ${response.status}` };
    }
    const data = await response.json();
    return {
      ok: data?.status === 'ok',
      status: data?.status || 'unknown',
      colmapAvailable: data?.colmap_available ?? false
    };
  } catch (error) {
    return { ok: false, status: 'unavailable', error: error.message };
  }
}

/**
 * Submit multi-photo dataset for 3D Photogrammetry reconstruction
 * @param {Object} params
 * @param {number|string} params.artifactId - ID of the target artifact
 * @param {FileList|File[]} params.files - At least 5 photos of the same object (up to 80)
 * @param {Object} [params.metadata] - Device / capture metadata
 * @param {string} [params.serviceKey]
 * @returns {Promise<{ scanJobId: string, artifactId: number, status: string }>}
 */
export async function submitScanJobApi({ artifactId, files, metadata = {}, serviceKey = DEFAULT_SERVICE_KEY }) {
  if (!files || files.length < 5 || files.length > 80) {
    throw new Error('Cần ít nhất 5 ảnh của cùng một hiện vật (tối đa 80 ảnh).');
  }

  const formData = new FormData();
  formData.append('artifact_id', String(artifactId));
  formData.append('capture_metadata', JSON.stringify({ device: 'SMGS Curator Web Portal', ...metadata }));

  for (const file of Array.from(files)) {
    formData.append('images', file);
  }

  const startedAt = typeof performance !== 'undefined' ? performance.now() : Date.now();
  const response = await fetch(`${SCAN_BASE}/api/v1/scans`, {
    method: 'POST',
    headers: {
      'X-Service-Key': serviceKey
    },
    body: formData
  });
  const elapsed = (typeof performance !== 'undefined' ? performance.now() : Date.now()) - startedAt;

  if (!response.ok) {
    let detail = `Lỗi khởi tạo tác vụ quét 3D (${response.status})`;
    try {
      const errJson = await response.json();
      if (errJson?.detail) detail = errJson.detail;
    } catch {}
    reportScanEvent(artifactId, 'SubmitScan3D', 'Error', elapsed, `Khởi tạo quét 3D thất bại cho hiện vật #${artifactId}`, detail);
    throw new Error(detail);
  }

  const created = await response.json();
  reportScanEvent(artifactId, 'SubmitScan3D', 'Success', elapsed, `Đã gửi ${Array.from(files).length} ảnh dựng 3D cho hiện vật #${artifactId} (job ${created?.scanJobId || ''})`);
  return created;
}

/**
 * Check reconstruction job status
 * @param {string} scanJobId
 * @param {string} [serviceKey]
 * @returns {Promise<{ scanJobId: string, artifactId: number, status: 'QUEUED'|'PROCESSING'|'REVIEW_REQUIRED'|'COMPLETED'|'FAILED', modelUrl?: string, errorMessage?: string }>}
 */
export async function getScanJobStatusApi(scanJobId, serviceKey = DEFAULT_SERVICE_KEY) {
  const response = await fetch(`${SCAN_BASE}/api/v1/scans/${encodeURIComponent(scanJobId)}`, {
    method: 'GET',
    headers: {
      'Accept': 'application/json',
      'X-Service-Key': serviceKey
    }
  });

  if (!response.ok) {
    let detail = `Lỗi kiểm tra tiến trình 3D (${response.status})`;
    try {
      const errJson = await response.json();
      if (errJson?.detail) detail = errJson.detail;
    } catch {}
    throw new Error(detail);
  }

  const data = await response.json();
  const normalized = { ...data, errorMessage: data.error ?? data.errorMessage ?? null };
  if (normalized.artifactId && (normalized.status === 'COMPLETED' || normalized.status === 'FAILED')) {
    reportScanEvent(
      normalized.artifactId,
      'Scan3DStatus',
      normalized.status === 'FAILED' ? 'Error' : 'Success',
      0,
      normalized.status === 'FAILED'
        ? `Dựng mô hình 3D thất bại cho hiện vật #${normalized.artifactId}`
        : `Hoàn tất dựng mô hình GLB cho hiện vật #${normalized.artifactId}`,
      normalized.errorMessage
    );
  }
  return normalized;
}

/**
 * Approve reconstructed GLB model for publication
 * @param {string} scanJobId
 * @param {string} [serviceKey]
 */
export async function approveScanJobApi(scanJobId, serviceKey = DEFAULT_SERVICE_KEY) {
  const response = await fetch(`${SCAN_BASE}/api/v1/scans/${encodeURIComponent(scanJobId)}/approve`, {
    method: 'POST',
    headers: {
      'Accept': 'application/json',
      'X-Service-Key': serviceKey
    }
  });

  if (!response.ok) {
    let detail = `Lỗi phê duyệt mô hình 3D (${response.status})`;
    try {
      const errJson = await response.json();
      if (errJson?.detail) detail = errJson.detail;
    } catch {}
    throw new Error(detail);
  }

  const approved = await response.json();
  if (approved?.artifactId) {
    reportScanEvent(approved.artifactId, 'ApproveScan3D', 'Success', 0, `Đã phê duyệt mô hình 3D cho hiện vật #${approved.artifactId} (job ${scanJobId})`);
  }
  return approved;
}

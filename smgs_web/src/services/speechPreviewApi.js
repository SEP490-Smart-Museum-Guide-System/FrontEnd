import { getAuthToken } from './auth.js';

const API_BASE = (import.meta.env?.VITE_API_BASE_URL ?? '/api').replace(/\/+$/, '');

export async function createSpeechPreview(artifactId, text, signal, languageCode = 'vi') {
  const id = Number(artifactId);
  if (!Number.isSafeInteger(id) || id <= 0 || typeof text !== 'string' || !text.trim() || text.length > 12000) {
    throw new Error('Cần chọn hiện vật và nhập bản thuyết minh tối đa 12.000 ký tự.');
  }
  const token = getAuthToken();
  if (!token) throw new Error('Vui lòng đăng nhập lại để nghe bản thuyết minh.');
  const response = await fetch(`${API_BASE}/artifacts/${id}/ai/speech-preview`, {
    method: 'POST', headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json', Accept: 'audio/wav' },
    body: JSON.stringify({ text: text.trim(), languageCode }),
    signal: signal ? AbortSignal.any([signal, AbortSignal.timeout(70000)]) : AbortSignal.timeout(70000),
  });
  if (!response.ok) {
    const error = await response.json().catch(() => null);
    const err = new Error(error?.message || 'Chưa tạo được giọng đọc. Vui lòng thử lại.');
    err.status = response.status;
    throw err;
  }
  if (languageCode === 'en' && response.headers.get('content-language') !== 'en') {
    throw new Error('Bộ đọc tiếng Anh chưa sẵn sàng trên máy chủ.');
  }
  const blob = await response.blob();
  const header = new Uint8Array(await blob.slice(0, 12).arrayBuffer());
  const ascii = (start, end) => String.fromCharCode(...header.slice(start, end));
  if (!response.headers.get('content-type')?.startsWith('audio/wav') || blob.size < 46 || ascii(0, 4) !== 'RIFF' || ascii(8, 12) !== 'WAVE') {
    throw new Error('Máy chủ chưa trả về tệp âm thanh hợp lệ.');
  }
  return blob;
}

function waitAbortable(ms, signal) {
  return new Promise((resolve, reject) => {
    if (signal?.aborted) {
      reject(signal.reason || new DOMException('Aborted', 'AbortError'));
      return;
    }
    const timer = setTimeout(() => {
      signal?.removeEventListener('abort', onAbort);
      resolve();
    }, ms);
    function onAbort() {
      clearTimeout(timer);
      reject(signal.reason || new DOMException('Aborted', 'AbortError'));
    }
    signal?.addEventListener('abort', onAbort, { once: true });
  });
}

export async function createSpeechPreviewWithRetry(
  artifactId,
  text,
  signal,
  languageCode = 'vi',
  { maxBusyRetries = 3, baseDelayMs = 2000 } = {},
) {
  for (let attempt = 0; ; attempt++) {
    try {
      return await createSpeechPreview(artifactId, text, signal, languageCode);
    } catch (error) {
      if (signal?.aborted) throw error;
      const isBusy = error?.status === 503 && /đang bận|chưa sẵn sàng/i.test(error?.message || '');
      if (!isBusy || attempt >= maxBusyRetries) throw error;
      await waitAbortable(Math.round(baseDelayMs * (attempt + 1)), signal);
    }
  }
}

import { getAuthToken } from './auth.js';
import { apiErrorMessage, networkError } from './apiErrors.js';

const base = (import.meta.env?.VITE_API_BASE_URL ?? '/api').replace(/\/+$/, '');
const uploadBase = (import.meta.env?.VITE_UPLOAD_API_BASE_URL || base).replace(/\/+$/, '');

// List responses use /api/... while gallery responses include the API origin.
export function artifactImageUrl(src, pageOrigin, apiBase = base) {
  const api = new URL(apiBase, pageOrigin);
  const image = new URL(src, pageOrigin);
  if (image.origin !== pageOrigin && image.origin !== api.origin) return null;
  const match = image.pathname.match(/^\/api(\/artifacts\/\d+\/media\/\d+\/file)$/);
  if (!match) return null;
  api.pathname = api.pathname.replace(/\/+$/, '') + match[1];
  api.search = image.search;
  return api.href;
}

export function validateMediaFile(file, model = false, maxMb = model ? 100 : 15) {
  if (!file || file.size === 0) throw new Error('Vui lòng chọn file không rỗng.');
  if (!(model ? /\.glb$/i : /\.(png|jpe?g|webp)$/i).test(file.name))
    throw new Error(model ? 'Chỉ hỗ trợ mô hình .glb tự chứa.' : 'Chọn ảnh PNG, JPEG hoặc WebP.');
  if (file.size > maxMb * 1024 * 1024) throw new Error(`File tối đa ${maxMb} MB.`);
}

export function uploadMedia(path, form, onProgress = () => {}, signal, { timeoutMs = 180000 } = {}) {
  return new Promise((resolve, reject) => {
    const xhr = new XMLHttpRequest();
    const abort = () => xhr.abort();
    xhr.open('POST', `${uploadBase}/${path}`);
    xhr.setRequestHeader('Authorization', `Bearer ${getAuthToken()}`);
    xhr.timeout = timeoutMs;
    xhr.upload.onprogress = e => { if (e.lengthComputable) onProgress(Math.round(e.loaded * 100 / e.total)); };
    xhr.onload = () => {
      let result;
      try { result = JSON.parse(xhr.responseText); } catch { /* Non-JSON gateway error. */ }
      if (xhr.status >= 200 && xhr.status < 300) resolve(result?.data);
      else { const error = new Error(apiErrorMessage(result, xhr.status)); error.status = xhr.status; reject(error); }
    };
    xhr.onerror = () => { const error = new Error('Mất kết nối khi tải file.'); error.code = 'UPLOAD_NETWORK'; reject(error); };
    xhr.ontimeout = () => { const error = new Error('Tải file quá thời gian.'); error.code = 'UPLOAD_TIMEOUT'; reject(error); };
    xhr.onabort = () => reject(new DOMException('Đã hủy tải file.', 'AbortError'));
    xhr.onloadend = () => signal?.removeEventListener('abort', abort);
    if (signal?.aborted) { reject(new DOMException('Đã hủy tải file.', 'AbortError')); return; }
    signal?.addEventListener('abort', abort, { once: true });
    xhr.send(form);
  });
}

export async function mediaApi(path, { method = 'GET', body, blob = false, signal, onProgress, direct = false } = {}) {
  const headers = { Authorization: `Bearer ${getAuthToken()}` };
  let payload = undefined;
  if (body !== undefined) {
    headers['Content-Type'] = 'application/json';
    payload = typeof body === 'string' ? body : JSON.stringify(body);
  }
  const targetBase = direct ? uploadBase : base;
  let response;
  try { response = await fetch(`${targetBase}/${path}`, { method, signal, headers, body: payload }); }
  catch (cause) { throw networkError(cause, signal); }
  if (response.ok && blob) {
    if (typeof onProgress === 'function' && response.body && typeof response.body.getReader === 'function') {
      const total = Number(response.headers.get('content-length') || 0);
      const reader = response.body.getReader();
      const chunks = [];
      let loaded = 0;
      onProgress({ loaded: 0, total, percent: total > 0 ? 0 : null });
      while (true) {
        let step;
        try { step = await reader.read(); }
        catch (cause) { throw networkError(cause, signal); }
        if (step.done) break;
        if (step.value) {
          chunks.push(step.value);
          loaded += step.value.byteLength;
          onProgress({
            loaded,
            total,
            percent: total > 0 ? Math.min(100, Math.round((loaded * 100) / total)) : null
          });
        }
      }
      return new Blob(chunks, { type: response.headers.get('content-type') || 'application/octet-stream' });
    }
    return response.blob();
  }
  const result = await response.json().catch(() => null);
  if (!response.ok) { const error = new Error(apiErrorMessage(result, response.status)); error.status = response.status; throw error; }
  return result?.data;
}

import { backend } from './backend.js';

// Keep the envelope consumed by existing components while sharing safe HTTP handling.
const envelope = async promise => ({ data: await promise });
export function getCurationContentsApi(query = {}) {
  const params = new URLSearchParams(Object.entries(query).filter(([, value]) => value !== undefined && value !== null && value !== ''));
  return envelope(backend(`artifact-contents?${params}`));
}
export function getCurationContentByIdApi(id) { return envelope(backend(`artifact-contents/${id}`)); }
export function approveCurationContentApi(id, note = '') {
  return envelope(backend(`artifact-contents/${id}/approve`, { method: 'POST', body: { note } }));
}
export function rejectCurationContentApi(id, note = '') {
  return envelope(backend(`artifact-contents/${id}/reject`, { method: 'POST', body: { note } }));
}

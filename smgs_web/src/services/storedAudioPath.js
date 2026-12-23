// Stored media URLs may contain an older API host. Resolve only the known
// artifact media route through the configured backend.
export function storedAudioMediaPath(value) {
  if (!value || typeof value !== 'string') return null;
  try {
    const url = new URL(value, 'https://local.invalid');
    const match = url.pathname.match(/^\/api\/artifacts\/(\d+)\/media\/(\d+)\/file$/);
    if (!match || !['http:', 'https:'].includes(url.protocol)) return null;
    return `artifacts/${match[1]}/media/${match[2]}/file`;
  } catch {
    return null;
  }
}

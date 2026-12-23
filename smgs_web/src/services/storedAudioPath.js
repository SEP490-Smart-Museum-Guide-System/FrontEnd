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

/**
 * Resolve which stored audio URL belongs to the currently selected content version
 * in ArtifactDetailModal. Never fall back to another language's artifact-level audio
 * when staff/curator is viewing a specific language/version in ArtifactContentManager.
 */
export function resolveArtifactModalAudio({
  canViewContentHistory = false,
  selectedContent = null,
  publishedContent = null,
  artifact = null,
}) {
  if (canViewContentHistory) {
    if (!selectedContent?.loaded) {
      return { url: '', loading: true, languageCode: selectedContent?.languageCode || 'vi', versionNo: null };
    }
    const version = selectedContent.version || null;
    return {
      url: version?.audioUrl || '',
      loading: false,
      languageCode: version?.languageCode || selectedContent.languageCode || 'vi',
      versionNo: version?.versionNo ?? null,
    };
  }
  return {
    url: publishedContent ? (publishedContent.audioUrl || '') : (artifact?.audioUrl || ''),
    loading: false,
    languageCode: publishedContent?.languageCode || 'vi',
    versionNo: publishedContent?.versionNo ?? null,
  };
}

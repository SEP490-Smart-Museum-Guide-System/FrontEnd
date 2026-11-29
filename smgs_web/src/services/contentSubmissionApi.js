import { backend } from './backend.js';

export async function submitArtifactContentApi(artifactId, contentData) {
  return { data: await backend(`artifacts/${artifactId}/contents`, { method: 'POST', body: {
    ...contentData, languageCode: contentData.languageCode || 'vi', isAiGenerated: contentData.isAiGenerated ?? false,
  } }) };
}
export async function getPublishedArtifactContentApi(artifactId, languageCode = 'vi') {
  return { data: await backend(`artifacts/${artifactId}/contents/published?languageCode=${encodeURIComponent(languageCode)}`) };
}

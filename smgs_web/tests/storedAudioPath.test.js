import test from 'node:test';
import assert from 'node:assert/strict';
import { storedAudioMediaPath, resolveArtifactModalAudio } from '../src/services/storedAudioPath.js';

test('resolves stored artifact audio through the current API', () => {
  const path = 'artifacts/12/media/34/file';
  assert.equal(storedAudioMediaPath('/api/' + path), path);
  assert.equal(storedAudioMediaPath('https://old.example/api/' + path), path);
});

test('ignores missing or unrelated media URLs', () => {
  assert.equal(storedAudioMediaPath(null), null);
  assert.equal(storedAudioMediaPath('https://example.com/audio.mp3'), null);
  assert.equal(storedAudioMediaPath('javascript:/api/artifacts/12/media/34/file'), null);
});

test('ArtifactDetailModal audio follows selected language & version and never falls back to wrong-language artifact audio', () => {
  const artifactWithEnMediaFirst = { audioUrl: '/api/artifacts/10/media/99/file' };

  // While content versions are loading, do not play fallback English artifact media for Vietnamese.
  const loadingState = resolveArtifactModalAudio({
    canViewContentHistory: true,
    selectedContent: { version: null, languageCode: 'vi', loaded: false },
    publishedContent: null,
    artifact: artifactWithEnMediaFirst,
  });
  assert.equal(loadingState.loading, true);
  assert.equal(loadingState.url, '');

  // Viewing Vietnamese v2 plays Vietnamese v2 audio, not artifact-level English media.
  const viV2 = resolveArtifactModalAudio({
    canViewContentHistory: true,
    selectedContent: {
      loaded: true,
      languageCode: 'vi',
      version: { id: 2, versionNo: 2, languageCode: 'vi', audioUrl: '/api/artifacts/10/media/50/file' },
    },
    publishedContent: null,
    artifact: artifactWithEnMediaFirst,
  });
  assert.equal(viV2.url, '/api/artifacts/10/media/50/file');
  assert.equal(viV2.languageCode, 'vi');
  assert.equal(viV2.versionNo, 2);

  // Switching to English v1 switches player strictly to English v1 audio.
  const enV1 = resolveArtifactModalAudio({
    canViewContentHistory: true,
    selectedContent: {
      loaded: true,
      languageCode: 'en',
      version: { id: 3, versionNo: 1, languageCode: 'en', audioUrl: '/api/artifacts/10/media/99/file' },
    },
    publishedContent: null,
    artifact: artifactWithEnMediaFirst,
  });
  assert.equal(enV1.url, '/api/artifacts/10/media/99/file');
  assert.equal(enV1.languageCode, 'en');

  // Viewing a Vietnamese version with NO audio shows empty audio, NEVER falls back to English artifact.audioUrl.
  const viNoAudio = resolveArtifactModalAudio({
    canViewContentHistory: true,
    selectedContent: {
      loaded: true,
      languageCode: 'vi',
      version: { id: 1, versionNo: 1, languageCode: 'vi', audioUrl: null },
    },
    publishedContent: null,
    artifact: artifactWithEnMediaFirst,
  });
  assert.equal(viNoAudio.url, '');
  assert.equal(viNoAudio.loading, false);
});

import test from 'node:test';
import assert from 'node:assert/strict';
import { storedAudioMediaPath } from '../src/services/storedAudioPath.js';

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

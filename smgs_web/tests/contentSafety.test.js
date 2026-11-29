import test from 'node:test';
import assert from 'node:assert/strict';
import { backend } from '../src/services/backend.js';
import { apiErrorMessage } from '../src/services/apiErrors.js';
import { validateContentHistory } from '../src/services/contentHistory.js';

globalThis.localStorage = { getItem: () => null };
test('HTTP errors never expose technical messages, status codes, or ProblemDetails', () => {
  for (const status of [400, 401, 403, 404, 409, 500, 503, 504]) {
    for (const message of ['SQL exception at System.Database', 'Lỗi SQL exception 500', 'Internal Server Error', { raw: 'secret' }]) {
      const shown = apiErrorMessage({ message, title: 'SQL exception', errors: { field: ['stack trace'] } }, status);
      assert.doesNotMatch(shown, /SQL|exception|\b[45]\d\d\b|stack trace|Internal Server|object Object/i);
    }
  }
  assert.equal(apiErrorMessage({ message: 'Vui lòng nhập lý do từ chối.' }, 400), 'Vui lòng nhập lý do từ chối.');
  assert.match(apiErrorMessage({ code: 'CONTENT_CONFLICT', message: 'unsafe' }, 409), /Nội dung vừa/);
});
test('network and timeout errors are localized and preserve uncertain mutation outcomes', async t => {
  const stub = t.mock.method(globalThis, 'fetch', async () => { throw new TypeError('Failed to fetch'); });
  await assert.rejects(backend('artifacts/1/contents', { method: 'POST', body: {} }), e => /kiểm tra Internet/.test(e.message) && e.outcomeUnknown);
  stub.mock.mockImplementation(async () => { throw new DOMException('raw timeout', 'TimeoutError'); });
  await assert.rejects(backend('artifact-contents'), /xử lý quá lâu/);
  stub.mock.mockImplementation(async () => new Response('{"message":"Internal Server Error"}', { status: 500 }));
  await assert.rejects(backend('artifacts/1/contents', { method: 'POST', body: {} }), e => e.status === 500 && e.outcomeUnknown && !e.message.includes('500'));
});
test('history rejects malformed envelopes and rows before the rendering loop', () => {
  for (const rows of [null, {}, [null], [{ id: 1 }]]) assert.throws(() => validateContentHistory(rows), /không hợp lệ/);
  assert.deepEqual(validateContentHistory([]), []);
  const valid = [{ id: 1, versionNo: 2, languageCode: 'vi', title: 'Tiêu đề', description: 'Nội dung' }];
  assert.equal(validateContentHistory(valid), valid);
});

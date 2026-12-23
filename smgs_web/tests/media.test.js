import test from 'node:test';
import assert from 'node:assert/strict';
import { artifactImageUrl, validateMediaFile, uploadMedia, mediaApi } from '../src/services/mediaApi.js';

test('list and gallery resolve artifact images to the same configured API', () => {
  const page = 'https://web.example';
  const api = 'https://backend.example/api';
  const path = '/api/artifacts/16/media/48/file?size=small';
  const expected = 'https://backend.example' + path;
  for (const src of [path, page + path, expected]) {
    assert.equal(artifactImageUrl(src, page, api), expected);
  }
  assert.equal(artifactImageUrl(path, page, '/api'), page + path);
  assert.equal(artifactImageUrl('https://external.example' + path, page, api), null);
  assert.equal(artifactImageUrl('/assets/images/placeholder.svg', page, api), null);
});

test('image/GLB selection rejects empty, unsupported, external glTF and oversized files', () => {
  validateMediaFile({ name: 'image.webp', size: 12 });
  validateMediaFile({ name: 'model.glb', size: 12 }, true);
  for (const file of [null, { name: 'a.png', size: 0 }, { name: 'a.svg', size: 10 }, { name: 'a.png', size: 16 * 1024 * 1024 }])
    assert.throws(() => validateMediaFile(file));
  assert.throws(() => validateMediaFile({ name: 'a.gltf', size: 10 }, true));
});

test('authenticated multipart upload reports progress, API errors and cancellation', async () => {
  const oldXHR = globalThis.XMLHttpRequest, oldStorage = globalThis.localStorage;
  globalThis.localStorage = { getItem: key => key === 'smgs_web_jwt_token' ? 'test-token' : null };
  let request;
  globalThis.XMLHttpRequest = class {
    upload = {}; headers = {};
    constructor() { request = this; }
    open(method, url) { this.method = method; this.url = url; }
    setRequestHeader(key, value) { this.headers[key] = value; }
    send(body) { this.body = body; }
    abort() { this.onabort(); this.onloadend(); }
  };
  try {
    let progress;
    const form = new FormData(); form.append('file', new Blob(['content']), 'a.png');
    const promise = uploadMedia('artifacts/1/media', form, value => progress = value);
    assert.equal(request.timeout, 180000);
    assert.equal(request.headers.Authorization, 'Bearer test-token');
    assert.equal(request.headers['Content-Type'], undefined);
    assert.equal(request.body, form);
    request.upload.onprogress({ lengthComputable: true, loaded: 5, total: 10 }); assert.equal(progress, 50);
    request.status = 201; request.responseText = '{"data":{"id":1}}'; request.onload(); request.onloadend();
    assert.deepEqual(await promise, { id: 1 });
    const failed = uploadMedia('museums/1/image', form);
    request.status = 503; request.responseText = '{"message":"Storage unavailable"}'; request.onload(); request.onloadend();
    await assert.rejects(failed, /Hệ thống đang gặp sự cố/);
    const controller = new AbortController(); const canceled = uploadMedia('artifacts/1/model-3d', form, undefined, controller.signal);
    controller.abort(); await assert.rejects(canceled, { name: 'AbortError' });
    const timeout = uploadMedia('artifacts/1/model-3d', form); request.ontimeout(); await assert.rejects(timeout, /quá thời gian/);
    const scan = uploadMedia('artifacts/1/scans', form, undefined, undefined, { timeoutMs: 900000 });
    assert.equal(request.timeout, 900000);
    request.ontimeout(); await assert.rejects(scan, { code: 'UPLOAD_TIMEOUT' });
  } finally { globalThis.XMLHttpRequest = oldXHR; globalThis.localStorage = oldStorage; }
});

test('preview and deletion use backend authentication without R2 credentials', async () => {
  const oldFetch = globalThis.fetch, oldStorage = globalThis.localStorage;
  globalThis.localStorage = { getItem: () => 'token' };
  globalThis.fetch = async (url, options) => {
    assert.equal(options.headers.Authorization, 'Bearer token');
    assert.equal(url, '/api/artifacts/1/media/2/file');
    return new Response('image', { status: 200 });
  };
  try { assert.equal(await (await mediaApi('artifacts/1/media/2/file', { blob: true })).text(), 'image'); }
  finally { globalThis.fetch = oldFetch; globalThis.localStorage = oldStorage; }
});

test('mediaApi reports streaming blob download progress when Content-Length is present', async () => {
  const oldFetch = globalThis.fetch, oldStorage = globalThis.localStorage;
  globalThis.localStorage = { getItem: () => 'token' };
  const encoder = new TextEncoder();
  const part1 = encoder.encode('hello ');
  const part2 = encoder.encode('world!');
  const total = part1.byteLength + part2.byteLength;
  globalThis.fetch = async () => new Response(new ReadableStream({
    start(controller) {
      controller.enqueue(part1);
      controller.enqueue(part2);
      controller.close();
    }
  }), {
    status: 200,
    headers: { 'content-type': 'model/gltf-binary', 'content-length': String(total) }
  });
  const events = [];
  try {
    const blob = await mediaApi('artifacts/1/scans/job/model', {
      blob: true,
      direct: true,
      onProgress: p => events.push(p)
    });
    assert.equal(await blob.text(), 'hello world!');
    assert.equal(events.at(-1)?.loaded, total);
    assert.equal(events.at(-1)?.percent, 100);
  } finally { globalThis.fetch = oldFetch; globalThis.localStorage = oldStorage; }
});

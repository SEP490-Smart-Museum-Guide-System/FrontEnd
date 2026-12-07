import test from 'node:test';
import assert from 'node:assert/strict';
import { allPages, backend, artifactView, latestArtifactReviews, museumView, reviewView, complaintView } from '../src/services/backend.js';

globalThis.localStorage = { getItem: () => null };
const response = data => new Response(JSON.stringify({ data }));
test('empty DB lists remain empty; an array endpoint is never paginated repeatedly', async t => {
  t.mock.method(globalThis, 'fetch', async () => response([]));
  assert.deepEqual(await allPages('museums'), []);
  const rows = Array.from({ length: 50 }, (_, id) => ({ id }));
  globalThis.fetch = t.mock.fn(async () => response(rows));
  assert.deepEqual(await allPages('commerce/museums/7/products'), rows);
  assert.equal(globalThis.fetch.mock.callCount(), 1);
});

test('all pages are loaded without losing filters or duplicating records', async t => {
  const urls = [];
  t.mock.method(globalThis, 'fetch', async url => {
    urls.push(url);
    const page = Number(new URL(url, 'https://example.invalid').searchParams.get('page'));
    return response({ items: [{ id: page }], totalPages: 2, totalCount: 2 });
  });
  assert.deepEqual(await allPages('artifacts?museumId=7'), [{ id: 1 }, { id: 2 }]);
  assert.ok(urls.every(url => url.includes('museumId=7')));
});

test('HTTP errors and malformed success responses never become empty or sample data', async t => {
  const stub = t.mock.method(globalThis, 'fetch');
  for (const status of [401, 403, 500]) {
    stub.mock.mockImplementation(async () => new Response(JSON.stringify({ message: 'Không thể tải dữ liệu' }), { status }));
    await assert.rejects(allPages('museums'), /Không thể tải dữ liệu/);
  }
  stub.mock.mockImplementation(async () => response({ invalid: true }));
  await assert.rejects(allPages('artifacts'), /không hợp lệ/);
  stub.mock.mockImplementation(async () => new Response('{}'));
  await assert.rejects(backend('museums'), /không hợp lệ/);
});

test('adapters do not invent geographic, media, QR or analytics values', () => {
  const museum = museumView({ id: 7, name: 'Bảo tàng từ DB', isActive: true });
  assert.equal(museum.image, '');
  assert.equal(museum.latitude, undefined);
  assert.equal(museum.openingHours, '');
  const artifact = artifactView({ id: 1, museumId: 7, name: 'Hiện vật từ DB' });
  assert.equal(artifact.code, '');
  assert.equal(artifact.qrCode, '');
  assert.equal(artifact.scansCount, undefined);
  assert.equal(artifact.modelUrl, '');
});

test('reviewView and complaintView convert raw GUIDs to user-friendly visitor labels', () => {
  const review = reviewView({ id: 1, museumId: 7, visitorId: '50c0fccd-a4e3-4e27-b372-985970f78a9f', overallRating: 5 }, [{ id: 7, name: 'Bảo tàng Lịch sử' }]);
  assert.equal(review.visitorName, 'Khách tham quan');
  const complaint = complaintView({ id: 2, subject: 'Khiếu nại', body: 'Chi tiết', visitorId: '50c0fccd-a4e3-4e27-b372-985970f78a9f', status: 'Open' });
  assert.equal(complaint.visitorName, 'Khách tham quan');
  assert.equal(complaint.type, 'complaint');

  const refundComplaint = complaintView({
    id: 3,
    subject: 'Yêu cầu kiểm tra & hoàn tiền đơn hàng',
    body: '[Loại: Hoàn tiền]\n[Mã đơn: #9426bd35-1111-2222-3333-444444444444]\nKhách đổi lịch',
    visitorId: '50c0fccd-a4e3-4e27-b372-985970f78a9f',
    museumId: 7,
    museumName: 'Bảo tàng Lịch sử Quốc gia',
    status: 'New'
  });
  assert.equal(refundComplaint.type, 'refund');
  assert.equal(refundComplaint.orderRef, '9426bd35-1111-2222-3333-444444444444');
  assert.equal(refundComplaint.museumId, 7);
  assert.equal(refundComplaint.museumName, 'Bảo tàng Lịch sử Quốc gia');
  assert.equal(refundComplaint.museum, 'Bảo tàng Lịch sử Quốc gia');
  assert.equal(refundComplaint.detail.includes('[Loại:'), false);

  const fallbackMuseumComplaint = complaintView({
    id: 5,
    subject: 'Hoàn vé',
    body: '[Loại: Hoàn tiền]\n[Mã đơn: #11112222-1111-2222-3333-444444444444]\nĐổi kế hoạch',
    visitorId: '50c0fccd-a4e3-4e27-b372-985970f78a9f',
    museumId: 9,
    status: 'New'
  });
  assert.equal(fallbackMuseumComplaint.museumName, 'Bảo tàng #9');

  const techComplaint = complaintView({
    id: 4,
    subject: 'Báo lỗi ứng dụng hoặc AI hướng dẫn',
    body: '[Loại: Lỗi kỹ thuật / AI]\nTTS không phát tiếng',
    visitorId: '50c0fccd-a4e3-4e27-b372-985970f78a9f',
    status: 'InProgress'
  });
  assert.equal(techComplaint.type, 'operations');
  assert.equal(techComplaint.detail, 'TTS không phát tiếng');
});

test('array endpoints with pagination fetch the next page while preserving filters', async t => {
  const calls = [];
  t.mock.method(globalThis, 'fetch', async url => {
    calls.push(url); const page = Number(new URL(url, 'https://example.invalid').searchParams.get('page'));
    return response(page === 1 ? Array.from({ length: 50 }, (_, id) => ({ id })) : [{ id: 50 }]);
  });
  const rows = await allPages('question-bank/questions?artifactId=11', { pagedArray: true });
  assert.equal(rows.length, 51); assert.equal(calls.length, 2);
  assert.ok(calls.every(url => url.includes('artifactId=11')));
});

test('artifact status reflects activity', () => {
  assert.equal(artifactView({ isActive: true }).status, 'active');
  assert.equal(artifactView({ isActive: false }).status, 'inactive');
});

test('latest submitted artifact version determines review status', () => {
  const row = (id, status) => ({ id, status, targetArtifactId: 7, createdAt: `2026-11-${id}` });
  for (const status of ['pending_review', 'published', 'rejected']) {
    assert.equal(latestArtifactReviews([row(12, status), row(11, 'published'), row(13, 'archived')]).get(7).status, status);
  }
  assert.equal(latestArtifactReviews([]).has(7), false);
});

test('authenticated 401 responses notify session handler without crashing when window is absent', async t => {
  const prevStorage = globalThis.localStorage;
  const prevWindow = globalThis.window;
  let events = 0;
  try {
    globalThis.localStorage = { getItem: key => (key === 'smgs_web_jwt_token' ? 'jwt-123' : null) };
    globalThis.window = { dispatchEvent: evt => { if (evt?.type === 'smgs:unauthorized') events++; } };
    t.mock.method(globalThis, 'fetch', async () => new Response(JSON.stringify({ message: 'Phiên đăng nhập đã hết hạn.' }), { status: 401 }));
    await assert.rejects(backend('dashboard/staff'), /Phiên đăng nhập/);
    assert.equal(events, 1);
  } finally {
    globalThis.localStorage = prevStorage;
    globalThis.window = prevWindow;
  }
});

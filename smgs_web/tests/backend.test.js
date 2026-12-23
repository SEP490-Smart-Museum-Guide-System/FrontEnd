import test from 'node:test';
import assert from 'node:assert/strict';
import { allPages, backend, artifactView, latestArtifactReviews, museumView, reviewView, complaintView, tourView, getLiveApprovedVersion, summarizeTourActiveVersions } from '../src/services/backend.js';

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

test('tourView displays live approved version instead of future-scheduled version', () => {
  const pastIso = new Date(Date.now() - 86_400_000).toISOString();
  const futureIso = new Date(Date.now() + 86_400_000 * 3).toISOString();
  const tour = {
    id: 12,
    title: 'Tuyến v1',
    description: 'Mô tả v1',
    estimatedMinutes: 30,
    status: 'published',
    items: [{ artifactId: 1, orderNo: 1 }],
    versions: [
      {
        id: 101,
        versionNo: 1,
        title: 'Tuyến đang mở v1',
        description: 'Mô tả v1',
        estimatedMinutes: 30,
        status: 'approved',
        publicAt: pastIso,
        items: [{ artifactId: 1, orderNo: 1 }, { artifactId: 2, orderNo: 2 }]
      },
      {
        id: 102,
        versionNo: 2,
        title: 'Tuyến hẹn giờ tuần sau v2',
        description: 'Mô tả v2',
        estimatedMinutes: 45,
        status: 'approved',
        publicAt: futureIso,
        items: [{ artifactId: 1, orderNo: 1 }, { artifactId: 2, orderNo: 2 }, { artifactId: 3, orderNo: 3 }]
      }
    ]
  };
  const view = tourView(tour);
  assert.equal(view.title, 'Tuyến đang mở v1');
  assert.equal(view.estimatedMinutes, 30);
  assert.equal(view.latestVersionNo, 1);
  assert.deepEqual(view.artifacts, [1, 2]);

  const scheduledOnly = tourView({ ...tour, status: 'draft', versions: [tour.versions[1]] });
  assert.equal(scheduledOnly.title, 'Tuyến hẹn giờ tuần sau v2');
  assert.equal(scheduledOnly.latestVersionNo, 2);

  const withDraft = tourView({
    ...tour,
    versions: [
      ...tour.versions,
      { id: 103, versionNo: 3, title: 'Bản nháp v3', description: 'Draft', estimatedMinutes: 50, status: 'draft', items: [{ artifactId: 9, orderNo: 1 }] }
    ]
  });
  assert.equal(withDraft.title, 'Bản nháp v3');
  assert.equal(withDraft.latestVersionNo, 3);
});

test('summarizeTourActiveVersions surfaces visitors on older and withdrawn versions cleanly', () => {
  const onlyLive = summarizeTourActiveVersions([
    { id: 3, versionNo: 3, status: 'approved', activeVisitorCount: 2 },
    { id: 2, versionNo: 2, status: 'approved', activeVisitorCount: 0 },
    { id: 1, versionNo: 1, status: 'approved', activeVisitorCount: 0 }
  ], 3);
  assert.equal(onlyLive.hasNonLiveActive, false);
  assert.equal(onlyLive.liveActiveCount, 2);
  assert.equal(onlyLive.cardNotice, '');
  assert.deepEqual(onlyLive.cardBadges.map(b => `${b.tone}:${b.text}`), ['live:v3 · 2 khách']);

  // Teacher scenario: v3 is public (0 active), v1 still has 1 active visitor
  const oldOnly = summarizeTourActiveVersions([
    { id: 3, versionNo: 3, status: 'approved', activeVisitorCount: 0 },
    { id: 2, versionNo: 2, status: 'approved', activeVisitorCount: 0 },
    { id: 1, versionNo: 1, status: 'approved', activeVisitorCount: 1 }
  ], 3);
  assert.equal(oldOnly.hasNonLiveActive, true);
  assert.equal(oldOnly.nonLiveActiveCount, 1);
  assert.equal(oldOnly.cardNotice, 'Trong đó: bản cũ v1 (1 khách)');
  assert.deepEqual(oldOnly.cardBadges.map(b => b.text), ['v1 · 1 khách']);
  assert.deepEqual(oldOnly.cardBadges.map(b => b.title), ['v1 (bản cũ): 1 khách']);

  // Mixed: both v3 (live) and v1 (older) have active visitors
  const mixed = summarizeTourActiveVersions([
    { id: 3, versionNo: 3, status: 'approved', activeVisitorCount: 2 },
    { id: 1, versionNo: 1, status: 'approved', activeVisitorCount: 1 }
  ], 3);
  assert.equal(mixed.hasNonLiveActive, true);
  assert.equal(mixed.cardNotice, 'Trong đó: v3 (công khai): 2 · bản cũ v1: 1');
  assert.deepEqual(mixed.cardBadges.map(b => `${b.tone}:${b.text}`), ['live:v3 · 2 khách', 'old:v1 · 1 khách']);
  assert.equal(mixed.tooltip, 'v3 (đang công khai): 2 khách\nv1 (bản cũ): 1 khách');

  // Paused tour: v3 is paused (not public!) and v1 still has active visitors
  const pausedMixed = summarizeTourActiveVersions([
    { id: 3, versionNo: 3, status: 'approved', activeVisitorCount: 2 },
    { id: 1, versionNo: 1, status: 'approved', activeVisitorCount: 1 }
  ], 3, { liveLabel: 'tạm ngưng' });
  assert.equal(pausedMixed.cardNotice, 'Trong đó: v3 (tạm ngưng): 2 · bản cũ v1: 1');
  assert.deepEqual(pausedMixed.cardBadges.map(b => `${b.tone}:${b.text}`), ['paused:v3 tạm ngưng · 2', 'old:v1 · 1 khách']);

  // Mixed withdrawn (v2) + superseded (v1) when v3 is public with 0 visitors
  const mixedNonLive = summarizeTourActiveVersions([
    { id: 3, versionNo: 3, status: 'approved', activeVisitorCount: 0 },
    { id: 2, versionNo: 2, status: 'withdrawn', activeVisitorCount: 1 },
    { id: 1, versionNo: 1, status: 'approved', activeVisitorCount: 1 }
  ], 3);
  assert.equal(mixedNonLive.supersededActiveCount, 1);
  assert.equal(mixedNonLive.withdrawnActiveCount, 1);
  assert.equal(mixedNonLive.cardNotice, 'Trong đó: v2 thu hồi (1), v1 bản cũ (1)');
  assert.deepEqual(mixedNonLive.cardBadges.map(b => `${b.tone}:${b.text}`), ['withdrawn:v2 · 1 khách', 'old:v1 · 1 khách']);

  // Legacy approved version without publicAt is still recognized consistently
  assert.equal(getLiveApprovedVersion([
    { id: 1, versionNo: 1, status: 'approved', publicAt: null },
    { id: 2, versionNo: 2, status: 'draft', publicAt: null }
  ])?.id, 1);

  // Withdrawn version still has active visitors (no live version)
  const withdrawn = summarizeTourActiveVersions([
    { id: 1, versionNo: 1, status: 'withdrawn', activeVisitorCount: 2 }
  ], null);
  assert.equal(withdrawn.hasNonLiveActive, true);
  assert.equal(withdrawn.cardNotice, 'Trong đó: bản đã thu hồi v1 (2 khách)');
  assert.deepEqual(withdrawn.cardBadges.map(b => `${b.tone}:${b.text}`), ['withdrawn:v1 · 2 khách']);

  // Scalable summary for many older versions (e.g. 5 older versions with 12 visitors)
  const manyOlder = summarizeTourActiveVersions([
    { id: 6, versionNo: 6, status: 'approved', activeVisitorCount: 0 },
    { id: 5, versionNo: 5, status: 'approved', activeVisitorCount: 3 },
    { id: 4, versionNo: 4, status: 'approved', activeVisitorCount: 2 },
    { id: 3, versionNo: 3, status: 'approved', activeVisitorCount: 4 },
    { id: 2, versionNo: 2, status: 'approved', activeVisitorCount: 1 },
    { id: 1, versionNo: 1, status: 'approved', activeVisitorCount: 2 }
  ], 6);
  assert.equal(manyOlder.hasNonLiveActive, true);
  assert.equal(manyOlder.nonLiveActiveCount, 12);
  assert.equal(manyOlder.cardNotice, 'Trong đó: 12 khách ở 5 bản cũ');
  assert.deepEqual(manyOlder.cardBadges.map(b => `${b.tone}:${b.text}`), ['old:5 bản cũ · 12 khách']);
});

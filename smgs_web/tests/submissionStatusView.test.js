import test from 'node:test';
import assert from 'node:assert/strict';
import {
  buildSubmissionGroups,
  filterSubmissions,
  resolveSubmissionStatusKey,
  summarizeSubmissionCounts,
} from '../src/utils/submissionStatusView.js';

const SAMPLE_ARTIFACTS = [
  { id: 10, museumId: 1, name: 'test', code: 'HV019', image: '' },
  { id: 20, museumId: 1, name: 'Bình gốm hoa lam trang trí rồng và hoa văn mây', code: 'HV005', image: '' },
];

// Mirrors the exact screenshot order where published v1 (2026-12-21) was wedged between pending VI and pending EN (2026-12-22).
const SCREENSHOT_ITEMS = [
  {
    id: 102, backendId: 102, targetArtifactId: 10, targetArtifactName: 'test',
    title: 'Test', languageCode: 'vi', versionNo: 2, status: 'pending_review',
    submittedDate: '2026-12-22T14:15:10.956768Z', description: 'Nội dung tiếng Việt bản 2.', isAiGenerated: false,
  },
  {
    id: 101, backendId: 101, targetArtifactId: 10, targetArtifactName: 'test',
    title: 'Test', languageCode: 'vi', versionNo: 1, status: 'published',
    submittedDate: '2026-12-21T12:54:46.158796Z', description: 'Nội dung tiếng Việt bản 1.',
    feedback: 'Đã thẩm định phê duyệt theo quy chuẩn lưu trữ và truyền thông di sản bảo tàng.',
  },
  {
    id: 103, backendId: 103, targetArtifactId: 10, targetArtifactName: 'test',
    title: 'test', languageCode: 'en', versionNo: 1, status: 'pending_review',
    submittedDate: '2026-12-22T14:15:10.686759Z', description: 'English narration version 1.', isAiGenerated: true,
  },
  {
    id: 201, backendId: 201, targetArtifactId: 20, targetArtifactName: 'Bình gốm hoa lam trang trí rồng và hoa văn mây',
    title: 'Blue-and-White Ceramic Vase Decorated with Dragons and Cloud Motifs',
    languageCode: 'en', versionNo: 1, status: 'published',
    submittedDate: '2026-12-08T02:17:25.099345Z',
  },
  {
    id: 200, backendId: 200, targetArtifactId: 20, targetArtifactName: 'Bình gốm hoa lam trang trí rồng và hoa văn mây',
    title: 'Bình gốm hoa lam trang trí rồng và hoa văn mây',
    languageCode: 'vi', versionNo: 1, status: 'published',
    submittedDate: '2026-12-08T02:17:23.591598Z',
  },
];

test('groups pending VI and EN side-by-side and moves older published VI into history instead of wedging it in between', () => {
  const groups = buildSubmissionGroups(SCREENSHOT_ITEMS, SAMPLE_ARTIFACTS);
  assert.equal(groups.length, 2);

  // Artifact with pending_review versions always sorts first.
  const first = groups[0];
  assert.equal(first.artifactId, 10);
  assert.equal(first.pendingCount, 2);
  assert.deepEqual(
    first.primaryItems.map(i => `${i.languageCode}:v${i.versionNo}:${i.status}`),
    ['vi:v2:pending_review', 'en:v1:pending_review']
  );
  // Older published VI v1 is tucked into olderItems, not sandwiched between VI v2 and EN v1.
  assert.deepEqual(
    first.olderItems.map(i => `${i.languageCode}:v${i.versionNo}:${i.status}`),
    ['vi:v1:published']
  );

  // Second artifact pairs VI then EN cleanly.
  const second = groups[1];
  assert.equal(second.artifactId, 20);
  assert.deepEqual(second.primaryItems.map(i => i.languageCode), ['vi', 'en']);
  assert.equal(second.olderItems.length, 0);
});

test('counts and filters pending, published, language, and tour vs artifact accurately', () => {
  const tourItem = {
    id: 'tour_version_9', backendId: 9, tourId: 3, type: 'new_tour',
    title: 'Hành trình Gốm cổ', versionNo: 2, status: 'published',
    publicAt: '2099-01-01T00:00:00Z', submittedDate: '2026-12-20T10:00:00Z',
  };
  const rejectedArtifact = {
    id: 301, backendId: 301, targetArtifactId: 30, targetArtifactName: 'Trống đồng',
    title: 'Trống đồng Đông Sơn', languageCode: 'vi', versionNo: 1, status: 'rejected',
    feedback: 'Cần bổ sung niên đại theo hồ sơ.', submittedDate: '2026-12-22T10:00:00Z',
  };
  const all = [...SCREENSHOT_ITEMS, tourItem, rejectedArtifact];
  const counts = summarizeSubmissionCounts(all, Date.parse('2026-12-22T15:00:00Z'));

  assert.equal(counts.pending_review, 2);
  assert.equal(counts.needs_action, 1);
  assert.equal(counts.published, 4); // 3 published artifacts + 1 scheduled tour
  assert.equal(counts.tours, 1);
  assert.equal(resolveSubmissionStatusKey(tourItem, Date.parse('2026-12-22T15:00:00Z')), 'scheduled');

  const onlyPending = filterSubmissions(all, { statusFilter: 'pending_review' });
  assert.equal(onlyPending.length, 2);

  const onlyEn = filterSubmissions(all, { categoryFilter: 'artifact', languageFilter: 'en' });
  assert.equal(onlyEn.length, 2);

  const byFeedback = filterSubmissions(all, { searchTerm: 'niên đại' });
  assert.deepEqual(byFeedback.map(i => i.id), [301]);
});

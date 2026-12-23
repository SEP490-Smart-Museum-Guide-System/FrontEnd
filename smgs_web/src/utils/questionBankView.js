/**
 * Pure view-model helpers for QuestionBank ("Ngân hàng câu hỏi").
 * Prioritizes actionable items (rejected questions first for Staff, draft/pending first for Curator),
 * summarizes counts per status, and supports filtering by status, language, and search (including curator review notes).
 */

export const QUESTION_STATUS_META = {
  rejected: {
    key: 'rejected',
    label: 'Bị từ chối · Cần sửa',
    shortLabel: 'Bị từ chối',
    tone: 'rejected',
  },
  draft: {
    key: 'draft',
    label: 'Chờ thẩm định',
    shortLabel: 'Chờ thẩm định',
    tone: 'draft',
  },
  approved: {
    key: 'approved',
    label: 'Đã phê duyệt',
    shortLabel: 'Đã duyệt',
    tone: 'approved',
  },
};

export function normalizeQuestionStatus(status) {
  const value = String(status || 'draft').trim().toLowerCase();
  if (value === 'rejected') return 'rejected';
  if (value === 'approved' || value === 'published') return 'approved';
  return 'draft';
}

export function getQuestionStatusMeta(status) {
  return QUESTION_STATUS_META[normalizeQuestionStatus(status)] || QUESTION_STATUS_META.draft;
}

export function summarizeQuestionCounts(questions = []) {
  const counts = { all: 0, rejected: 0, draft: 0, approved: 0, vi: 0, en: 0 };
  for (const q of questions) {
    counts.all += 1;
    const status = normalizeQuestionStatus(q?.status);
    counts[status] += 1;
    const lang = String(q?.languageCode || 'vi').toLowerCase().startsWith('en') ? 'en' : 'vi';
    counts[lang] += 1;
  }
  return counts;
}

export function sortAndFilterQuestions(questions = [], {
  statusFilter = 'all',
  languageFilter = 'all',
  searchTerm = '',
  prioritizeCurator = false,
} = {}) {
  const query = String(searchTerm || '').trim().toLowerCase();
  const rank = prioritizeCurator
    ? { draft: 0, rejected: 1, approved: 2 }
    : { rejected: 0, draft: 1, approved: 2 };

  return questions
    .filter(q => {
      const status = normalizeQuestionStatus(q?.status);
      if (statusFilter !== 'all' && status !== statusFilter) return false;
      const lang = String(q?.languageCode || 'vi').toLowerCase().startsWith('en') ? 'en' : 'vi';
      if (languageFilter !== 'all' && lang !== languageFilter) return false;
      if (query) {
        const haystack = [
          q?.content,
          q?.explanation,
          q?.reviewNote,
          ...(q?.options || []).map(o => o?.content),
        ].join(' ').toLowerCase();
        if (!haystack.includes(query)) return false;
      }
      return true;
    })
    .sort((a, b) => {
      const rA = rank[normalizeQuestionStatus(a?.status)] ?? 9;
      const rB = rank[normalizeQuestionStatus(b?.status)] ?? 9;
      if (rA !== rB) return rA - rB;
      return Number(b?.id || 0) - Number(a?.id || 0);
    });
}

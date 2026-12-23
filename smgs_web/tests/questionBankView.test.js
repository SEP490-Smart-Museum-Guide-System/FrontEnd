import test from 'node:test';
import assert from 'node:assert/strict';
import {
  sortAndFilterQuestions,
  summarizeQuestionCounts,
} from '../src/utils/questionBankView.js';

const QUESTIONS = [
  { id: 10, languageCode: 'vi', status: 'approved', content: 'Câu đã duyệt?', explanation: 'OK', reviewNote: 'Tốt', options: [{ id: 1, content: 'A', isCorrect: true }] },
  { id: 12, languageCode: 'vi', status: 'draft', content: 'Câu đang chờ duyệt?', explanation: 'Chi tiết', reviewNote: null, options: [{ id: 2, content: 'B', isCorrect: true }] },
  { id: 8, languageCode: 'vi', status: 'rejected', content: 'Hình dáng bình gốm?', explanation: 'cổ ngắn', reviewNote: 'sai câu, thiếu căn cứ', options: [{ id: 3, content: 'Cổ ngắn', isCorrect: true }] },
  { id: 15, languageCode: 'en', status: 'rejected', content: 'What is the shape?', explanation: 'Short neck', reviewNote: 'Incorrect option', options: [{ id: 4, content: 'Short neck', isCorrect: true }] },
];

test('sorts rejected questions to the very top for museum staff and draft first for curator', () => {
  const counts = summarizeQuestionCounts(QUESTIONS);
  assert.deepEqual(counts, { all: 4, rejected: 2, draft: 1, approved: 1, vi: 3, en: 1 });

  const staffOrder = sortAndFilterQuestions(QUESTIONS, { prioritizeCurator: false });
  assert.deepEqual(staffOrder.map(q => `${q.id}:${q.status}`), ['15:rejected', '8:rejected', '12:draft', '10:approved']);

  const curatorOrder = sortAndFilterQuestions(QUESTIONS, { prioritizeCurator: true });
  assert.deepEqual(curatorOrder.map(q => `${q.id}:${q.status}`), ['12:draft', '15:rejected', '8:rejected', '10:approved']);
});

test('filters by rejected status, language, and curator review note search', () => {
  const onlyRejected = sortAndFilterQuestions(QUESTIONS, { statusFilter: 'rejected' });
  assert.deepEqual(onlyRejected.map(q => q.id), [15, 8]);

  const onlyRejectedVi = sortAndFilterQuestions(QUESTIONS, { statusFilter: 'rejected', languageFilter: 'vi' });
  assert.deepEqual(onlyRejectedVi.map(q => q.id), [8]);

  const byReviewNote = sortAndFilterQuestions(QUESTIONS, { searchTerm: 'sai câu' });
  assert.deepEqual(byReviewNote.map(q => q.id), [8]);
});

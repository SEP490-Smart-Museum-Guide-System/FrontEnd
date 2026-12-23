import React, { useMemo, useState } from 'react';
import {
  AlertTriangle,
  CheckCircle2,
  Clock3,
  FileEdit,
  Languages,
  MessageSquareWarning,
  MessageSquareText,
  Plus,
  RefreshCw,
  Search,
  ShieldCheck,
  Sparkles,
} from 'lucide-react';
import { useApp, formatCurationDate } from '../../context/AppContext';
import { backend, allPages } from '../../services/backend';
import { alertAppDialog, confirmAppDialog } from '../common/appDialogs';
import { Field, Modal, PageTitle, LoadState, ErrorNotice, Empty, useData, useAction, statusLabels } from '../common/BusinessUI';
import { findContentWarnings, inappropriateContentWarning } from '../../utils/contentModeration';
import {
  getQuestionStatusMeta,
  groupQuizzesByLanguage,
  normalizeQuestionStatus,
  sortAndFilterQuestions,
  summarizeQuestionCounts,
} from '../../utils/questionBankView';
import './curation.css';

const EMPTY_LIST = [];
const QUESTIONS_PER_PAGE = 5;

export default function QuestionBank({ imported, onOpenAI }) {
  const { artifacts, currentMuseum, currentRole, museums, setSelectedMuseumId } = useApp();
  const scoped = useMemo(
    () => artifacts.filter(a => a.museumId === currentMuseum?.id && a.status !== 'inactive'),
    [artifacts, currentMuseum?.id]
  );
  const [artifactId, setArtifactId] = useState(imported?.artifactId?.toString() || '');
  const [statusFilter, setStatusFilter] = useState('all'); // 'all' | 'rejected' | 'draft' | 'approved'
  const [languageFilter, setLanguageFilter] = useState('all'); // 'all' | 'vi' | 'en'
  const [searchTerm, setSearchTerm] = useState('');
  const [questionPage, setQuestionPage] = useState(1);
  const [savedDrafts, setSavedDrafts] = useState([]);
  const [batchBusy, setBatchBusy] = useState(false);
  const [hasPickedArtifact, setHasPickedArtifact] = useState(Boolean(imported?.artifactId));
  const [summaryReloadTick, setSummaryReloadTick] = useState(0);

  const canReview = ['administrator', 'curator'].includes(currentRole);
  const canGenerate = ['administrator', 'museumStaff'].includes(currentRole);
  const isCuratorOnly = currentRole === 'curator';

  const museumQuestionSummary = useData(
    `qb-museum-summary:${currentMuseum?.id || 0}:${scoped.map(a => a.id).join(',')}:${summaryReloadTick}`,
    async signal => {
      if (!isCuratorOnly || !scoped.length) return { byArtifact: {}, totals: null };
      const entries = await Promise.all(
        scoped.map(async a => {
          const [qs, qzs] = await Promise.all([
            allPages(`question-bank/questions?artifactId=${a.id}`, { signal, pagedArray: true }).catch(() => []),
            backend(`question-bank/quizzes?artifactId=${a.id}`, { signal }).catch(() => [])
          ]);
          const qSummary = summarizeQuestionCounts(qs);
          const publishedQuizzes = (qzs || []).filter(qz => qz.status === 'published').length;
          const draftQuizzes = (qzs || []).length - publishedQuizzes;
          return [String(a.id), { ...qSummary, publishedQuizzes, draftQuizzes }];
        })
      );
      const byArtifact = Object.fromEntries(entries);
      const totals = entries.reduce(
        (acc, [, s]) => ({
          draft: acc.draft + s.draft,
          rejected: acc.rejected + s.rejected,
          approved: acc.approved + s.approved,
          publishedQuizzes: acc.publishedQuizzes + s.publishedQuizzes,
          draftQuizzes: acc.draftQuizzes + s.draftQuizzes
        }),
        { draft: 0, rejected: 0, approved: 0, publishedQuizzes: 0, draftQuizzes: 0 }
      );
      return { byArtifact, totals };
    },
    { byArtifact: {}, totals: null }
  );

  const summaryByArtifact = museumQuestionSummary.data?.byArtifact || {};
  const museumTotals = museumQuestionSummary.data?.totals || null;
  const firstPendingCuratorArtifact = isCuratorOnly
    ? scoped.find(a => {
        const s = summaryByArtifact[String(a.id)];
        return s && (s.draft > 0 || s.draftQuizzes > 0);
      })
    : null;

  const selected = scoped.some(a => String(a.id) === artifactId)
    ? artifactId
    : (!hasPickedArtifact && firstPendingCuratorArtifact)
      ? String(firstPendingCuratorArtifact.id)
      : (scoped[0] ? String(scoped[0].id) : '');

  const data = useData(
    `questions:${selected}`,
    async signal => selected
      ? Promise.all([
          allPages(`question-bank/questions?artifactId=${selected}`, { signal, pagedArray: true }),
          backend(`question-bank/quizzes?artifactId=${selected}`, { signal }),
        ])
      : [[], []],
    [[], []]
  );

  const reloadQuestionWorkspace = () => {
    data.reload();
    if (isCuratorOnly) setSummaryReloadTick(t => t + 1);
  };

  const [modal, setModal] = useState(null);
  const action = useAction('Đã lưu thay đổi vào ngân hàng câu hỏi.');

  const allQuestions = data.data[0] || EMPTY_LIST;
  const allQuizzes = data.data[1] || EMPTY_LIST;

  const counts = useMemo(() => summarizeQuestionCounts(allQuestions), [allQuestions]);
  const quizGroups = useMemo(
    () => groupQuizzesByLanguage(allQuizzes, allQuestions),
    [allQuizzes, allQuestions]
  );
  const visibleQuizLangs = languageFilter === 'vi'
    ? ['vi']
    : languageFilter === 'en'
      ? ['en']
      : ['vi', 'en'];
  const visibleQuestions = useMemo(
    () => sortAndFilterQuestions(allQuestions, {
      statusFilter,
      languageFilter,
      searchTerm,
      prioritizeCurator: isCuratorOnly,
    }),
    [allQuestions, statusFilter, languageFilter, searchTerm, isCuratorOnly]
  );

  const unsavedDrafts = (imported?.drafts || [])
    .map((draft, index) => ({ draft, index }))
    .filter(({ index }) => !savedDrafts.includes(index));

  async function handleSaveAllDrafts() {
    if (!unsavedDrafts.length || batchBusy) return;
    if (unsavedDrafts.some(({ draft }) => findContentWarnings(draft.content, draft.explanation, ...(draft.options || []).map(o => o.content)).length)) {
      alertAppDialog(inappropriateContentWarning, { title: 'Cần chỉnh sửa câu hỏi AI' });
      return;
    }
    setBatchBusy(true);
    try {
      for (const { draft, index } of unsavedDrafts) {
        const correct = draft.options.findIndex(o => o.isCorrect);
        await backend(`question-bank/questions?artifactId=${selected}`, {
          method: 'POST',
          body: {
            content: draft.content.trim(),
            explanation: (draft.explanation || '').trim(),
            languageCode: draft.languageCode || 'vi',
            options: draft.options.map((o, i) => ({
              content: o.content.trim(),
              isCorrect: i === (correct >= 0 ? correct : 0)
            }))
          }
        });
        setSavedDrafts(prev => [...prev, index]);
      }
      data.reload();
    } catch (err) {
      alertAppDialog(err.message || 'Lỗi khi lưu câu hỏi hàng loạt.', { title: 'Không thể lưu câu hỏi' });
    } finally {
      setBatchBusy(false);
    }
  }

  const pendingQuestions = allQuestions.filter(q => normalizeQuestionStatus(q.status) === 'draft');
  const totalQuestionPages = Math.max(1, Math.ceil(visibleQuestions.length / QUESTIONS_PER_PAGE));
  const safeQuestionPage = Math.min(questionPage, totalQuestionPages);
  const pagedQuestions = visibleQuestions.slice(
    (safeQuestionPage - 1) * QUESTIONS_PER_PAGE,
    safeQuestionPage * QUESTIONS_PER_PAGE
  );

  async function handleApproveAllPending() {
    if (!pendingQuestions.length || batchBusy) return;
    if (pendingQuestions.some(q => findContentWarnings(q.content, q.explanation, ...(q.options || []).map(o => o.content)).length)) {
      alertAppDialog('Có câu hỏi chứa từ ngữ cần kiểm tra. Hãy mở từng câu, chỉnh sửa hoặc từ chối trước khi phê duyệt hàng loạt.', { title: 'Cần kiểm tra nội dung' });
      return;
    }
    if (!await confirmAppDialog(`Bạn có chắc muốn phê duyệt toàn bộ ${pendingQuestions.length} câu hỏi đang chờ?`, { title: 'Xác nhận phê duyệt', confirmText: 'Phê duyệt' })) return;
    setBatchBusy(true);
    try {
      for (const q of pendingQuestions) {
        await backend(`question-bank/questions/${q.id}/review`, {
          method: 'POST',
          body: { approve: true, note: 'Phê duyệt nhanh từ danh sách gợi ý AI' }
        });
      }
      data.reload();
      if (isCuratorOnly) setSummaryReloadTick(t => t + 1);
    } catch (err) {
      alertAppDialog(err.message || 'Lỗi khi duyệt câu hỏi hàng loạt.', { title: 'Không thể duyệt câu hỏi' });
    } finally {
      setBatchBusy(false);
    }
  }

  return (
    <div className="qb-page">
      <PageTitle description={isCuratorOnly
        ? 'Kiểm tra nội dung, đáp án, giải thích của từng câu hỏi chờ duyệt và xuất bản bộ câu hỏi cho khách tham quan.'
        : 'Chuẩn bị câu hỏi, theo dõi nhận xét thẩm định của Giám tuyển, sửa các câu bị từ chối và xuất bản bộ câu hỏi cho khách tham quan.'}>
        {isCuratorOnly ? 'Thẩm định câu hỏi & quiz' : 'Ngân hàng câu hỏi'}
      </PageTitle>

      {isCuratorOnly && museumTotals && (
        <div style={{ display: 'flex', flexWrap: 'wrap', gap: 8, marginBottom: 14 }}>
          <span className="qb-count-pill">Toàn bảo tàng: {museumTotals.draft} câu hỏi chờ thẩm định</span>
          {museumTotals.rejected > 0 && <span className="qb-count-pill">{museumTotals.rejected} câu bị từ chối</span>}
          <span className="qb-count-pill">{museumTotals.approved} câu đã phê duyệt</span>
          <span className="qb-count-pill">{museumTotals.publishedQuizzes} bộ quiz đã xuất bản</span>
          {museumTotals.draftQuizzes > 0 && <span className="qb-count-pill">{museumTotals.draftQuizzes} bộ quiz chờ xuất bản</span>}
        </div>
      )}

      {currentRole === 'administrator' && (
        <div style={{ marginBottom: 14, maxWidth: 360 }}>
          <select className="form-select" aria-label="Bảo tàng đang quản lý" value={currentMuseum?.id || ''} onChange={e => setSelectedMuseumId(Number(e.target.value))}>
            <option value="" disabled>Chọn bảo tàng</option>
            {museums.map(m => <option key={m.id} value={m.id}>{m.name}</option>)}
          </select>
        </div>
      )}

      <section className="card business-card qb-top-bar">
        <div className="qb-top-left">
          <select
            className="form-select qb-artifact-select"
            aria-label="Hiện vật"
            value={selected}
            onChange={e => {
              setHasPickedArtifact(true);
              setArtifactId(e.target.value);
              setStatusFilter('all');
              setLanguageFilter('all');
              setSearchTerm('');
              setQuestionPage(1);
              setModal(null);
            }}
          >
            {!scoped.length && <option value="">-- Chưa có hiện vật --</option>}
            {scoped.map(a => {
              const s = summaryByArtifact[String(a.id)];
              const hints = isCuratorOnly && s
                ? [
                    s.draft > 0 ? `${s.draft} chờ duyệt` : '',
                    s.draftQuizzes > 0 ? `${s.draftQuizzes} quiz chờ xuất bản` : ''
                  ].filter(Boolean)
                : [];
              return (
                <option key={a.id} value={a.id}>
                  {hints.length ? `${a.name} (${hints.join(' · ')})` : a.name}
                </option>
              );
            })}
          </select>
          <button type="button" className="btn btn-secondary" onClick={reloadQuestionWorkspace}>
            <RefreshCw size={14} /> Tải lại
          </button>
        </div>
        {selected && !isCuratorOnly && (
          <div className="qb-top-actions">
            {canGenerate && onOpenAI && (
              <button type="button" className="btn btn-gold" onClick={() => onOpenAI(scoped.find(a => String(a.id) === selected))}>
                <Sparkles size={15} /> AI gợi ý câu hỏi
              </button>
            )}
            <button type="button" className="btn btn-primary" onClick={() => setModal({ type: 'question', value: null })}>
              <Plus size={15} /> Thêm câu hỏi
            </button>
            <button type="button" className="btn btn-secondary" onClick={() => setModal({ type: 'quiz' })}>
              <Plus size={15} /> Tạo bộ câu hỏi
            </button>
          </div>
        )}
      </section>

      {imported && String(imported.artifactId) === selected && (
        <section className="card business-card" style={{ border: '1.5px solid var(--color-gold-500, #C4A482)', marginBottom: 16 }}>
          <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: 10, marginBottom: 12 }}>
            <div>
              <h3 style={{ margin: 0 }}>Gợi ý từ Xưởng AI ({imported.drafts.length} câu)</h3>
              <p style={{ margin: '4px 0 0', fontSize: '0.85rem', color: 'var(--color-muted-text, #776E65)' }}>
                Rà soát nội dung trước khi lưu. Bạn có thể bấm "Lưu tất cả" hoặc chỉnh sửa từng câu.
              </p>
            </div>
            {unsavedDrafts.length > 0 && (
              <button type="button" className="btn btn-gold" disabled={batchBusy || unsavedDrafts.some(({ draft }) => findContentWarnings(draft.content, draft.explanation, ...(draft.options || []).map(o => o.content)).length)} onClick={handleSaveAllDrafts}>
                {batchBusy ? 'Đang lưu hàng loạt…' : `Lưu tất cả (${unsavedDrafts.length} câu) vào Ngân hàng`}
              </button>
            )}
          </div>
          {imported.drafts.map((draft, index) => (
            <div className="business-actions" key={index} style={{ marginBottom: 8, padding: '8px 12px', background: 'rgba(196,164,130,0.08)', borderRadius: 8 }}>
              <span style={{ flex: 1 }}><strong>Câu {index + 1} · {draft.languageCode === 'en' ? 'English' : 'Tiếng Việt'}:</strong> {draft.content}{findContentWarnings(draft.content, draft.explanation, ...(draft.options || []).map(o => o.content)).length > 0 && <span role="alert" style={{ display: 'block', color: '#9A3412', marginTop: 4 }}>⚠ {findContentWarnings(draft.content, draft.explanation, ...(draft.options || []).map(o => o.content)).join(' ')} Hãy chỉnh sửa trước khi lưu.</span>}</span>
              <button type="button" className="btn btn-secondary btn-sm" disabled={savedDrafts.includes(index) || batchBusy} onClick={() => setModal({ type: 'question', draft, draftIndex: index })}>
                {savedDrafts.includes(index) ? '✓ Đã lưu câu' : 'Chỉnh sửa & lưu'}
              </button>
            </div>
          ))}
        </section>
      )}

      <ErrorNotice>{action.error}</ErrorNotice>

      <LoadState resource={data}>
        {selected && allQuestions.length > 0 && (
          <>
            {counts.rejected > 0 && (
              <div className="qb-rejected-banner" role="alert">
                <div className="qb-rejected-banner-copy">
                  <AlertTriangle size={20} aria-hidden="true" />
                  <div>
                    <strong>
                      {isCuratorOnly
                        ? `Hiện vật này có ${counts.rejected} câu hỏi đã từ chối`
                        : `Có ${counts.rejected} câu hỏi bị Giám tuyển từ chối cần chỉnh sửa`}
                    </strong>
                    <p>
                      {isCuratorOnly
                        ? 'Các câu hỏi này đang chờ Nhân viên bảo tàng chỉnh sửa theo nhận xét của Giám tuyển và gửi duyệt lại.'
                        : 'Các câu bị từ chối được đưa lên đầu danh sách kèm nhận xét của Giám tuyển. Bấm “Sửa & gửi duyệt lại” để cập nhật.'}
                    </p>
                  </div>
                </div>
                <button
                  type="button"
                  className={`btn btn-sm ${statusFilter === 'rejected' ? 'btn-secondary' : 'qb-btn-danger'}`}
                  onClick={() => {
                    setStatusFilter(prev => (prev === 'rejected' ? 'all' : 'rejected'));
                    setQuestionPage(1);
                  }}
                >
                  {statusFilter === 'rejected' ? 'Xem tất cả câu hỏi' : `Lọc ${counts.rejected} câu bị từ chối`}
                </button>
              </div>
            )}

            <div className="qb-kpis" role="tablist" aria-label="Lọc câu hỏi theo trạng thái">
              {[
                { id: 'rejected', label: 'Bị từ chối · Cần sửa', count: counts.rejected, tone: 'bad', hint: 'Có nhận xét từ Giám tuyển' },
                { id: 'draft', label: 'Chờ thẩm định', count: counts.draft, tone: 'warn', hint: 'Đang chờ Giám tuyển duyệt' },
                { id: 'approved', label: 'Đã phê duyệt', count: counts.approved, tone: 'ok', hint: 'Sẵn sàng đưa vào bộ câu hỏi' },
                { id: 'all', label: 'Tất cả câu hỏi', count: counts.all, tone: 'total', hint: `${counts.vi} Tiếng Việt · ${counts.en} Tiếng Anh` },
              ].map(kpi => (
                <button
                  key={kpi.id}
                  type="button"
                  role="tab"
                  aria-selected={statusFilter === kpi.id}
                  className={`qb-kpi qb-kpi-${kpi.tone} ${statusFilter === kpi.id ? 'is-active' : ''} ${kpi.id === 'rejected' && kpi.count > 0 ? 'has-alert' : ''}`}
                  onClick={() => {
                    setStatusFilter(kpi.id);
                    setQuestionPage(1);
                  }}
                >
                  <div className="qb-kpi-row">
                    <strong>{kpi.count}</strong>
                    <span className="qb-kpi-label">{kpi.label}</span>
                  </div>
                  <small>{kpi.hint}</small>
                </button>
              ))}
            </div>
          </>
        )}

        <div className="business-grid question-bank-columns" style={{ gap: 20, alignItems: 'start' }}>
          <section>
            <div className="qb-column-header">
              <div className="qb-column-title">
                <h3>Câu hỏi</h3>
                <span className="qb-count-pill">
                  {visibleQuestions.length}{visibleQuestions.length !== allQuestions.length ? ` / ${allQuestions.length}` : ''}
                </span>
              </div>
              {canReview && pendingQuestions.length > 1 && (
                <button type="button" className="btn btn-primary btn-sm" disabled={batchBusy} onClick={handleApproveAllPending}>
                  {batchBusy ? 'Đang duyệt…' : `Phê duyệt tất cả (${pendingQuestions.length} câu)`}
                </button>
              )}
            </div>

            {allQuestions.length > 0 && (
              <div className="qb-filter-bar">
                <div className="ss-search">
                  <Search size={15} aria-hidden="true" />
                  <input
                    type="search"
                    value={searchTerm}
                    onChange={e => {
                      setSearchTerm(e.target.value);
                      setQuestionPage(1);
                    }}
                    placeholder="Tìm câu hỏi, đáp án hoặc nhận xét Giám tuyển…"
                    aria-label="Tìm câu hỏi"
                  />
                </div>
                <div className="ss-chip-group" role="group" aria-label="Lọc theo ngôn ngữ">
                  {[
                    { id: 'all', label: 'Mọi ngôn ngữ' },
                    { id: 'vi', label: `Tiếng Việt (${counts.vi})` },
                    { id: 'en', label: `Tiếng Anh (${counts.en})` },
                  ].map(opt => (
                    <button
                      key={opt.id}
                      type="button"
                      className={`ss-filter-chip ${languageFilter === opt.id ? 'is-active' : ''}`}
                      onClick={() => {
                        setLanguageFilter(opt.id);
                        setQuestionPage(1);
                      }}
                    >
                      {opt.label}
                    </button>
                  ))}
                </div>
              </div>
            )}

            {!allQuestions.length ? (
              <Empty>Chưa có câu hỏi cho hiện vật này.</Empty>
            ) : !visibleQuestions.length ? (
              <div className="qb-empty-filter">
                <p>Không có câu hỏi nào khớp bộ lọc hiện tại.</p>
                <button
                  type="button"
                  className="btn btn-secondary btn-sm"
                  onClick={() => { setStatusFilter('all'); setLanguageFilter('all'); setSearchTerm(''); setQuestionPage(1); }}
                >
                  Xem tất cả {allQuestions.length} câu hỏi
                </button>
              </div>
            ) : (
              <>
                <div className="qb-question-list">
                  {pagedQuestions.map((q, qIdx) => {
                    const displayNo = (safeQuestionPage - 1) * QUESTIONS_PER_PAGE + qIdx + 1;
                    const statusKey = normalizeQuestionStatus(q.status);
                    const statusMeta = getQuestionStatusMeta(statusKey);
                    const isApproved = statusKey === 'approved';
                    const isRejected = statusKey === 'rejected';
                    const langCode = String(q.languageCode || 'vi').toLowerCase().startsWith('en') ? 'en' : 'vi';
                    const StatusIcon = isRejected ? AlertTriangle : isApproved ? CheckCircle2 : Clock3;

                    return (
                      <article key={q.id} className={`card business-card qb-card is-${statusKey}`}>
                        <div className="qb-card-head">
                          <div className="qb-card-badges">
                            <span className="qb-index-chip">Câu {displayNo}</span>
                          <span className={`ss-lang-chip ss-lang-${langCode}`}>
                            <Languages size={12} /> {langCode === 'en' ? 'Tiếng Anh' : 'Tiếng Việt'}
                          </span>
                          <span className={`qb-status-pill is-${statusKey}`}>
                            <StatusIcon size={12} aria-hidden="true" />
                            {statusMeta.label}
                          </span>
                        </div>
                        <div className="qb-card-actions">
                          {!isCuratorOnly && !isApproved && (
                            <button
                              type="button"
                              className={`btn btn-sm ${isRejected ? 'qb-btn-danger' : 'btn-secondary'}`}
                              onClick={() => setModal({ type: 'question', value: q })}
                            >
                              <FileEdit size={13} /> {isRejected ? 'Sửa & gửi duyệt lại' : 'Chỉnh sửa'}
                            </button>
                          )}
                          {canReview && !isApproved && (
                            <button type="button" className="btn btn-primary btn-sm" onClick={() => setModal({ type: 'review', value: q })}>
                              <ShieldCheck size={13} /> Thẩm định
                            </button>
                          )}
                        </div>
                      </div>

                      {isRejected && (
                        <div className="qb-review-callout is-rejected" role="note">
                          <MessageSquareWarning size={16} aria-hidden="true" />
                          <div className="qb-review-callout-body">
                            <div className="qb-review-callout-head">
                              <strong>Nhận xét từ chối của Giám tuyển</strong>
                              {q.reviewedAt && <span>{formatCurationDate(q.reviewedAt)}</span>}
                            </div>
                            <p>{q.reviewNote ? q.reviewNote : 'Giám tuyển chưa để lại ghi chú chi tiết. Hãy kiểm tra lại câu hỏi và đáp án trước khi gửi lại.'}</p>
                          </div>
                        </div>
                      )}

                      <div className="qb-question-text">{q.content}</div>

                      <div className="qb-options">
                        {q.options.map((o, oIdx) => (
                          <div key={o.id} className={`qb-option ${o.isCorrect ? 'is-correct' : ''}`}>
                            <span>
                              <strong>{String.fromCharCode(65 + oIdx)}.</strong> {o.content}
                            </span>
                            {o.isCorrect && <span className="qb-correct-tag">✓ Đáp án đúng</span>}
                          </div>
                        ))}
                      </div>

                      {q.explanation && (
                        <div className="qb-explanation">
                          <strong>Giải thích:</strong> {q.explanation}
                        </div>
                      )}

                      {!isRejected && q.reviewNote && (
                        <div className="qb-review-callout is-approved">
                          <MessageSquareText size={15} aria-hidden="true" />
                          <div className="qb-review-callout-body">
                            <div className="qb-review-callout-head">
                              <strong>Nhận xét thẩm định</strong>
                              {q.reviewedAt && <span>{formatCurationDate(q.reviewedAt)}</span>}
                            </div>
                            <p>{q.reviewNote}</p>
                          </div>
                        </div>
                      )}
                    </article>
                  );
                })}
                </div>
                {totalQuestionPages > 1 && (
                  <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 12, marginTop: 14, flexWrap: 'wrap' }}>
                    <button
                      type="button"
                      className="btn btn-secondary btn-sm"
                      disabled={safeQuestionPage <= 1}
                      onClick={() => setQuestionPage(Math.max(1, safeQuestionPage - 1))}
                    >
                      Trang trước
                    </button>
                    <span className="business-muted" style={{ fontSize: '0.84rem' }}>
                      Trang {safeQuestionPage} / {totalQuestionPages} · {visibleQuestions.length} câu hỏi
                    </span>
                    <button
                      type="button"
                      className="btn btn-secondary btn-sm"
                      disabled={safeQuestionPage >= totalQuestionPages}
                      onClick={() => setQuestionPage(Math.min(totalQuestionPages, safeQuestionPage + 1))}
                    >
                      Trang sau
                    </button>
                  </div>
                )}
              </>
            )}
          </section>

          <section>
            <div className="qb-column-header">
              <div className="qb-column-title">
                <h3>Bộ câu hỏi theo ngôn ngữ</h3>
                <span className="qb-count-pill">{allQuizzes.length}</span>
              </div>
            </div>
            <p className="qb-quiz-lang-note">
              Hệ thống tách riêng 2 bộ: <strong>khách Việt</strong> chỉ nhận bộ Tiếng Việt, <strong>khách quốc tế</strong> chỉ nhận bộ Tiếng Anh.
            </p>
            <div className="qb-quiz-groups">
              {visibleQuizLangs.map(langKey => {
                const isEn = langKey === 'en';
                const list = quizGroups[langKey];
                const pubCount = isEn ? quizGroups.summary.enPublished : quizGroups.summary.viPublished;
                const approvedLangCount = allQuestions.filter(
                  q => normalizeQuestionStatus(q.status) === 'approved'
                    && (String(q.languageCode || 'vi').toLowerCase().startsWith('en') ? 'en' : 'vi') === langKey
                ).length;

                return (
                  <div key={langKey} className={`qb-quiz-group is-${langKey}`}>
                    <div className="qb-quiz-group-head">
                      <div className="qb-quiz-group-title">
                        <span className={`ss-lang-chip ss-lang-${langKey}`}>
                          <Languages size={12} /> {isEn ? 'Bộ Tiếng Anh' : 'Bộ Tiếng Việt'}
                        </span>
                        <span className="qb-quiz-audience">
                          {isEn ? 'Khách quốc tế (EN)' : 'Khách Việt (VI)'}
                        </span>
                      </div>
                      <span className={`qb-quiz-cov-pill ${pubCount > 0 ? 'is-ok' : list.length > 0 ? 'is-warn' : 'is-empty'}`}>
                        {pubCount > 0
                          ? `Đã xuất bản (${pubCount})`
                          : list.length > 0
                            ? 'Bản nháp · Chờ xuất bản'
                            : 'Chưa có bộ'}
                      </span>
                    </div>

                    {!list.length ? (
                      <div className="qb-quiz-empty">
                        <p>
                          {approvedLangCount > 0
                            ? (isCuratorOnly
                                ? `Hiện có ${approvedLangCount} câu ${isEn ? 'Tiếng Anh' : 'Tiếng Việt'} đã duyệt, đang chờ Nhân viên ghép bộ.`
                                : `Hiện có ${approvedLangCount} câu ${isEn ? 'Tiếng Anh' : 'Tiếng Việt'} đã duyệt sẵn sàng ghép bộ.`)
                            : `Chưa có câu hỏi ${isEn ? 'Tiếng Anh' : 'Tiếng Việt'} đã duyệt cho bộ này.`}
                        </p>
                        {selected && !isCuratorOnly && (
                          <button
                            type="button"
                            className="btn btn-secondary btn-sm"
                            onClick={() => setModal({ type: 'quiz', languageCode: langKey })}
                          >
                            <Plus size={13} /> Tạo bộ {isEn ? 'Tiếng Anh' : 'Tiếng Việt'}
                          </button>
                        )}
                      </div>
                    ) : (
                      <div className="qb-quiz-list">
                        {list.map(q => {
                          const isPub = q.status === 'published';
                          return (
                            <article key={q.id} className="card business-card qb-quiz-card">
                              <div className="qb-quiz-card-head">
                                <h4>{q.title}</h4>
                                <span className={`qb-quiz-status ${isPub ? 'is-pub' : 'is-draft'}`}>
                                  {statusLabels[q.status] || q.status}
                                </span>
                              </div>
                              <div className="qb-quiz-chips">
                                <span>{q.questionsPerAttempt} câu mỗi lượt</span>
                                <span>{q.questions.length} câu trong bộ</span>
                              </div>
                              {canReview && !isPub && (
                                <button
                                  type="button"
                                  className="btn btn-primary btn-sm"
                                  disabled={action.busy}
                                  onClick={async () => {
                                    if (await confirmAppDialog(`Xuất bản bộ câu hỏi ${isEn ? 'Tiếng Anh' : 'Tiếng Việt'} này cho khách?`, { title: 'Xác nhận xuất bản', confirmText: 'Xuất bản' })) {
                                      action.run(() => backend(`question-bank/quizzes/${q.id}/publish`, { method: 'POST' }), reloadQuestionWorkspace);
                                    }
                                  }}
                                >
                                  Xuất bản bộ {isEn ? 'Tiếng Anh' : 'Tiếng Việt'}
                                </button>
                              )}
                            </article>
                          );
                        })}
                        {selected && !isCuratorOnly && (
                          <button
                            type="button"
                            className="btn btn-secondary btn-sm"
                            style={{ alignSelf: 'flex-start' }}
                            onClick={() => setModal({ type: 'quiz', languageCode: langKey })}
                          >
                            <Plus size={13} /> Thêm bộ {isEn ? 'Tiếng Anh' : 'Tiếng Việt'}
                          </button>
                        )}
                      </div>
                    )}
                  </div>
                );
              })}
            </div>
          </section>
        </div>
      </LoadState>

      {modal && selected && (
        <QuestionModal
          key={`${modal.type}:${modal.value?.id || 'new'}:${modal.languageCode || ''}:${selected}`}
          modal={modal}
          artifactId={selected}
          questions={allQuestions}
          onClose={() => setModal(null)}
          onSaved={() => {
            if (modal.draftIndex != null) setSavedDrafts(p => [...p, modal.draftIndex]);
            setModal(null);
            reloadQuestionWorkspace();
          }}
        />
      )}
    </div>
  );
}

function QuestionModal({ modal, artifactId, questions, onClose, onSaved }) {
  const q = modal.value;
  const seed = modal.draft || q;
  const isEditingRejected = modal.type === 'question' && q && normalizeQuestionStatus(q.status) === 'rejected';
  const [languageCode, setLanguageCode] = useState(modal.languageCode || seed?.languageCode || 'vi');
  const [content, setContent] = useState(seed?.content || '');
  const [explanation, setExplanation] = useState(seed?.explanation || '');
  const [options, setOptions] = useState(seed?.options.map(o => o.content) || ['', '']);
  const [correct, setCorrect] = useState(seed ? Math.max(0, seed.options.findIndex(o => o.isCorrect)) : 0);
  const [note, setNote] = useState('');
  const [approve, setApprove] = useState(true);
  const [title, setTitle] = useState('');
  const [count, setCount] = useState(1);
  const [ids, setIds] = useState([]);
  const action = useAction(
    isEditingRejected
      ? 'Đã cập nhật câu hỏi và chuyển sang chờ Giám tuyển thẩm định lại.'
      : 'Đã lưu thay đổi vào ngân hàng câu hỏi.'
  );

  const contentWarnings = modal.type === 'review'
    ? findContentWarnings(q?.content, q?.explanation, ...(q?.options || []).map(o => o.content))
    : modal.type === 'quiz'
      ? findContentWarnings(title)
      : findContentWarnings(content, explanation, ...options);

  async function save(e) {
    e.preventDefault();
    if ((modal.type === 'review' && approve || modal.type === 'question' || modal.type === 'quiz') && contentWarnings.length) {
      return action.run(() => { throw new Error(inappropriateContentWarning); });
    }
    if (modal.type === 'review') {
      return action.run(() => backend(`question-bank/questions/${q.id}/review`, { method: 'POST', body: { approve, note: note.trim() || null } }), onSaved);
    }
    if (modal.type === 'quiz') {
      return action.run(() => backend(`question-bank/quizzes?artifactId=${artifactId}`, { method: 'POST', body: { title: title.trim(), questionIds: ids, questionsPerAttempt: Number(count) } }), onSaved);
    }
    if (new Set(options.map(o => o.trim().toLocaleLowerCase('vi'))).size !== options.length) {
      return action.run(() => { throw new Error('Các đáp án phải khác nhau.'); });
    }
    return action.run(() => backend(q ? `question-bank/questions/${q.id}` : `question-bank/questions?artifactId=${artifactId}`, {
      method: q ? 'PUT' : 'POST',
      body: {
        content: content.trim(),
        explanation: explanation.trim(),
        languageCode,
        options: options.map((o, i) => ({ content: o.trim(), isCorrect: i === correct })),
      },
    }), onSaved);
  }

  const approved = questions.filter(item => item.status === 'approved' && item.languageCode === languageCode);
  const modalTitle = modal.type === 'review'
    ? 'Thẩm định câu hỏi'
    : modal.type === 'quiz'
      ? 'Tạo bộ câu hỏi'
      : isEditingRejected
        ? 'Chỉnh sửa câu hỏi bị từ chối'
        : q
          ? 'Sửa câu hỏi'
          : 'Thêm câu hỏi';

  return (
    <Modal title={modalTitle} onClose={onClose} busy={action.busy}>
      <form onSubmit={save}>
        <ErrorNotice>{action.error}</ErrorNotice>

        {isEditingRejected && (
          <div className="qb-review-callout is-rejected" style={{ marginBottom: 14 }} role="note">
            <MessageSquareWarning size={16} aria-hidden="true" />
            <div className="qb-review-callout-body">
              <div className="qb-review-callout-head">
                <strong>Lý do Giám tuyển từ chối</strong>
                {q.reviewedAt && <span>{formatCurationDate(q.reviewedAt)}</span>}
              </div>
              <p>{q.reviewNote || 'Giám tuyển yêu cầu chỉnh sửa lại câu hỏi này.'}</p>
            </div>
          </div>
        )}

        {contentWarnings.length > 0 && (
          <div role="alert" style={{ margin: '8px 0 12px', padding: '10px 12px', borderRadius: 8, border: '1px solid #F0B44D', background: '#FFF8E8', color: '#7A3E00' }}>
            <strong>Phát hiện nội dung cần kiểm tra:</strong> {contentWarnings.join(' ')}
            <div style={{ marginTop: 4 }}>{inappropriateContentWarning}</div>
          </div>
        )}

        {modal.type !== 'review' && (
          <Field label={modal.type === 'quiz' ? 'Ngôn ngữ bộ câu hỏi' : 'Ngôn ngữ'}>
            <select
              className="form-select"
              value={languageCode}
              onChange={e => {
                setLanguageCode(e.target.value);
                setIds([]);
                setCount(1);
              }}
            >
              <option value="vi">{modal.type === 'quiz' ? 'Tiếng Việt (dành cho khách Việt)' : 'Tiếng Việt'}</option>
              <option value="en">{modal.type === 'quiz' ? 'English (dành cho khách quốc tế)' : 'English'}</option>
            </select>
          </Field>
        )}

        {modal.type === 'review' ? (
          <>
            <p style={{ fontWeight: 600, color: '#2C1810' }}>{q.content}</p>
            <Field label="Quyết định">
              <select className="form-select" value={String(approve)} onChange={e => setApprove(e.target.value === 'true')}>
                <option value="true">Phê duyệt</option>
                <option value="false">Từ chối</option>
              </select>
            </Field>
            <Field label={approve ? 'Nhận xét (không bắt buộc)' : 'Lý do từ chối (bắt buộc để nhân viên biết cần sửa gì)'}>
              <textarea
                className="form-input"
                required={!approve}
                maxLength={1000}
                rows={3}
                placeholder={approve ? 'Ghi chú ngắn nếu cần…' : 'Ví dụ: Sai đáp án theo tư liệu, câu hỏi bị lặp ý…'}
                value={note}
                onChange={e => setNote(e.target.value)}
              />
            </Field>
          </>
        ) : modal.type === 'quiz' ? (
          <>
            <Field label="Tên bộ câu hỏi">
              <input
                className="form-input"
                required
                maxLength={200}
                placeholder={languageCode === 'en' ? 'Ví dụ: English Quiz – Main Artifact' : 'Ví dụ: Bộ câu hỏi Tiếng Việt'}
                value={title}
                onChange={e => setTitle(e.target.value)}
              />
            </Field>
            <Field label="Số câu mỗi lượt">
              <input
                className="form-input"
                type="number"
                required
                min={1}
                max={Math.min(20, ids.length) || 1}
                value={count}
                onChange={e => setCount(e.target.value)}
              />
            </Field>
            <div className="qb-quiz-select-bar">
              <span>Chọn câu hỏi {languageCode === 'en' ? 'Tiếng Anh' : 'Tiếng Việt'} đã duyệt ({ids.length}/{approved.length}):</span>
              {approved.length > 0 && (
                <button
                  type="button"
                  className="btn btn-secondary btn-sm"
                  onClick={() => {
                    if (ids.length === approved.length) {
                      setIds([]);
                      setCount(1);
                    } else {
                      const allIds = approved.map(item => item.id);
                      setIds(allIds);
                      setCount(Math.min(5, allIds.length));
                    }
                  }}
                >
                  {ids.length === approved.length ? 'Bỏ chọn tất cả' : `Chọn tất cả (${approved.length})`}
                </button>
              )}
            </div>
            {!approved.length && (
              <Empty>
                Chưa có câu hỏi {languageCode === 'en' ? 'Tiếng Anh' : 'Tiếng Việt'} đã duyệt. Hãy tạo và duyệt câu hỏi {languageCode === 'en' ? 'Tiếng Anh' : 'Tiếng Việt'} trước.
              </Empty>
            )}
            {approved.map(item => (
              <label key={item.id} className="business-check">
                <input
                  type="checkbox"
                  checked={ids.includes(item.id)}
                  onChange={e => {
                    const next = e.target.checked ? [...ids, item.id] : ids.filter(id => id !== item.id);
                    setIds(next);
                    if (next.length > 0 && Number(count) > next.length) {
                      setCount(next.length);
                    }
                  }}
                />
                {item.content}
              </label>
            ))}
          </>
        ) : (
          <>
            <Field label="Nội dung câu hỏi"><textarea className="form-input" required maxLength={4000} rows={3} value={content} onChange={e => setContent(e.target.value)} /></Field>
            <p style={{ fontSize: '.84rem', color: 'var(--color-charcoal-600)', marginBottom: 8 }}>Chọn nút tròn bên trái đáp án đúng:</p>
            {options.map((o, i) => (
              <div key={i} className="business-actions qb-modal-option-row">
                <input aria-label={`Đáp án đúng ${i + 1}`} type="radio" name="correct" checked={correct === i} onChange={() => setCorrect(i)} />
                <span className="qb-modal-opt-letter">{String.fromCharCode(65 + i)}.</span>
                <input className="form-input" aria-label={`Nội dung đáp án ${i + 1}`} required maxLength={1000} value={o} onChange={e => setOptions(p => p.map((v, j) => j === i ? e.target.value : v))} />
                {options.length > 2 && (
                  <button type="button" className="btn btn-secondary btn-sm" onClick={() => { setOptions(p => p.filter((_, j) => i !== j)); setCorrect(p => p === i ? 0 : p > i ? p - 1 : p); }}>
                    Bỏ
                  </button>
                )}
              </div>
            ))}
            {options.length < 6 && (
              <button type="button" className="btn btn-secondary btn-sm" style={{ marginBottom: 12 }} onClick={() => setOptions(p => [...p, ''])}>
                + Thêm đáp án
              </button>
            )}
            <Field label="Giải thích"><textarea className="form-input" maxLength={4000} rows={3} value={explanation} onChange={e => setExplanation(e.target.value)} /></Field>
            {isEditingRejected && (
              <p className="qb-resubmit-hint">
                Sau khi lưu, câu hỏi sẽ tự động chuyển sang trạng thái <strong>Chờ thẩm định</strong> để Giám tuyển duyệt lại.
              </p>
            )}
          </>
        )}

        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 10, marginTop: 14 }}>
          <button type="button" className="btn btn-secondary" disabled={action.busy} onClick={onClose}>Hủy</button>
          <button
            type="submit"
            className={`btn ${isEditingRejected ? 'qb-btn-danger' : 'btn-primary'}`}
            disabled={action.busy || (modal.type === 'quiz' && !ids.length) || (contentWarnings.length > 0 && (modal.type !== 'review' || approve))}
          >
            {action.busy ? 'Đang lưu…' : isEditingRejected ? 'Lưu & gửi duyệt lại' : 'Lưu'}
          </button>
        </div>
      </form>
    </Modal>
  );
}

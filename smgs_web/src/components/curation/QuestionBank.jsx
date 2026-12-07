import React, { useState } from 'react';
import { useApp } from '../../context/AppContext';
import { backend, allPages } from '../../services/backend';
import { alertAppDialog, confirmAppDialog } from '../common/appDialogs';
import { Field, Modal, PageTitle, LoadState, ErrorNotice, Empty, useData, useAction, statusLabels } from '../common/BusinessUI';
import { findContentWarnings, inappropriateContentWarning } from '../../utils/contentModeration';

export default function QuestionBank({ imported, onOpenAI }) {
  const { artifacts, currentMuseum, currentRole, museums, setSelectedMuseumId } = useApp();
  const scoped = artifacts.filter(a => a.museumId === currentMuseum?.id);
  const [artifactId, setArtifactId] = useState(imported?.artifactId?.toString() || '');
  const [savedDrafts, setSavedDrafts] = useState([]);
  const [batchBusy, setBatchBusy] = useState(false);
  const selected = scoped.some(a => String(a.id) === artifactId) ? artifactId : '';
  const data = useData(`questions:${selected}`, async signal => selected ? Promise.all([allPages(`question-bank/questions?artifactId=${selected}`, { signal, pagedArray: true }), backend(`question-bank/quizzes?artifactId=${selected}`, { signal })]) : [[], []], [[], []]);
  const [modal, setModal] = useState(null), action = useAction('Đã lưu thay đổi vào ngân hàng câu hỏi.');
  const canReview = ['administrator', 'curator'].includes(currentRole);
  const canGenerate = ['administrator', 'museumStaff'].includes(currentRole);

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

  const pendingQuestions = (data.data[0] || []).filter(q => q.status !== 'approved');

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
    } catch (err) {
      alertAppDialog(err.message || 'Lỗi khi duyệt câu hỏi hàng loạt.', { title: 'Không thể duyệt câu hỏi' });
    } finally {
      setBatchBusy(false);
    }
  }

  return (
    <div>
      <PageTitle description="Chuẩn bị câu hỏi, kiểm duyệt đáp án và xuất bản bộ câu hỏi cho khách tham quan.">
        Ngân hàng câu hỏi
      </PageTitle>

      {currentRole === 'administrator' && (
        <div style={{ marginBottom: 14, maxWidth: 360 }}>
          <select className="form-select" aria-label="Bảo tàng đang quản lý" value={currentMuseum?.id || ''} onChange={e => setSelectedMuseumId(Number(e.target.value))}>
            <option value="" disabled>Chọn bảo tàng</option>
            {museums.map(m => <option key={m.id} value={m.id}>{m.name}</option>)}
          </select>
        </div>
      )}

      <section className="card business-card" style={{ padding: '14px 18px', marginBottom: 18 }}>
        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 10, flexWrap: 'wrap' }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: 10, flex: '1 1 260px', minWidth: 220 }}>
            <select
              className="form-select"
              aria-label="Hiện vật"
              style={{ maxWidth: 320 }}
              value={selected}
              onChange={e => { setArtifactId(e.target.value); setModal(null); }}
            >
              <option value="">-- Chọn hiện vật --</option>
              {scoped.map(a => <option key={a.id} value={a.id}>{a.name}</option>)}
            </select>
            <button className="btn btn-secondary" onClick={data.reload}>Tải lại</button>
          </div>
          {selected && (
            <div style={{ display: 'flex', alignItems: 'center', gap: 8, flexWrap: 'wrap' }}>
              {canGenerate && onOpenAI && (
                <button className="btn btn-gold" onClick={() => onOpenAI(scoped.find(a => String(a.id) === selected))}>
                  ✨ AI gợi ý câu hỏi
                </button>
              )}
              <button className="btn btn-primary" onClick={() => setModal({ type: 'question', value: null })}>
                + Thêm câu hỏi
              </button>
              <button className="btn btn-secondary" onClick={() => setModal({ type: 'quiz' })}>
                + Tạo bộ câu hỏi
              </button>
            </div>
          )}
        </div>
      </section>
    {imported && String(imported.artifactId) === selected && (
      <section className="card business-card" style={{ border: '1.5px solid var(--color-gold-500, #C4A482)' }}>
        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: 10, marginBottom: 12 }}>
          <div>
            <h3 style={{ margin: 0 }}>Gợi ý từ Xưởng AI ({imported.drafts.length} câu)</h3>
            <p style={{ margin: '4px 0 0', fontSize: '0.85rem', color: 'var(--color-muted-text, #776E65)' }}>
              Rà soát nội dung trước khi lưu. Bạn có thể bấm "Lưu tất cả" hoặc chỉnh sửa từng câu.
            </p>
          </div>
          {unsavedDrafts.length > 0 && (
            <button className="btn btn-gold" disabled={batchBusy || unsavedDrafts.some(({ draft }) => findContentWarnings(draft.content, draft.explanation, ...(draft.options || []).map(o => o.content)).length)} onClick={handleSaveAllDrafts}>
              {batchBusy ? 'Đang lưu hàng loạt…' : `Lưu tất cả (${unsavedDrafts.length} câu) vào Ngân hàng`}
            </button>
          )}
        </div>
        {imported.drafts.map((draft, index) => (
          <div className="business-actions" key={index} style={{ marginBottom: 8, padding: '8px 12px', background: 'rgba(196,164,130,0.08)', borderRadius: 8 }}>
            <span style={{ flex: 1 }}><strong>Câu {index + 1} · {draft.languageCode === 'en' ? 'English' : 'Tiếng Việt'}:</strong> {draft.content}{findContentWarnings(draft.content, draft.explanation, ...(draft.options || []).map(o => o.content)).length > 0 && <span role="alert" style={{ display: 'block', color: '#9A3412', marginTop: 4 }}>⚠ {findContentWarnings(draft.content, draft.explanation, ...(draft.options || []).map(o => o.content)).join(' ')} Hãy chỉnh sửa trước khi lưu.</span>}</span>
            <button className="btn btn-secondary btn-sm" disabled={savedDrafts.includes(index) || batchBusy} onClick={() => setModal({ type: 'question', draft, draftIndex: index })}>
              {savedDrafts.includes(index) ? '✓ Đã lưu câu' : 'Chỉnh sửa & lưu'}
            </button>
          </div>
        ))}
      </section>
    )}
    <ErrorNotice>{action.error}</ErrorNotice>
    <LoadState resource={data}>
      <div className="business-grid question-bank-columns" style={{ gap: 20, alignItems: 'start' }}>
        <section>
          <div className="question-bank-column-heading" style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 12 }}>
            <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
              <h3 style={{ margin: 0, fontSize: 16, fontWeight: 700, color: '#2C1810' }}>Câu hỏi</h3>
              <span style={{ fontSize: 12, fontWeight: 600, padding: '2px 10px', borderRadius: 999, background: '#F5EDE8', color: '#6F221F' }}>
                {data.data[0].length}
              </span>
            </div>
            {canReview && pendingQuestions.length > 1 && (
              <button className="btn btn-primary btn-sm" disabled={batchBusy} onClick={handleApproveAllPending}>
                {batchBusy ? 'Đang duyệt…' : `Phê duyệt tất cả (${pendingQuestions.length} câu)`}
              </button>
            )}
          </div>
          {!data.data[0].length && <Empty>Chưa có câu hỏi.</Empty>}
          <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
            {data.data[0].map((q, qIdx) => {
              const isApproved = q.status === 'approved';
              const isRejected = q.status === 'rejected';
              const badgeStyle = isApproved
                ? { background: '#ECFDF3', color: '#027A48', border: '1px solid #ABEFC6' }
                : isRejected
                  ? { background: '#FEF3F2', color: '#B42318', border: '1px solid #FECDCA' }
                  : { background: '#FFFAEB', color: '#B54708', border: '1px solid #FEDF89' };
              return (
                <article key={q.id} className="card business-card" style={{ padding: '16px 18px' }}>
                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 8, marginBottom: 10, flexWrap: 'wrap' }}>
                    <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                      <span style={{ fontSize: 11.5, fontWeight: 700, padding: '2px 8px', borderRadius: 6, background: '#F5EDE8', color: '#6F221F' }}>
                        Câu {qIdx + 1} · {(q.languageCode || 'vi').toUpperCase()}
                      </span>
                      <span style={{ fontSize: 11.5, fontWeight: 600, padding: '2px 9px', borderRadius: 999, ...badgeStyle }}>
                        {statusLabels[q.status] || q.status}
                      </span>
                    </div>
                    <div style={{ display: 'flex', gap: 6 }}>
                      {q.status !== 'approved' && (
                        <button className="btn btn-secondary btn-sm" onClick={() => setModal({ type: 'question', value: q })}>
                          Chỉnh sửa
                        </button>
                      )}
                      {canReview && q.status !== 'approved' && (
                        <button className="btn btn-primary btn-sm" onClick={() => setModal({ type: 'review', value: q })}>
                          Thẩm định
                        </button>
                      )}
                    </div>
                  </div>

                  <div style={{ fontSize: 14.5, fontWeight: 700, color: '#2C1810', marginBottom: 10, lineHeight: 1.45 }}>
                    {q.content}
                  </div>

                  <div style={{ display: 'flex', flexDirection: 'column', gap: 6, marginBottom: q.explanation || q.reviewNote ? 12 : 0 }}>
                    {q.options.map((o, oIdx) => (
                      <div
                        key={o.id}
                        style={{
                          display: 'flex',
                          alignItems: 'center',
                          justifyContent: 'space-between',
                          gap: 8,
                          padding: '7px 10px',
                          borderRadius: 8,
                          fontSize: 13,
                          background: o.isCorrect ? '#ECFDF3' : '#FAF7F5',
                          border: `1px solid ${o.isCorrect ? '#ABEFC6' : '#EDE2DC'}`,
                          color: o.isCorrect ? '#065F46' : '#3E2E26',
                          fontWeight: o.isCorrect ? 600 : 400,
                        }}
                      >
                        <span>
                          <strong style={{ marginRight: 6 }}>{String.fromCharCode(65 + oIdx)}.</strong>
                          {o.content}
                        </span>
                        {o.isCorrect && (
                          <span style={{ flexShrink: 0, fontSize: 11.5, fontWeight: 700, color: '#027A48' }}>
                            ✓ Đáp án đúng
                          </span>
                        )}
                      </div>
                    ))}
                  </div>

                  {q.explanation && (
                    <div style={{ padding: '8px 12px', borderRadius: 8, background: '#FAF7F5', borderLeft: '3px solid #C4A482', fontSize: 12.5, color: '#5C4A42', lineHeight: 1.45 }}>
                      <strong>Giải thích:</strong> {q.explanation}
                    </div>
                  )}
                  {q.reviewNote && (
                    <div style={{ marginTop: 6, fontSize: 12, color: '#7A6860', fontStyle: 'italic' }}>
                      Nhận xét thẩm định: {q.reviewNote}
                    </div>
                  )}
                </article>
              );
            })}
          </div>
        </section>

        <section>
          <div className="question-bank-column-heading" style={{ display: 'flex', alignItems: 'center', gap: 8, marginBottom: 12 }}>
            <h3 style={{ margin: 0, fontSize: 16, fontWeight: 700, color: '#2C1810' }}>Bộ câu hỏi</h3>
            <span style={{ fontSize: 12, fontWeight: 600, padding: '2px 10px', borderRadius: 999, background: '#F5EDE8', color: '#6F221F' }}>
              {data.data[1].length}
            </span>
          </div>
          {!data.data[1].length && <Empty>Chưa có bộ câu hỏi.</Empty>}
          <div style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
            {data.data[1].map(q => {
              const isPub = q.status === 'published';
              return (
                <article key={q.id} className="card business-card" style={{ padding: '16px 18px' }}>
                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8, marginBottom: 10 }}>
                    <h4 style={{ margin: 0, fontSize: 15, fontWeight: 700, color: '#2C1810' }}>{q.title}</h4>
                    <span
                      style={{
                        flexShrink: 0,
                        fontSize: 11.5,
                        fontWeight: 600,
                        padding: '2px 9px',
                        borderRadius: 999,
                        background: isPub ? '#ECFDF3' : '#F3F4F6',
                        color: isPub ? '#027A48' : '#4B5563',
                        border: `1px solid ${isPub ? '#ABEFC6' : '#E5E7EB'}`,
                      }}
                    >
                      {statusLabels[q.status] || q.status}
                    </span>
                  </div>
                  <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap', marginBottom: canReview && !isPub ? 12 : 0 }}>
                    <span style={{ fontSize: 12, fontWeight: 600, padding: '3px 10px', borderRadius: 999, background: '#FAF7F5', border: '1px solid #EDE2DC', color: '#5C4A42' }}>
                      {q.questionsPerAttempt} câu mỗi lượt
                    </span>
                    <span style={{ fontSize: 12, fontWeight: 600, padding: '3px 10px', borderRadius: 999, background: '#FAF7F5', border: '1px solid #EDE2DC', color: '#5C4A42' }}>
                      {q.questions.length} câu trong bộ
                    </span>
                  </div>
                  {canReview && !isPub && (
                    <button
                      className="btn btn-primary btn-sm"
                      disabled={action.busy}
                      onClick={async () => {
                        if (await confirmAppDialog('Xuất bản bộ câu hỏi này cho khách?', { title: 'Xác nhận xuất bản', confirmText: 'Xuất bản' })) {
                          action.run(() => backend(`question-bank/quizzes/${q.id}/publish`, { method: 'POST' }), data.reload);
                        }
                      }}
                    >
                      Xuất bản bộ câu hỏi
                    </button>
                  )}
                </article>
              );
            })}
          </div>
        </section>
      </div>
    </LoadState>
    {modal && selected && <QuestionModal key={`${modal.type}:${modal.value?.id || 'new'}:${selected}`} modal={modal} artifactId={selected} questions={data.data[0]} onClose={() => setModal(null)} onSaved={() => { if (modal.draftIndex != null) setSavedDrafts(p => [...p, modal.draftIndex]); setModal(null); data.reload(); }} />}
  </div>);
}
function QuestionModal({ modal, artifactId, questions, onClose, onSaved }) {
  const q = modal.value, seed = modal.draft || q;
  const [languageCode, setLanguageCode] = useState(seed?.languageCode || 'vi');
  const [content, setContent] = useState(seed?.content || ''), [explanation, setExplanation] = useState(seed?.explanation || '');
  const [options, setOptions] = useState(seed?.options.map(o => o.content) || ['', '']);
  const [correct, setCorrect] = useState(seed ? seed.options.findIndex(o => o.isCorrect) : 0);
  const [note, setNote] = useState(''), [approve, setApprove] = useState(true), [title, setTitle] = useState(''), [count, setCount] = useState(1), [ids, setIds] = useState([]);
  const action = useAction('Đã lưu thay đổi vào ngân hàng câu hỏi.');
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
    if (modal.type === 'review') return action.run(() => backend(`question-bank/questions/${q.id}/review`, { method: 'POST', body: { approve, note: note.trim() || null } }), onSaved);
    if (modal.type === 'quiz') return action.run(() => backend(`question-bank/quizzes?artifactId=${artifactId}`, { method: 'POST', body: { title: title.trim(), questionIds: ids, questionsPerAttempt: Number(count) } }), onSaved);
    if (new Set(options.map(o => o.trim().toLocaleLowerCase('vi'))).size !== options.length) return action.run(() => { throw new Error('Các đáp án phải khác nhau.'); });
    return action.run(() => backend(q ? `question-bank/questions/${q.id}` : `question-bank/questions?artifactId=${artifactId}`, { method: q ? 'PUT' : 'POST', body: { content: content.trim(), explanation: explanation.trim(), languageCode, options: options.map((o, i) => ({ content: o.trim(), isCorrect: i === correct })) } }), onSaved);
  }
  const approved = questions.filter(q => q.status === 'approved' && q.languageCode === languageCode);
  return <Modal title={modal.type === 'review' ? 'Thẩm định câu hỏi' : modal.type === 'quiz' ? 'Tạo bộ câu hỏi' : q ? 'Sửa câu hỏi' : 'Thêm câu hỏi'} onClose={onClose} busy={action.busy}><form onSubmit={save}><ErrorNotice>{action.error}</ErrorNotice>
    {contentWarnings.length > 0 && <div role="alert" style={{ margin: '8px 0 12px', padding: '10px 12px', borderRadius: 8, border: '1px solid #F0B44D', background: '#FFF8E8', color: '#7A3E00' }}><strong>Phát hiện nội dung cần kiểm tra:</strong> {contentWarnings.join(' ')}<div style={{ marginTop: 4 }}>{inappropriateContentWarning}</div></div>}
    {modal.type !== 'review' && <Field label="Ngôn ngữ"><select className="form-select" value={languageCode} onChange={e => { setLanguageCode(e.target.value); setIds([]); }}><option value="vi">Tiếng Việt</option><option value="en">English</option></select></Field>}
    {modal.type === 'review' ? <><p>{q.content}</p><Field label="Quyết định"><select className="form-select" value={String(approve)} onChange={e => setApprove(e.target.value === 'true')}><option value="true">Phê duyệt</option><option value="false">Từ chối</option></select></Field><Field label="Nhận xét"><textarea className="form-input" required={!approve} maxLength={1000} value={note} onChange={e => setNote(e.target.value)} /></Field></> : modal.type === 'quiz' ? <><Field label="Tên bộ câu hỏi"><input className="form-input" required maxLength={200} value={title} onChange={e => setTitle(e.target.value)} /></Field><Field label="Số câu mỗi lượt"><input className="form-input" type="number" required min={1} max={Math.min(20, ids.length) || 1} value={count} onChange={e => setCount(e.target.value)} /></Field><p>Chọn câu hỏi đã duyệt:</p>{!approved.length && <Empty>Chưa có câu hỏi đã duyệt.</Empty>}{approved.map(q => <label key={q.id} className="business-check"><input type="checkbox" checked={ids.includes(q.id)} onChange={e => setIds(p => e.target.checked ? [...p, q.id] : p.filter(id => id !== q.id))} />{q.content}</label>)}</> : <>
      <Field label="Nội dung câu hỏi"><textarea className="form-input" required maxLength={4000} value={content} onChange={e => setContent(e.target.value)} /></Field><p>Chọn đúng một đáp án chính xác.</p>{options.map((o, i) => <div key={i} className="business-actions"><input aria-label={`Đáp án đúng ${i + 1}`} type="radio" name="correct" checked={correct === i} onChange={() => setCorrect(i)} /><input className="form-input" aria-label={`Nội dung đáp án ${i + 1}`} required maxLength={1000} value={o} onChange={e => setOptions(p => p.map((v, j) => j === i ? e.target.value : v))} />{options.length > 2 && <button type="button" onClick={() => { setOptions(p => p.filter((_, j) => i !== j)); setCorrect(p => p === i ? 0 : p > i ? p - 1 : p); }}>Bỏ đáp án</button>}</div>)}{options.length < 6 && <button type="button" className="btn btn-secondary" onClick={() => setOptions(p => [...p, ''])}>Thêm đáp án</button>}<Field label="Giải thích"><textarea className="form-input" maxLength={4000} value={explanation} onChange={e => setExplanation(e.target.value)} /></Field>
    </>}
    <button className="btn btn-primary" disabled={action.busy || (modal.type === 'quiz' && !ids.length) || (contentWarnings.length > 0 && (modal.type !== 'review' || approve))}>{action.busy ? 'Đang lưu…' : 'Lưu'}</button></form></Modal>;
}

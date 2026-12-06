import React, { useEffect, useRef, useState } from 'react';
import { Landmark, ChevronDown, ShieldCheck, Sparkles, Volume2, HelpCircle, RefreshCw, Send, Copy, CheckCircle2, Loader2, X } from 'lucide-react';
import { useApp } from '../../context/AppContext';
import { parseQuestionDrafts } from '../../services/questionDrafts';
import { generateStaffDraft, staffDraftRetry } from '../../services/staffAiApi';
import ArtifactThumbnail from '../artifacts/ArtifactThumbnail';
import { mediaApi, uploadMedia } from '../../services/mediaApi';
import { findContentWarnings, inappropriateContentWarning } from '../../utils/contentModeration';
import NarrationPreview from './NarrationPreview';

async function sendNarration({ artifact, languageCode, title, output, narrationAudio, submissionAttempt, submitToCuration, isAiGenerated }) {
  const fingerprint = JSON.stringify([artifact.id, languageCode, title.trim(), output]);
  if (submissionAttempt.current?.fingerprint !== fingerprint || submissionAttempt.current?.audioBlob !== narrationAudio) {
    submissionAttempt.current = { fingerprint, audioBlob: narrationAudio, id: crypto.randomUUID(), audio: null };
  }
  const attempt = submissionAttempt.current;
  let uploadedAudio = attempt.audio;
  if (narrationAudio && !uploadedAudio) {
    const form = new FormData();
    form.append('file', narrationAudio, `artifact-${artifact.id}-narration-${languageCode}.wav`);
    form.append('title', title.trim());
    form.append('mediaType', 'audio');
    form.append('languageCode', languageCode);
    form.append('sortOrder', '0');
    uploadedAudio = await uploadMedia(`artifacts/${artifact.id}/media`, form);
    if (!uploadedAudio?.fileUrl) throw new Error('Đã tải audio nhưng máy chủ không trả về đường dẫn tệp.');
    attempt.audio = uploadedAudio;
  }
  const result = await submitToCuration({ targetArtifactId: artifact.id, title: title.trim(), proposedContent: output, narrationText: output, audioUrl: uploadedAudio?.fileUrl, languageCode, submissionId: attempt.id, isAiGenerated }, { notifyError: false });
  if (result.success) return;
  // A lost response may follow a successful commit. Never delete its audio blindly.
  if (uploadedAudio?.id && !result.outcomeUnknown) {
    await mediaApi(`artifacts/${artifact.id}/media/${uploadedAudio.id}`, { method: 'DELETE' }).catch(() => {});
    submissionAttempt.current = null;
  }
  throw new Error(result.error);
}

function ManualNarration({ artifact, languageCode, submitToCuration }) {
  const language = languageCode === 'en' ? 'tiếng Anh' : 'tiếng Việt';
  const [title, setTitle] = useState('');
  const [output, setOutput] = useState('');
  const [audio, setAudio] = useState(null);
  const [status, setStatus] = useState('editing');
  const [error, setError] = useState('');
  const submissionAttempt = useRef(null);
  const saving = status === 'saving';

  async function submit() {
    if (!artifact || saving || status === 'sent' || !title.trim() || !output.trim()) return;
    setStatus('saving');
    setError('');
    try {
      await sendNarration({ artifact, languageCode, title, output, narrationAudio: audio,
        submissionAttempt, submitToCuration, isAiGenerated: false });
      setStatus('sent');
    } catch (err) {
      setError(err.message || 'Không gửi được bản thuyết minh.');
      setStatus('editing');
    }
  }

  return <section className="studio-manual-form" aria-label={`Bản thuyết minh ${language}`}>
    <label className="form-label" htmlFor={`manual-title-${languageCode}`}>Tiêu đề {language}</label>
    <input id={`manual-title-${languageCode}`} lang={languageCode} className="form-input" maxLength={200} value={title} disabled={saving}
      onChange={e => { setTitle(e.target.value); setStatus('editing'); setError(''); }} />
    <label className="form-label" htmlFor={`manual-text-${languageCode}`}>Nội dung {language}</label>
    <textarea id={`manual-text-${languageCode}`} lang={languageCode} className="form-input" rows={5} value={output} disabled={saving}
      onChange={e => { setOutput(e.target.value); setAudio(null); setStatus('editing'); setError(''); }} />
    {output.trim() && artifact && <NarrationPreview key={output} artifactId={artifact.id} languageCode={languageCode} text={output}
      disabled={saving} onAudioGenerated={blob => { setAudio(blob); setStatus('editing'); }} />}
    {error && <p role="alert">{error}</p>}
    <div className="business-actions">
      <button type="button" className="btn btn-secondary" disabled={!output.trim()} onClick={() => navigator.clipboard?.writeText(output)}><Copy size={16} />Sao chép</button>
      <button type="button" onClick={submit} className="btn btn-primary" disabled={saving || status === 'sent' || !artifact || !title.trim() || !output.trim()}>
        <Send size={16} />{saving ? 'Đang gửi…' : status === 'sent' ? 'Đã gửi chờ thẩm định' : `Gửi bản ${language} để kiểm duyệt`}
      </button>
    </div>
  </section>;
}

export default function AIContentStudio(props) {
  const app = useApp();
  return <Studio key={`${app.currentMuseum?.id}:${props.initialArtifact?.id || ''}:${props.initialMode || 'narration'}`} app={app} {...props} />;
}

function Studio({ app, initialArtifact, initialMode = 'narration', onOpenQuestionBank }) {
  const { artifacts, currentMuseum, currentRole, museums, setSelectedMuseumId, submitToCuration, showToast } = app;
  const available = artifacts.filter(a => String(a.museumId) === String(currentMuseum?.id) && Number.isSafeInteger(Number(a.id)) && Number(a.id) > 0);
  const [artifactId, setArtifactId] = useState(String(available.find(a => String(a.id) === String(initialArtifact?.id))?.id || available[0]?.id || ''));
  const artifact = available.find(a => String(a.id) === artifactId);
  const [languageCode, setLanguageCode] = useState('vi');
  const [mode, setMode] = useState(initialMode);
  const [sourceText, setSourceText] = useState('');
  const [count, setCount] = useState(5), [difficulty, setDifficulty] = useState('medium');
  const [output, setOutput] = useState(''), [title, setTitle] = useState('');
  const [source, setSource] = useState(null), [evidence, setEvidence] = useState([]);
  const [narrationAudio, setNarrationAudio] = useState(null);
  const [error, setError] = useState(''), [busy, setBusy] = useState(false), [saving, setSaving] = useState(false), [submitted, setSubmitted] = useState(false);
  const [progress, setProgress] = useState('');
  const [currentStep, setCurrentStep] = useState(1);
  const activeRequest = useRef(null);
  const submissionAttempt = useRef(null);
  const submitLock = useRef(false);
  const contentWarnings = mode === 'quiz' ? findContentWarnings(title, output) : [];
  let currentQuizDrafts = [];
  if (mode === 'quiz' && output.trim()) {
    try {
      const parsed = JSON.parse(output);
      if (Array.isArray(parsed)) currentQuizDrafts = parsed.filter(item => typeof item?.question === 'string' && item.question.trim());
    } catch { /* Invalid edited JSON will be handled when opening the question bank. */ }
  }
  const canContinueQuiz = currentQuizDrafts.length > 0 && currentQuizDrafts.length < count;
  useEffect(() => () => activeRequest.current?.abort(), []);
  const allowed = ['administrator', 'museumStaff'].includes(currentRole);

  function invalidate() { setOutput(''); setTitle(''); setSource(null); setEvidence([]); setNarrationAudio(null); setError(''); setSubmitted(false); setProgress(''); setCurrentStep(1); }

  async function generate() {
    if (!artifact || busy || !allowed) return;
    const controller = new AbortController(); activeRequest.current = controller;
    const targetCount = mode === 'quiz' ? count : 1;
    const previousDrafts = mode === 'quiz' && output.trim() && currentQuizDrafts.length < targetCount
      ? currentQuizDrafts
      : [];
    const continuingQuiz = previousDrafts.length > 0;
    if (continuingQuiz) {
      setError('');
      setProgress('');
    } else {
      invalidate();
    }
    setBusy(true); setCurrentStep(continuingQuiz ? 3 : 1);
    const drafts = [...previousDrafts];
    let lastItemError;
    try {
      if (mode === 'quiz' && targetCount > 1) {
        setCurrentStep(3);
        const remainingCount = targetCount - drafts.length;
        setProgress(continuingQuiz
          ? `Đang tạo tiếp ${remainingCount} câu còn thiếu (${drafts.length}/${targetCount} đã có)…`
          : `Đang tạo cả bộ ${targetCount} câu hỏi trong một lượt AI…`);
        const response = await generateStaffDraft(artifact.id, {
          mode, count: remainingCount, languageCode, sourceText, audience: 'general', tone: 'vivid', difficulty,
          excludeQuestions: drafts.map(draft => draft.question),
        }, controller.signal);
        if (controller.signal.aborted) return;
        const set = response.draft;
        drafts.push(...set.questions);
        setSource(response.source);
        setEvidence(previous => [...previous, ...set.questions.map(question => question.evidenceQuote)]);
        setTitle(`Câu hỏi về ${artifact.name}`);
        setOutput(JSON.stringify(drafts.map(({ question, options, correctIndex, explanation }) => ({ question, options, correctIndex, explanation })), null, 2));
        if (!set.complete) lastItemError = new Error('AI chưa tạo đủ câu trong lượt này.');
      } else {
        let attempts = 0;
        let busyRetries = 0;
        const maxAttempts = targetCount === 1 ? 3 : targetCount + 4;
        const maxBusyRetries = 6; // max ~30s wait for busy model
        while (drafts.length < targetCount && attempts < maxAttempts) {
          attempts++;
          setCurrentStep(drafts.length === 0 ? 2 : 3);
          setProgress(mode === 'quiz' ? `Đang tạo câu đố ${drafts.length + 1}/${targetCount}…` : 'Đang soạn bản thuyết minh…');
          try {
            // Small delay between sequential quiz calls so the model lock has time to release
            if (drafts.length > 0 && mode === 'quiz') {
              await new Promise(r => setTimeout(r, 1500));
              if (controller.signal.aborted) return;
            }
            const response = await generateStaffDraft(artifact.id, {
              mode, languageCode, sourceText, audience: 'general', tone: 'vivid', difficulty, excludeQuestions: drafts.map(d => d.question),
            }, controller.signal);
            if (controller.signal.aborted) return;
            if (mode === 'quiz' && drafts.some(d => d.question.normalize('NFC').trim().toLocaleLowerCase('vi').replace(/\s+/g, ' ') === response.draft.question.normalize('NFC').trim().toLocaleLowerCase('vi').replace(/\s+/g, ' '))) {
              const duplicate = new Error('AI trả lại câu hỏi đã có. Hãy tạo lại hoặc bổ sung tư liệu.');
              duplicate.retryable = true;
              throw duplicate;
            }
            busyRetries = 0; // reset on success
            drafts.push(response.draft);
            setSource(response.source);
            setEvidence(drafts.flatMap(d => mode === 'quiz' ? [d.evidenceQuote] : d.evidenceQuotes || []));
            setTitle(response.draft.title || `Câu hỏi về ${artifact.name}`);
            setOutput(mode === 'quiz' ? JSON.stringify(drafts.map(d => ({ question: d.question, options: d.options, correctIndex: d.correctIndex, explanation: d.explanation })), null, 2) : response.draft.narrationText);
          } catch (itemErr) {
            if (controller.signal.aborted) return;
            lastItemError = itemErr;
            const retry = staffDraftRetry(itemErr);
            if (retry === 'stop') {
              if (drafts.length) break;
              throw itemErr;
            }
            if (retry === 'busy' && busyRetries < maxBusyRetries) {
              busyRetries++;
              attempts--; // don't count busy-retry as a real attempt
              setProgress(mode === 'quiz' ? `Model đang bận, thử lại sau ${busyRetries * 5}s… (câu ${drafts.length + 1}/${targetCount})` : 'Model đang bận, thử lại…');
              await new Promise(r => setTimeout(r, busyRetries * 5000));
              if (controller.signal.aborted) return;
              continue;
            }
            if (retry === 'busy') {
              if (drafts.length) break;
              throw itemErr;
            }
            busyRetries = 0;
            console.warn(`Lần thử ${attempts} cho câu ${drafts.length + 1} chưa đạt căn cứ:`, itemErr.message);
            if (attempts >= maxAttempts && !drafts.length) {
              throw itemErr;
            }
          }
        }
      }
      if (drafts.length > 0) {
        setCurrentStep(4);
        showToast(mode === 'quiz' ? `Đã tạo ${drafts.length}/${targetCount} câu hỏi nháp. Cần kiểm tra trước khi lưu.` : 'Đã tạo bản nháp AI.');
        if (drafts.length < targetCount) {
          setError(`Mới tạo ${drafts.length}/${targetCount} câu hỏi. Bộ câu hỏi chưa hoàn tất. Bấm “Tạo tiếp ${targetCount - drafts.length} câu hỏi” để AI bổ sung phần còn thiếu.${lastItemError ? ` ${lastItemError.message}` : ''}`);
        }
      } else {
        throw new Error('Chưa thể tạo câu hỏi nào từ tư liệu này. Hãy bổ sung tư liệu cụ thể hơn.');
      }
    } catch (e) {
      if (!controller.signal.aborted) setError(`${drafts.length && mode === 'quiz' ? `Đã tạo ${drafts.length}/${count} câu. ` : ''}${e.message}`);
    } finally {
      if (activeRequest.current === controller) { setBusy(false); setProgress(''); activeRequest.current = null; }
    }
  }

  async function submit() {
    if (!output.trim() || !artifact || busy || saving || submitted || submitLock.current) return;
    if (contentWarnings.length) {
      setError(inappropriateContentWarning);
      return;
    }
    if (mode === 'quiz') {
      try { onOpenQuestionBank?.({ artifactId: artifact.id, drafts: parseQuestionDrafts(output, languageCode) }); }
      catch (e) { setError(e.message); }
      return;
    }
    submitLock.current = true;
    setSaving(true); setError('');
    try {
      await sendNarration({ artifact, languageCode, title, output, narrationAudio, submissionAttempt, submitToCuration, isAiGenerated: true });
      setSubmitted(true);
    } catch (e) {
      // Preserve uploads when the outcome is unknown; a saved version may reference them.
      setError(e.message || 'Không gửi được bản nháp.');
    } finally { submitLock.current = false; setSaving(false); }
  }

  if (!allowed) return <p role="alert">Chức năng tạo bản nháp dành cho Quản trị viên và Nhân viên bảo tàng.</p>;
  const studioLayout = allowed;
  return <div className={studioLayout ? 'admin-studio' : undefined}>
    {studioLayout && <small className="studio-eyebrow">NỘI DUNG & TRẢI NGHIỆM</small>}
    <h1 style={{ fontFamily: 'var(--font-heading)', color: 'var(--color-burgundy-900)', fontSize: '1.75rem' }}>{!studioLayout && <Sparkles size={25} />} Xưởng nội dung AI</h1>
    <p>{studioLayout ? 'Soạn thuyết minh và bộ câu hỏi từ tư liệu bảo tàng. Kết quả luôn là bản nháp cần thẩm định.' : 'Soạn thuyết minh và bộ câu hỏi tiếng Việt hoặc tiếng Anh từ tư liệu bảo tàng. Bộ câu hỏi mặc định gồm 5 câu; kết quả luôn là bản nháp cần thẩm định.'}</p>
    {currentRole === 'administrator' && <div className="studio-museum"><Landmark size={14} /><span>{currentMuseum?.name || 'Chọn bảo tàng'}</span><ChevronDown size={12} /><select id="studio-museum" aria-label="Bảo tàng" className="form-select" value={currentMuseum?.id || ''} disabled={busy || saving} onChange={e => setSelectedMuseumId(Number(e.target.value))}>{museums.map(m => <option key={m.id} value={m.id}>{m.name}</option>)}</select></div>}
    {!available.length ? <div className="card business-card">Bảo tàng chưa có hiện vật đã lưu. Hãy tạo hiện vật và bổ sung tư liệu trước.</div> : <>
        <div className="form-group"><label className="form-label" htmlFor="studio-artifact">Hiện vật</label>{studioLayout && (artifact?.image || artifact?.imageUrl) && <ArtifactThumbnail src={artifact.image || artifact.imageUrl} alt={`Ảnh đối chiếu ${artifact.name}`} style={{ maxWidth: '100%', height: 170, objectFit: 'contain', borderRadius: 10, marginBottom: 12 }} />}
          <select id="studio-artifact" className="form-select" value={artifactId} disabled={busy || saving} onChange={e => { setArtifactId(e.target.value); setSourceText(''); invalidate(); }}>{available.map(a => <option key={a.id} value={a.id}>{a.name}</option>)}</select></div>
    <div className="business-grid" style={{ alignItems: 'start' }}>
      <section className="card business-card">
        <h2>Soạn nội dung thủ công</h2>
        <p>Nhân viên nhập thuyết minh và gửi từng bản ngôn ngữ để kiểm duyệt.</p>
        {['vi', 'en'].map(code => <ManualNarration key={`${artifactId}:${code}`} artifact={artifact} languageCode={code} submitToCuration={submitToCuration} />)}
      </section>
      <section className="card business-card">
        <div className="studio-ai-config">
          <h2>Tạo bản nháp bằng AI</h2>
          <p>Chọn ngôn ngữ và cung cấp tư liệu để AI soạn thuyết minh hoặc câu hỏi.</p>
          <div className="form-group">
            <span className="form-label" id="studio-language-label">Ngôn ngữ bản nháp</span>
            <div className="business-actions studio-language-options" role="group" aria-labelledby="studio-language-label">
              {[{ code: 'vi', label: 'Tiếng Việt' }, { code: 'en', label: 'English' }].map(({ code, label }) => (
                <button
                  key={code}
                  type="button"
                  className={`btn ${languageCode === code ? 'btn-primary' : 'btn-secondary'}`}
                  aria-pressed={languageCode === code}
                  disabled={busy || saving}
                  onClick={() => {
                    if (languageCode === code) return;
                    setLanguageCode(code);
                    invalidate();
                  }}
                >
                  {label}
                </button>
              ))}
            </div>
          </div>
          {studioLayout && <span className="studio-mode-label">Loại nội dung</span>}
          <div className="business-actions studio-modes" style={{ marginBottom: 16 }}>{[{ id: 'narration', label: 'Thuyết minh âm thanh', Icon: Volume2 }, { id: 'quiz', label: 'Bộ câu hỏi trắc nghiệm', Icon: HelpCircle }].map(({ id, label, Icon }) => <button key={id} className={`btn ${mode === id ? 'btn-primary' : 'btn-secondary'}`} aria-pressed={mode === id} disabled={busy || saving} onClick={() => { setMode(id); invalidate(); }}><Icon size={16} />{label}</button>)}</div>
          {mode === 'quiz' && <>
            <div className="form-group"><label className="form-label" htmlFor="studio-count">Số lượng câu hỏi</label><select id="studio-count" className="form-select" value={count} disabled={busy || saving} onChange={e => { setCount(Number(e.target.value)); invalidate(); }}><option value={1}>1 câu hỏi</option><option value={3}>3 câu hỏi</option><option value={5}>5 câu hỏi</option></select><small>Nếu AI tạo chưa đủ, hệ thống giữ các câu đã có để kiểm tra và cho phép tạo tiếp số câu còn thiếu.</small></div>
            <div className="form-group"><label className="form-label" htmlFor="studio-difficulty">Độ khó</label><select id="studio-difficulty" className="form-select" value={difficulty} disabled={busy || saving} onChange={e => { setDifficulty(e.target.value); invalidate(); }}><option value="easy">Dễ</option><option value="medium">Trung bình</option><option value="hard">Thử thách</option></select></div>
          </>}
          <div className="form-group">
            <label className="form-label" htmlFor="studio-source">Tư liệu nguồn bổ sung</label>
            <textarea id="studio-source" className="form-input" aria-describedby="studio-source-limit studio-source-help" rows={studioLayout ? 3 : 6} maxLength={6000} disabled={busy || saving} value={sourceText} onChange={e => { setSourceText(e.target.value); invalidate(); }} placeholder="Chép nội dung bảng tên, tài liệu hoặc thông tin đã kiểm chứng về hiện vật…" />
            <small id="studio-source-limit">{sourceText.length.toLocaleString('vi-VN')}/6.000 ký tự bổ sung</small>
            <small id="studio-source-help">
              Hệ thống ghép phần này với nội dung tiếng Việt đã xuất bản. Tổng tư liệu cần từ 20 đến 12.000 ký tự. AI xử lý tối đa 4.096 token mỗi lượt, tính cả chỉ dẫn và dữ liệu đi kèm. Ảnh chỉ dùng để đối chiếu.
            </small>
          </div>
          <div style={{ display: 'flex', gap: '8px', alignItems: 'center' }}>
            <button className="btn btn-gold" disabled={busy || saving || !artifact} onClick={generate}>
              {busy ? <Loader2 size={16} className="spin-animation" /> : <Sparkles size={16} />}
              {busy ? (canContinueQuiz ? `Đang tạo tiếp (${currentQuizDrafts.length}/${count})…` : 'Đang tạo bản nháp…') : canContinueQuiz ? `Tạo tiếp ${count - currentQuizDrafts.length} câu hỏi` : mode === 'quiz' && currentQuizDrafts.length >= count ? 'Tạo lại bộ câu hỏi bằng AI' : 'Sinh nội dung bằng AI'}
            </button>
            {busy && (
              <button
                type="button"
                className="btn btn-secondary"
                style={{ color: 'var(--color-burgundy-800, #6B2E2E)', borderColor: '#e2d7c9' }}
                onClick={() => activeRequest.current?.abort()}
              >
                <X size={15} style={{ marginRight: 4 }} /> Hủy
              </button>
            )}
          </div>
          {busy && <p role="status" style={{ fontSize: '0.85rem', color: 'var(--color-burgundy-900)', marginTop: 8 }}>{progress}</p>}
        </div>
        {error && <p role="alert" style={{ color: 'var(--color-burgundy-700)' }}>{error}</p>}
        {busy ? (
          <div style={{
            background: 'var(--color-paper-card, #FAF6EE)',
            border: '1.5px solid var(--color-gold-500, #C4A482)',
            borderRadius: '14px',
            padding: '20px',
            boxShadow: '0 6px 20px rgba(59, 48, 42, 0.06)'
          }}>
            {/* Header */}
            <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', marginBottom: '14px' }}>
              <div style={{ display: 'flex', alignItems: 'center', gap: '10px' }}>
                <div style={{
                  width: '36px', height: '36px', borderRadius: '50%',
                  background: 'var(--color-burgundy-900, #6B2E2E)', color: '#fff',
                  display: 'flex', alignItems: 'center', justifyContent: 'center'
                }}>
                  <Sparkles size={18} />
                </div>
                <div>
                  <h3 style={{ margin: 0, color: 'var(--color-burgundy-900)', fontSize: '1rem', fontFamily: 'var(--font-heading)' }}>
                    {mode === 'quiz' ? 'Trợ lý AI đang soạn bộ câu đố di sản' : 'Trợ lý AI đang soạn thuyết minh'}
                  </h3>
                  <span style={{ fontSize: '0.78rem', color: 'var(--color-muted-text, #776E65)' }}>
                    Hiện vật: <strong>{artifact?.name}</strong>
                  </span>
                </div>
              </div>
              <button
                type="button"
                className="btn btn-secondary"
                style={{ fontSize: '0.78rem', padding: '5px 10px', color: '#b91c1c', borderColor: '#fca5a5' }}
                onClick={() => activeRequest.current?.abort()}
              >
                <X size={13} style={{ marginRight: 4 }} /> Dừng
              </button>
            </div>

            {/* Shimmer Fill Bar */}
            <div className="ai-scan-progress-shimmer" style={{ height: '6px', borderRadius: '3px', background: '#e5e0d8', overflow: 'hidden', marginBottom: '16px' }}>
              <div className="ai-scan-progress-shimmer-fill" style={{ width: `${Math.min(100, Math.max(20, (currentStep / 4) * 100))}%` }} />
            </div>

            {/* Multi-stage Stepper */}
            <div style={{ display: 'flex', flexDirection: 'column', gap: '8px', marginBottom: '18px' }}>
              {[
                { step: 1, title: 'Lấy tư liệu nguồn của hiện vật' },
                { step: 2, title: mode === 'quiz' ? `Thiết lập độ khó: ${difficulty}` : 'Chuẩn bị bản thuyết minh' },
                { step: 3, title: mode === 'quiz' ? progress || `Đang biên soạn câu đố (1/${count})…` : progress || 'Đang tạo lời bình thuyết minh…' },
                { step: 4, title: 'Kiểm tra cấu trúc và trích dẫn của bản nháp' }
              ].map(s => {
                const isDone = s.step < currentStep;
                const isCurrent = s.step === currentStep;
                return (
                  <div key={s.step} style={{
                    display: 'flex', alignItems: 'center', gap: '10px', fontSize: '0.8rem',
                    padding: '7px 10px', borderRadius: '8px',
                    background: isCurrent ? '#fff' : 'transparent',
                    border: isCurrent ? '1px solid var(--color-gold-500, #C4A482)' : '1px solid transparent',
                    color: isCurrent ? 'var(--color-burgundy-900)' : (isDone ? '#15803d' : '#8c827a'),
                    fontWeight: isCurrent ? '600' : 'normal'
                  }}>
                    {isDone ? <CheckCircle2 size={15} color="#15803d" /> :
                     isCurrent ? <Loader2 size={15} className="spin-animation" color="var(--color-burgundy-900)" /> :
                     <div style={{ width: 14, height: 14, borderRadius: '50%', border: '1.5px solid #c5bcb4' }} />}
                    <span>{s.title}</span>
                  </div>
                );
              })}
            </div>

            {/* Skeleton Mockup */}
            <div style={{
              padding: '14px', borderRadius: '10px',
              background: '#fff', border: '1px dashed var(--color-paper-border, #d8d0c5)'
            }}>
              <div style={{ display: 'flex', alignItems: 'center', gap: '8px', marginBottom: '12px' }}>
                <div style={{ width: '75px', height: '16px', borderRadius: '4px', background: '#ece6dd', animation: 'scanPulseGlow 1.8s infinite ease-in-out' }} />
                <div style={{ flex: 1, height: '13px', borderRadius: '4px', background: '#f5f0e9', animation: 'scanPulseGlow 1.8s infinite ease-in-out' }} />
              </div>

              {mode === 'quiz' ? (
                <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: '8px' }}>
                  <div style={{ height: '34px', borderRadius: '6px', background: '#faf6f0', border: '1px solid #ebe5dc', animation: 'scanPulseGlow 1.8s infinite ease-in-out' }} />
                  <div style={{ height: '34px', borderRadius: '6px', background: '#faf6f0', border: '1px solid #ebe5dc', animation: 'scanPulseGlow 1.8s infinite ease-in-out' }} />
                  <div style={{ height: '34px', borderRadius: '6px', background: '#faf6f0', border: '1px solid #ebe5dc', animation: 'scanPulseGlow 1.8s infinite ease-in-out' }} />
                  <div style={{ height: '34px', borderRadius: '6px', background: '#faf6f0', border: '1px solid #ebe5dc', animation: 'scanPulseGlow 1.8s infinite ease-in-out' }} />
                </div>
              ) : (
                <div style={{ display: 'flex', flexDirection: 'column', gap: '6px' }}>
                  <div style={{ height: '11px', width: '95%', borderRadius: '3px', background: '#f2ece3', animation: 'scanPulseGlow 1.8s infinite ease-in-out' }} />
                  <div style={{ height: '11px', width: '85%', borderRadius: '3px', background: '#f2ece3', animation: 'scanPulseGlow 1.8s infinite ease-in-out' }} />
                  <div style={{ height: '11px', width: '90%', borderRadius: '3px', background: '#f2ece3', animation: 'scanPulseGlow 1.8s infinite ease-in-out' }} />
                  <div style={{ height: '11px', width: '60%', borderRadius: '3px', background: '#f2ece3', animation: 'scanPulseGlow 1.8s infinite ease-in-out' }} />
                </div>
              )}
            </div>
          </div>
        ) : !output && !source ? null : !output && mode === 'quiz' ? (
          <p>Chọn hiện vật, kiểm tra tư liệu rồi bấm “Sinh nội dung bằng AI”. Tạo bản nháp chưa lưu hoặc xuất bản dữ liệu.</p>
        ) : (
          <>
            <h3>Kết quả AI</h3>
            {mode === 'narration' && <div className="form-group"><label className="form-label" htmlFor="studio-title">Tiêu đề bản nháp</label><input id="studio-title" className="form-input" maxLength={200} value={title} disabled={busy || saving} onChange={e => { setTitle(e.target.value); setSubmitted(false); }} /></div>}
            <label className="form-label" htmlFor="studio-output">Nội dung bản nháp</label><textarea id="studio-output" className="form-input" rows={studioLayout ? 7 : 17} value={output} disabled={busy || saving} onChange={e => { setOutput(e.target.value); setNarrationAudio(null); setSubmitted(false); }} style={{ fontFamily: mode === 'quiz' ? 'monospace' : 'inherit', lineHeight: 1.65 }} />
            {contentWarnings.length > 0 && <div role="alert" style={{ marginTop: 10, padding: '10px 12px', borderRadius: 8, border: '1px solid #F0B44D', background: '#FFF8E8', color: '#7A3E00', fontSize: '.84rem' }}><strong>Phát hiện nội dung cần chỉnh sửa:</strong><ul style={{ margin: '6px 0 0', paddingLeft: 20 }}>{contentWarnings.map(warning => <li key={warning}>{warning}</li>)}</ul><div style={{ marginTop: 6 }}>{inappropriateContentWarning}</div></div>}
            <p className="studio-warning">{studioLayout && <ShieldCheck size={16} />} AI có thể diễn giải sai. Hãy đối chiếu tên, niên đại, chất liệu và đáp án trước khi gửi.</p>
            {mode === 'narration' && <NarrationPreview key={`${artifactId}:${languageCode}:${output}`} languageCode={languageCode} artifactId={artifact.id} text={output} disabled={busy || saving} onAudioGenerated={setNarrationAudio} />}
            {(!studioLayout || source?.text || evidence.length > 0) && <details><summary>Tư liệu và đoạn trích AI tham khảo</summary>{source?.contentVersionId && <p>Nội dung đã xuất bản · Phiên bản {source.versionNo}</p>}<p style={{ whiteSpace: 'pre-wrap' }}>{source?.text}</p>{[...new Set(evidence)].map((q, i) => <blockquote key={i}>{q}</blockquote>)}</details>}
            <div className="business-actions" style={{ marginTop: 16 }}><button className="btn btn-secondary" onClick={() => navigator.clipboard?.writeText(output)}><Copy size={16} />Sao chép</button><button className="btn btn-primary" disabled={busy || saving || submitted || !output.trim() || contentWarnings.length > 0 || (mode === 'narration' && !title.trim())} onClick={submit}><Send size={16} />{submitted ? 'Đã gửi chờ thẩm định' : saving ? 'Đang gửi…' : mode === 'quiz' ? 'Chỉnh sửa & lưu vào Ngân hàng câu hỏi' : 'Gửi sang Hàng đợi Kiểm duyệt'}</button></div>
          </>
        )}
      </section>
    </div></>}
  </div>;
}

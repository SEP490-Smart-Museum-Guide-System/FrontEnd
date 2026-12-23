import React, { useEffect, useRef, useState } from 'react';
import { Landmark, ChevronDown, ShieldCheck, Sparkles, Volume2, HelpCircle, Send, Copy, CheckCircle2, Loader2, X, Languages, FileEdit, History, BookOpen, ArrowLeft, ArrowRight, Lightbulb, AlertTriangle, Circle } from 'lucide-react';
import { useApp } from '../../context/AppContext';
import { backend } from '../../services/backend';
import { validateContentHistory } from '../../services/contentHistory';
import { parseQuestionDrafts } from '../../services/questionDrafts';
import {
  generateStaffDraft,
  staffDraftRetry,
  startStaffAiJob,
  getLatestStaffAiJob,
  getStaffAiJob,
  cancelStaffAiJob,
  dismissStaffAiJob,
} from '../../services/staffAiApi';
import ArtifactThumbnail from '../artifacts/ArtifactThumbnail';
import { useData } from '../common/BusinessUI';
import { mediaApi, uploadMedia } from '../../services/mediaApi';
import { createSpeechPreviewWithRetry } from '../../services/speechPreviewApi.js';
import { findContentWarnings, inappropriateContentWarning } from '../../utils/contentModeration';
import NarrationPreview from './NarrationPreview';
import ExistingArtifactContent from './ExistingArtifactContent';
import EvidenceAttachmentPanel from './EvidenceAttachmentPanel';

const DRAFT_LANGUAGES = [
  { code: 'vi', label: 'Tiếng Việt', shortLabel: 'VI' },
  { code: 'en', label: 'English', shortLabel: 'EN' },
];

function preferredContentVersion(versions) {
  return versions.find(v => v.isCurrent && v.status === 'published')
    || versions.find(v => v.status === 'published')
    || versions.find(v => v.isCurrent)
    || versions[0]
    || null;
}

function narrationTextOf(version) {
  return (version?.narrationText || version?.description || '').trim();
}

function hasVersionEvidence(version) {
  return Boolean(version && (version.evidenceFileUrl || version.evidenceLocation || version.evidenceExcerpt));
}

function buildDatabaseSourceText(version) {
  if (!version) return '';
  const desc = (version.description || '').trim();
  const narr = (version.narrationText || '').trim();
  const parts = [];
  if (desc) parts.push(desc);
  if (narr && narr !== desc) parts.push(narr);
  return parts.join('\n\n').slice(0, 6000);
}

function nextValidQuizCount(remaining) {
  if (remaining >= 5) return 5;
  if (remaining >= 3) return 3;
  return 1;
}

function canonicalArtifactMediaUrl(item, artifactId, fallback = '') {
  if (item?.id && artifactId) {
    return `/api/artifacts/${artifactId}/media/${item.id}/file`;
  }
  const candidate = item?.fileUrl || fallback || '';
  if (!candidate) return '';
  if (candidate.startsWith(`/api/artifacts/${artifactId}/media/`)) return candidate;
  try {
    const pathname = new URL(candidate, 'http://localhost').pathname;
    if (/^\/api\/artifacts\/\d+\/media\/\d+\/file$/.test(pathname)) return pathname;
  } catch { /* Preserve raw URL if unparseable. */ }
  return candidate;
}

async function sendNarration({
  artifact,
  languageCode,
  title,
  output,
  narrationAudio,
  existingAudioUrl = null,
  evidence = null,
  submissionAttempt,
  submitToCuration,
  isAiGenerated,
}) {
  const evidenceFileUrl = evidence?.evidenceFileUrl || '';
  const evidenceFileName = evidence?.evidenceFileName || '';
  const evidenceLocation = evidence?.evidenceLocation || '';
  const evidenceExcerpt = evidence?.evidenceExcerpt || '';
  const fingerprint = JSON.stringify([
    artifact.id,
    languageCode,
    title.trim(),
    output,
    existingAudioUrl || '',
    evidenceFileUrl,
    evidenceLocation,
    evidenceExcerpt,
  ]);
  if (submissionAttempt.current[languageCode]?.fingerprint !== fingerprint || submissionAttempt.current[languageCode]?.audioBlob !== narrationAudio) {
    submissionAttempt.current[languageCode] = { fingerprint, audioBlob: narrationAudio, id: crypto.randomUUID(), audio: null };
  }
  const attempt = submissionAttempt.current[languageCode];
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
  const resolvedAudioUrl = uploadedAudio
    ? canonicalArtifactMediaUrl(uploadedAudio, artifact.id, uploadedAudio.fileUrl)
    : (existingAudioUrl ? canonicalArtifactMediaUrl(null, artifact.id, existingAudioUrl) : undefined);
  const result = await submitToCuration({
    targetArtifactId: artifact.id,
    title: title.trim(),
    proposedContent: output,
    narrationText: output,
    audioUrl: resolvedAudioUrl,
    evidenceFileUrl: evidenceFileUrl || undefined,
    evidenceFileName: evidenceFileName || undefined,
    evidenceLocation: evidenceLocation || undefined,
    evidenceExcerpt: evidenceExcerpt || undefined,
    languageCode,
    submissionId: attempt.id,
    isAiGenerated,
  }, { notifyError: false });
  if (result.success) return;
  // A lost response may follow a successful commit. Never delete its audio blindly.
  if (uploadedAudio?.id && !result.outcomeUnknown) {
    await mediaApi(`artifacts/${artifact.id}/media/${uploadedAudio.id}`, { method: 'DELETE' }).catch(() => {});
    delete submissionAttempt.current[languageCode];
  }
  throw new Error(result.error);
}

function createManualDraft(prefill = null) {
  return {
    title: prefill?.title || '',
    output: prefill?.text || '',
    audio: null,
    status: 'editing',
    error: '',
    prefill,
  };
}

function ManualNarrationCard({ artifact, languageCode, draft, disabled, onUpdate, onSubmit }) {
  const isEn = languageCode === 'en';
  const language = isEn ? 'tiếng Anh' : 'tiếng Việt';
  const { title, output, audio, status, error, prefill } = draft;
  const saving = status === 'saving';
  const locked = disabled || saving;
  const sourceTextSnapshot = (prefill?.text || '').trim();
  const canKeepExistingAudio = Boolean(!audio && prefill?.existingAudioUrl && output.trim() === sourceTextSnapshot);

  return (
    <section className="studio-manual-form studio-manual-card" aria-label={`Bản thuyết minh ${language}`}>
      <div className="studio-manual-card-head">
        <div className="studio-existing-lang">
          <span className="studio-lang-badge">{isEn ? 'EN' : 'VI'}</span>
          <div>
            <strong className="studio-manual-card-title">{isEn ? 'Tiếng Anh (English)' : 'Tiếng Việt'}</strong>
            <span className="studio-manual-card-sub">
              {isEn ? 'Nội dung & giọng đọc cho khách quốc tế' : 'Nội dung & giọng đọc chính của hiện vật'}
            </span>
          </div>
        </div>
        <span className={`studio-chip ${audio || canKeepExistingAudio ? 'studio-chip-ok' : 'studio-chip-muted'}`}>
          <Volume2 size={13} />
          {audio ? 'Đã có giọng đọc' : canKeepExistingAudio ? `Giữ giọng đọc cũ (Bản ${prefill.versionNo})` : 'Chưa có giọng đọc'}
        </span>
      </div>

      {prefill?.versionNo && (
        <div className={`studio-prefill-notice ${prefill.existingAudioUrl ? 'has-audio' : 'needs-audio'}`}>
          {prefill.existingAudioUrl
            ? `Đang sửa từ Bản ${prefill.versionNo}. Nếu không đổi chữ, giọng đọc cũ sẽ được giữ nguyên; nếu có sửa chữ, hãy bấm “Tạo giọng đọc” bên dưới.`
            : `Đang lấy từ Bản ${prefill.versionNo} (chưa có giọng đọc). Hãy bấm “Tạo giọng đọc” bên dưới trước khi gửi duyệt.`}
        </div>
      )}

      <div className="studio-field">
        <div className="studio-field-head">
          <label className="form-label" htmlFor={`manual-title-${languageCode}`}>Tiêu đề {language}</label>
          <span className="studio-field-count">{title.length}/200</span>
        </div>
        <input
          id={`manual-title-${languageCode}`}
          lang={languageCode}
          className="form-input"
          maxLength={200}
          value={title}
          disabled={locked}
          placeholder={isEn ? 'Gõ tên hiện vật bằng tiếng Anh…' : 'Gõ tên hiện vật bằng tiếng Việt…'}
          onChange={e => onUpdate({ title: e.target.value, status: 'editing', error: '' })}
        />
      </div>

      <div className="studio-field">
        <div className="studio-field-head">
          <label className="form-label" htmlFor={`manual-text-${languageCode}`}>Nội dung {language}</label>
          <span className="studio-field-count">{output.trim().length.toLocaleString('vi-VN')} ký tự</span>
        </div>
        <textarea
          id={`manual-text-${languageCode}`}
          lang={languageCode}
          className="form-input"
          rows={6}
          value={output}
          disabled={locked}
          placeholder={isEn ? 'Gõ lời giới thiệu tiếng Anh ở đây…' : 'Gõ lời giới thiệu tiếng Việt ở đây…'}
          onChange={e => onUpdate({ output: e.target.value, audio: null, status: 'editing', error: '' })}
        />
      </div>

      {artifact && (
        <NarrationPreview
          key={`${artifact.id}:${languageCode}:${output}`}
          artifactId={artifact.id}
          languageCode={languageCode}
          text={output}
          audioBlob={audio}
          existingAudioNote={canKeepExistingAudio ? `Đang giữ nguyên giọng đọc từ Bản ${prefill.versionNo}. Bạn chỉ cần bấm tạo lại nếu muốn đổi giọng đọc.` : ''}
          disabled={locked}
          onAudioGenerated={blob => onUpdate({ audio: blob, status: 'editing', error: '' })}
        />
      )}

      {error && <p role="alert" className="studio-manual-error">{error}</p>}

      <div className="studio-manual-footer">
        <button type="button" className="btn btn-secondary btn-sm" disabled={!output.trim()} onClick={() => navigator.clipboard?.writeText(output)}>
          <Copy size={15} /> Sao chép chữ
        </button>
        <button type="button" onClick={onSubmit} className="btn btn-primary" disabled={locked || status === 'sent' || !artifact || !title.trim() || !output.trim()}>
          <Send size={15} /> {saving ? 'Đang gửi…' : status === 'sent' ? 'Đã gửi cho Giám tuyển' : `Gửi bản ${language} để kiểm duyệt`}
        </button>
      </div>
    </section>
  );
}

function ManualNarrationWorkspace({ artifact, prefills, resolveEvidence, submitToCuration, onSubmitted, showToast }) {
  const [drafts, setDrafts] = useState(() => ({
    vi: createManualDraft(prefills.vi),
    en: createManualDraft(prefills.en),
  }));
  const [batchBusy, setBatchBusy] = useState(false);
  const [batchError, setBatchError] = useState('');
  const submissionAttempt = useRef({});
  const appliedNonces = useRef({ vi: prefills.vi?.nonce || 0, en: prefills.en?.nonce || 0 });
  const submitLockRef = useRef({});

  useEffect(() => {
    const nextViNonce = prefills.vi?.nonce || 0;
    const nextEnNonce = prefills.en?.nonce || 0;
    const viChanged = nextViNonce !== appliedNonces.current.vi;
    const enChanged = nextEnNonce !== appliedNonces.current.en;
    if (!viChanged && !enChanged) return;
    appliedNonces.current = { vi: nextViNonce, en: nextEnNonce };
    setDrafts(prev => ({
      vi: viChanged ? createManualDraft(prefills.vi) : prev.vi,
      en: enChanged ? createManualDraft(prefills.en) : prev.en,
    }));
    setBatchError('');
  }, [prefills.vi, prefills.en]);

  function updateDraft(code, patch) {
    setBatchError('');
    setDrafts(prev => ({ ...prev, [code]: { ...prev[code], ...patch } }));
  }

  async function submitOne(code, { reload = true, preResolvedEvidence = undefined } = {}) {
    const draft = drafts[code];
    if (!artifact || submitLockRef.current[code] || draft.status === 'saving' || draft.status === 'sent' || !draft.title.trim() || !draft.output.trim()) {
      return false;
    }
    submitLockRef.current[code] = true;
    const sourceTextSnapshot = (draft.prefill?.text || '').trim();
    const canKeepExistingAudio = Boolean(
      !draft.audio && draft.prefill?.existingAudioUrl && draft.output.trim() === sourceTextSnapshot
    );
    updateDraft(code, { status: 'saving', error: '' });
    try {
      const resolvedEvidence = preResolvedEvidence !== undefined
        ? preResolvedEvidence
        : (resolveEvidence ? await resolveEvidence() : null);
      await sendNarration({
        artifact,
        languageCode: code,
        title: draft.title,
        output: draft.output,
        narrationAudio: draft.audio,
        existingAudioUrl: canKeepExistingAudio ? draft.prefill.existingAudioUrl : null,
        evidence: resolvedEvidence,
        submissionAttempt,
        submitToCuration,
        isAiGenerated: false,
      });
      updateDraft(code, { status: 'sent', error: '' });
      if (reload) onSubmitted?.();
      return true;
    } catch (err) {
      updateDraft(code, { status: 'editing', error: err.message || 'Không gửi được bản thuyết minh.' });
      return false;
    } finally {
      submitLockRef.current[code] = false;
    }
  }

  const readyCodes = ['vi', 'en'].filter(code => drafts[code].title.trim() && drafts[code].output.trim());
  const pendingReadyCodes = readyCodes.filter(code => drafts[code].status !== 'sent');
  const bothReady = readyCodes.length === 2;
  const bothSent = drafts.vi.status === 'sent' && drafts.en.status === 'sent';
  const anySaving = batchBusy || drafts.vi.status === 'saving' || drafts.en.status === 'saving';

  async function submitBoth() {
    if (!artifact || anySaving || !bothReady || pendingReadyCodes.length === 0) return;
    setBatchBusy(true);
    setBatchError('');
    const succeeded = [];
    const failed = [];
    try {
      let sharedEvidence = null;
      if (resolveEvidence) {
        try {
          sharedEvidence = await resolveEvidence();
        } catch (evErr) {
          setBatchError(evErr.message || 'Không tải lên được tệp tài liệu chứng minh.');
          return;
        }
      }
      for (const code of pendingReadyCodes) {
        const ok = await submitOne(code, { reload: false, preResolvedEvidence: sharedEvidence });
        if (ok) succeeded.push(code);
        else failed.push(code);
      }
      if (succeeded.length > 0) onSubmitted?.();
      if (failed.length === 0 && succeeded.length > 0) {
        showToast?.(
          succeeded.length === 2
            ? 'Đã gửi cả 2 bản thuyết minh (VI & EN) kèm audio để kiểm duyệt.'
            : `Đã gửi bản ${succeeded[0] === 'en' ? 'tiếng Anh' : 'tiếng Việt'} để kiểm duyệt.`
        );
      } else if (failed.length > 0) {
        const failedLabels = failed.map(c => (c === 'en' ? 'Tiếng Anh' : 'Tiếng Việt')).join(', ');
        setBatchError(
          succeeded.length > 0
            ? `Đã gửi thành công bản ${succeeded[0] === 'en' ? 'Tiếng Anh' : 'Tiếng Việt'}, nhưng bản ${failedLabels} bị lỗi. Hãy kiểm tra và bấm gửi lại.`
            : `Chưa gửi được bản ${failedLabels}. Hãy kiểm tra thông báo lỗi ở từng thẻ.`
        );
      }
    } finally {
      setBatchBusy(false);
    }
  }

  function statusMeta(code) {
    const d = drafts[code];
    const sourceTextSnapshot = (d.prefill?.text || '').trim();
    const hasAudio = Boolean(d.audio || (d.prefill?.existingAudioUrl && d.output.trim() === sourceTextSnapshot));
    if (d.status === 'sent') return { label: 'Đã gửi duyệt', tone: 'studio-chip-ok' };
    if (d.status === 'saving') return { label: 'Đang gửi…', tone: 'studio-chip-muted' };
    if (!d.title.trim() || !d.output.trim()) return { label: 'Chưa nhập đủ', tone: 'studio-chip-muted' };
    return hasAudio
      ? { label: 'Sẵn sàng · Có giọng đọc', tone: 'studio-chip-ok' }
      : { label: 'Sẵn sàng · Chưa có giọng đọc', tone: 'studio-chip-warn' };
  }

  return (
    <>
      <div className="studio-manual-grid">
        {['vi', 'en'].map(code => (
          <ManualNarrationCard
            key={code}
            artifact={artifact}
            languageCode={code}
            draft={drafts[code]}
            disabled={batchBusy}
            onUpdate={patch => updateDraft(code, patch)}
            onSubmit={() => submitOne(code)}
          />
        ))}
      </div>

      <div className="studio-manual-batch-bar" role="region" aria-label="Gửi duyệt cả hai ngôn ngữ">
        <div className="studio-manual-batch-info">
          <div className="studio-manual-batch-title">
            <Languages size={17} />
            <strong>Gửi cả tiếng Việt và tiếng Anh cùng lúc</strong>
          </div>
          <div className="studio-manual-batch-chips">
            {['vi', 'en'].map(code => {
              const meta = statusMeta(code);
              return (
                <span key={code} className={`studio-chip ${meta.tone}`}>
                  <strong>{code === 'en' ? 'Tiếng Anh' : 'Tiếng Việt'}</strong>: {meta.label}
                </span>
              );
            })}
          </div>
          {!bothReady && !bothSent && (
            <p className="studio-manual-batch-hint">
              Hoặc bạn có thể gửi riêng từng bản bằng nút ở cuối mỗi ô bên trên.
            </p>
          )}
          {batchError && <p role="alert" className="studio-manual-error">{batchError}</p>}
        </div>
        <button
          type="button"
          className="btn btn-primary studio-manual-batch-btn"
          disabled={!artifact || anySaving || !bothReady || pendingReadyCodes.length === 0}
          onClick={submitBoth}
        >
          {batchBusy ? <Loader2 size={16} className="spin-animation" /> : <Send size={16} />}
          {batchBusy
            ? 'Đang gửi cả 2 bản…'
            : bothSent
              ? 'Đã gửi cả 2 bản cho Giám tuyển'
              : pendingReadyCodes.length === 1 && bothReady
                ? `Gửi bản ${pendingReadyCodes[0] === 'en' ? 'tiếng Anh' : 'tiếng Việt'} còn lại`
                : 'Gửi cả 2 bản cho Giám tuyển'}
        </button>
      </div>
    </>
  );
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
  const [activeLanguage, setActiveLanguage] = useState('vi');
  const [mode, setMode] = useState(initialMode);
  const [sourceOverride, setSourceOverride] = useState({ key: '', value: '' });
  const [count, setCount] = useState(5), [difficulty, setDifficulty] = useState('medium');
  const [quizLanguageScope, setQuizLanguageScope] = useState('vi');
  const [viQuizSources, setViQuizSources] = useState([]);
  const [outputs, setOutputs] = useState({ vi: '', en: '' });
  const [titles, setTitles] = useState({ vi: '', en: '' });
  const [sources, setSources] = useState({ vi: null, en: null });
  const [evidenceByLanguage, setEvidenceByLanguage] = useState({ vi: [], en: [] });
  const [narrationAudioByLanguage, setNarrationAudioByLanguage] = useState({ vi: null, en: null });
  const [speechErrorsByLanguage, setSpeechErrorsByLanguage] = useState({ vi: '', en: '' });
  const [submittedLanguages, setSubmittedLanguages] = useState([]);
  const [error, setError] = useState(''), [busy, setBusy] = useState(false), [saving, setSaving] = useState(false);
  const [progress, setProgress] = useState('');
  const [currentStep, setCurrentStep] = useState(1);
  const [requestedLanguages, setRequestedLanguages] = useState(['vi', 'en']);
  const [manualPrefills, setManualPrefills] = useState({ vi: null, en: null });
  const [evidenceState, setEvidenceState] = useState({
    localFile: null,
    fileUrl: '',
    fileName: '',
    location: '',
    excerpt: '',
    fileError: '',
  });
  const [supplementSaving, setSupplementSaving] = useState(false);
  const [supplementError, setSupplementError] = useState('');
  const [supplementSuccess, setSupplementSuccess] = useState('');
  // Guided layout: null = chưa chọn việc; 'manual' | 'ai' | 'evidence' | 'view'. Quiz uses task 'ai' + mode 'quiz'.
  const [task, setTask] = useState(initialMode === 'quiz' ? 'ai' : null);
  const setWorkspace = setTask;
  const step3Ref = useRef(null);
  const step2Ref = useRef(null);
  const [serverJob, setServerJob] = useState(null);
  const activeRequest = useRef(null);
  const submissionAttempt = useRef({});
  const supplementAttempt = useRef({});
  const evidenceUploadCache = useRef(new WeakMap());
  const submitLock = useRef(false);
  const applyJobRef = useRef(null);
  const contentHistory = useData(
    artifact ? `studio-content:${artifact.id}` : 'studio-content:none',
    async signal => (artifact ? validateContentHistory(await backend(`artifacts/${artifact.id}/contents/versions`, { signal })) : []),
    []
  );
  const savedDocuments = useData(
    artifact ? `studio-docs:${artifact.id}` : 'studio-docs:none',
    async signal => (artifact ? mediaApi(`artifacts/${artifact.id}/media?mediaType=document`, { signal }).catch(() => []) : []),
    []
  );
  const viVersions = contentHistory.data.filter(row => (row.languageCode || '').toLowerCase() === 'vi').sort((a, b) => b.versionNo - a.versionNo);
  const enVersions = contentHistory.data.filter(row => (row.languageCode || '').toLowerCase() === 'en').sort((a, b) => b.versionNo - a.versionNo);
  const publishedVi = viVersions.find(v => v.isCurrent && v.status === 'published') || viVersions.find(v => v.status === 'published') || null;
  const latestVi = preferredContentVersion(viVersions);
  const latestEn = preferredContentVersion(enVersions);
  const existingEvidenceTargets = [
    { code: 'vi', shortLabel: 'VI', label: 'Tiếng Việt', version: latestVi, list: viVersions },
    { code: 'en', shortLabel: 'EN', label: 'English', version: latestEn, list: enVersions },
  ]
    .filter(({ version }) => Boolean(version && (version.title || '').trim() && narrationTextOf(version)))
    .map(({ code, shortLabel, label, version, list }) => ({
      code,
      shortLabel,
      label,
      version,
      hasEvidence: hasVersionEvidence(version),
      pendingWithEvidence: list.find(v => v.status === 'pending_review' && hasVersionEvidence(v)) || null,
    }));
  const quizDbVersion = publishedVi || latestVi || latestEn || null;
  const quizDbText = buildDatabaseSourceText(quizDbVersion);
  const quizDbIsPublishedVi = Boolean(publishedVi && quizDbVersion?.id === publishedVi.id);
  const sourceKey = `${artifactId}:${mode}`;
  const isSourceCustomized = sourceOverride.key === sourceKey;
  const sourceText = isSourceCustomized ? sourceOverride.value : (mode === 'quiz' ? quizDbText : '');
  const output = outputs[activeLanguage];
  const title = titles[activeLanguage];
  const source = sources[activeLanguage];
  const evidence = evidenceByLanguage[activeLanguage];
  const narrationAudio = narrationAudioByLanguage[activeLanguage];
  const savedVersions = { vi: latestVi, en: latestEn };
  const languageHasText = code => Boolean(outputs[code].trim() || narrationTextOf(savedVersions[code]));
  const languageHasAudio = code => {
    const saved = savedVersions[code];
    if (narrationAudioByLanguage[code]) return true;
    if (!saved?.audioUrl) return false;
    const draftText = outputs[code].trim();
    return !draftText || draftText === narrationTextOf(saved);
  };
  const missingNarrationLanguages = DRAFT_LANGUAGES.filter(({ code }) => !languageHasText(code) || !languageHasAudio(code));
  const currentQuizDraftsByLanguage = Object.fromEntries(DRAFT_LANGUAGES.map(({ code }) => {
    try {
      const parsed = JSON.parse(outputs[code] || '');
      return [code, Array.isArray(parsed) ? parsed.filter(item => typeof item?.question === 'string' && item.question.trim()) : []];
    } catch { return [code, []]; }
  }));
  const targetDraftLanguages = DRAFT_LANGUAGES.filter(({ code }) => requestedLanguages.includes(code));
  const incompleteLanguages = targetDraftLanguages.filter(({ code }) => mode === 'quiz'
    ? currentQuizDraftsByLanguage[code].length < count
    : !languageHasText(code) || !languageHasAudio(code));
  const hasAnyOutput = DRAFT_LANGUAGES.some(({ code }) => outputs[code].trim());
  const canContinue = hasAnyOutput && incompleteLanguages.length > 0;
  const submitted = submittedLanguages.includes(activeLanguage);
  const contentWarnings = mode === 'quiz'
    ? DRAFT_LANGUAGES.flatMap(({ code }) => findContentWarnings(...currentQuizDraftsByLanguage[code].map(q => `${q.question} ${q.explanation || ''} ${(q.options || []).join(' ')}`)))
    : [];
  useEffect(() => () => activeRequest.current?.abort(), []);
  const allowed = ['administrator', 'museumStaff'].includes(currentRole);

  function applyServerJobSnapshot(job, { switchWorkspace = false, notifyCompletion = false } = {}) {
    if (!job?.jobId) return;
    const res = job.result && typeof job.result === 'object' ? job.result : {};
    const nextOutputs = {
      vi: typeof res.outputs?.vi === 'string' ? res.outputs.vi : '',
      en: typeof res.outputs?.en === 'string' ? res.outputs.en : '',
    };
    const nextTitles = {
      vi: typeof res.titles?.vi === 'string' ? res.titles.vi : '',
      en: typeof res.titles?.en === 'string' ? res.titles.en : '',
    };
    const nextSources = {
      vi: res.sources?.vi || null,
      en: res.sources?.en || null,
    };
    const nextEvidence = {
      vi: Array.isArray(res.evidenceByLanguage?.vi) ? res.evidenceByLanguage.vi : [],
      en: Array.isArray(res.evidenceByLanguage?.en) ? res.evidenceByLanguage.en : [],
    };
    const nextViSources = Array.isArray(res.viQuizSources) ? res.viQuizSources : [];
    const nextReqLangs = Array.isArray(res.requestedLanguages) && res.requestedLanguages.length
      ? res.requestedLanguages
      : (job.languageScope === 'vi' ? ['vi'] : job.languageScope === 'en' ? ['en'] : ['vi', 'en']);

    setServerJob(job);
    if (job.mode === 'quiz' || job.mode === 'narration') setMode(job.mode);
    if (job.mode === 'quiz' && [1, 3, 5].includes(Number(job.requestedCount))) setCount(Number(job.requestedCount));
    if (['easy', 'medium', 'hard'].includes(job.difficulty)) setDifficulty(job.difficulty);
    if (['both', 'vi', 'en'].includes(job.languageScope)) setQuizLanguageScope(job.languageScope);
    setRequestedLanguages(nextReqLangs);
    setOutputs(nextOutputs);
    setTitles(nextTitles);
    setSources(nextSources);
    setEvidenceByLanguage(nextEvidence);
    setViQuizSources(nextViSources);
    setCurrentStep(Number(job.currentStep) || (job.status === 'running' ? 3 : 4));
    setProgress(job.progressMessage || '');
    setError(job.errorMessage || '');
    setBusy(job.status === 'running');
    setSubmittedLanguages([]);

    if (nextOutputs.vi.trim() && !nextOutputs.en.trim()) setActiveLanguage('vi');
    else if (!nextOutputs.vi.trim() && nextOutputs.en.trim()) setActiveLanguage('en');

    if (switchWorkspace && job.status === 'running') {
      setWorkspace('ai');
    }
    if (notifyCompletion && job.status === 'completed') {
      showToast(job.mode === 'quiz'
        ? 'Tác vụ tạo bộ câu hỏi AI đã hoàn tất. Hãy kiểm tra trước khi lưu.'
        : nextOutputs.vi.trim() && nextOutputs.en.trim()
          ? 'AI đã viết xong bản tiếng Việt và tự dịch sang tiếng Anh. Hãy kiểm tra rồi gửi cho Giám tuyển.'
          : 'AI đã soạn xong bản nháp. Hãy kiểm tra rồi gửi cho Giám tuyển.');
    }
  }
  useEffect(() => {
    applyJobRef.current = applyServerJobSnapshot;
  });

  // Restore active or completed server-side AI job whenever the user opens this artifact (survives refresh / logout).
  useEffect(() => {
    if (!allowed || !artifact?.id) return undefined;
    const controller = new AbortController();
    getLatestStaffAiJob(artifact.id, null, controller.signal)
      .then(job => {
        if (controller.signal.aborted || !job?.jobId) return;
        applyJobRef.current?.(job, { switchWorkspace: job.status === 'running' });
      })
      .catch(() => { /* Older backend or fixture without /draft-jobs endpoint: stay silent. */ });
    return () => controller.abort();
  }, [allowed, artifact?.id]);

  // Poll server-side AI job while running; unmounting only stops polling, never cancels the server job.
  useEffect(() => {
    if (!allowed || !artifact?.id || !serverJob?.jobId || serverJob.status !== 'running') return undefined;
    const controller = new AbortController();
    let timer;
    async function poll() {
      try {
        const next = await getStaffAiJob(artifact.id, serverJob.jobId, controller.signal);
        if (controller.signal.aborted) return;
        if (next?.jobId) {
          const finishedNow = next.status !== 'running';
          applyJobRef.current?.(next, { notifyCompletion: finishedNow });
          if (finishedNow) return;
        }
      } catch {
        // Keep polling across transient network hiccups.
      }
      if (!controller.signal.aborted) timer = setTimeout(poll, 1000);
    }
    timer = setTimeout(poll, 1000);
    return () => {
      controller.abort();
      clearTimeout(timer);
    };
  }, [allowed, artifact?.id, serverJob?.jobId, serverJob?.status]);

  function invalidate({ keepServerJob = false } = {}) {
    setOutputs({ vi: '', en: '' }); setTitles({ vi: '', en: '' }); setSources({ vi: null, en: null });
    setEvidenceByLanguage({ vi: [], en: [] }); setNarrationAudioByLanguage({ vi: null, en: null });
    setSpeechErrorsByLanguage({ vi: '', en: '' });
    setViQuizSources([]);
    setRequestedLanguages(['vi', 'en']);
    if (!keepServerJob) setServerJob(null);
    setError(''); setSubmittedLanguages([]); setProgress(''); setCurrentStep(1);
  }

  async function stopActiveJob() {
    if (serverJob?.jobId && serverJob.status === 'running' && artifact?.id) {
      try {
        const cancelled = await cancelStaffAiJob(artifact.id, serverJob.jobId);
        if (cancelled?.jobId) applyServerJobSnapshot(cancelled);
        else setBusy(false);
        showToast('Đã dừng tác vụ AI trên máy chủ.');
      } catch (e) {
        setError(e.message || 'Chưa dừng được tác vụ AI.');
      }
      return;
    }
    activeRequest.current?.abort();
  }

  async function clearServerDraft() {
    if (serverJob?.jobId && artifact?.id) {
      await dismissStaffAiJob(artifact.id, serverJob.jobId).catch(() => {});
    }
    invalidate();
  }

  function focusManualField(code) {
    setWorkspace('manual');
    setTimeout(() => {
      const el = document.getElementById(`manual-title-${code}`);
      el?.scrollIntoView({ behavior: 'smooth', block: 'center' });
      el?.focus({ preventScroll: true });
    }, 60);
  }

  function resetEvidence() {
    setEvidenceState({
      localFile: null,
      fileUrl: '',
      fileName: '',
      location: '',
      excerpt: '',
      fileError: '',
    });
    setSupplementError('');
    setSupplementSuccess('');
    supplementAttempt.current = {};
  }

  async function ensureEvidencePayload() {
    if (!artifact) return null;
    let fileUrl = evidenceState.fileUrl;
    let fileName = evidenceState.fileName;
    if (evidenceState.localFile) {
      const cached = evidenceUploadCache.current.get(evidenceState.localFile);
      if (cached?.fileUrl) {
        fileUrl = cached.fileUrl;
        fileName = cached.fileName || evidenceState.localFile.name;
      } else {
        const form = new FormData();
        form.append('file', evidenceState.localFile, evidenceState.localFile.name);
        form.append('title', evidenceState.localFile.name);
        form.append('mediaType', 'document');
        form.append('sortOrder', '0');
        const uploaded = await uploadMedia(`artifacts/${artifact.id}/media`, form);
        if (!uploaded?.fileUrl) {
          throw new Error('Đã tải tài liệu chứng minh nhưng máy chủ không trả về đường dẫn tệp.');
        }
        fileUrl = canonicalArtifactMediaUrl(uploaded, artifact.id, uploaded.fileUrl);
        fileName = uploaded.fileName || evidenceState.localFile.name;
        evidenceUploadCache.current.set(evidenceState.localFile, { id: uploaded.id, fileUrl, fileName });
        setEvidenceState(prev => (prev.localFile === evidenceState.localFile
          ? { ...prev, localFile: null, fileUrl, fileName, fileError: '' }
          : prev));
        savedDocuments.reload();
      }
    }
    return {
      evidenceFileUrl: fileUrl ? canonicalArtifactMediaUrl(null, artifact.id, fileUrl) : undefined,
      evidenceFileName: fileName || undefined,
      evidenceLocation: evidenceState.location.trim() || undefined,
      evidenceExcerpt: evidenceState.excerpt.trim() || undefined,
    };
  }

  function loadVersionToManual(code, version) {
    if (!version) return;
    const text = (version.narrationText || version.description || '').trim();
    setManualPrefills(prev => ({
      ...prev,
      [code]: {
        nonce: (prev[code]?.nonce || 0) + 1,
        title: version.title || '',
        text,
        existingAudioUrl: version.audioUrl || null,
        versionNo: version.versionNo,
      },
    }));
    if (version.evidenceFileUrl || version.evidenceLocation || version.evidenceExcerpt) {
      setEvidenceState({
        localFile: null,
        fileUrl: version.evidenceFileUrl || '',
        fileName: version.evidenceFileName || '',
        location: version.evidenceLocation || '',
        excerpt: version.evidenceExcerpt || '',
        fileError: '',
      });
    }
    showToast(
      version.audioUrl
        ? `Đã nạp phiên bản v${version.versionNo} (${code === 'en' ? 'Tiếng Anh' : 'Tiếng Việt'}) vào khung soạn thủ công.`
        : `Đã nạp phiên bản v${version.versionNo}. Hãy bấm “Tạo giọng đọc” để thêm audio trước khi gửi duyệt.`
    );
    focusManualField(code);
  }

  async function requestDraftWithRetry(options, signal, languageLabel) {
    let transientRetries = 0;
    let busyRetries = 0;
    while (true) {
      try {
        return await generateStaffDraft(artifact.id, options, signal);
      } catch (requestError) {
        if (signal.aborted) throw requestError;
        const retry = staffDraftRetry(requestError);
        const canRetry = retry === 'busy' ? busyRetries < 3 : retry === 'retry' && transientRetries < 2;
        if (!canRetry) throw requestError;
        if (retry === 'busy') {
          busyRetries++;
          setProgress(`Space đang bận khi tạo ${languageLabel}; thử lại sau ${busyRetries * 3}s…`);
        } else {
          transientRetries++;
          setProgress(`Kết nối tạo ${languageLabel} gặp lỗi tạm thời; thử lại lần ${transientRetries}/2…`);
        }
        await new Promise(resolve => {
          const timer = setTimeout(done, retry === 'busy' ? busyRetries * 3000 : transientRetries * 1000);
          function done() {
            clearTimeout(timer);
            signal.removeEventListener('abort', done);
            resolve();
          }
          signal.addEventListener('abort', done, { once: true });
        });
        if (signal.aborted) throw requestError;
      }
    }
  }

  async function generate(onlyLanguage = null, selectedVersion = null, force = false) {
    if (!artifact || busy || !allowed) return;
    if (mode === 'narration' && contentHistory.busy) {
      setError('Đang kiểm tra nội dung và audio đã có. Đợi kiểm tra xong rồi hãy tạo tiếp.');
      return;
    }
    const isSingleLanguage = onlyLanguage === 'vi' || onlyLanguage === 'en';
    const effectiveMode = isSingleLanguage ? 'narration' : mode;
    if (isSingleLanguage && mode !== 'narration') setMode('narration');
    if (isSingleLanguage) setActiveLanguage(onlyLanguage);
    const savedVersionFor = code => (isSingleLanguage && code === onlyLanguage && selectedVersion)
      ? selectedVersion
      : savedVersions[code];
    const languageNeedsWork = code => {
      const version = savedVersionFor(code);
      const draftText = outputs[code].trim();
      const text = draftText || narrationTextOf(version);
      const hasAudio = Boolean(
        narrationAudioByLanguage[code]
        || (version?.audioUrl && (!draftText || draftText === narrationTextOf(version)))
      );
      return !text || !hasAudio;
    };
    const resume = !isSingleLanguage && !force && canContinue;
    const quizSelectedLanguages = quizLanguageScope === 'both'
      ? DRAFT_LANGUAGES
      : DRAFT_LANGUAGES.filter(({ code }) => code === quizLanguageScope);
    const plannedLanguages = isSingleLanguage
      ? DRAFT_LANGUAGES.filter(({ code }) => code === onlyLanguage)
      : effectiveMode === 'narration'
        ? (force ? DRAFT_LANGUAGES : DRAFT_LANGUAGES.filter(({ code }) => languageNeedsWork(code)))
        : quizSelectedLanguages;
    const languagesToRun = effectiveMode === 'quiz'
      ? (resume ? targetDraftLanguages : quizSelectedLanguages)
      : (resume ? targetDraftLanguages : plannedLanguages);
    if (languagesToRun.length === 1) {
      setActiveLanguage(languagesToRun[0].code);
    }
    if (!languagesToRun.length) {
      showToast('Hiện vật đã có đủ nội dung và giọng đọc cả tiếng Việt lẫn tiếng Anh.');
      return;
    }
    const controller = new AbortController(); activeRequest.current = controller;
    const startingOutputs = resume ? outputs : { vi: '', en: '' };
    const startingTitles = resume ? titles : { vi: '', en: '' };
    const generatedOutputs = { ...startingOutputs };
    const generatedTitles = { ...startingTitles };
    const startingAudio = resume ? narrationAudioByLanguage : { vi: null, en: null };
    const startingQuizDrafts = resume ? currentQuizDraftsByLanguage : { vi: [], en: [] };
    let viSourcePool = resume ? [...viQuizSources] : [];
    const trimmedSource = sourceText.trim();
    // For quiz mode, the box is pre-populated from DB content; avoid duplicating published VI content
    // that the backend StaffAiSourceReader already loads automatically.
    let effectiveSourceText = trimmedSource;
    if (effectiveMode === 'quiz' && quizDbIsPublishedVi && quizDbText) {
      if (trimmedSource === quizDbText) {
        effectiveSourceText = '';
      } else if (trimmedSource.startsWith(quizDbText)) {
        effectiveSourceText = trimmedSource.slice(quizDbText.length).trim();
      }
    }
    // Use persistent server-side background job for quiz (and text-generation narration) so progress survives refresh/logout.
    const needsNarrationTextGen = effectiveMode === 'narration'
      && languagesToRun.some(({ code }) => force || (!startingOutputs[code].trim() && !narrationTextOf(savedVersionFor(code))));
    const shouldUseServerJob = effectiveMode === 'quiz' || needsNarrationTextGen;
    if (shouldUseServerJob) {
      setError('');
      setBusy(true);
      setCurrentStep(resume ? 3 : 1);
      setProgress(resume ? 'Đang nối tiếp tác vụ trên máy chủ…' : 'Đang gửi tác vụ lên máy chủ…');
      try {
        const existingViNarration = effectiveMode === 'narration' && !languagesToRun.some(({ code }) => code === 'vi')
          ? (outputs.vi.trim() || narrationTextOf(latestVi) || '').trim()
          : '';
        const existingViTitle = effectiveMode === 'narration' && !languagesToRun.some(({ code }) => code === 'vi')
          ? (outputs.vi.trim() ? titles.vi : (latestVi?.title || '')).trim()
          : '';
        const started = await startStaffAiJob(artifact.id, {
          mode: effectiveMode,
          languageScope: effectiveMode === 'quiz' ? quizLanguageScope : (languagesToRun.length === 1 ? languagesToRun[0].code : 'both'),
          count: effectiveMode === 'quiz' ? count : 1,
          difficulty,
          audience: 'general',
          tone: 'vivid',
          sourceText: effectiveSourceText,
          ...(existingViNarration && existingViNarration.length <= 3500
            ? {
                sourceNarration: existingViNarration,
                ...(existingViTitle && existingViTitle.length <= 200 ? { sourceTitle: existingViTitle } : {}),
              }
            : {}),
          resumeJobId: resume && serverJob?.jobId ? serverJob.jobId : null,
          requestedLanguages: languagesToRun.map(({ code }) => code),
          force,
        }, controller.signal);
        if (started?.jobId) {
          applyServerJobSnapshot(started, { switchWorkspace: true });
          return;
        }
      } catch (jobStartError) {
        if (controller.signal.aborted) { setBusy(false); return; }
        // Fallback smoothly to direct /ai/drafts when /draft-jobs is unavailable (404) or its job table is not bootstrapped yet (500).
        if (![404, 500].includes(jobStartError?.status)) {
          setBusy(false);
          setProgress('');
          setError(jobStartError.message || 'Không khởi chạy được tác vụ AI trên máy chủ.');
          return;
        }
      }
    }

    if (resume) {
      setError('');
      setProgress('');
    } else {
      invalidate();
      setRequestedLanguages(languagesToRun.map(({ code }) => code));
    }
    setBusy(true); setCurrentStep(resume ? 3 : 1);
    const failures = [];
    const speechFailures = [];
    const audioOnlyLanguages = [];
    try {
      for (const { code, label, shortLabel } of languagesToRun) {
        if (controller.signal.aborted) return;
        let drafts = [];
        if (effectiveMode === 'quiz') drafts = startingQuizDrafts[code];
        else if (startingOutputs[code].trim()) continue;
        if (effectiveMode === 'quiz' && drafts.length >= count) continue;

        try {
          setCurrentStep(2);
          if (effectiveMode === 'quiz') {
            setCurrentStep(3);
            const hasViInRun = languagesToRun.some(item => item.code === 'vi');
            const viDraftCount = code === 'en'
              ? Math.max(viSourcePool.length, startingQuizDrafts.vi.length)
              : drafts.length;
            if (code === 'en' && hasViInRun && viDraftCount === 0) {
              failures.push(`${shortLabel}: Chưa dịch được bộ câu hỏi tiếng Anh vì chưa tạo xong bộ tiếng Việt.`);
              continue;
            }
            const usedEnQuoteCounts = new Map();
            for (const q of (resume ? evidenceByLanguage.en : [])) {
              const key = (q || '').trim().toLowerCase();
              if (key) usedEnQuoteCounts.set(key, (usedEnQuoteCounts.get(key) || 0) + 1);
            }
            let round = 0;
            while (drafts.length < count && round < 3) {
              if (controller.signal.aborted) return;
              round++;
              const remainingCount = count - drafts.length;
              const batchCount = nextValidQuizCount(remainingCount);
              const sourceBatch = (() => {
                if (code !== 'en') return [];
                const remainingCounts = new Map(usedEnQuoteCounts);
                const picked = [];
                for (const item of viSourcePool) {
                  if (!item?.question || !Array.isArray(item.options) || !item.evidenceQuote) continue;
                  const key = item.evidenceQuote.trim().toLowerCase();
                  if ((remainingCounts.get(key) || 0) > 0) {
                    remainingCounts.set(key, remainingCounts.get(key) - 1);
                    continue;
                  }
                  picked.push(item);
                  if (picked.length >= batchCount) break;
                }
                return picked;
              })();
              if (code === 'en' && hasViInRun && sourceBatch.length === 0 && viDraftCount < count) break;
              setProgress(
                sourceBatch.length > 0
                  ? `Đang dịch ${label} từ ${sourceBatch.length} câu tiếng Việt (${drafts.length}/${count} đã có)…`
                  : `${resume || round > 1 ? 'Đang tạo tiếp' : 'Đang tạo'} ${label}: ${remainingCount} câu còn thiếu (${drafts.length}/${count} đã có)…`
              );
              const response = await requestDraftWithRetry({
                mode: effectiveMode,
                count: batchCount,
                languageCode: code,
                sourceText: effectiveSourceText,
                audience: 'general',
                tone: 'vivid',
                difficulty,
                excludeQuestions: drafts.map(draft => draft.question).slice(0, 5),
                ...(sourceBatch.length > 0 ? { sourceQuestions: sourceBatch } : {}),
              }, controller.signal, label);
              if (controller.signal.aborted) return;
              const received = batchCount > 1 ? (response.draft?.questions || []) : (response.draft ? [response.draft] : []);
              if (!received.length) break;
              drafts = [...drafts, ...received];
              if (code === 'vi') {
                viSourcePool = [...viSourcePool, ...received.map(({ question, options, correctIndex, explanation, evidenceQuote }) => ({
                  question, options, correctIndex, explanation: explanation || evidenceQuote || '', evidenceQuote: evidenceQuote || '',
                }))];
                setViQuizSources(viSourcePool);
              }
              const serializedDrafts = JSON.stringify(drafts.map(({ question, options, correctIndex, explanation }) => ({ question, options, correctIndex, explanation })), null, 2);
              const receivedQuotes = received.map(question => question.evidenceQuote).filter(Boolean);
              if (code === 'en') {
                receivedQuotes.forEach(q => {
                  const key = q.trim().toLowerCase();
                  usedEnQuoteCounts.set(key, (usedEnQuoteCounts.get(key) || 0) + 1);
                });
              }
              setOutputs(previous => ({ ...previous, [code]: serializedDrafts }));
              setTitles(previous => ({ ...previous, [code]: `Câu hỏi về ${artifact.name}` }));
              setSources(previous => ({ ...previous, [code]: response.source }));
              setEvidenceByLanguage(previous => ({ ...previous, [code]: [...previous[code], ...receivedQuotes] }));
              const hasInsufficientSource = Array.isArray(response.draft?.warnings)
                && response.draft.warnings.some(w => typeof w === 'string' && /chưa đủ đoạn tư liệu/i.test(w));
              if (received.length < batchCount && hasInsufficientSource) break;
            }
            if (drafts.length < count) failures.push(`${shortLabel}: mới có ${drafts.length}/${count} câu.`);
          } else {
            const existingVersion = savedVersionFor(code);
            const existingText = narrationTextOf(existingVersion);
            const initialText = startingOutputs[code].trim();
            const shouldReuseExisting = !initialText && Boolean(existingText) && !force;
            if (shouldReuseExisting) {
              generatedOutputs[code] = existingText;
              generatedTitles[code] = existingVersion.title || artifact.name;
              audioOnlyLanguages.push(shortLabel);
              setOutputs(previous => ({ ...previous, [code]: existingText }));
              setTitles(previous => ({ ...previous, [code]: existingVersion.title || artifact.name }));
              setSources(previous => ({ ...previous, [code]: { text: existingText } }));
              setEvidenceByLanguage(previous => ({ ...previous, [code]: [] }));
            }
            if ((!initialText && !shouldReuseExisting) || force) {
              setCurrentStep(3);
              const viNarrationSource = code === 'en'
                ? (generatedOutputs.vi || outputs.vi || narrationTextOf(latestVi) || '').trim()
                : '';
              const viTitleSource = code === 'en'
                ? (generatedTitles.vi || titles.vi || latestVi?.title || '').trim()
                : '';
              if (code === 'en' && !viNarrationSource && languagesToRun.some(item => item.code === 'vi')) {
                failures.push(`${shortLabel}: Chưa dịch được sang tiếng Anh vì chưa tạo xong bản tiếng Việt.`);
                continue;
              }
              setProgress(
                code === 'en' && viNarrationSource
                  ? 'Đang dịch sang tiếng Anh từ bản tiếng Việt…'
                  : `${resume ? 'Đang tạo tiếp' : 'Đang soạn'} bản ${label}…`
              );
              const response = await requestDraftWithRetry({
                mode: effectiveMode,
                languageCode: code,
                sourceText: effectiveSourceText,
                audience: 'general',
                tone: 'vivid',
                difficulty,
                excludeQuestions: [],
                ...(code === 'en' && viNarrationSource && viNarrationSource.length <= 3500
                  ? {
                      sourceNarration: viNarrationSource,
                      ...(viTitleSource && viTitleSource.length <= 200 ? { sourceTitle: viTitleSource } : {}),
                    }
                  : {}),
              }, controller.signal, label);
              if (controller.signal.aborted) return;
              const generatedText = response.draft.narrationText;
              const generatedTitle = response.draft.title || artifact.name;
              generatedOutputs[code] = generatedText;
              generatedTitles[code] = generatedTitle;
              setOutputs(previous => ({ ...previous, [code]: generatedText }));
              setTitles(previous => ({ ...previous, [code]: generatedTitle }));
              setSources(previous => ({ ...previous, [code]: response.source }));
              setEvidenceByLanguage(previous => ({ ...previous, [code]: response.draft.evidenceQuotes || [] }));
            }
          }
        } catch (languageError) {
          if (controller.signal.aborted) return;
          failures.push(`${shortLabel}: ${languageError.message}`);
        }
      }

      if (effectiveMode === 'narration') {
        setCurrentStep(3);
        const audioTargets = languagesToRun.filter(({ code }) => {
          const text = generatedOutputs[code]?.trim();
          if (!text || startingAudio[code]) return false;
          const existingVersion = savedVersionFor(code);
          return force || narrationTextOf(existingVersion) !== text || !existingVersion?.audioUrl;
        });
        if (audioTargets.length) {
          setProgress(
            audioTargets.length > 1
              ? 'Đang tạo giọng đọc tiếng Việt và tiếng Anh song song…'
              : `Đang tạo audio ${audioTargets[0].label}…`
          );
          await Promise.all(audioTargets.map(async ({ code, shortLabel }) => {
            if (controller.signal.aborted) return;
            const text = generatedOutputs[code].trim();
            try {
              const audioBlob = await createSpeechPreviewWithRetry(artifact.id, text, controller.signal, code);
              if (controller.signal.aborted) return;
              setNarrationAudioByLanguage(previous => ({ ...previous, [code]: audioBlob }));
              setSpeechErrorsByLanguage(previous => ({ ...previous, [code]: '' }));
            } catch (speechError) {
              if (controller.signal.aborted) return;
              speechFailures.push(`${shortLabel}: ${speechError.message}`);
              setSpeechErrorsByLanguage(previous => ({ ...previous, [code]: speechError.message || 'Chưa tạo được audio.' }));
            }
          }));
        }
      }

      setCurrentStep(4);
      if (failures.length) {
        const failureHeading = isSingleLanguage
          ? 'Chưa tạo được bản nháp.'
          : effectiveMode === 'quiz' && quizLanguageScope === 'vi'
            ? 'Chưa tạo đủ bộ câu hỏi Tiếng Việt.'
            : effectiveMode === 'quiz' && quizLanguageScope === 'en'
              ? 'Chưa tạo đủ bộ câu hỏi English.'
              : effectiveMode === 'quiz'
                ? 'Chưa tạo đủ bộ câu hỏi song ngữ.'
                : 'Chưa tạo đủ nội dung hai ngôn ngữ.';
        setError(`${failureHeading} ${failures.join(' ')} Nội dung đã tạo được giữ lại; bấm “Tạo tiếp” để thử phần còn thiếu.`);
      }
      else if (speechFailures.length) setError(`Đã có bản thuyết minh nhưng chưa tạo đủ audio. ${speechFailures.join(' ')} Hãy bấm “Tạo lại audio” ở bản bị lỗi hoặc nút tiếp tục để thử lại.`);
      else if (effectiveMode === 'quiz') {
        const doneLabel = languagesToRun.length === 1
          ? `${count} câu hỏi ${languagesToRun[0].label}`
          : `${count} câu hỏi tiếng Việt và ${count} câu hỏi English`;
        showToast(`Đã tạo ${doneLabel}. Hãy kiểm tra trước khi lưu.`);
      }
      else if (audioOnlyLanguages.length && !failures.length) showToast(`Đã dùng nội dung ${audioOnlyLanguages.join(', ')} đang có; chỉ tạo audio còn thiếu. Hãy kiểm tra trước khi gửi.`);
      else if (isSingleLanguage) showToast(`Đã xử lý phần còn thiếu của bản ${onlyLanguage === 'en' ? 'English' : 'tiếng Việt'}. Hãy kiểm tra trước khi gửi.`);
      else showToast('Đã xử lý các phần còn thiếu về nội dung và audio. Hãy kiểm tra từng bản trước khi gửi.');
    } catch (e) {
      if (!controller.signal.aborted) setError(e.message);
    } finally {
      if (activeRequest.current === controller) { setBusy(false); setProgress(''); activeRequest.current = null; }
    }
  }

  const hasEvidence = Boolean(
    evidenceState.localFile
    || evidenceState.fileUrl
    || evidenceState.location.trim()
    || evidenceState.excerpt.trim()
  );
  const missingAiEvidence = mode === 'narration' && !hasEvidence;

  function applyAiQuotesToEvidence() {
    const unique = [...new Set(evidence.map(q => (q || '').trim()).filter(Boolean))];
    if (!unique.length) return;
    setEvidenceState(prev => ({ ...prev, excerpt: unique.join('\n\n').slice(0, 10000) }));
    setError('');
  }

  async function submit() {
    const hasOutputToSubmit = mode === 'quiz' ? DRAFT_LANGUAGES.some(({ code }) => outputs[code].trim()) : Boolean(output.trim());
    if (!hasOutputToSubmit || !artifact || busy || saving || submitted || submitLock.current) return;
    if (contentWarnings.length) {
      setError(inappropriateContentWarning);
      return;
    }
    if (mode === 'quiz') {
      try {
        const drafts = DRAFT_LANGUAGES.flatMap(({ code }) => outputs[code].trim() ? parseQuestionDrafts(outputs[code], code) : []);
        onOpenQuestionBank?.({ artifactId: artifact.id, drafts });
      }
      catch (e) { setError(e.message); }
      return;
    }
    if (!hasEvidence) {
      setError('Nội dung do AI tạo bắt buộc phải đính kèm tệp tài liệu nguồn, vị trí tài liệu hoặc đoạn trích gốc ở mục Tài liệu chứng minh trước khi gửi kiểm duyệt.');
      return;
    }
    submitLock.current = true;
    setSaving(true); setError('');
    try {
      const resolvedEvidence = await ensureEvidencePayload();
      await sendNarration({ artifact, languageCode: activeLanguage, title, output, narrationAudio, evidence: resolvedEvidence, submissionAttempt, submitToCuration, isAiGenerated: true });
      setSubmittedLanguages(previous => [...new Set([...previous, activeLanguage])]);
      contentHistory.reload();
    } catch (e) {
      // Preserve uploads when the outcome is unknown; a saved version may reference them.
      setError(e.message || 'Không gửi được bản nháp.');
    } finally { submitLock.current = false; setSaving(false); }
  }

  const readyAiNarrationCodes = mode === 'narration'
    ? DRAFT_LANGUAGES.map(l => l.code).filter(code => titles[code].trim() && outputs[code].trim() && !submittedLanguages.includes(code))
    : [];

  async function submitBothAiNarrations() {
    if (mode !== 'narration' || !artifact || busy || saving || submitLock.current || readyAiNarrationCodes.length < 2) return;
    if (!hasEvidence) {
      setError('Nội dung do AI tạo bắt buộc phải đính kèm tệp tài liệu nguồn, vị trí tài liệu hoặc đoạn trích gốc ở mục Tài liệu chứng minh trước khi gửi kiểm duyệt.');
      return;
    }
    submitLock.current = true;
    setSaving(true);
    setError('');
    const succeeded = [];
    const failed = [];
    try {
      const sharedEvidence = await ensureEvidencePayload();
      for (const code of readyAiNarrationCodes) {
        try {
          await sendNarration({
            artifact,
            languageCode: code,
            title: titles[code],
            output: outputs[code],
            narrationAudio: narrationAudioByLanguage[code],
            evidence: sharedEvidence,
            submissionAttempt,
            submitToCuration,
            isAiGenerated: true,
          });
          succeeded.push(code);
          setSubmittedLanguages(previous => [...new Set([...previous, code])]);
        } catch (err) {
          failed.push(`${code === 'en' ? 'English' : 'Tiếng Việt'}: ${err.message || 'Không gửi được.'}`);
        }
      }
      if (succeeded.length > 0) contentHistory.reload();
      if (failed.length === 0 && succeeded.length > 0) {
        showToast('Đã gửi cả 2 bản thuyết minh (VI & EN) kèm audio sang Kiểm duyệt.');
      } else if (failed.length > 0) {
        setError(failed.join(' '));
      }
    } catch (evErr) {
      setError(evErr.message || 'Không tải lên được tệp tài liệu chứng minh.');
    } finally {
      submitLock.current = false;
      setSaving(false);
    }
  }

  async function submitSupplementalEvidence(targetCodes) {
    if (!artifact || busy || saving || supplementSaving || submitLock.current) return;
    if (!hasEvidence) {
      setSupplementError('Vui lòng tải lên tệp tài liệu nguồn, ghi vị trí hoặc nhập đoạn trích gốc trước khi gửi duyệt bổ sung.');
      return;
    }
    const targets = existingEvidenceTargets.filter(t => targetCodes.includes(t.code));
    if (!targets.length) return;
    submitLock.current = true;
    setSupplementSaving(true);
    setSupplementError('');
    setSupplementSuccess('');
    const succeeded = [];
    const failed = [];
    try {
      const resolvedEvidence = await ensureEvidencePayload();
      for (const target of targets) {
        const { code, shortLabel, version } = target;
        const existingDescription = (version.description || version.narrationText || '').trim();
        const existingNarration = (version.narrationText || version.description || '').trim();
        const versionTitle = (version.title || artifact.name || '').trim();
        const fingerprint = JSON.stringify([
          artifact.id,
          code,
          version.id,
          versionTitle,
          existingDescription,
          existingNarration,
          version.audioUrl || '',
          resolvedEvidence?.evidenceFileUrl || '',
          resolvedEvidence?.evidenceLocation || '',
          resolvedEvidence?.evidenceExcerpt || '',
        ]);
        if (supplementAttempt.current[code]?.fingerprint !== fingerprint) {
          supplementAttempt.current[code] = { fingerprint, id: crypto.randomUUID() };
        }
        const result = await submitToCuration({
          targetArtifactId: artifact.id,
          title: versionTitle,
          proposedContent: existingDescription,
          narrationText: existingNarration,
          audioUrl: version.audioUrl || undefined,
          evidenceFileUrl: resolvedEvidence?.evidenceFileUrl || undefined,
          evidenceFileName: resolvedEvidence?.evidenceFileName || undefined,
          evidenceLocation: resolvedEvidence?.evidenceLocation || undefined,
          evidenceExcerpt: resolvedEvidence?.evidenceExcerpt || undefined,
          languageCode: code,
          submissionId: supplementAttempt.current[code].id,
          isAiGenerated: Boolean(version.isAiGenerated),
        }, { notify: false, notifyError: false });
        if (result.success) {
          succeeded.push(`${shortLabel} (từ v${version.versionNo})`);
        } else {
          failed.push(`${shortLabel}: ${result.error || 'Không gửi được.'}`);
        }
      }
      if (succeeded.length > 0) {
        contentHistory.reload();
      }
      if (failed.length === 0 && succeeded.length > 0) {
        const msg = `Đã gửi duyệt bổ sung tài liệu nguồn cho ${succeeded.join(' & ')} (giữ nguyên nội dung và audio hiện có).`;
        setSupplementSuccess(msg);
        showToast(msg);
      } else if (failed.length > 0) {
        setSupplementError(
          succeeded.length > 0
            ? `Đã gửi thành công ${succeeded.join(' & ')}, nhưng gặp lỗi ở ${failed.join(' ')}`
            : failed.join(' ')
        );
      }
    } catch (evErr) {
      setSupplementError(evErr.message || 'Không tải lên được tệp tài liệu chứng minh.');
    } finally {
      submitLock.current = false;
      setSupplementSaving(false);
    }
  }

  if (!allowed) return <p role="alert">Chức năng tạo bản nháp dành cho Quản trị viên và Nhân viên bảo tàng.</p>;
  const studioLayout = allowed;
  const versionStatusText = version => {
    if (!version) return 'Chưa có';
    if (version.status === 'published') return 'Khách đang xem';
    if (version.status === 'pending_review') return 'Đang chờ Giám tuyển duyệt';
    if (version.status === 'rejected') return 'Bị trả lại, cần sửa';
    return 'Bản cũ';
  };
  const hasViText = Boolean(narrationTextOf(latestVi));
  const hasEnText = Boolean(narrationTextOf(latestEn));
  const viAudio = Boolean(latestVi?.audioUrl);
  const enAudio = Boolean(latestEn?.audioUrl);
  const evidenceCovered = existingEvidenceTargets.filter(t => t.hasEvidence || t.pendingWithEvidence);
  const evidenceMissingTargets = existingEvidenceTargets.filter(t => !t.hasEvidence && !t.pendingWithEvidence);
  const evidenceMissing = evidenceMissingTargets.length > 0;
  const checklist = [
    {
      key: 'vi', label: 'Lời giới thiệu tiếng Việt',
      state: hasViText ? (latestVi.status === 'rejected' ? 'warn' : 'ok') : 'missing',
      detail: versionStatusText(hasViText ? latestVi : null),
    },
    {
      key: 'en', label: 'Lời giới thiệu tiếng Anh',
      state: hasEnText ? (latestEn.status === 'rejected' ? 'warn' : 'ok') : 'missing',
      detail: versionStatusText(hasEnText ? latestEn : null),
    },
    {
      key: 'audio', label: 'Giọng đọc',
      state: viAudio && enAudio ? 'ok' : (viAudio || enAudio ? 'warn' : 'missing'),
      detail: `Tiếng Việt: ${viAudio ? 'có' : 'chưa có'} · Tiếng Anh: ${enAudio ? 'có' : 'chưa có'}`,
    },
    {
      key: 'evidence', label: 'Tài liệu nguồn',
      state: existingEvidenceTargets.length === 0 ? 'muted' : evidenceMissing ? (evidenceCovered.length ? 'warn' : 'missing') : 'ok',
      detail: existingEvidenceTargets.length === 0
        ? 'Sẽ đính kèm khi gửi nội dung'
        : evidenceMissing
          ? `Còn thiếu cho bản ${evidenceMissingTargets.map(t => (t.code === 'en' ? 'tiếng Anh' : 'tiếng Việt')).join(', ')}`
          : 'Đã đính kèm',
    },
  ];
  let nextTip = null;
  if (!contentHistory.busy && !contentHistory.error && artifact) {
    if (!hasViText) nextTip = { text: 'Hiện vật chưa có lời giới thiệu. Bạn có thể tự viết hoặc nhờ AI viết tiếng Việt rồi tự dịch tiếng Anh.', task: 'ai', action: 'Nhờ AI viết giúp' };
    else if (latestVi.status === 'rejected') nextTip = { text: 'Bản tiếng Việt bị Giám tuyển trả lại. Hãy xem lý do và sửa lại.', task: 'view', action: 'Xem lý do' };
    else if (!viAudio) nextTip = { text: 'Bản tiếng Việt chưa có giọng đọc. Mở nội dung đã có, bấm “Sửa bản này” rồi bấm “Tạo giọng đọc”.', task: 'view', action: 'Thêm giọng đọc' };
    else if (evidenceMissing) nextTip = { text: 'Nội dung chưa có tài liệu nguồn. Hãy gửi kèm tài liệu để Giám tuyển kiểm tra thông tin.', task: 'evidence', action: 'Gửi tài liệu nguồn' };
    else if (!hasEnText) nextTip = { text: 'Hiện vật đã có bản tiếng Việt nhưng chưa có bản tiếng Anh. Bạn có thể nhờ AI tự dịch sang tiếng Anh.', task: 'ai', action: 'Dịch sang tiếng Anh' };
    else if (latestEn.status === 'rejected') nextTip = { text: 'Bản tiếng Anh bị Giám tuyển trả lại. Hãy xem lý do và sửa lại.', task: 'view', action: 'Xem lý do' };
    else if (!enAudio) nextTip = { text: 'Bản tiếng Anh chưa có giọng đọc. Mở nội dung đã có để thêm giọng đọc.', task: 'view', action: 'Thêm giọng đọc' };
    else nextTip = { text: 'Hiện vật đã đầy đủ nội dung. Bạn có thể tạo thêm câu hỏi trắc nghiệm cho khách.', task: 'quiz', action: 'Tạo câu hỏi', done: true };
  }
  const activeTaskId = task === 'ai' ? (mode === 'quiz' ? 'quiz' : 'ai') : task;
  const aiRunning = busy || serverJob?.status === 'running';
  const aiBadge = targetMode => (mode !== targetMode ? null : aiRunning ? 'Đang làm…' : hasAnyOutput ? 'Có bản nháp' : null);
  const taskCards = [
    { id: 'manual', Icon: FileEdit, title: 'Tự viết lời giới thiệu', desc: 'Gõ hoặc sửa nội dung, nghe thử giọng đọc rồi gửi Giám tuyển duyệt.' },
    { id: 'ai', Icon: Sparkles, title: 'Nhờ AI viết giúp', desc: 'AI viết bản tiếng Việt rồi tự dịch sang tiếng Anh. Bạn đọc lại rồi gửi.', badge: aiBadge('narration') },
    { id: 'evidence', Icon: BookOpen, title: 'Gửi tài liệu nguồn', desc: 'Đính kèm sách, hồ sơ gốc để Giám tuyển kiểm tra thông tin.', badge: evidenceMissing ? 'Nên làm' : null, badgeTone: 'warn' },
    { id: 'quiz', Icon: HelpCircle, title: 'Tạo câu hỏi trắc nghiệm', desc: 'AI gợi ý câu hỏi để khách tham quan trả lời.', badge: aiBadge('quiz') },
    { id: 'view', Icon: History, title: 'Xem nội dung đã có', desc: 'Đọc lại, nghe giọng đọc và sửa các bản đã lưu.' },
  ];
  const taskGuides = {
    manual: { title: 'Tự viết lời giới thiệu', steps: ['Gõ tiêu đề và nội dung (tiếng Việt, tiếng Anh nếu có).', 'Bấm “Tạo giọng đọc” để nghe thử.', 'Bấm nút “Gửi …” để Giám tuyển duyệt.'] },
    ai: { title: 'Nhờ AI viết giúp', steps: ['Đính kèm tài liệu nguồn (bắt buộc với nội dung do AI viết).', 'Bấm nút tạo bên trái để AI viết tiếng Việt và tự dịch tiếng Anh.', 'Đọc lại hai bản, sửa nếu cần rồi bấm gửi cho Giám tuyển.'] },
    quiz: { title: 'Tạo câu hỏi trắc nghiệm', steps: ['Chọn số câu và độ khó.', 'Bấm nút “Nhờ AI tạo câu hỏi…” bên trái.', 'Kiểm tra rồi lưu vào Ngân hàng câu hỏi.'] },
    evidence: { title: 'Gửi tài liệu nguồn', steps: ['Chọn tệp tài liệu hoặc chép đoạn văn gốc.', 'Chọn bản tiếng Việt / tiếng Anh cần gửi kèm.', 'Bấm “Gửi tài liệu cho Giám tuyển”.'] },
    view: { title: 'Nội dung đã có', steps: ['Chọn phiên bản muốn xem và nghe lại giọng đọc.', 'Bấm “Sửa bản này” nếu cần chỉnh lại hoặc thêm giọng đọc.'] },
  };
  const guide = activeTaskId ? taskGuides[activeTaskId] : null;
  const showEvidencePanel = task === 'evidence' || task === 'manual' || (task === 'ai' && mode === 'narration');

  function openTask(id) {
    if (id === 'ai' || id === 'quiz') {
      const nextMode = id === 'quiz' ? 'quiz' : 'narration';
      if (mode !== nextMode && !busy && !saving) { setMode(nextMode); invalidate(); }
      setTask('ai');
    } else {
      setTask(id);
    }
    setTimeout(() => step3Ref.current?.scrollIntoView({ behavior: 'smooth', block: 'start' }), 60);
  }

  function backToTasks() {
    setTask(null);
    setTimeout(() => step2Ref.current?.scrollIntoView({ behavior: 'smooth', block: 'start' }), 60);
  }

  const statusIcon = state => (
    state === 'ok' ? <CheckCircle2 size={18} />
      : state === 'warn' ? <AlertTriangle size={18} />
        : state === 'missing' ? <X size={18} />
          : <Circle size={18} />
  );

  return <div className={studioLayout ? 'admin-studio studio-simple' : undefined}>
    {studioLayout && <small className="studio-eyebrow">NỘI DUNG &amp; TRẢI NGHIỆM</small>}
    <h1 style={{ fontFamily: 'var(--font-heading)', color: 'var(--color-burgundy-900)', fontSize: '1.75rem' }}>{!studioLayout && <Sparkles size={25} />} Xưởng nội dung AI</h1>
    <p>Viết lời giới thiệu và giọng đọc cho hiện vật. Mọi nội dung đều được Giám tuyển kiểm tra trước khi khách xem.</p>
    {currentRole === 'administrator' && <div className="studio-museum"><Landmark size={14} /><span>{currentMuseum?.name || 'Chọn bảo tàng'}</span><ChevronDown size={12} /><select id="studio-museum" aria-label="Bảo tàng" className="form-select" value={currentMuseum?.id || ''} disabled={busy || saving || supplementSaving} onChange={e => setSelectedMuseumId(Number(e.target.value))}>{museums.map(m => <option key={m.id} value={m.id}>{m.name}</option>)}</select></div>}
    {!available.length ? <div className="card business-card">Bảo tàng chưa có hiện vật đã lưu. Hãy tạo hiện vật và bổ sung tư liệu trước.</div> : <>
        {/* BƯỚC 1: CHỌN HIỆN VẬT & XEM TÌNH TRẠNG */}
        <section className="card business-card studio-step-card" aria-labelledby="studio-step1-title">
          <div className="studio-step-head">
            <span className="studio-step-num" aria-hidden="true">1</span>
            <div className="studio-step-heading">
              <h2 id="studio-step1-title">Chọn hiện vật</h2>
              <p>Chọn hiện vật bạn muốn làm nội dung. Bên dưới sẽ cho biết hiện vật đã có gì và còn thiếu gì.</p>
            </div>
          </div>
          <div className="studio-pick">
            <div className="studio-pick-thumb">
              {(artifact?.image || artifact?.imageUrl)
                ? <ArtifactThumbnail src={artifact.image || artifact.imageUrl} alt={`Ảnh ${artifact.name}`} style={{ width: '100%', height: '100%', objectFit: 'cover' }} />
                : <Landmark size={30} />}
            </div>
            <div className="studio-pick-main">
              <label className="form-label" htmlFor="studio-artifact">Hiện vật</label>
              <select id="studio-artifact" className="form-select" value={artifactId} disabled={busy || saving || supplementSaving} onChange={e => { setArtifactId(e.target.value); setSourceOverride({ key: '', value: '' }); setManualPrefills({ vi: null, en: null }); resetEvidence(); invalidate(); }}>{available.map(a => <option key={a.id} value={a.id}>{a.name}</option>)}</select>
              {artifact?.code && <small className="studio-pick-code">Mã hiện vật: {artifact.code}</small>}
            </div>
          </div>

          <div className="studio-status">
            <h3 className="studio-status-title">Hiện vật này đã có gì?</h3>
            {contentHistory.busy ? (
              <p role="status" className="studio-status-loading"><Loader2 size={16} className="spin-animation" /> Đang kiểm tra nội dung của hiện vật…</p>
            ) : contentHistory.error ? (
              <p role="alert" className="studio-manual-error">{contentHistory.error}</p>
            ) : (
              <ul className="studio-status-list">
                {checklist.map(item => (
                  <li key={item.key} className={`studio-status-item is-${item.state}`}>
                    <span className="studio-status-icon" aria-hidden="true">{statusIcon(item.state)}</span>
                    <span className="studio-status-text">
                      <strong>{item.label}</strong>
                      <small>{item.detail}</small>
                    </span>
                  </li>
                ))}
              </ul>
            )}
          </div>

          {nextTip && (
            <div className={`studio-tip ${nextTip.done ? 'is-done' : ''}`}>
              <span className="studio-tip-icon" aria-hidden="true"><Lightbulb size={20} /></span>
              <p><strong>Gợi ý việc nên làm: </strong>{nextTip.text}</p>
              <button type="button" className="btn btn-primary" onClick={() => openTask(nextTip.task)}>
                {nextTip.action} <ArrowRight size={16} />
              </button>
            </div>
          )}
        </section>

        {/* BƯỚC 2: CHỌN VIỆC CẦN LÀM */}
        <section ref={step2Ref} className="card business-card studio-step-card" aria-labelledby="studio-step2-title">
          <div className="studio-step-head">
            <span className="studio-step-num" aria-hidden="true">2</span>
            <div className="studio-step-heading">
              <h2 id="studio-step2-title">Bạn muốn làm gì?</h2>
              <p>Bấm vào một ô bên dưới. Mỗi lần chỉ làm một việc cho đơn giản.</p>
            </div>
          </div>
          <div className="studio-task-grid" role="group" aria-label="Chọn việc cần làm">
            {taskCards.map(card => {
              const Icon = card.Icon;
              const active = activeTaskId === card.id;
              return (
                <button
                  key={card.id}
                  type="button"
                  className={`studio-task-card ${active ? 'is-active' : ''}`}
                  aria-pressed={active}
                  onClick={() => openTask(card.id)}
                >
                  <span className="studio-task-icon" aria-hidden="true"><Icon size={22} /></span>
                  <span className="studio-task-body">
                    <strong>{card.title}</strong>
                    <span>{card.desc}</span>
                  </span>
                  {card.badge && <span className={`studio-task-badge ${card.badgeTone === 'warn' ? 'is-warn' : ''}`}>{card.badge}</span>}
                </button>
              );
            })}
          </div>
        </section>

        {/* BƯỚC 3: LÀM VIỆC ĐÃ CHỌN */}
        {guide ? (
          <section ref={step3Ref} className="card business-card studio-step-card studio-step3" aria-labelledby="studio-step3-title">
            <div className="studio-step-head">
              <span className="studio-step-num" aria-hidden="true">3</span>
              <div className="studio-step-heading">
                <h2 id="studio-step3-title">{guide.title}</h2>
                <p>Làm lần lượt theo các bước sau:</p>
              </div>
              <button type="button" className="btn btn-secondary studio-step-back" onClick={backToTasks}>
                <ArrowLeft size={16} /> Chọn việc khác
              </button>
            </div>
            <ol className="studio-howto">
              {guide.steps.map((stepText, index) => <li key={index}>{stepText}</li>)}
            </ol>
          </section>
        ) : (
          <div className="studio-step3-empty">
            <span className="studio-step-num is-muted" aria-hidden="true">3</span>
            <p>Hãy chọn một việc ở <strong>Bước 2</strong> để bắt đầu.</p>
          </div>
        )}

        {(task === 'view' || task === 'manual') && (
          <ExistingArtifactContent
            key={`existing:${artifactId}:${task}`}
            artifact={artifact}
            versions={contentHistory.data}
            loading={contentHistory.busy}
            error={contentHistory.error}
            busy={busy || saving || supplementSaving}
            defaultCollapsed={task === 'manual'}
            title={task === 'manual' ? 'Lấy bản đã lưu ra sửa (không bắt buộc)' : 'Nội dung đã lưu của hiện vật'}
            onReload={contentHistory.reload}
            onLoadToManual={loadVersionToManual}
            onFocusManual={focusManualField}
          />
        )}
        {showEvidencePanel && (
          <EvidenceAttachmentPanel
            key={`evidence:${artifactId}:${activeTaskId}`}
            value={evidenceState}
            savedDocuments={savedDocuments.data}
            aiQuotes={evidence}
            existingTargets={task === 'evidence' ? existingEvidenceTargets : []}
            standalone={task === 'evidence'}
            disabled={busy || saving || supplementSaving}
            required={task === 'ai' && mode === 'narration'}
            defaultCollapsed={task === 'manual'}
            supplementBusy={supplementSaving}
            supplementError={supplementError}
            supplementSuccess={supplementSuccess}
            onChange={next => {
              setEvidenceState(next);
              setSupplementError('');
              setSupplementSuccess('');
            }}
            onApplyTextToAiSource={task === 'ai' ? (txt => {
              setSourceOverride({ key: sourceKey, value: txt });
              showToast('Đã đưa nội dung tệp TXT vào ô thông tin cho AI.');
            }) : undefined}
            onSubmitSupplemental={submitSupplementalEvidence}
          />
        )}
    <section className="card business-card studio-workspace" hidden={task !== 'manual' && task !== 'ai'}>
      <div className="studio-panel" hidden={task !== 'manual'}>
        <ManualNarrationWorkspace
          key={artifactId}
          artifact={artifact}
          prefills={manualPrefills}
          resolveEvidence={ensureEvidencePayload}
          submitToCuration={submitToCuration}
          onSubmitted={contentHistory.reload}
          showToast={showToast}
        />
      </div>

      <div className="studio-panel" hidden={task !== 'ai'}>
      <div className="studio-ai-layout">
        <div className="studio-ai-config">
          <div className="studio-ai-config-head">
            <h3 className="studio-ai-config-title">{mode === 'quiz' ? 'Thiết lập câu hỏi' : 'Thông tin cho AI'}</h3>
          </div>
        {mode === 'quiz' && <>
          <div className="form-group">
            <label className="form-label" htmlFor="studio-quiz-lang">Ngôn ngữ câu hỏi</label>
            <select
              id="studio-quiz-lang"
              className="form-select"
              value={quizLanguageScope}
              disabled={busy || saving}
              onChange={e => {
                const next = e.target.value;
                setQuizLanguageScope(next);
                if (next === 'vi' || next === 'en') setActiveLanguage(next);
                invalidate();
              }}
            >
              <option value="both">Cả tiếng Việt và tiếng Anh</option>
              <option value="vi">Chỉ tiếng Việt (nhanh hơn)</option>
              <option value="en">Chỉ tiếng Anh</option>
            </select>
          </div>
          <div className="form-group"><label className="form-label" htmlFor="studio-count">Số câu hỏi mỗi ngôn ngữ</label><select id="studio-count" className="form-select" value={count} disabled={busy || saving} onChange={e => { setCount(Number(e.target.value)); invalidate(); }}><option value={1}>1 câu hỏi</option><option value={3}>3 câu hỏi</option><option value={5}>5 câu hỏi</option></select><small>Nếu AI tạo thiếu câu, hệ thống vẫn giữ các câu đã có để bạn bấm tạo tiếp.</small></div>
          <div className="form-group"><label className="form-label" htmlFor="studio-difficulty">Độ khó</label><select id="studio-difficulty" className="form-select" value={difficulty} disabled={busy || saving} onChange={e => { setDifficulty(e.target.value); invalidate(); }}><option value="easy">Dễ</option><option value="medium">Trung bình</option><option value="hard">Khó</option></select></div>
        </>}
        <div className="form-group">
          <div className="studio-field-head">
            <label className="form-label" htmlFor="studio-source">
              {mode === 'quiz' ? 'Nội dung dùng để tạo câu hỏi' : 'Thông tin bổ sung cho AI (nếu có)'}
            </label>
            {mode === 'quiz' && isSourceCustomized && quizDbText && sourceText !== quizDbText && (
              <button
                type="button"
                className="studio-link-btn"
                disabled={busy || saving}
                onClick={() => { setSourceOverride({ key: '', value: '' }); invalidate(); }}
              >
                Lấy lại nội dung gốc
              </button>
            )}
          </div>
          {mode === 'quiz' && (
            <div className="studio-db-source-bar">
              {contentHistory.busy ? (
                <span className="studio-chip studio-chip-muted">Đang lấy nội dung hiện vật đang lưu…</span>
              ) : quizDbVersion && quizDbText ? (
                <span className="studio-chip studio-chip-ok">
                  <CheckCircle2 size={13} /> Đã lấy sẵn từ {quizDbVersion.languageCode === 'en' ? 'bản tiếng Anh' : 'bản tiếng Việt'} (Bản {quizDbVersion.versionNo})
                </span>
              ) : (
                <span className="studio-chip studio-chip-warn">
                  Hiện vật chưa có lời giới thiệu — hãy dán thông tin vào ô bên dưới
                </span>
              )}
            </div>
          )}
          <textarea
            id="studio-source"
            className="form-input"
            aria-describedby="studio-source-limit studio-source-help"
            rows={mode === 'quiz' ? 5 : (studioLayout ? 4 : 6)}
            maxLength={6000}
            disabled={busy || saving}
            value={sourceText}
            onChange={e => { setSourceOverride({ key: sourceKey, value: e.target.value }); invalidate(); }}
            placeholder={mode === 'quiz'
              ? 'Nội dung hiện vật sẽ tự hiện ở đây. Bạn có thể gõ thêm thông tin nếu muốn…'
              : 'Dán hoặc gõ thông tin từ bảng giới thiệu, sách bảo tàng về hiện vật…'}
          />
          <small id="studio-source-limit">{sourceText.length.toLocaleString('vi-VN')}/6.000 ký tự</small>
          <small id="studio-source-help">
            {mode === 'quiz'
              ? 'Hệ thống tự lấy lời giới thiệu hiện có của hiện vật. Bạn có thể giữ nguyên hoặc viết thêm rồi bấm nút tạo câu hỏi.'
              : 'Hệ thống sẽ kết hợp thông tin này với bản tiếng Việt đang có (nếu có) để viết đúng sự thật nhất.'}
          </small>
        </div>
        <div className="studio-ai-actions">
          {(() => {
            const hasCustomNarrationSource = mode === 'narration' && Boolean(sourceText.trim());
            const onlyEnMissing = mode === 'narration' && !canContinue && !hasCustomNarrationSource
              && missingNarrationLanguages.length === 1 && missingNarrationLanguages[0].code === 'en';
            const forceNarrationRewrite = mode === 'narration' && !canContinue && (hasCustomNarrationSource || missingNarrationLanguages.length === 0);
            const narrationButtonLabel = canContinue
              ? 'Làm tiếp phần còn thiếu'
              : onlyEnMissing
                ? (!hasEnText ? 'Dịch sang tiếng Anh' : 'Tạo giọng đọc tiếng Anh')
                : forceNarrationRewrite && (hasAnyOutput || (hasViText && hasEnText))
                  ? 'Viết lại (Việt + dịch Anh)'
                  : 'Nhờ AI viết (Việt + dịch Anh)';
            const busyButtonLabel = progress.includes('audio')
              ? 'Đang tạo giọng đọc…'
              : progress.includes('dịch')
                ? 'Đang dịch tiếng Anh…'
                : canContinue
                  ? 'Đang làm phần còn thiếu…'
                  : 'AI đang viết…';
            return (
              <>
                <button
                  className="btn btn-gold"
                  disabled={busy || saving || !artifact || (mode === 'narration' && contentHistory.busy)}
                  onClick={() => generate(null, null, forceNarrationRewrite)}
                >
                  {busy ? <Loader2 size={16} className="spin-animation" /> : <Sparkles size={16} />}
                  {busy
                    ? busyButtonLabel
                    : mode === 'quiz'
                      ? (canContinue ? `Tạo tiếp ${incompleteLanguages.map(({ code, shortLabel }) => `${shortLabel} (${count - currentQuizDraftsByLanguage[code].length} câu)`).join(' + ')}` : hasAnyOutput ? 'Tạo lại câu hỏi bằng AI' : quizLanguageScope === 'both' ? 'Nhờ AI tạo câu hỏi (Việt + Anh)' : quizLanguageScope === 'vi' ? 'Nhờ AI tạo câu hỏi tiếng Việt' : 'Nhờ AI tạo câu hỏi tiếng Anh')
                      : narrationButtonLabel}
                </button>
                {onlyEnMissing && !busy && (
                  <button
                    type="button"
                    className="btn btn-secondary"
                    disabled={saving || !artifact || contentHistory.busy}
                    onClick={() => generate(null, null, true)}
                  >
                    <Sparkles size={15} /> Viết lại cả hai bản (Việt + Anh)
                  </button>
                )}
              </>
            );
          })()}
          {busy && (
            <button
              type="button"
              className="btn btn-secondary"
              style={{ color: 'var(--color-burgundy-800, #6B2E2E)', borderColor: '#e2d7c9' }}
              onClick={stopActiveJob}
            >
              <X size={15} style={{ marginRight: 4 }} /> Dừng lại
            </button>
          )}
        </div>
        {busy && <p role="status" style={{ fontSize: '0.9rem', color: 'var(--color-burgundy-900)', marginTop: 8 }}>{progress}</p>}
        </div>
        <div className="studio-ai-result">
        {error && <p role="alert" className="studio-manual-error">{error}</p>}
        {!busy && !hasAnyOutput && !error && (
          <div className="studio-ai-empty">
            <span className="studio-ai-empty-icon" aria-hidden="true"><Sparkles size={26} /></span>
            <strong>{mode === 'quiz' ? 'Câu hỏi AI tạo sẽ hiện ở đây' : 'Nội dung AI viết sẽ hiện ở đây'}</strong>
            <p>
              {mode === 'quiz'
                ? 'Chọn số câu hỏi ở bên trái rồi bấm nút tạo câu hỏi. Sau đó bạn kiểm tra lại và lưu vào Ngân hàng câu hỏi.'
                : 'Bấm nút tạo ở bên trái để AI viết giúp. Sau đó bạn đọc lại, sửa chữ nếu cần rồi gửi cho Giám tuyển duyệt.'}
            </p>
          </div>
        )}
        {!busy && serverJob && hasAnyOutput && (
          <div className="studio-job-banner">
            <span>
              <strong>Bản nháp đã tự lưu lại</strong>
              {serverJob.updatedAt ? ` · lúc ${new Date(serverJob.updatedAt).toLocaleTimeString('vi-VN', { hour: '2-digit', minute: '2-digit' })}` : ''}
            </span>
            <button type="button" className="studio-link-btn" onClick={clearServerDraft}>
              Xóa bản nháp này
            </button>
          </div>
        )}
        {!busy && hasAnyOutput && (mode === 'narration' || quizLanguageScope === 'both' || (outputs.vi.trim() && outputs.en.trim())) && <div className="business-actions studio-language-options" role="group" aria-label="Chọn bản ngôn ngữ để xem và chỉnh sửa">
          {DRAFT_LANGUAGES.map(({ code, label }) => {
            const ready = mode === 'quiz' ? currentQuizDraftsByLanguage[code].length > 0 : Boolean(outputs[code].trim());
            const sent = submittedLanguages.includes(code);
            const audioReady = Boolean(narrationAudioByLanguage[code]);
            const statusText = `${ready ? mode === 'quiz' ? `${currentQuizDraftsByLanguage[code].length}/${count} câu` : `Đã viết xong${audioReady ? ' · Có giọng đọc' : ' · Chưa có giọng đọc'}` : 'Chưa tạo'}${sent ? ' · Đã gửi' : ''}`;
            return <button key={code} type="button" className={`btn ${activeLanguage === code ? 'btn-primary' : 'btn-secondary'}`} aria-pressed={activeLanguage === code} onClick={() => setActiveLanguage(code)}>
              <span>{code === 'en' ? 'Tiếng Anh' : label}</span><small>{statusText}</small>
            </button>;
          })}
        </div>}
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
                    {serverJob?.jobId ? ' · Chạy nền trên máy chủ (có thể đóng trang / đăng xuất rồi quay lại)' : ''}
                  </span>
                </div>
              </div>
              <button
                type="button"
                className="btn btn-secondary"
                style={{ fontSize: '0.78rem', padding: '5px 10px', color: '#b91c1c', borderColor: '#fca5a5' }}
                onClick={stopActiveJob}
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
        ) : !hasAnyOutput ? null : !output && mode === 'quiz' ? (
          <p>Chọn hiện vật, kiểm tra tư liệu rồi bấm “Sinh nội dung song ngữ bằng AI”. AI sẽ tạo bộ câu hỏi tiếng Việt và English để bạn kiểm tra.</p>
        ) : (
          <>
            {!output && <p>Bản {activeLanguage === 'vi' ? 'Tiếng Việt' : 'Tiếng Anh'} chưa được tạo. Bấm nút tạo tiếp để tạo hoặc tiếp tục tạo song ngữ.</p>}
            {mode === 'narration' && <div className="form-group"><label className="form-label" htmlFor="studio-title">Tiêu đề bản nháp · {activeLanguage === 'vi' ? 'Tiếng Việt' : 'Tiếng Anh'}</label><input id="studio-title" className="form-input" maxLength={200} value={title} disabled={busy || saving} onChange={e => { setTitles(previous => ({ ...previous, [activeLanguage]: e.target.value })); setSubmittedLanguages(previous => previous.filter(code => code !== activeLanguage)); }} /></div>}
            <label className="form-label" htmlFor="studio-output">Nội dung bản nháp · {activeLanguage === 'vi' ? 'Tiếng Việt' : 'Tiếng Anh'}</label><textarea id="studio-output" className="form-input" rows={studioLayout ? 7 : 17} value={output} disabled={busy || saving} onChange={e => { setOutputs(previous => ({ ...previous, [activeLanguage]: e.target.value })); setNarrationAudioByLanguage(previous => ({ ...previous, [activeLanguage]: null })); setSubmittedLanguages(previous => previous.filter(code => code !== activeLanguage)); }} style={{ fontFamily: mode === 'quiz' ? 'monospace' : 'inherit', lineHeight: 1.65 }} />
            {contentWarnings.length > 0 && <div role="alert" style={{ marginTop: 10, padding: '10px 12px', borderRadius: 8, border: '1px solid #F0B44D', background: '#FFF8E8', color: '#7A3E00', fontSize: '.84rem' }}><strong>Phát hiện nội dung cần chỉnh sửa:</strong><ul style={{ margin: '6px 0 0', paddingLeft: 20 }}>{contentWarnings.map(warning => <li key={warning}>{warning}</li>)}</ul><div style={{ marginTop: 6 }}>{inappropriateContentWarning}</div></div>}
            <p className="studio-warning">{studioLayout && <ShieldCheck size={17} />} Lưu ý: AI có thể viết sai chi tiết lịch sử. Hãy đọc kiểm tra lại tên, niên đại và chất liệu trước khi gửi.</p>
            {missingAiEvidence && (
              <div role="alert" style={{ marginTop: 10, padding: '12px 14px', borderRadius: 10, border: '1px solid #FCA5A5', background: '#FEF2F2', color: '#991B1B', fontSize: '.9rem', lineHeight: 1.5, display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 10, flexWrap: 'wrap' }}>
                <span>
                  <strong>Cần đính kèm tài liệu nguồn</strong> — hãy chọn tệp tài liệu, ghi số trang hoặc dán đoạn văn gốc ở khung phía trên rồi mới gửi cho Giám tuyển được.
                </span>
                {evidence.length > 0 && (
                  <button
                    type="button"
                    className="btn btn-secondary btn-sm"
                    disabled={busy || saving}
                    onClick={applyAiQuotesToEvidence}
                  >
                    Lấy đoạn trích AI tìm được ({evidence.length})
                  </button>
                )}
              </div>
            )}
            {mode === 'narration' && DRAFT_LANGUAGES.map(({ code }) => <div key={`preview-${code}`} hidden={activeLanguage !== code}><NarrationPreview key={`${artifactId}:${code}:${outputs[code]}`} languageCode={code} artifactId={artifact.id} text={outputs[code]} audioBlob={narrationAudioByLanguage[code]} externalError={speechErrorsByLanguage[code]} disabled={busy || saving} active={activeLanguage === code} onAudioGenerated={blob => { setNarrationAudioByLanguage(previous => ({ ...previous, [code]: blob })); setSpeechErrorsByLanguage(previous => ({ ...previous, [code]: '' })); }} /></div>)}
            {(!studioLayout || source?.text || evidence.length > 0) && <details><summary>Xem nguồn thông tin AI đã dùng</summary>{source?.contentVersionId && <p>Lấy từ bản đang hiển thị · Bản {source.versionNo}</p>}<p style={{ whiteSpace: 'pre-wrap' }}>{source?.text}</p>{[...new Set(evidence)].map((q, i) => <blockquote key={i}>{q}</blockquote>)}</details>}
            <div className="business-actions" style={{ marginTop: 16 }}>
              <button className="btn btn-secondary" disabled={!output.trim()} onClick={() => navigator.clipboard?.writeText(output)}><Copy size={16} />Sao chép chữ</button>
              <button className={`btn ${mode === 'narration' && readyAiNarrationCodes.length === 2 ? 'btn-secondary' : 'btn-primary'}`} disabled={busy || saving || submitted || (mode === 'narration' && (!output.trim() || !title.trim() || missingAiEvidence)) || (mode === 'quiz' && (!hasAnyOutput || contentWarnings.length > 0))} onClick={submit}><Send size={16} />{submitted ? `Đã gửi bản ${activeLanguage === 'vi' ? 'tiếng Việt' : 'tiếng Anh'}` : saving ? 'Đang gửi…' : mode === 'quiz' ? `Xem & lưu ${DRAFT_LANGUAGES.reduce((sum, { code }) => sum + currentQuizDraftsByLanguage[code].length, 0)} câu hỏi` : `Gửi bản ${activeLanguage === 'vi' ? 'tiếng Việt' : 'tiếng Anh'} cho Giám tuyển`}</button>
              {mode === 'narration' && readyAiNarrationCodes.length === 2 && (
                <button type="button" className="btn btn-primary" disabled={busy || saving || missingAiEvidence} onClick={submitBothAiNarrations}>
                  {saving ? <Loader2 size={16} className="spin-animation" /> : <Send size={16} />}
                  {saving ? 'Đang gửi cả 2 bản…' : 'Gửi cả tiếng Việt & tiếng Anh cho Giám tuyển'}
                </button>
              )}
            </div>
          </>
        )}
        </div>
      </div>
      </div>
    </section></>}
  </div>;
}

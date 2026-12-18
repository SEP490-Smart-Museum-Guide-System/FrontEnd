import React, { useEffect, useState } from 'react';
import {
  Volume2,
  VolumeX,
  History,
  FileEdit,
  Sparkles,
  RefreshCw,
  CheckCircle2,
  AlertTriangle,
  Clock,
  ChevronDown,
  ChevronUp,
  Paperclip
} from 'lucide-react';
import { mediaApi } from '../../services/mediaApi';

const LANGUAGES = [
  { code: 'vi', shortLabel: 'VI', label: 'Tiếng Việt' },
  { code: 'en', shortLabel: 'EN', label: 'Tiếng Anh (English)' },
];

const STATUS_META = {
  published: { label: 'Khách đang xem', tone: 'ok' },
  pending_review: { label: 'Chờ Giám tuyển duyệt', tone: 'warn' },
  rejected: { label: 'Bị trả lại', tone: 'danger' },
  archived: { label: 'Bản cũ', tone: 'muted' },
};

function formatDateTime(value) {
  if (!value) return '';
  const ts = Date.parse(value);
  if (!Number.isFinite(ts)) return '';
  return new Date(ts).toLocaleString('vi-VN', {
    day: '2-digit',
    month: '2-digit',
    year: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
  });
}

function getApiMediaPath(audioUrl) {
  if (!audioUrl) return null;
  try {
    const parsed = new URL(audioUrl, window.location.origin);
    const match = parsed.pathname.match(/^\/api\/artifacts\/(\d+)\/media\/(\d+)\/file$/);
    return match ? `artifacts/${match[1]}/media/${match[2]}/file` : null;
  } catch {
    return null;
  }
}

function StoredAudioPlayer({ audioUrl, languageLabel }) {
  const apiPath = getApiMediaPath(audioUrl);
  const [resolvedUrl, setResolvedUrl] = useState(() => (apiPath ? '' : audioUrl));
  const [loadError, setLoadError] = useState('');

  useEffect(() => {
    if (!apiPath) return undefined;
    let objectUrl = '';
    const controller = new AbortController();
    mediaApi(apiPath, { blob: true, signal: controller.signal })
      .then(blob => {
        if (!blob.type.startsWith('audio/')) throw new Error('Tệp audio không hợp lệ.');
        objectUrl = URL.createObjectURL(blob);
        setResolvedUrl(objectUrl);
      })
      .catch(() => {
        if (!controller.signal.aborted) {
          setLoadError('Không tải được file audio đã lưu.');
        }
      });
    return () => {
      controller.abort();
      if (objectUrl) URL.revokeObjectURL(objectUrl);
    };
  }, [apiPath]);

  return (
    <div className="studio-existing-audio">
      <div className="studio-existing-audio-head">
        <Volume2 size={15} />
        <span>Nghe lại giọng đọc ({languageLabel})</span>
      </div>
      {resolvedUrl ? (
        <audio
          aria-label={`Audio hiện có ${languageLabel}`}
          controls
          controlsList="nodownload"
          preload="metadata"
          src={resolvedUrl}
          style={{ width: '100%', height: 34 }}
        />
      ) : (
        <p role={loadError ? 'alert' : 'status'} className="studio-existing-audio-note">
          {loadError || 'Đang tải audio đã lưu…'}
        </p>
      )}
    </div>
  );
}

function hasVersionEvidence(version) {
  return Boolean(version && (version.evidenceFileUrl || version.evidenceLocation || version.evidenceExcerpt));
}

function pickDefaultVersion(versions) {
  return (
    versions.find(v => v.isCurrent && v.status === 'published')
    || versions.find(v => v.status === 'published')
    || versions.find(v => v.isCurrent)
    || versions[0]
    || null
  );
}

export default function ExistingArtifactContent({
  artifact,
  versions = [],
  loading = false,
  error = '',
  busy = false,
  defaultCollapsed = false,
  title = 'Nội dung đã lưu của hiện vật',
  onReload,
  onLoadToManual,
  onFocusManual,
  onGenerateEnglish,
}) {
  const [selectedIds, setSelectedIds] = useState({});
  const [collapsed, setCollapsed] = useState(defaultCollapsed);

  const byLanguage = Object.fromEntries(
    LANGUAGES.map(({ code }) => {
      const list = versions
        .filter(row => (row.languageCode || '').toLowerCase() === code)
        .sort((a, b) => b.versionNo - a.versionNo);
      return [code, list];
    })
  );

  const primaryVi = pickDefaultVersion(byLanguage.vi);
  const primaryEn = pickDefaultVersion(byLanguage.en);

  const gaps = [];
  if (!primaryVi) gaps.push('Chưa có tiếng Việt');
  else if (!primaryVi.audioUrl) gaps.push('Thiếu giọng đọc tiếng Việt');
  if (!primaryEn) gaps.push('Chưa có tiếng Anh');
  else if (!primaryEn.audioUrl) gaps.push('Thiếu giọng đọc tiếng Anh');

  const viNeedsEvidence = Boolean(
    primaryVi && !hasVersionEvidence(primaryVi) && !byLanguage.vi.some(v => v.status === 'pending_review' && hasVersionEvidence(v))
  );
  const enNeedsEvidence = Boolean(
    primaryEn && !hasVersionEvidence(primaryEn) && !byLanguage.en.some(v => v.status === 'pending_review' && hasVersionEvidence(v))
  );
  const missingEvidenceLangs = [viNeedsEvidence ? 'Tiếng Việt' : null, enNeedsEvidence ? 'Tiếng Anh' : null].filter(Boolean);

  return (
    <section className="card business-card studio-existing-card" aria-label="Nội dung và giọng đọc hiện có của hiện vật">
      <div className="studio-existing-header">
        <div className="studio-existing-title-wrap">
          <div className="studio-existing-title-row">
            <History size={19} color="var(--color-burgundy-900)" />
            <h2>{title}</h2>
            {!loading && !error && (
              <>
                {gaps.length === 0 ? (
                  <span className="studio-chip studio-chip-ok">
                    <CheckCircle2 size={13} /> Đủ chữ &amp; giọng đọc
                  </span>
                ) : (
                  gaps.map(gap => (
                    <span key={gap} className="studio-chip studio-chip-warn">
                      <AlertTriangle size={13} /> {gap}
                    </span>
                  ))
                )}
                {missingEvidenceLangs.length > 0 && (
                  <span
                    className="studio-chip studio-chip-warn"
                    title="Nội dung hiện có chưa đính kèm tài liệu nguồn. Hãy chọn mục Gửi tài liệu nguồn ở Bước 2 để bổ sung."
                  >
                    <AlertTriangle size={13} /> Thiếu tài liệu nguồn ({missingEvidenceLangs.join(', ')})
                  </span>
                )}
              </>
            )}
          </div>
          <p className="studio-existing-subtitle">
            Xem lại và nghe thử nội dung của <strong>{artifact?.name}</strong>. Bấm <strong>Sửa bản này</strong> nếu muốn chỉnh lại chữ hoặc thêm giọng đọc.
          </p>
        </div>
        <div className="studio-existing-header-actions">
          <button
            type="button"
            className="btn btn-secondary btn-sm"
            disabled={loading}
            onClick={onReload}
            title="Cập nhật lại danh sách"
          >
            <RefreshCw size={14} className={loading ? 'spin-animation' : ''} /> Tải lại
          </button>
          <button
            type="button"
            className="btn btn-secondary btn-sm"
            aria-expanded={!collapsed}
            onClick={() => setCollapsed(v => !v)}
          >
            {collapsed ? <ChevronDown size={14} /> : <ChevronUp size={14} />}
            {collapsed ? 'Mở xem' : 'Ẩn bớt'}
          </button>
        </div>
      </div>

      {!collapsed && (
        <>
          {error && <p role="alert" className="business-error" style={{ marginTop: 12 }}>{error}</p>}
          {loading ? (
            <p role="status" className="studio-existing-loading">Đang tải lịch sử nội dung và audio của hiện vật…</p>
          ) : (
            <div className="studio-existing-grid">
              {LANGUAGES.map(({ code, shortLabel, label }) => {
                const list = byLanguage[code];
                const defaultVersion = pickDefaultVersion(list);
                const selectedVersion = list.find(v => v.id === selectedIds[code]) || defaultVersion;
                const statusMeta = selectedVersion
                  ? (STATUS_META[selectedVersion.status] || { label: selectedVersion.status || 'Chưa rõ', tone: 'muted' })
                  : null;
                const hasAudio = Boolean(selectedVersion?.audioUrl);
                const bodyText = (selectedVersion?.narrationText || selectedVersion?.description || '').trim();

                return (
                  <article key={code} className="studio-existing-col" aria-label={`Nội dung hiện có ${label}`}>
                    <div className="studio-existing-col-head">
                      <div className="studio-existing-lang">
                        <span className="studio-lang-badge">{shortLabel}</span>
                        <strong>{label}</strong>
                      </div>
                      <div className="studio-existing-badges">
                        {statusMeta ? (
                          <span className={`studio-chip studio-chip-${statusMeta.tone}`}>
                            {statusMeta.label} · Bản {selectedVersion.versionNo}
                          </span>
                        ) : (
                          <span className="studio-chip studio-chip-danger">Chưa có</span>
                        )}
                        {selectedVersion && (
                          hasAudio ? (
                            <span className="studio-chip studio-chip-ok">
                              <Volume2 size={12} /> Có giọng đọc
                            </span>
                          ) : (
                            <span className="studio-chip studio-chip-warn">
                              <VolumeX size={12} /> Chưa có giọng đọc
                            </span>
                          )
                        )}
                        {selectedVersion && (
                          hasVersionEvidence(selectedVersion) ? (
                            <span
                              className="studio-chip studio-chip-ok"
                              title={[selectedVersion.evidenceFileName, selectedVersion.evidenceLocation].filter(Boolean).join(' · ') || 'Đã đính kèm tài liệu nguồn'}
                            >
                              <Paperclip size={12} /> Có tài liệu nguồn
                            </span>
                          ) : (
                            <span
                              className="studio-chip studio-chip-warn"
                              title="Bản này chưa có tài liệu nguồn. Chọn “Gửi tài liệu nguồn” ở Bước 2 để bổ sung."
                            >
                              <AlertTriangle size={12} /> Chưa có tài liệu nguồn
                            </span>
                          )
                        )}
                      </div>
                    </div>

                    {selectedVersion ? (
                      <>
                        {list.length > 1 && (
                          <label className="studio-version-picker">
                            <span>Chọn phiên bản ({list.length})</span>
                            <select
                              className="form-select"
                              aria-label={`Chọn phiên bản ${label}`}
                              value={selectedVersion.id}
                              onChange={e => setSelectedIds(prev => ({ ...prev, [code]: Number(e.target.value) }))}
                            >
                              {list.map(row => {
                                const meta = STATUS_META[row.status]?.label || row.status || 'Chưa rõ';
                                const audioTag = row.audioUrl ? 'Có giọng đọc' : 'Chưa có giọng đọc';
                                return (
                                  <option key={row.id} value={row.id}>
                                    Bản {row.versionNo} · {meta} · {audioTag}
                                  </option>
                                );
                              })}
                            </select>
                          </label>
                        )}

                        <div className="studio-existing-preview">
                          <div className="studio-existing-preview-title">
                            <span>{selectedVersion.title}</span>
                            {selectedVersion.createdAt && (
                              <small>
                                <Clock size={11} /> {formatDateTime(selectedVersion.createdAt)}
                              </small>
                            )}
                          </div>
                          <p className="studio-existing-preview-body">
                            {bodyText || '(Chưa có nội dung văn bản)'}
                          </p>
                          {selectedVersion.status === 'rejected' && selectedVersion.reviewNote && (
                            <p className="studio-existing-reject-note">
                              <strong>Lý do từ chối:</strong> {selectedVersion.reviewNote}
                            </p>
                          )}
                        </div>

                        {hasAudio ? (
                          <StoredAudioPlayer
                            key={selectedVersion.audioUrl}
                            audioUrl={selectedVersion.audioUrl}
                            languageLabel={label}
                          />
                        ) : (
                          <div className="studio-missing-audio-callout">
                            <VolumeX size={15} />
                            <span>
                              Bản này chưa có giọng đọc. Hãy bấm <strong>Sửa &amp; thêm giọng đọc</strong> bên dưới.
                            </span>
                          </div>
                        )}

                        <div className="studio-existing-actions">
                          <button
                            type="button"
                            className={`btn ${hasAudio ? 'btn-secondary' : 'btn-primary'} btn-sm`}
                            disabled={busy}
                            onClick={() => onLoadToManual?.(code, selectedVersion)}
                          >
                            <FileEdit size={14} />
                            {hasAudio ? 'Sửa bản này' : 'Sửa & thêm giọng đọc'}
                          </button>
                          {code === 'en' && typeof onGenerateEnglish === 'function' && (
                            <button
                              type="button"
                              className="btn btn-secondary btn-sm"
                              disabled={busy || loading}
                              onClick={() => onGenerateEnglish(selectedVersion, hasAudio)}
                            >
                              <Sparkles size={14} /> {hasAudio
                                ? 'Nhờ AI dịch lại tiếng Anh'
                                : bodyText ? 'Nhờ AI tạo giọng đọc tiếng Anh' : 'Nhờ AI viết bản tiếng Anh'}
                            </button>
                          )}
                        </div>
                      </>
                    ) : (
                      <div className="studio-existing-empty">
                        <p>
                          {code === 'en'
                            ? 'Hiện vật này chưa có bản tiếng Anh. Bạn có thể tự viết lời giới thiệu tiếng Anh ở khung soạn thảo.'
                            : 'Hiện vật này chưa có lời giới thiệu tiếng Việt.'}
                        </p>
                        <div className="studio-existing-actions">
                          {code === 'en' && typeof onGenerateEnglish === 'function' && (
                            <button
                              type="button"
                              className="btn btn-gold btn-sm"
                              disabled={busy || loading}
                              onClick={() => onGenerateEnglish(null, false)}
                            >
                              <Sparkles size={14} /> Nhờ AI viết bản tiếng Anh
                            </button>
                          )}
                          <button
                            type="button"
                            className="btn btn-secondary btn-sm"
                            disabled={busy}
                            onClick={() => onFocusManual?.(code)}
                          >
                            <FileEdit size={14} /> {code === 'en' ? 'Tự viết tiếng Anh' : 'Tự viết tiếng Việt'}
                          </button>
                        </div>
                      </div>
                    )}
                  </article>
                );
              })}
            </div>
          )}
        </>
      )}
    </section>
  );
}

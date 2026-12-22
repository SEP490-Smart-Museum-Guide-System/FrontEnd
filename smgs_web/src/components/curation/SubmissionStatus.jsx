import React, { useEffect, useMemo, useState } from 'react';
import { createPortal } from 'react-dom';
import {
  AlertCircle,
  BookOpen,
  CheckCircle2,
  ChevronDown,
  ChevronUp,
  Clock3,
  Compass,
  Eye,
  FileEdit,
  History,
  Landmark,
  Languages,
  MessageSquareText,
  Search,
  Send,
  Sparkles,
  Volume2,
  X,
} from 'lucide-react';
import { useApp, formatCurationDate } from '../../context/AppContext';
import { mediaApi } from '../../services/mediaApi';
import ArtifactThumbnail from '../artifacts/ArtifactThumbnail';
import EvidenceViewer from '../common/EvidenceViewer';
import {
  buildSubmissionGroups,
  filterSubmissions,
  getSubmissionStatusMeta,
  itemBodyText,
  itemHasEvidence,
  languageDisplay,
  resolveSubmissionStatusKey,
  summarizeSubmissionCounts,
} from '../../utils/submissionStatusView';
import './curation.css';

function StatusPill({ item }) {
  const meta = getSubmissionStatusMeta(item);
  const Icon = meta.tone === 'pending'
    ? Clock3
    : meta.tone === 'rejected'
      ? AlertCircle
      : meta.tone === 'published' || meta.tone === 'scheduled'
        ? CheckCircle2
        : History;
  return (
    <span className={`ss-status ss-status-${meta.tone}`}>
      <Icon size={13} aria-hidden="true" />
      {meta.label}
    </span>
  );
}

function SubmissionDetailModal({ item, group, onClose, onOpenStudio, onOpenTours }) {
  const rawAudioUrl = item?.audioUrl || '';
  const [audioState, setAudioState] = useState({ key: '', url: '', error: '' });

  const audioInfo = useMemo(() => {
    if (!rawAudioUrl) return { directUrl: '', apiPath: '', invalid: false };
    try {
      const parsed = new URL(rawAudioUrl, window.location.origin);
      const match = parsed.pathname.match(/^\/api\/artifacts\/(\d+)\/media\/(\d+)\/file$/);
      if (match) return { directUrl: '', apiPath: `artifacts/${match[1]}/media/${match[2]}/file`, invalid: false };
      return { directUrl: rawAudioUrl, apiPath: '', invalid: false };
    } catch {
      return { directUrl: '', apiPath: '', invalid: true };
    }
  }, [rawAudioUrl]);

  useEffect(() => {
    if (!audioInfo.apiPath) return undefined;
    let objectUrl = '';
    const controller = new AbortController();
    mediaApi(audioInfo.apiPath, { blob: true, signal: controller.signal })
      .then(blob => {
        if (!blob.type.startsWith('audio/')) throw new Error('invalid');
        objectUrl = URL.createObjectURL(blob);
        setAudioState({ key: rawAudioUrl, url: objectUrl, error: '' });
      })
      .catch(() => {
        if (!controller.signal.aborted) {
          setAudioState({ key: rawAudioUrl, url: '', error: 'Không tải được tệp giọng đọc của phiên bản này.' });
        }
      });
    return () => {
      controller.abort();
      if (objectUrl) URL.revokeObjectURL(objectUrl);
    };
  }, [audioInfo.apiPath, rawAudioUrl]);

  const audioObjectUrl = audioInfo.directUrl || (audioState.key === rawAudioUrl ? audioState.url : '');
  const audioError = audioInfo.invalid
    ? 'Đường dẫn tệp giọng đọc không hợp lệ.'
    : (audioState.key === rawAudioUrl ? audioState.error : '');

  useEffect(() => {
    if (!item) return undefined;
    const onKeyDown = e => { if (e.key === 'Escape') onClose(); };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [item, onClose]);

  if (!item) return null;
  const isTour = item.type === 'new_tour';
  const lang = languageDisplay(item.languageCode);
  const bodyText = itemBodyText(item);
  const feedbackText = String(item.feedback || item.reviewNote || '').trim();
  const withdrawText = String(item.withdrawReason || '').trim();
  const statusKey = resolveSubmissionStatusKey(item);
  const hasEvidence = itemHasEvidence(item);

  return createPortal(
    <div
      className="modal-overlay"
      role="dialog"
      aria-modal="true"
      aria-labelledby="ss-detail-title"
      onClick={e => { if (e.target === e.currentTarget) onClose(); }}
    >
      <div className="modal-content ss-modal">
        <div className="ss-modal-head">
          <div className="ss-modal-title-wrap">
            <div className="ss-modal-chips">
              {isTour ? (
                <span className="ss-lang-chip ss-lang-tour"><Compass size={12} /> Tuyến tham quan</span>
              ) : (
                <span className={`ss-lang-chip ss-lang-${lang.code}`}><Languages size={12} /> {lang.label}</span>
              )}
              {item.versionNo ? <span className="ss-ver-chip">Bản {item.versionNo}</span> : null}
              <StatusPill item={item} />
            </div>
            <h2 id="ss-detail-title">{item.title || group?.name || 'Chi tiết bản đệ trình'}</h2>
            <p className="ss-modal-sub">
              {isTour
                ? `${(item.items || []).length} trạm dừng · ${item.estimatedMinutes || 0} phút`
                : `Hiện vật: ${group?.name || item.targetArtifactName || 'Chưa rõ'}`}
              {' · '}Gửi lúc {formatCurationDate(item.submittedDate)}
            </p>
          </div>
          <button type="button" className="ss-modal-close" onClick={onClose} aria-label="Đóng cửa sổ">
            <X size={18} />
          </button>
        </div>

        <div className="ss-modal-body">
          {feedbackText && (
            <div className={`ss-feedback-box ${statusKey === 'rejected' ? 'is-rejected' : 'is-approved'}`}>
              <div className="ss-feedback-head">
                <MessageSquareText size={15} />
                <strong>{statusKey === 'rejected' ? 'Yêu cầu chỉnh sửa từ Giám tuyển' : 'Phản hồi từ Giám tuyển'}</strong>
                {item.reviewedAt && <span>{formatCurationDate(item.reviewedAt)}</span>}
              </div>
              <p>{feedbackText}</p>
            </div>
          )}

          {withdrawText && (
            <div className="ss-feedback-box is-rejected">
              <div className="ss-feedback-head">
                <AlertCircle size={15} />
                <strong>Lý do thu hồi</strong>
              </div>
              <p>{withdrawText}</p>
            </div>
          )}

          <div className="ss-modal-section">
            <h3>{isTour ? 'Mô tả tuyến tham quan' : 'Nội dung lời giới thiệu đã gửi'}</h3>
            {bodyText ? (
              <div className="ss-prose-box">{bodyText}</div>
            ) : (
              <p className="ss-muted-note">Phiên bản này không có văn bản mô tả chi tiết.</p>
            )}
          </div>

          {!isTour && (
            <div className="ss-modal-section">
              <h3>Giọng đọc thuyết minh</h3>
              {audioObjectUrl ? (
                <audio controls src={audioObjectUrl} className="ss-audio-player" />
              ) : item.audioUrl ? (
                <p className="ss-muted-note">{audioError || 'Đang tải giọng đọc…'}</p>
              ) : (
                <p className="ss-muted-note">Phiên bản này chưa đính kèm tệp giọng đọc.</p>
              )}
            </div>
          )}

          {!isTour && (
            <div className="ss-modal-section">
              <EvidenceViewer
                fileUrl={item.evidenceFileUrl || ''}
                fileName={item.evidenceFileName || ''}
                location={item.evidenceLocation || ''}
                excerpt={item.evidenceExcerpt || ''}
                showMissingWarning={!hasEvidence}
                title="Tài liệu nguồn đối chiếu"
              />
            </div>
          )}
        </div>

        <div className="ss-modal-foot">
          <button type="button" className="btn btn-secondary" onClick={onClose}>Đóng</button>
          {isTour ? (
            <button type="button" className="btn btn-primary" onClick={() => { onClose(); onOpenTours(); }}>
              <Compass size={15} /> Mở quản lý tuyến
            </button>
          ) : group?.artifact ? (
            <button type="button" className="btn btn-primary" onClick={() => { onClose(); onOpenStudio(group.artifact); }}>
              <FileEdit size={15} /> {statusKey === 'rejected' ? 'Sửa và gửi duyệt lại' : 'Mở trong Xưởng nội dung'}
            </button>
          ) : null}
        </div>
      </div>
    </div>,
    document.body
  );
}

export default function SubmissionStatus({ onOpenAIStudio }) {
  const {
    curationQueue,
    artifacts,
    currentMuseum,
    setActiveTab,
    pendingNotificationTarget,
    setPendingNotificationTarget,
  } = useApp();

  const [statusFilter, setStatusFilter] = useState('all');
  const [categoryFilter, setCategoryFilter] = useState('all'); // 'all' | 'artifact' | 'tour'
  const [languageFilter, setLanguageFilter] = useState('all'); // 'all' | 'vi' | 'en'
  const [searchTerm, setSearchTerm] = useState('');
  const [expandedGroups, setExpandedGroups] = useState({});
  const [detailState, setDetailState] = useState(null); // { item, group }

  const museumId = currentMuseum?.id ?? null;

  const museumArtifacts = useMemo(
    () => artifacts.filter(a => String(a.museumId) === String(museumId)),
    [artifacts, museumId]
  );

  const museumSubmissions = useMemo(() => {
    const artifactIds = new Set(museumArtifacts.map(a => String(a.id)));
    return curationQueue.filter(item => {
      if (item.museumId && museumId) {
        return String(item.museumId) === String(museumId);
      }
      if (item.targetArtifactId) {
        return artifactIds.has(String(item.targetArtifactId));
      }
      return false;
    });
  }, [curationQueue, museumArtifacts, museumId]);

  const counts = useMemo(() => summarizeSubmissionCounts(museumSubmissions), [museumSubmissions]);

  const filteredItems = useMemo(
    () => filterSubmissions(museumSubmissions, { statusFilter, categoryFilter, languageFilter, searchTerm }),
    [museumSubmissions, statusFilter, categoryFilter, languageFilter, searchTerm]
  );

  const groups = useMemo(
    () => buildSubmissionGroups(filteredItems, museumArtifacts),
    [filteredItems, museumArtifacts]
  );

  const highlightedId = pendingNotificationTarget?.referenceId
    ? String(pendingNotificationTarget.referenceId)
    : null;

  const matchesHighlight = item => Boolean(
    highlightedId
    && (String(item.backendId) === highlightedId
      || String(item.id) === highlightedId
      || String(item.id) === `tour_version_${highlightedId}`)
  );

  function openStudioForArtifact(artifact) {
    if (typeof onOpenAIStudio === 'function' && artifact) {
      onOpenAIStudio(artifact, 'narration');
      return;
    }
    setActiveTab('ai_studio');
  }

  function renderVersionSlot(item, group, { compact = false } = {}) {
    const isTour = item.type === 'new_tour';
    const lang = languageDisplay(item.languageCode);
    const statusKey = resolveSubmissionStatusKey(item);
    const bodyText = itemBodyText(item);
    const feedbackText = String(item.feedback || item.reviewNote || '').trim();
    const hasAudio = Boolean(item.audioUrl);
    const hasEvidence = itemHasEvidence(item);
    const isHighlighted = matchesHighlight(item);

    return (
      <div
        key={item.id}
        className={`ss-slot ${compact ? 'is-compact' : ''} is-tone-${getSubmissionStatusMeta(item).tone} ${isHighlighted ? 'is-highlighted' : ''}`}
        onClick={() => {
          if (isHighlighted && setPendingNotificationTarget) setPendingNotificationTarget(null);
        }}
      >
        <div className="ss-slot-top">
          <div className="ss-slot-badges">
            {isTour ? (
              <span className="ss-lang-chip ss-lang-tour"><Compass size={12} /> Tuyến tham quan</span>
            ) : (
              <span className={`ss-lang-chip ss-lang-${lang.code}`}>
                <Languages size={12} /> {lang.label}
              </span>
            )}
            {item.versionNo ? <span className="ss-ver-chip">Bản {item.versionNo}</span> : null}
          </div>
          <StatusPill item={item} />
        </div>

        <div className="ss-slot-title">{item.title || group.name}</div>

        {!compact && bodyText && (
          <p className="ss-slot-excerpt">{bodyText}</p>
        )}

        <div className="ss-slot-meta">
          <span><Clock3 size={12} /> {formatCurationDate(item.submittedDate)}</span>
          {isTour ? (
            <span>{(item.items || []).length} trạm · {item.estimatedMinutes || 0} phút</span>
          ) : (
            <>
              <span className={`ss-meta-tag ${item.isAiGenerated ? 'is-ai' : ''}`}>
                {item.isAiGenerated ? <Sparkles size={11} /> : <FileEdit size={11} />}
                {item.isAiGenerated ? 'AI hỗ trợ' : 'Tự viết'}
              </span>
              <span className={`ss-meta-tag ${hasAudio ? 'is-ok' : ''}`}>
                <Volume2 size={11} /> {hasAudio ? 'Có giọng đọc' : 'Chưa có audio'}
              </span>
              <span className={`ss-meta-tag ${hasEvidence ? 'is-ok' : 'is-warn'}`}>
                <BookOpen size={11} /> {hasEvidence ? 'Có tài liệu nguồn' : 'Chưa có nguồn'}
              </span>
            </>
          )}
        </div>

        {feedbackText && (
          <div className={`ss-slot-feedback ${statusKey === 'rejected' ? 'is-rejected' : ''}`}>
            <MessageSquareText size={13} aria-hidden="true" />
            <span>
              <strong>{statusKey === 'rejected' ? 'Giám tuyển yêu cầu sửa: ' : 'Phản hồi Giám tuyển: '}</strong>
              {feedbackText}
            </span>
          </div>
        )}

        <div className="ss-slot-actions">
          <button
            type="button"
            className="ss-btn-link"
            onClick={() => setDetailState({ item, group })}
          >
            <Eye size={14} /> Xem chi tiết
          </button>
          {!isTour && group.artifact && (statusKey === 'rejected' || !hasEvidence || !hasAudio) && (
            <button
              type="button"
              className={`ss-btn-link ${statusKey === 'rejected' ? 'is-emphasis' : ''}`}
              onClick={() => openStudioForArtifact(group.artifact)}
            >
              <FileEdit size={14} /> {statusKey === 'rejected' ? 'Sửa & gửi lại' : 'Bổ sung trong Xưởng'}
            </button>
          )}
          {isTour && (
            <button type="button" className="ss-btn-link" onClick={() => setActiveTab('tours')}>
              <Compass size={14} /> Quản lý tuyến
            </button>
          )}
        </div>
      </div>
    );
  }

  return (
    <div className="ss-page">
      <section className="role-dashboard-hero ss-hero">
        <div className="ss-hero-top">
          <div>
            <div className="role-dashboard-eyebrow">THEO DÕI KIỂM DUYỆT NỘI DUNG</div>
            <h1>Đệ trình &amp; phản hồi Giám tuyển</h1>
            <p>
              Xem nhanh bản tiếng Việt và tiếng Anh đã gửi của từng hiện vật, biết rõ bản nào đang chờ duyệt,
              bản nào cần chỉnh sửa theo góp ý Giám tuyển.
            </p>
          </div>
          <div className="ss-hero-cta">
            <button type="button" className="btn btn-primary" onClick={() => setActiveTab('ai_studio')}>
              <Sparkles size={16} /> Mở Xưởng nội dung AI
            </button>
          </div>
        </div>
      </section>

      <div className="ss-kpis" role="tablist" aria-label="Lọc theo trạng thái duyệt">
        {[
          { id: 'pending_review', label: 'Đang chờ duyệt', count: counts.pending_review, tone: 'warn', hint: 'Chờ Giám tuyển kiểm tra' },
          { id: 'needs_action', label: 'Cần chỉnh sửa', count: counts.needs_action, tone: 'bad', hint: 'Bị từ chối hoặc yêu cầu sửa' },
          { id: 'published', label: 'Đã xuất bản', count: counts.published, tone: 'ok', hint: 'Đang hiển thị cho khách' },
          { id: 'all', label: 'Tất cả bản đã gửi', count: counts.all, tone: 'total', hint: `${counts.artifacts} hiện vật · ${counts.tours} tuyến` },
        ].map(kpi => (
          <button
            key={kpi.id}
            type="button"
            role="tab"
            aria-selected={statusFilter === kpi.id}
            className={`ss-kpi ss-kpi-${kpi.tone} ${statusFilter === kpi.id ? 'is-active' : ''}`}
            onClick={() => setStatusFilter(kpi.id)}
          >
            <div className="ss-kpi-row">
              <strong>{kpi.count}</strong>
              <span className="ss-kpi-label">{kpi.label}</span>
            </div>
            <small>{kpi.hint}</small>
          </button>
        ))}
      </div>

      <section className="card ss-panel">
        <div className="ss-toolbar">
          <div className="ss-toolbar-head">
            <div className="ss-toolbar-title">
              <Send size={18} color="var(--color-burgundy-700)" />
              <h2>Nội dung đã đệ trình</h2>
              <span className="ss-count-pill">
                {groups.length} {categoryFilter === 'artifact' ? 'hiện vật' : categoryFilter === 'tour' ? 'tuyến' : 'hiện vật & tuyến'} · {filteredItems.length} phiên bản
              </span>
            </div>
            <span className="ss-museum-note">{currentMuseum?.name || currentMuseum?.shortName}</span>
          </div>

          <div className="ss-filters">
            <div className="ss-search">
              <Search size={15} aria-hidden="true" />
              <input
                type="search"
                value={searchTerm}
                onChange={e => setSearchTerm(e.target.value)}
                placeholder="Tìm theo tên hiện vật, tiêu đề hoặc phản hồi Giám tuyển…"
                aria-label="Tìm nội dung đã đệ trình"
              />
            </div>

            <div className="ss-chip-group" role="group" aria-label="Lọc theo loại nội dung">
              {[
                { id: 'all', label: 'Tất cả' },
                { id: 'artifact', label: `Hiện vật (${counts.artifacts})` },
                ...(counts.tours > 0 ? [{ id: 'tour', label: `Tuyến (${counts.tours})` }] : []),
              ].map(opt => (
                <button
                  key={opt.id}
                  type="button"
                  className={`ss-filter-chip ${categoryFilter === opt.id ? 'is-active' : ''}`}
                  onClick={() => setCategoryFilter(opt.id)}
                >
                  {opt.label}
                </button>
              ))}
            </div>

            {categoryFilter !== 'tour' && (
              <div className="ss-chip-group" role="group" aria-label="Lọc theo ngôn ngữ">
                {[
                  { id: 'all', label: 'Mọi ngôn ngữ' },
                  { id: 'vi', label: 'Tiếng Việt' },
                  { id: 'en', label: 'Tiếng Anh' },
                ].map(opt => (
                  <button
                    key={opt.id}
                    type="button"
                    className={`ss-filter-chip ${languageFilter === opt.id ? 'is-active' : ''}`}
                    onClick={() => setLanguageFilter(opt.id)}
                  >
                    {opt.label}
                  </button>
                ))}
              </div>
            )}
          </div>
        </div>

        <div className="ss-group-list">
          {groups.length > 0 ? groups.map(group => {
            const autoExpandForHighlight = Boolean(highlightedId && group.olderItems.some(matchesHighlight));
            const isExpanded = expandedGroups[group.groupKey] ?? autoExpandForHighlight;
            const isArtifact = group.kind === 'artifact';
            return (
              <article key={group.groupKey} className="ss-group-card">
                <header className="ss-group-head">
                  <div className="ss-group-identity">
                    <div className="ss-group-thumb">
                      {isArtifact && group.image ? (
                        <ArtifactThumbnail src={group.image} alt={group.name} style={{ width: '100%', height: '100%', objectFit: 'cover' }} />
                      ) : isArtifact ? (
                        <Landmark size={20} />
                      ) : (
                        <Compass size={20} />
                      )}
                    </div>
                    <div className="ss-group-heading">
                      <div className="ss-group-title-row">
                        <h3>{group.name}</h3>
                        {group.code && <span className="ss-code-pill">{group.code}</span>}
                        {group.pendingCount > 0 && (
                          <span className="ss-summary-pill is-warn">{group.pendingCount} bản chờ duyệt</span>
                        )}
                        {group.rejectedCount > 0 && (
                          <span className="ss-summary-pill is-bad">{group.rejectedCount} bản cần sửa</span>
                        )}
                      </div>
                      <p className="ss-group-sub">
                        {isArtifact
                          ? `Hiển thị bản mới nhất theo từng ngôn ngữ (${group.primaryItems.map(i => languageDisplay(i.languageCode).label).join(' & ')})`
                          : 'Tuyến tham quan đã đệ trình'}
                        {group.olderItems.length > 0 ? ` · Còn ${group.olderItems.length} phiên bản trước đó` : ''}
                      </p>
                    </div>
                  </div>

                  {isArtifact && group.artifact && (
                    <button
                      type="button"
                      className="btn btn-secondary ss-open-studio-btn"
                      onClick={() => openStudioForArtifact(group.artifact)}
                    >
                      <FileEdit size={14} /> Mở Xưởng
                    </button>
                  )}
                </header>

                <div className={`ss-slots-grid ${group.primaryItems.length === 1 ? 'is-single' : ''}`}>
                  {group.primaryItems.map(item => renderVersionSlot(item, group))}
                </div>

                {group.olderItems.length > 0 && (
                  <div className="ss-history-wrap">
                    <button
                      type="button"
                      className="ss-history-toggle"
                      aria-expanded={isExpanded}
                      onClick={() => setExpandedGroups(prev => ({ ...prev, [group.groupKey]: !isExpanded }))}
                    >
                      <History size={14} />
                      {isExpanded
                        ? `Ẩn ${group.olderItems.length} phiên bản trước đó`
                        : `Xem ${group.olderItems.length} phiên bản trước đó (lịch sử đã xuất bản / bản cũ)`}
                      {isExpanded ? <ChevronUp size={15} /> : <ChevronDown size={15} />}
                    </button>

                    {isExpanded && (
                      <div className="ss-history-list">
                        {group.olderItems.map(item => renderVersionSlot(item, group, { compact: true }))}
                      </div>
                    )}
                  </div>
                )}
              </article>
            );
          }) : (
            <div className="ss-empty">
              <Send size={26} />
              <strong>Không có bản đệ trình nào khớp bộ lọc</strong>
              <p>
                {museumSubmissions.length === 0
                  ? 'Bảo tàng này chưa có nội dung nào được gửi Giám tuyển. Bạn có thể bắt đầu tại Xưởng nội dung AI.'
                  : 'Hãy chuyển sang tab "Tất cả bản đã gửi" hoặc xóa từ khóa tìm kiếm để xem đầy đủ.'}
              </p>
              {statusFilter !== 'all' || searchTerm || categoryFilter !== 'all' || languageFilter !== 'all' ? (
                <button
                  type="button"
                  className="btn btn-secondary"
                  onClick={() => {
                    setStatusFilter('all');
                    setCategoryFilter('all');
                    setLanguageFilter('all');
                    setSearchTerm('');
                  }}
                >
                  Xem tất cả bản đã gửi
                </button>
              ) : null}
            </div>
          )}
        </div>
      </section>

      <SubmissionDetailModal
        item={detailState?.item || null}
        group={detailState?.group || null}
        onClose={() => setDetailState(null)}
        onOpenStudio={openStudioForArtifact}
        onOpenTours={() => setActiveTab('tours')}
      />
    </div>
  );
}

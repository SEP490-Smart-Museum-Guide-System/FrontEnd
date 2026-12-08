import React, { useState, useEffect, useRef } from 'react';
import ActionGroup from '../common/ActionGroup';
import { createPortal } from 'react-dom';
import { alertAppDialog, confirmAppDialog } from '../common/appDialogs';
import { useApp, formatCurationDate } from '../../context/AppContext';
import { allPages, backend } from '../../services/backend';
import {
  getIndoorMapsApi,
  getIndoorMapDraftApi,
  fetchIndoorMapImageBlob
} from '../../services/indoorMapApi';
import {
  Compass,
  Calendar,
  Clock,
  MapPin,
  Plus,
  Users,
  Layers,
  Award,
  CheckCircle,
  Eye,
  Tag,
  Send,
  Copy,
  ZoomIn,
  ZoomOut,
  Maximize2,
  Trash2,
  Map as MapIcon
} from 'lucide-react';

export default function TourManager() {
  const { tours, loading, addTour, updateTour, publishTour, deleteTour, deleteTourVersionDraft, submitTourVersion, createTourVersionDraft, updateTourVersionDraft, exhibitions, artifacts, currentMuseum, currentRole } = useApp();
  const museumTours = tours.filter(item => item.museumId === currentMuseum?.id);
  const museumExhibitions = exhibitions.filter(item => item.museumId === currentMuseum?.id);
  const museumArtifacts = artifacts.filter(item => item.museumId === currentMuseum?.id);
  const [activeSection, setActiveSection] = useState('tours'); // 'tours' | 'exhibitions'
  const [isCreatingTour, setIsCreatingTour] = useState(false);
  const [contentLang, setContentLang] = useState('vi'); // 'vi' | 'en'
  const [editingTour, setEditingTour] = useState(null);
  const [isSubmittingForm, setIsSubmittingForm] = useState(false);
  const [busyTourId, setBusyTourId] = useState(null);

  // Topics for the current museum
  const [topicsList, setTopicsList] = useState([]);
  const [statusSummary, setStatusSummary] = useState(null);
  const [versionModalTour, setVersionModalTour] = useState(null);
  const [compareFromId, setCompareFromId] = useState('');
  const [compareToId, setCompareToId] = useState('');
  const [versionDiff, setVersionDiff] = useState(null);
  const [loadingDiff, setLoadingDiff] = useState(false);

  // Indoor Maps for visual preview
  const [indoorMaps, setIndoorMaps] = useState([]);
  const [selectedMapId, setSelectedMapId] = useState(null);
  const [indoorMapDraft, setIndoorMapDraft] = useState(null);
  const [indoorMapImageUrl, setIndoorMapImageUrl] = useState(null);
  const [mapLoading, setMapLoading] = useState(false);
  const [mapZoom, setMapZoom] = useState(1);
  const [mapPan, setMapPan] = useState({ x: 0, y: 0 });
  const [isPanning, setIsPanning] = useState(false);
  const panStartRef = useRef({ x: 0, y: 0, panX: 0, panY: 0 });

  const [tourForm, setTourForm] = useState({
    title: '',
    duration: '60 phút',
    selectedTopics: [],
    description: '',
    selectedArtifacts: []
  });

  // Load topics and version status summary of current museum
  useEffect(() => {
    if (!currentMuseum?.id) return;
    let cancelled = false;
    allPages(`museums/${currentMuseum.id}/topics`)
      .then(data => {
        if (!cancelled && Array.isArray(data)) {
          setTopicsList(data);
        }
      })
      .catch(() => { });

    backend(`tours/versions/status-summary?museumId=${currentMuseum.id}`)
      .then(summary => {
        if (!cancelled && summary) {
          setStatusSummary(summary);
        }
      })
      .catch(() => {
        if (!cancelled) setStatusSummary(null);
      });

    return () => { cancelled = true; };
  }, [currentMuseum?.id, tours]);

  const openVersionHistory = (tour) => {
    const sorted = (tour.versions || []).slice().sort((a, b) => (b.versionNo || 0) - (a.versionNo || 0));
    setVersionModalTour(tour);
    setVersionDiff(null);
    if (sorted.length >= 2) {
      setCompareToId(String(sorted[0].id));
      setCompareFromId(String(sorted[1].id));
      runCompareVersions(tour.id, sorted[1].id, sorted[0].id);
    } else {
      setCompareToId(sorted[0] ? String(sorted[0].id) : '');
      setCompareFromId('');
    }
  };

  const runCompareVersions = async (tourId, fromId, toId) => {
    if (!tourId || !toId || !fromId || String(fromId) === String(toId)) {
      setVersionDiff(null);
      return;
    }
    setLoadingDiff(true);
    try {
      const diff = await backend(`tours/${tourId}/versions/compare?toVersionId=${toId}&fromVersionId=${fromId}`);
      setVersionDiff(diff || null);
    } catch (_) {
      setVersionDiff(null);
    } finally {
      setLoadingDiff(false);
    }
  };

  // Load list of indoor maps when modal opens
  useEffect(() => {
    if (!isCreatingTour || !currentMuseum?.id) return;
    let cancelled = false;
    setMapZoom(1);
    setMapPan({ x: 0, y: 0 });
    getIndoorMapsApi(currentMuseum.id)
      .then(res => {
        if (cancelled) return;
        const list = res?.data || res || [];
        setIndoorMaps(list);
        if (list.length > 0) {
          const activeMap = list.find(m => m.publishedAt) || list[0];
          setSelectedMapId(activeMap.id);
        } else {
          setSelectedMapId(null);
          setIndoorMapDraft(null);
          setIndoorMapImageUrl(null);
        }
      })
      .catch(() => { });
    return () => { cancelled = true; };
  }, [isCreatingTour, currentMuseum?.id]);

  // Load draft & image blob for selected indoor map
  useEffect(() => {
    if (!selectedMapId || !isCreatingTour) return;
    let cancelled = false;
    let blobUrl = null;
    setMapLoading(true);

    getIndoorMapDraftApi(selectedMapId)
      .then(async (res) => {
        if (cancelled) return;
        const draft = res?.data || res;
        setIndoorMapDraft(draft);
        if (draft?.imageKey) {
          try {
            blobUrl = await fetchIndoorMapImageBlob(selectedMapId, draft.imageKey);
            if (!cancelled) {
              setIndoorMapImageUrl(blobUrl);
            }
          } catch (_) {
            if (!cancelled) setIndoorMapImageUrl(null);
          }
        } else {
          if (!cancelled) setIndoorMapImageUrl(null);
        }
      })
      .catch(() => {
        if (!cancelled) {
          setIndoorMapDraft(null);
          setIndoorMapImageUrl(null);
        }
      })
      .finally(() => {
        if (!cancelled) setMapLoading(false);
      });

    return () => {
      cancelled = true;
      if (blobUrl) URL.revokeObjectURL(blobUrl);
    };
  }, [selectedMapId, isCreatingTour]);

  // Pan handlers for indoor map preview
  const handleMouseDown = (e) => {
    if (e.button !== 0) return;
    setIsPanning(true);
    panStartRef.current = { x: e.clientX, y: e.clientY, panX: mapPan.x, panY: mapPan.y };
  };

  const handleMouseMove = (e) => {
    if (!isPanning) return;
    const dx = e.clientX - panStartRef.current.x;
    const dy = e.clientY - panStartRef.current.y;
    setMapPan({ x: panStartRef.current.panX + dx, y: panStartRef.current.panY + dy });
  };

  const handleMouseUp = () => setIsPanning(false);

  const getArtifactTopicNames = (art) => {
    if (!art) return [];
    if (Array.isArray(art.topics) && art.topics.length > 0) {
      return art.topics.map(t => (typeof t === 'string' ? t : t?.name)).filter(Boolean);
    }
    if (art.category) {
      return art.category.split(',').map(s => s.trim()).filter(Boolean);
    }
    return [];
  };

  const getTourTopicNames = (tour) => {
    if (tour.theme) {
      return tour.theme.split(',').map(s => s.trim()).filter(Boolean);
    }
    const derived = new Set();
    (tour.artifacts || []).forEach(artId => {
      const art = museumArtifacts.find(a => a.id === artId);
      getArtifactTopicNames(art).forEach(name => derived.add(name));
    });
    return Array.from(derived);
  };

  const handleCreateTour = async (e) => {
    e.preventDefault();
    if (isSubmittingForm) return;
    const trimmedTitle = (tourForm.title || '').trim();
    if (!trimmedTitle) {
      setContentLang('vi');
      alertAppDialog('Vui lòng nhập tên hành trình tham quan.', { title: 'Thiếu tên hành trình' });
      return;
    }
    if (trimmedTitle.length > 200) {
      alertAppDialog('Tên hành trình không được vượt quá 200 ký tự.', { title: 'Tên hành trình quá dài' });
      return;
    }
    const parsedMinutes = parseInt(String(tourForm.duration || '').trim(), 10);
    if (!Number.isFinite(parsedMinutes) || parsedMinutes < 1 || parsedMinutes > 1440) {
      alertAppDialog('Vui lòng nhập thời lượng ước tính hợp lệ (từ 1 đến 1440 phút).', { title: 'Thời lượng không hợp lệ' });
      return;
    }
    if (!Array.isArray(tourForm.selectedArtifacts) || tourForm.selectedArtifacts.length === 0) {
      alertAppDialog('Vui lòng chọn ít nhất 1 hiện vật làm trạm dừng cho hành trình.', { title: 'Chưa chọn trạm dừng hiện vật' });
      return;
    }
    if ((tourForm.description || '').length > 4000) {
      alertAppDialog('Mô tả lộ trình không được vượt quá 4000 ký tự.', { title: 'Mô tả quá dài' });
      return;
    }
    const data = {
      title: trimmedTitle,
      titleEn: tourForm.titleEn?.trim(),
      descriptionEn: tourForm.descriptionEn?.trim(),
      duration: `${parsedMinutes} phút`,
      theme: (tourForm.selectedTopics || []).join(', '),
      isPaidGuide: false,
      price: 0,
      museumId: currentMuseum?.id,
      museumName: currentMuseum?.name,
      description: (tourForm.description || '').trim(),
      stopsCount: tourForm.selectedArtifacts.length,
      artifacts: tourForm.selectedArtifacts
    };
    const draftVer = editingTour ? (editingTour.versions || []).find(v => v.status === 'draft') : null;
    setIsSubmittingForm(true);
    try {
      let result;
      if (draftVer?.id) {
        result = await updateTourVersionDraft(draftVer.id, data);
      } else if (editingTour) {
        result = await createTourVersionDraft(editingTour.id, null, data);
      } else {
        result = await addTour(data);
      }
      if (!result?.success) return;
      setIsCreatingTour(false);
      setEditingTour(null);
      setTourForm({
        title: '',
        duration: '60 phút',
        selectedTopics: [],
        description: '',
        selectedArtifacts: []
      });
    } finally {
      setIsSubmittingForm(false);
    }
  };

  const openTourEditor = (tour) => {
    const sorted = (tour.versions || []).slice().sort((a, b) => (b.versionNo || 0) - (a.versionNo || 0));
    const draftVer = sorted.find(v => v.status === 'draft');
    const submittedVer = sorted.find(v => v.status === 'submitted');
    if (submittedVer && !draftVer) {
      alertAppDialog(
        `Phiên bản v${submittedVer.versionNo} của hành trình "${tour.title}" đang chờ Giám tuyển thẩm định. Vui lòng đợi kết quả phê duyệt hoặc phản hồi trước khi tạo bản chỉnh sửa mới.`,
        { title: 'Hành trình đang chờ Giám tuyển thẩm định' }
      );
      return;
    }
    const latestVer = sorted[0] || null;
    const editSource = draftVer || (latestVer?.status === 'rejected' ? latestVer : null);
    const sourceArtifacts = editSource?.items?.length
      ? editSource.items.slice().sort((a, b) => a.orderNo - b.orderNo).map(i => i.artifactId)
      : (tour.artifacts || []);
    const sourceDuration = editSource?.estimatedMinutes
      ? `${editSource.estimatedMinutes} phút`
      : tour.duration;

    setEditingTour(tour);
    setTourForm({
      title: editSource?.title || tour.title,
      titleEn: (editSource ?? latestVer)?.titleEn ?? '',
      descriptionEn: (editSource ?? latestVer)?.descriptionEn ?? '',
      duration: sourceDuration,
      selectedTopics: getTourTopicNames({ ...tour, artifacts: sourceArtifacts }),
      description: editSource?.description ?? (tour.description || ''),
      selectedArtifacts: sourceArtifacts
    });
    setIsCreatingTour(true);
  };

  const toggleTopicInTour = (topicName) => {
    setTourForm(prev => {
      const current = prev.selectedTopics || [];
      const exists = current.includes(topicName);
      const nextTopics = exists
        ? current.filter(name => name !== topicName)
        : [...current, topicName];
      return { ...prev, selectedTopics: nextTopics };
    });
  };

  const toggleArtifactInTour = (artId) => {
    setTourForm(prev => {
      const exists = prev.selectedArtifacts.includes(artId);
      if (exists) {
        return { ...prev, selectedArtifacts: prev.selectedArtifacts.filter(id => id !== artId) };
      } else {
        return { ...prev, selectedArtifacts: [...prev.selectedArtifacts, artId] };
      }
    });
  };

  const imgW = indoorMapDraft?.imageWidth || 1000;
  const imgH = indoorMapDraft?.imageHeight || 700;

  return (
    <div>
      {/* Header */}
      <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', marginBottom: '24px', flexWrap: 'wrap', gap: '16px' }}>
        <div>
          <h2 style={{ fontSize: '1.625rem', fontWeight: '700', color: 'var(--color-burgundy-900)' }} className="font-serif">
            Quản Lý Hành Trình & Tuyến Tham Quan
          </h2>
          <p style={{ fontSize: '0.875rem', color: 'var(--color-charcoal-500)', marginTop: '4px' }}>
            Thiết kế các lộ trình tham quan mẫu có thuyết minh tự động và quản lý vòng đời phiên bản hành trình
          </p>
        </div>

        <div style={{ display: 'flex', gap: '12px' }}>
          <button
            type="button"
            onClick={() => {
              setEditingTour(null);
              setTourForm({
                title: '',
                duration: '60 phút',
                selectedTopics: [],
                description: '',
                selectedArtifacts: []
              });
              setIsCreatingTour(true);
            }}
            className="btn btn-primary"
          >
            <Plus size={16} /> Tạo Hành Trình Mới
          </button>
        </div>
      </div>

      {/* Version Status Summary Strip (WF-02 F04) */}
      {activeSection === 'tours' && statusSummary && (() => {
        const nowMs = Date.now();
        const computedPublicTours = museumTours.filter(t =>
          (t.versions || []).some(v => v.status === 'approved' && v.publicAt && new Date(v.publicAt).getTime() <= nowMs)
          || t.status === 'published'
        ).length;
        const totalTours = statusSummary.totalTours ?? museumTours.length;
        const publicToursCount = (statusSummary.publicCount ?? 0) <= totalTours
          ? (statusSummary.publicCount ?? 0)
          : computedPublicTours;
        const totalVersions = statusSummary.totalVersions ?? museumTours.reduce((sum, t) => sum + (t.versions || []).length, 0);
        const totalActiveVisitors = museumTours.reduce((sum, t) => sum + (t.activeVisitorCount || 0), 0);

        return (
          <div style={{ marginBottom: '22px' }}>
            <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: '8px', marginBottom: '10px', fontSize: '0.78rem', color: 'var(--color-charcoal-500)' }}>
              <span>
                Thống kê toàn bảo tàng: <strong style={{ color: 'var(--color-charcoal-800)' }}>{totalTours} tuyến</strong> · <strong style={{ color: 'var(--color-charcoal-800)' }}>{totalVersions} phiên bản</strong> · <strong style={{ color: totalActiveVisitors > 0 ? '#15803D' : 'var(--color-charcoal-800)' }}>{totalActiveVisitors} khách đang tham quan</strong>
              </span>
            </div>
            <div
              style={{
                display: 'grid',
                gridTemplateColumns: 'repeat(auto-fit, minmax(155px, 1fr))',
                gap: '12px'
              }}
            >
              {[
                { label: 'Tổng số tuyến', value: totalTours, unit: 'tuyến', sub: 'Tất cả tuyến trong bảo tàng', color: 'var(--color-burgundy-900)', bg: '#FAF7F2' },
                { label: 'Đang công khai', value: publicToursCount, unit: 'tuyến', sub: 'Tuyến đang mở trên ứng dụng', color: '#166534', bg: '#F0FDF4' },
                { label: 'Chờ Giám tuyển', value: statusSummary.submittedCount ?? 0, unit: 'phiên bản', sub: 'Đang đợi phê duyệt', color: '#B45309', bg: '#FFFBEB' },
                { label: 'Hẹn giờ công bố', value: statusSummary.scheduledApprovalCount ?? 0, unit: 'phiên bản', sub: 'Đã duyệt, chờ đến lịch', color: '#1D4ED8', bg: '#EFF6FF' },
                { label: 'Bản nháp', value: statusSummary.draftCount ?? 0, unit: 'phiên bản', sub: 'Đang biên tập nội dung', color: '#475569', bg: '#F8FAFC' },
                { label: 'Bị từ chối', value: statusSummary.rejectedCount ?? 0, unit: 'phiên bản', sub: 'Cần chỉnh sửa & gửi lại', color: '#991B1B', bg: '#FEF2F2' }
              ].map((stat, idx) => (
                <div
                  key={idx}
                  style={{
                    padding: '14px 16px',
                    borderRadius: '10px',
                    background: stat.bg,
                    border: '1px solid var(--color-paper-border)',
                    display: 'flex',
                    flexDirection: 'column',
                    gap: '4px'
                  }}
                >
                  <span style={{ fontSize: '0.72rem', fontWeight: '700', color: 'var(--color-charcoal-600)', textTransform: 'uppercase', letterSpacing: '0.03em' }}>
                    {stat.label}
                  </span>
                  <div style={{ display: 'flex', alignItems: 'baseline', gap: '6px' }}>
                    <span style={{ fontSize: '1.5rem', fontWeight: '800', color: stat.color, lineHeight: 1.15 }}>
                      {stat.value}
                    </span>
                    <span style={{ fontSize: '0.8rem', fontWeight: '600', color: 'var(--color-charcoal-600)' }}>
                      {stat.unit}
                    </span>
                  </div>
                  <span style={{ fontSize: '0.72rem', color: 'var(--color-charcoal-500)' }}>
                    {stat.sub}
                  </span>
                </div>
              ))}
            </div>
          </div>
        );
      })()}

      {/* Tour List View */}
      {activeSection === 'tours' && loading?.tours && museumTours.length === 0 && (
        <div className="card" style={{ padding: '40px 24px', textAlign: 'center', color: 'var(--color-charcoal-500)' }}>
          Đang tải danh sách hành trình tham quan…
        </div>
      )}

      {activeSection === 'tours' && !loading?.tours && museumTours.length === 0 && (
        <div className="card" style={{ padding: '48px 24px', textAlign: 'center', color: 'var(--color-charcoal-600)' }}>
          <Compass size={36} color="var(--color-burgundy-700)" style={{ marginBottom: '10px', opacity: 0.8 }} />
          <h3 style={{ fontSize: '1.05rem', fontWeight: '700', color: 'var(--color-charcoal-900)', marginBottom: '6px' }}>
            Bảo tàng hiện chưa có hành trình tham quan nào
          </h3>
          <p style={{ fontSize: '0.85rem', color: 'var(--color-charcoal-500)', margin: '0 auto 16px', maxWidth: '460px' }}>
            Hãy bấm nút &ldquo;Tạo Hành Trình Mới&rdquo; ở góc trên để thiết kế lộ trình các điểm dừng hiện vật và gửi Giám tuyển phê duyệt công bố.
          </p>
        </div>
      )}

      {activeSection === 'tours' && museumTours.length > 0 && (
        <div className="business-grid">
          {museumTours.map(tour => {
            const sortedVersions = (tour.versions || []).slice().sort((a, b) => (b.versionNo || 0) - (a.versionNo || 0));
            const draftVersion = sortedVersions.find(v => v.status === 'draft');
            const submittedVersion = sortedVersions.find(v => v.status === 'submitted');
            const approvedVersion = sortedVersions.find(v => v.status === 'approved');
            const latestVersion = sortedVersions[0] || null;
            const hasSubmittedVersion = !!submittedVersion;
            const latestRejectedVersion = !draftVersion && !submittedVersion && latestVersion?.status === 'rejected'
              ? latestVersion
              : null;
            const approvedPublicMs = approvedVersion?.publicAt ? new Date(approvedVersion.publicAt).getTime() : null;
            const isScheduledFuture = approvedPublicMs !== null && Number.isFinite(approvedPublicMs) && approvedPublicMs > Date.now();
            const isReadyToPublishSync = tour.status !== 'published' && approvedVersion && approvedPublicMs !== null && approvedPublicMs <= Date.now();
            const copySourceVersion = draftVersion || latestRejectedVersion || approvedVersion || latestVersion || null;
            const isTourBusy = busyTourId === tour.id;
            return (
              <div key={tour.id} className="card business-card" style={{ display: 'flex', flexDirection: 'column' }}>
                <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', marginBottom: '12px', gap: '12px' }}>
                  <div style={{ display: 'flex', alignItems: 'flex-start', gap: '6px', flex: 1, minWidth: 0 }}>
                    <Compass size={16} color="var(--color-burgundy-700)" style={{ flexShrink: 0, marginTop: '2px' }} />
                    <span style={{
                      fontSize: '0.73rem',
                      fontWeight: '700',
                      textTransform: 'uppercase',
                      letterSpacing: '0.04em',
                      color: 'var(--color-burgundy-700)',
                      lineHeight: 1.35,
                      display: '-webkit-box',
                      WebkitLineClamp: 2,
                      WebkitBoxOrient: 'vertical',
                      overflow: 'hidden'
                    }}>
                      {getTourTopicNames(tour).join(' • ') || 'Tuyến tổng quát'}
                    </span>
                  </div>
                  <div style={{ display: 'flex', flexDirection: 'column', alignItems: 'flex-end', gap: '4px', flexShrink: 0 }}>
                    {draftVersion ? (
                      <span className="badge-status badge-draft" style={{ whiteSpace: 'nowrap' }}>
                        Bản nháp (v{draftVersion.versionNo})
                      </span>
                    ) : hasSubmittedVersion ? (
                      <span className="badge-status badge-gold" style={{ whiteSpace: 'nowrap' }}>
                        Chờ duyệt (v{submittedVersion.versionNo})
                      </span>
                    ) : latestRejectedVersion && !approvedVersion ? (
                      <span className="badge-status" style={{ whiteSpace: 'nowrap', background: '#FEE2E2', color: '#B91C1C', border: '1px solid #FCA5A5' }}>
                        Bị từ chối (v{latestRejectedVersion.versionNo})
                      </span>
                    ) : isScheduledFuture && tour.status !== 'published' ? (
                      <span className="badge-status badge-gold" style={{ whiteSpace: 'nowrap' }}>
                        Hẹn giờ công bố (v{approvedVersion.versionNo})
                      </span>
                    ) : (
                      <span className={`badge-status ${(tour.status === 'published' || approvedVersion) ? 'badge-published' : 'badge-draft'}`} style={{ whiteSpace: 'nowrap' }}>
                        {(tour.status === 'published' || approvedVersion) ? `Đã xuất bản${approvedVersion ? ` (v${approvedVersion.versionNo})` : ''}` : 'Bản nháp'}
                      </span>
                    )}
                    {(draftVersion || hasSubmittedVersion || latestRejectedVersion) && approvedVersion && !isScheduledFuture && (
                      <span style={{ fontSize: '0.7rem', color: 'var(--color-charcoal-500)', whiteSpace: 'nowrap' }}>
                        Đang công khai: v{approvedVersion.versionNo}
                      </span>
                    )}
                  </div>
                </div>

                <div className="card-body" style={{ flex: 1, display: 'flex', flexDirection: 'column' }}>
                  <h3 style={{ fontSize: '1.125rem', fontWeight: '700', marginBottom: '8px', color: 'var(--color-charcoal-900)' }}>
                    {tour.title}
                  </h3>

                  {latestRejectedVersion && (
                    <div style={{
                      marginBottom: '12px',
                      padding: '8px 10px',
                      borderRadius: '6px',
                      background: '#FEF2F2',
                      border: '1px solid #FECACA',
                      fontSize: '0.77rem',
                      color: '#991B1B',
                      lineHeight: 1.45
                    }}>
                      <strong>Giám tuyển từ chối v{latestRejectedVersion.versionNo}:</strong>{' '}
                      {latestRejectedVersion.reviewNote || 'Vui lòng hiệu đính lại nội dung và trạm dừng trước khi gửi duyệt lại.'}
                    </div>
                  )}

                  {isScheduledFuture && (
                    <div style={{
                      marginBottom: '12px',
                      padding: '8px 10px',
                      borderRadius: '6px',
                      background: '#FFFBEB',
                      border: '1px solid #FDE68A',
                      fontSize: '0.77rem',
                      color: '#92400E',
                      lineHeight: 1.45
                    }}>
                      <strong>Đã duyệt v{approvedVersion.versionNo} · Hẹn công bố:</strong>{' '}
                      {formatCurationDate(approvedVersion.publicAt)}
                    </div>
                  )}

                  <p style={{
                    fontSize: '0.8125rem',
                    color: 'var(--color-charcoal-600)',
                    lineHeight: '1.6',
                    marginBottom: '16px',
                    flex: 1,
                    display: '-webkit-box',
                    WebkitLineClamp: 4,
                    WebkitBoxOrient: 'vertical',
                    overflow: 'hidden'
                  }}>
                    {tour.description}
                  </p>

                  <div style={{ display: 'flex', flexWrap: 'wrap', gap: '12px', fontSize: '0.8125rem', color: 'var(--color-charcoal-700)', background: '#F8F5EE', padding: '12px', borderRadius: '8px', marginBottom: '16px' }}>
                    <div style={{ display: 'flex', alignItems: 'center', gap: '4px' }}>
                      <Clock size={14} color="var(--color-burgundy-700)" />
                      <span>{tour.duration}</span>
                    </div>
                    <div style={{ display: 'flex', alignItems: 'center', gap: '4px' }}>
                      <Layers size={14} color="var(--color-burgundy-700)" />
                      <span>{tour.stopsCount} Trạm dừng</span>
                    </div>
                    <button
                      type="button"
                      onClick={() => openVersionHistory(tour)}
                      title="Xem danh sách toàn bộ phiên bản của tuyến này"
                      style={{
                        display: 'inline-flex',
                        alignItems: 'center',
                        gap: '4px',
                        padding: '1px 8px',
                        borderRadius: '999px',
                        background: '#FFFFFF',
                        border: '1px solid #DFD3C8',
                        color: 'var(--color-burgundy-800)',
                        fontSize: '0.75rem',
                        fontWeight: '700',
                        cursor: 'pointer'
                      }}
                    >
                      <Eye size={12} />
                      <span>
                        {sortedVersions.length} phiên bản
                        {sortedVersions.length > 1
                          ? ` (v${sortedVersions[sortedVersions.length - 1]?.versionNo || 1}–v${sortedVersions[0]?.versionNo || sortedVersions.length})`
                          : sortedVersions.length === 1
                            ? ` (v${sortedVersions[0]?.versionNo || 1})`
                            : ''}
                      </span>
                    </button>
                    <div style={{ display: 'flex', alignItems: 'center', gap: '5px', whiteSpace: 'nowrap' }}>
                      <Users size={14} color={(tour.activeVisitorCount || 0) > 0 ? '#16A34A' : 'var(--color-burgundy-700)'} style={{ flexShrink: 0 }} />
                      <span style={{ fontWeight: (tour.activeVisitorCount || 0) > 0 ? '700' : 'normal', color: (tour.activeVisitorCount || 0) > 0 ? '#15803D' : 'inherit' }}>
                        {`${tour.completedVisitCount || 0} lượt hoàn thành · ${tour.activeVisitorCount || 0} khách đang đi`}
                      </span>
                    </div>
                  </div>

                  <div className="tour-card-footer" style={{ borderTop: '1px solid var(--color-paper-border)', paddingTop: '12px', display: 'flex', justifyContent: 'flex-end', alignItems: 'center' }}>
                    <ActionGroup visible={2}>
                      <button
                        type="button"
                        className="btn btn-secondary btn-sm"
                        style={{ flex: 1 }}
                        disabled={isTourBusy}
                        onClick={() => openTourEditor(tour)}
                      >
                        {latestRejectedVersion ? 'Hiệu đính lại' : (hasSubmittedVersion && !draftVersion ? 'Đang chờ duyệt' : 'Chỉnh sửa')}
                      </button>
                      <button
                        type="button"
                        className="btn btn-secondary btn-sm"
                        style={{ display: 'inline-flex', alignItems: 'center', gap: '4px' }}
                        onClick={() => openVersionHistory(tour)}
                      >
                        <Eye size={12} /> Phiên bản ({sortedVersions.length})
                      </button>
                      {!hasSubmittedVersion && (
                        <button
                          type="button"
                          className="btn btn-secondary btn-sm"
                          style={{ display: 'inline-flex', alignItems: 'center', gap: '4px' }}
                          title="Tạo bản sao phiên bản mới (Bản nháp) để chỉnh sửa"
                          disabled={isTourBusy}
                          onClick={async () => {
                            if (draftVersion) {
                              openTourEditor(tour);
                              return;
                            }
                            setBusyTourId(tour.id);
                            try {
                              await createTourVersionDraft(tour.id, copySourceVersion?.id || null);
                            } finally {
                              setBusyTourId(null);
                            }
                          }}
                        >
                          <Copy size={12} /> {draftVersion ? 'Mở bản nháp' : 'Tạo bản nháp mới'}
                        </button>
                      )}
                      {draftVersion && (
                        <button
                          type="button"
                          className="btn btn-primary btn-sm"
                          style={{ display: 'inline-flex', alignItems: 'center', gap: '4px' }}
                          disabled={isTourBusy}
                          onClick={async () => {
                            setBusyTourId(tour.id);
                            try {
                              await submitTourVersion(draftVersion.id);
                            } finally {
                              setBusyTourId(null);
                            }
                          }}
                        >
                          <Send size={12} /> {isTourBusy ? 'Đang xử lý…' : 'Gửi duyệt'}
                        </button>
                      )}
                      {isReadyToPublishSync && !hasSubmittedVersion && (
                        <button
                          type="button"
                          className="btn btn-gold btn-sm"
                          disabled={isTourBusy}
                          onClick={async () => {
                            setBusyTourId(tour.id);
                            try {
                              await publishTour(tour);
                            } finally {
                              setBusyTourId(null);
                            }
                          }}
                        >
                          Đồng bộ xuất bản
                        </button>
                      )}
                      {draftVersion && (tour.versions || []).length > 1 && (
                        <button
                          type="button"
                          className="btn btn-secondary btn-sm"
                          style={{ display: 'inline-flex', alignItems: 'center', gap: '4px', color: 'var(--color-danger)' }}
                          disabled={isTourBusy}
                          onClick={async () => {
                            if (await confirmAppDialog(`Bạn có chắc muốn hủy bản nháp v${draftVersion.versionNo} của hành trình "${tour.title}"?`, { title: 'Hủy bản nháp', destructive: true, confirmText: 'Xóa bản nháp' })) {
                              setBusyTourId(tour.id);
                              try {
                                await deleteTourVersionDraft(draftVersion.id);
                              } finally {
                                setBusyTourId(null);
                              }
                            }
                          }}
                        >
                          <Trash2 size={12} /> Hủy bản nháp (v{draftVersion.versionNo})
                        </button>
                      )}
                      <button
                        type="button"
                        className="btn btn-secondary btn-sm"
                        style={{ display: 'inline-flex', alignItems: 'center', gap: '4px', color: 'var(--color-danger)' }}
                        disabled={isTourBusy}
                        onClick={async () => {
                          const isPublishedOrApproved = tour.status === 'published' || !!approvedVersion;
                          if (isPublishedOrApproved && currentRole !== 'curator') {
                            alertAppDialog(
                              'Hành trình này đã được Giám tuyển phê duyệt công bố cho khách tham quan. Theo quy chế phân quyền, Nhân viên bảo tàng chỉ được xóa các hành trình nháp chưa công bố hoặc hủy bản nháp mới; việc gỡ bỏ hành trình đã xuất bản thuộc thẩm quyền của Giám tuyển.',
                              { title: 'Cần quyền Giám tuyển để gỡ hành trình đã công bố' }
                            );
                            return;
                          }
                          if (await confirmAppDialog(`Bạn có chắc chắn muốn gỡ bỏ toàn bộ hành trình "${tour.title}" không? Thao tác này không thể hoàn tác.`, { title: 'Xác nhận gỡ hành trình', destructive: true, confirmText: 'Gỡ hành trình' })) {
                            setBusyTourId(tour.id);
                            try {
                              await deleteTour(tour.id);
                            } finally {
                              setBusyTourId(null);
                            }
                          }
                        }}
                      >
                        <Trash2 size={12} /> {(tour.status === 'published' || !!approvedVersion) ? 'Gỡ hành trình' : 'Xóa hành trình nháp'}
                      </button>
                    </ActionGroup>
                  </div>
                </div>
              </div>
            );
          })}
        </div>
      )}

      {/* Create / Edit Tour Modal (Split View: Form Left, Indoor Map Right) */}
      {isCreatingTour && typeof document !== 'undefined' && createPortal(
        <div className="modal-overlay" onClick={() => setIsCreatingTour(false)}>
          <div
            className="modal-dialog"
            style={{
              maxWidth: '1240px',
              width: '95vw',
              maxHeight: 'calc(100vh - 40px)',
              display: 'flex',
              flexDirection: 'column',
              minHeight: 0
            }}
            onClick={(e) => e.stopPropagation()}
          >
            <div className="modal-header">
              {(() => {
                const existingVersions = editingTour
                  ? (editingTour.versions || []).slice().sort((a, b) => (a.versionNo || 0) - (b.versionNo || 0))
                  : [];
                const draftVer = existingVersions.find(v => v.status === 'draft');
                const maxVerNo = existingVersions.reduce((m, v) => Math.max(m, v.versionNo || 0), 0);
                const liveVer = existingVersions
                  .filter(v => v.status === 'approved' && v.publicAt && new Date(v.publicAt).getTime() <= Date.now())
                  .sort((a, b) => (b.versionNo || 0) - (a.versionNo || 0))[0];
                const versionListLabel = existingVersions.map(v => `v${v.versionNo}`).join(', ');
                return (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: '2px' }}>
                    <div style={{ display: 'flex', alignItems: 'center', gap: '8px', flexWrap: 'wrap' }}>
                      <Compass size={20} color="var(--color-burgundy-700)" />
                      <h3 className="modal-title font-serif" style={{ margin: 0 }}>
                        {!editingTour
                          ? 'Tạo hành trình mới (Phiên bản v1)'
                          : draftVer
                            ? `Chỉnh sửa bản nháp v${draftVer.versionNo}`
                            : `Tạo phiên bản mới v${maxVerNo + 1} (Bản nháp)`}
                      </h3>
                      {editingTour && (
                        <span style={{ fontSize: '0.73rem', fontWeight: '700', padding: '2px 9px', borderRadius: '999px', background: '#F5EDE8', color: '#6F221F' }}>
                          Hiện có {existingVersions.length} phiên bản ({versionListLabel || 'v1'})
                        </span>
                      )}
                    </div>
                    {editingTour && (
                      <span style={{ fontSize: '0.78rem', color: 'var(--color-charcoal-500)', paddingLeft: '28px' }}>
                        {liveVer
                          ? `Bản đang công khai: v${liveVer.versionNo} · Chỉnh sửa này chỉ áp dụng cho bản nháp mới, không ảnh hưởng khách đang đi.`
                          : 'Bản nháp sẽ được lưu riêng để gửi Giám tuyển phê duyệt trước khi công bố.'}
                      </span>
                    )}
                  </div>
                );
              })()}
              <button aria-label="Đóng" type="button" onClick={() => setIsCreatingTour(false)} className="dialog-icon-close btn btn-secondary btn-sm">✕</button>
            </div>

            <form onSubmit={handleCreateTour} style={{ display: 'flex', flexDirection: 'column', flex: 1, minHeight: 0, overflow: 'hidden' }}>
              <div
                className="modal-body"
                style={{
                  display: 'grid',
                  gridTemplateColumns: 'minmax(380px, 460px) 1fr',
                  gap: '20px',
                  flex: 1,
                  minHeight: 0,
                  overflow: 'hidden',
                  padding: '16px'
                }}
              >
                {/* CỘT TRÁI: FORM NHẬP LIỆU */}
                <div style={{ display: 'flex', flexDirection: 'column', gap: '14px', overflowY: 'auto', paddingRight: '6px' }}>
                  {/* KHỐI 1: NỘI DUNG SONG NGỮ (TIẾNG VIỆT / ENGLISH) */}
                  <div style={{ background: '#FAF7F2', border: '1px solid var(--color-paper-border)', borderRadius: '10px', padding: '12px', display: 'flex', flexDirection: 'column', gap: '10px' }}>
                    <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: '8px', flexWrap: 'wrap' }}>
                      <span style={{ fontSize: '0.8125rem', fontWeight: '700', color: 'var(--color-burgundy-900)' }}>
                        Nội dung hiển thị (Song ngữ)
                      </span>
                      <div style={{ display: 'inline-flex', background: '#EDE6D8', borderRadius: '8px', padding: '3px', gap: '4px' }}>
                        <button
                          type="button"
                          onClick={() => setContentLang('vi')}
                          style={{
                            border: 'none',
                            borderRadius: '6px',
                            padding: '4px 10px',
                            fontSize: '0.75rem',
                            fontWeight: '700',
                            cursor: 'pointer',
                            display: 'inline-flex',
                            alignItems: 'center',
                            gap: '5px',
                            background: contentLang === 'vi' ? 'var(--color-burgundy-700)' : 'transparent',
                            color: contentLang === 'vi' ? '#FFF' : 'var(--color-charcoal-700)',
                            transition: 'all 0.15s'
                          }}
                        >
                          <span>Tiếng Việt *</span>
                          {tourForm.title?.trim() && (
                            <span style={{ width: '6px', height: '6px', borderRadius: '50%', background: contentLang === 'vi' ? '#86EFAC' : '#16A34A' }} />
                          )}
                        </button>
                        <button
                          type="button"
                          onClick={() => setContentLang('en')}
                          style={{
                            border: 'none',
                            borderRadius: '6px',
                            padding: '4px 10px',
                            fontSize: '0.75rem',
                            fontWeight: '700',
                            cursor: 'pointer',
                            display: 'inline-flex',
                            alignItems: 'center',
                            gap: '5px',
                            background: contentLang === 'en' ? 'var(--color-burgundy-700)' : 'transparent',
                            color: contentLang === 'en' ? '#FFF' : 'var(--color-charcoal-700)',
                            transition: 'all 0.15s'
                          }}
                        >
                          <span>English</span>
                          {(tourForm.titleEn?.trim() || tourForm.descriptionEn?.trim()) ? (
                            <span style={{ width: '6px', height: '6px', borderRadius: '50%', background: contentLang === 'en' ? '#86EFAC' : '#16A34A' }} />
                          ) : (
                            <span style={{ fontSize: '0.68rem', opacity: 0.75 }}>(Tùy chọn)</span>
                          )}
                        </button>
                      </div>
                    </div>

                    {contentLang === 'vi' ? (
                      <>
                        <div className="form-group" style={{ marginBottom: 0 }}>
                          <label className="form-label">Tên hành trình (Tiếng Việt) *</label>
                          <input
                            type="text"
                            className="form-input"
                            maxLength={200}
                            value={tourForm.title}
                            onChange={(e) => setTourForm(prev => ({ ...prev, title: e.target.value }))}
                            placeholder="Ví dụ: Hành trình Di sản Đông Sơn & Triều Lý"
                          />
                        </div>
                        <div className="form-group" style={{ marginBottom: 0 }}>
                          <label className="form-label">Mô tả lộ trình (Tiếng Việt)</label>
                          <textarea
                            className="form-textarea"
                            rows={3}
                            maxLength={4000}
                            value={tourForm.description}
                            onChange={(e) => setTourForm(prev => ({ ...prev, description: e.target.value }))}
                            placeholder="Mô tả ý nghĩa và điểm nhấn của tour này..."
                          />
                        </div>
                      </>
                    ) : (
                      <>
                        <div className="form-group" style={{ marginBottom: 0 }}>
                          <label className="form-label">Tour Title (English)</label>
                          <input
                            type="text"
                            className="form-input"
                            lang="en"
                            maxLength={200}
                            value={tourForm.titleEn ?? ''}
                            onChange={(e) => setTourForm(prev => ({ ...prev, titleEn: e.target.value }))}
                            placeholder="E.g.: Dong Son & Ly Dynasty Heritage Journey"
                          />
                        </div>
                        <div className="form-group" style={{ marginBottom: 0 }}>
                          <label className="form-label">Route Description (English)</label>
                          <textarea
                            className="form-textarea"
                            lang="en"
                            rows={3}
                            maxLength={4000}
                            value={tourForm.descriptionEn ?? ''}
                            onChange={(e) => setTourForm(prev => ({ ...prev, descriptionEn: e.target.value }))}
                            placeholder="Describe the highlights and story of this tour in English..."
                          />
                        </div>
                      </>
                    )}
                  </div>

                  {/* KHỐI 2: THỜI LƯỢNG & CHỦ ĐỀ */}
                  <div className="form-group" style={{ marginBottom: 0 }}>
                    <label className="form-label">Thời lượng ước tính *</label>
                    <input
                      type="text"
                      className="form-input"
                      value={tourForm.duration}
                      onChange={(e) => setTourForm(prev => ({ ...prev, duration: e.target.value }))}
                      placeholder="45 phút"
                    />
                  </div>

                  <div className="form-group" style={{ marginBottom: 0 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '6px' }}>
                      <label className="form-label" style={{ marginBottom: 0 }}>
                        Chủ đề tham quan (có thể chọn nhiều):
                      </label>
                      {(tourForm.selectedTopics || []).length > 0 && (
                        <span style={{ fontSize: '0.75rem', fontWeight: '600', color: 'var(--color-burgundy-700)' }}>
                          Đã chọn {tourForm.selectedTopics.length} chủ đề
                        </span>
                      )}
                    </div>
                    <div style={{ display: 'flex', flexWrap: 'wrap', gap: '8px', padding: '8px 10px', border: '1px solid var(--color-paper-border)', borderRadius: '8px', background: '#FFF', maxHeight: '110px', overflowY: 'auto' }}>
                      {topicsList.length > 0 ? topicsList.map(t => {
                        const checked = (tourForm.selectedTopics || []).includes(t.name);
                        return (
                          <label
                            key={t.id}
                            style={{
                              display: 'inline-flex',
                              alignItems: 'center',
                              gap: '6px',
                              padding: '4px 10px',
                              borderRadius: '16px',
                              fontSize: '0.78rem',
                              fontWeight: checked ? '600' : '500',
                              cursor: 'pointer',
                              border: checked ? '1px solid var(--color-burgundy-700)' : '1px solid var(--color-paper-border)',
                              background: checked ? 'var(--color-paper-accent)' : '#FAF7F2',
                              color: checked ? 'var(--color-burgundy-900)' : 'var(--color-charcoal-700)',
                              transition: 'all 0.15s'
                            }}
                          >
                            <input
                              type="checkbox"
                              checked={checked}
                              onChange={() => toggleTopicInTour(t.name)}
                              style={{ margin: 0, cursor: 'pointer' }}
                            />
                            <span>{t.name}</span>
                          </label>
                        );
                      }) : (
                        <span style={{ fontSize: '0.78rem', color: 'var(--color-charcoal-500)' }}>
                          Bảo tàng chưa có chủ đề nào.
                        </span>
                      )}
                    </div>
                  </div>

                  {/* Select Artifact Stops */}
                  <div className="form-group" style={{ marginBottom: 0 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '6px' }}>
                      <label className="form-label" style={{ marginBottom: 0 }}>
                        Chọn các hiện vật thuộc tuyến ({tourForm.selectedArtifacts.length} trạm):
                      </label>
                      {tourForm.selectedArtifacts.length > 0 && (
                        <button
                          type="button"
                          className="btn btn-secondary btn-sm"
                          style={{ padding: '2px 8px', fontSize: '0.75rem' }}
                          onClick={() => setTourForm(prev => ({ ...prev, selectedArtifacts: [] }))}
                        >
                          Bỏ chọn tất cả
                        </button>
                      )}
                    </div>
                    <div style={{ maxHeight: '190px', overflowY: 'auto', border: '1px solid var(--color-paper-border)', borderRadius: '8px', padding: '8px', background: '#FFF' }}>
                      {museumArtifacts.map(art => {
                        const isSelected = tourForm.selectedArtifacts.includes(art.id);
                        const stopOrder = tourForm.selectedArtifacts.indexOf(art.id);
                        const artTopics = getArtifactTopicNames(art);
                        const matchesSelectedTopic = (tourForm.selectedTopics || []).length > 0 && artTopics.some(t => tourForm.selectedTopics.includes(t));
                        return (
                          <label
                            key={art.id}
                            style={{
                              display: 'flex',
                              alignItems: 'center',
                              justifyContent: 'space-between',
                              gap: '8px',
                              padding: '6px 8px',
                              borderRadius: '6px',
                              cursor: 'pointer',
                              fontSize: '0.8125rem',
                              background: isSelected ? '#FEF3C7' : (matchesSelectedTopic ? 'rgba(197, 160, 89, 0.12)' : 'transparent'),
                              border: matchesSelectedTopic && !isSelected ? '1px dashed var(--color-gold-400)' : '1px solid transparent',
                              marginBottom: '3px'
                            }}
                          >
                            <div style={{ display: 'flex', alignItems: 'center', gap: '8px', minWidth: 0, flex: 1 }}>
                              <input
                                type="checkbox"
                                checked={isSelected}
                                onChange={() => toggleArtifactInTour(art.id)}
                                style={{ flexShrink: 0 }}
                              />
                              {isSelected && (
                                <span style={{ background: '#F59E0B', color: '#FFF', borderRadius: '4px', padding: '1px 5px', fontSize: '0.7rem', fontWeight: 'bold', flexShrink: 0 }}>
                                  Trạm {stopOrder + 1}
                                </span>
                              )}
                              <span style={{ fontWeight: isSelected ? '600' : 'normal', color: 'var(--color-charcoal-800)', overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }} title={art.name}>
                                {art.name}
                              </span>
                            </div>

                            <div style={{ display: 'flex', alignItems: 'center', gap: '4px', flexWrap: 'wrap', justifyContent: 'flex-end', flexShrink: 0 }}>
                              {artTopics.length > 0 ? artTopics.map(topicName => (
                                <span
                                  key={topicName}
                                  style={{
                                    fontSize: '0.68rem',
                                    fontWeight: '600',
                                    padding: '1px 7px',
                                    borderRadius: '10px',
                                    background: (tourForm.selectedTopics || []).includes(topicName) ? 'var(--color-burgundy-700)' : '#F1ECE1',
                                    color: (tourForm.selectedTopics || []).includes(topicName) ? '#FFF' : 'var(--color-burgundy-800)',
                                    border: '1px solid var(--color-paper-border)',
                                    whiteSpace: 'nowrap'
                                  }}
                                >
                                  {topicName}
                                </span>
                              )) : (
                                <span style={{ fontSize: '0.68rem', color: 'var(--color-charcoal-400)', fontStyle: 'italic' }}>
                                  Chưa gán chủ đề
                                </span>
                              )}
                            </div>
                          </label>
                        );
                      })}
                      {museumArtifacts.length === 0 && (
                        <p style={{ fontSize: '0.8125rem', color: 'var(--color-charcoal-500)', padding: '8px', textAlign: 'center' }}>
                          Bảo tàng chưa có hiện vật nào.
                        </p>
                      )}
                    </div>
                  </div>
                </div>

                {/* CỘT PHẢI: SƠ ĐỒ MẶT BẰNG BẢO TÀNG */}
                <div style={{ display: 'flex', flexDirection: 'column', background: '#F8F5EE', borderRadius: '8px', border: '1px solid var(--color-paper-border)', padding: '12px', minHeight: 0, overflow: 'hidden' }}>
                  <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', marginBottom: '10px', gap: '10px', flexWrap: 'wrap' }}>
                    <div style={{ display: 'flex', alignItems: 'center', gap: '8px' }}>
                      <MapIcon size={16} color="var(--color-burgundy-700)" />
                      <strong style={{ fontSize: '0.875rem', color: 'var(--color-burgundy-900)' }}>
                        Sơ đồ mặt bằng bảo tàng
                      </strong>
                    </div>

                    <div style={{ display: 'flex', alignItems: 'center', gap: '8px' }}>
                      {indoorMaps.length > 1 && (
                        <select
                          className="form-select"
                          style={{ width: 'auto', padding: '4px 8px', fontSize: '0.8125rem' }}
                          value={selectedMapId || ''}
                          onChange={(e) => setSelectedMapId(Number(e.target.value))}
                        >
                          {indoorMaps.map(m => (
                            <option key={m.id} value={m.id}>
                              {m.name} {m.publishedAt ? '(Đã xuất bản)' : ''}
                            </option>
                          ))}
                        </select>
                      )}

                      <div style={{ display: 'flex', alignItems: 'center', gap: '4px' }}>
                        <button
                          type="button"
                          className="btn btn-secondary btn-sm"
                          style={{ padding: '4px 8px' }}
                          title="Phóng to"
                          onClick={() => setMapZoom(z => Math.min(3, +(z + 0.25).toFixed(2)))}
                        >
                          <ZoomIn size={14} />
                        </button>
                        <button
                          type="button"
                          className="btn btn-secondary btn-sm"
                          style={{ padding: '4px 8px' }}
                          title="Thu nhỏ"
                          onClick={() => setMapZoom(z => Math.max(0.4, +(z - 0.25).toFixed(2)))}
                        >
                          <ZoomOut size={14} />
                        </button>
                        <button
                          type="button"
                          className="btn btn-secondary btn-sm"
                          style={{ padding: '4px 8px' }}
                          title="Vừa khung"
                          onClick={() => { setMapZoom(1); setMapPan({ x: 0, y: 0 }); }}
                        >
                          <Maximize2 size={14} />
                        </button>
                        <span style={{ fontSize: '0.75rem', color: 'var(--color-charcoal-600)', minWidth: '38px', textAlign: 'right' }}>
                          {Math.round(mapZoom * 100)}%
                        </span>
                      </div>
                    </div>
                  </div>

                  {/* SVG Canvas Area */}
                  <div
                    style={{
                      flex: 1,
                      position: 'relative',
                      overflow: 'hidden',
                      borderRadius: '6px',
                      background: '#FFFFFF',
                      border: '1px solid var(--color-paper-border)',
                      cursor: isPanning ? 'grabbing' : 'grab',
                      userSelect: 'none'
                    }}
                    onMouseDown={handleMouseDown}
                    onMouseMove={handleMouseMove}
                    onMouseUp={handleMouseUp}
                    onMouseLeave={handleMouseUp}
                  >
                    {mapLoading ? (
                      <div style={{ position: 'absolute', inset: 0, display: 'flex', alignItems: 'center', justifyContent: 'center', color: 'var(--color-charcoal-500)', fontSize: '0.875rem' }}>
                        Đang tải sơ đồ mặt bằng…
                      </div>
                    ) : !indoorMapDraft ? (
                      <div style={{ position: 'absolute', inset: 0, display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center', color: 'var(--color-charcoal-500)', padding: '20px', textAlign: 'center' }}>
                        <MapIcon size={36} color="var(--color-charcoal-400)" style={{ marginBottom: '8px' }} />
                        <p style={{ fontSize: '0.875rem', margin: 0 }}>Bảo tàng này chưa có sơ đồ mặt bằng.</p>
                        <small style={{ color: 'var(--color-charcoal-400)', marginTop: '4px' }}>Hãy thiết lập sơ đồ tại mục "Sơ đồ trưng bày".</small>
                      </div>
                    ) : (
                      <svg
                        width={imgW}
                        height={imgH}
                        viewBox={`0 0 ${imgW} ${imgH}`}
                        style={{
                          transform: `translate(${mapPan.x}px, ${mapPan.y}px) scale(${mapZoom})`,
                          transformOrigin: '0 0',
                          position: 'absolute',
                          top: 0,
                          left: 0
                        }}
                      >
                        {/* 1. Ảnh mặt bằng */}
                        {indoorMapImageUrl && (
                          <image
                            href={indoorMapImageUrl}
                            x={0}
                            y={0}
                            width={imgW}
                            height={imgH}
                            style={{ pointerEvents: 'none' }}
                          />
                        )}

                        {/* 2. Cạnh nối hành lang (Edges) */}
                        {indoorMapDraft.edges?.map((edge, idx) => {
                          const fromNode = (indoorMapDraft.nodes || []).find(n => n.id === edge.fromNodeId);
                          const toNode = (indoorMapDraft.nodes || []).find(n => n.id === edge.toNodeId);
                          if (!fromNode || !toNode) return null;
                          const x1 = fromNode.x * imgW;
                          const y1 = fromNode.y * imgH;
                          const x2 = toNode.x * imgW;
                          const y2 = toNode.y * imgH;
                          return (
                            <line
                              key={edge.id || idx}
                              x1={x1}
                              y1={y1}
                              x2={x2}
                              y2={y2}
                              stroke="#800020"
                              strokeWidth={2.5 / mapZoom}
                              opacity={0.65}
                              strokeDasharray={edge.isAccessible ? 'none' : `${4 / mapZoom},${4 / mapZoom}`}
                            />
                          );
                        })}

                        {/* 3. Đường nối tuyến tham quan giữa các trạm dừng được chọn (Waypoint Polyline) */}
                        {(() => {
                          const selectedPins = tourForm.selectedArtifacts
                            .map(artId => (indoorMapDraft.markers || []).find(m => m.artifactId === artId))
                            .filter(Boolean);
                          if (selectedPins.length < 2) return null;
                          const points = selectedPins.map(p => `${p.x * imgW},${p.y * imgH}`).join(' ');
                          return (
                            <polyline
                              points={points}
                              fill="none"
                              stroke="#F59E0B"
                              strokeWidth={3.5 / mapZoom}
                              strokeDasharray={`${6 / mapZoom},${4 / mapZoom}`}
                              strokeLinecap="round"
                              strokeLinejoin="round"
                              opacity={0.9}
                            />
                          );
                        })()}

                        {/* 4. Nút dẫn đường (Nodes) */}
                        {indoorMapDraft.nodes?.map(node => {
                          const cx = node.x * imgW;
                          const cy = node.y * imgH;
                          return (
                            <g key={node.id}>
                              <circle
                                cx={cx}
                                cy={cy}
                                r={6 / mapZoom}
                                fill="#800020"
                                stroke="#FFF"
                                strokeWidth={1.5 / mapZoom}
                              />
                              <text
                                x={cx}
                                y={cy - 9 / mapZoom}
                                textAnchor="middle"
                                fontSize={10 / mapZoom}
                                fontWeight="600"
                                fill="#1E232B"
                                stroke="#FFF"
                                strokeWidth={2 / mapZoom}
                                paintOrder="stroke"
                              >
                                {node.label}
                              </text>
                            </g>
                          );
                        })}

                        {/* 5. Điểm ghim (Markers: hiện vật, phòng, tiện ích) */}
                        {indoorMapDraft.markers?.map(marker => {
                          const mx = marker.x * imgW;
                          const my = marker.y * imgH;
                          const isSelected = tourForm.selectedArtifacts.includes(marker.artifactId);
                          const stopIndex = tourForm.selectedArtifacts.indexOf(marker.artifactId);
                          const targetNode = marker.nodeId ? (indoorMapDraft.nodes || []).find(n => n.id === marker.nodeId) : null;

                          return (
                            <g
                              key={marker.id}
                              style={{ cursor: marker.artifactId ? 'pointer' : 'default' }}
                              onClick={(e) => {
                                e.stopPropagation();
                                if (marker.artifactId) toggleArtifactInTour(marker.artifactId);
                              }}
                            >
                              {/* Đường dóng nối tới node hành lang */}
                              {targetNode && (
                                <line
                                  x1={mx}
                                  y1={my}
                                  x2={targetNode.x * imgW}
                                  y2={targetNode.y * imgH}
                                  stroke="#C5A059"
                                  strokeWidth={1.5 / mapZoom}
                                  strokeDasharray={`${3 / mapZoom},${3 / mapZoom}`}
                                  opacity={0.7}
                                />
                              )}

                              {/* Vòng tròn ghim */}
                              <circle
                                cx={mx}
                                cy={my}
                                r={isSelected ? 13 / mapZoom : 8 / mapZoom}
                                fill={isSelected ? '#F59E0B' : marker.type === 'artifact' ? '#873C32' : '#2563EB'}
                                stroke="#FFF"
                                strokeWidth={isSelected ? 3 / mapZoom : 2 / mapZoom}
                              />

                              {/* Hiển thị số thứ tự trạm dừng nếu được chọn */}
                              {isSelected ? (
                                <text
                                  x={mx}
                                  y={my + 4 / mapZoom}
                                  textAnchor="middle"
                                  fontSize={11 / mapZoom}
                                  fontWeight="bold"
                                  fill="#FFF"
                                >
                                  {stopIndex + 1}
                                </text>
                              ) : (
                                <circle cx={mx} cy={my} r={2.5 / mapZoom} fill="#FFF" />
                              )}

                              {/* Nhãn tên hiện vật */}
                              <text
                                x={mx}
                                y={my + (isSelected ? 22 / mapZoom : 16 / mapZoom)}
                                textAnchor="middle"
                                fontSize={10.5 / mapZoom}
                                fontWeight={isSelected ? 'bold' : '600'}
                                fill={isSelected ? '#B45309' : marker.type === 'artifact' ? '#800020' : '#1E40AF'}
                                stroke="#FFF"
                                strokeWidth={2.5 / mapZoom}
                                paintOrder="stroke"
                              >
                                {isSelected ? `[Trạm ${stopIndex + 1}] ${marker.label}` : marker.label}
                              </text>
                            </g>
                          );
                        })}
                      </svg>
                    )}
                  </div>

                  {/* Chú giải sơ đồ (Legend) */}
                  <div style={{ display: 'flex', flexWrap: 'wrap', gap: '14px', alignItems: 'center', marginTop: '8px', fontSize: '0.75rem', color: 'var(--color-charcoal-600)' }}>
                    <span style={{ display: 'flex', alignItems: 'center', gap: '5px' }}>
                      <span style={{ width: '10px', height: '10px', borderRadius: '50%', background: '#873C32', display: 'inline-block' }} />
                      Hiện vật
                    </span>
                    <span style={{ display: 'flex', alignItems: 'center', gap: '5px' }}>
                      <span style={{ width: '12px', height: '12px', borderRadius: '50%', background: '#F59E0B', border: '2px solid #B45309', display: 'inline-block' }} />
                      Trạm dừng được chọn
                    </span>
                    <span style={{ display: 'flex', alignItems: 'center', gap: '5px' }}>
                      <span style={{ width: '16px', height: '0', borderTop: '2px dashed #F59E0B', display: 'inline-block' }} />
                      Tuyến lộ trình
                    </span>
                    <span style={{ display: 'flex', alignItems: 'center', gap: '5px' }}>
                      <span style={{ width: '8px', height: '8px', borderRadius: '50%', background: '#800020', display: 'inline-block' }} />
                      Nút hành lang
                    </span>
                    <span style={{ display: 'flex', alignItems: 'center', gap: '5px' }}>
                      <span style={{ width: '16px', height: '0', borderTop: '1.5px solid #800020', display: 'inline-block' }} />
                      Cạnh lối đi
                    </span>
                    <span style={{ marginLeft: 'auto', fontStyle: 'italic', color: 'var(--color-charcoal-400)' }}>
                      Bấm ghim trên sơ đồ để chọn trạm
                    </span>
                  </div>
                </div>
              </div>

              <div className="modal-footer" style={{ flexShrink: 0 }}>
                <button type="button" onClick={() => setIsCreatingTour(false)} className="btn btn-secondary" disabled={isSubmittingForm}>Hủy</button>
                <button type="submit" className="btn btn-primary" disabled={isSubmittingForm}>
                  {(() => {
                    if (isSubmittingForm) return 'Đang lưu…';
                    if (!editingTour) return 'Tạo hành trình (v1)';
                    const vers = editingTour.versions || [];
                    const draftVer = vers.find(v => v.status === 'draft');
                    if (draftVer) return `Lưu bản nháp v${draftVer.versionNo}`;
                    const maxVerNo = vers.reduce((m, v) => Math.max(m, v.versionNo || 0), 0);
                    return `Tạo bản nháp v${maxVerNo + 1}`;
                  })()}
                </button>
              </div>
            </form>
          </div>
        </div>,
        document.body
      )}

      {/* Version History & Diff Comparison Modal (WF-02 F04) */}
      {versionModalTour && typeof document !== 'undefined' && createPortal(
        <div className="modal-overlay" onClick={() => setVersionModalTour(null)}>
          <div
            className="modal-dialog"
            style={{
              maxWidth: '920px',
              width: '94vw',
              maxHeight: 'calc(100vh - 48px)',
              display: 'flex',
              flexDirection: 'column',
              minHeight: 0
            }}
            onClick={(e) => e.stopPropagation()}
          >
            <div className="modal-header">
              <div>
                <span style={{ fontSize: '0.72rem', fontWeight: '700', textTransform: 'uppercase', letterSpacing: '0.06em', color: 'var(--color-burgundy-700)' }}>
                  QUẢN TRỊ VÒNG ĐỜI PHIÊN BẢN · TUYẾN #{versionModalTour.id}
                </span>
                <h3 className="modal-title font-serif" style={{ marginTop: '2px' }}>
                  {versionModalTour.title}
                </h3>
              </div>
              <button aria-label="Đóng" type="button" onClick={() => setVersionModalTour(null)} className="dialog-icon-close btn btn-secondary btn-sm">✕</button>
            </div>

            <div className="modal-body" style={{ flex: 1, minHeight: 0, overflowY: 'auto', padding: '18px 20px', display: 'flex', flexDirection: 'column', gap: '18px' }}>
              {/* Khu vực 1: Đối chiếu 2 phiên bản (Version Diff) */}
              {(versionModalTour.versions || []).length >= 2 && (
                <div style={{ background: '#FFFDF8', border: '1.5px solid var(--color-gold-400)', borderRadius: '10px', padding: '14px 16px' }}>
                  <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', flexWrap: 'wrap', gap: '10px', marginBottom: '12px' }}>
                    <strong style={{ fontSize: '0.9rem', color: 'var(--color-burgundy-900)' }}>
                      So sánh sự khác biệt giữa 2 Phiên bản (Version Diff)
                    </strong>
                    <div style={{ display: 'flex', alignItems: 'center', gap: '8px', flexWrap: 'wrap' }}>
                      <select
                        className="form-select form-select-sm"
                        style={{ width: 'auto' }}
                        value={compareFromId}
                        onChange={(e) => {
                          const nextFrom = e.target.value;
                          setCompareFromId(nextFrom);
                          runCompareVersions(versionModalTour.id, nextFrom, compareToId);
                        }}
                      >
                        {(versionModalTour.versions || []).map(v => {
                          const labelMap = { draft: 'Bản nháp', submitted: 'Chờ duyệt', approved: 'Đã duyệt', rejected: 'Từ chối' };
                          return (
                            <option key={v.id} value={String(v.id)}>
                              Gốc: v{v.versionNo} ({labelMap[v.status] || 'Bản nháp'})
                            </option>
                          );
                        })}
                      </select>
                      <span style={{ fontWeight: '700', color: 'var(--color-charcoal-500)' }}>→</span>
                      <select
                        className="form-select form-select-sm"
                        style={{ width: 'auto' }}
                        value={compareToId}
                        onChange={(e) => {
                          const nextTo = e.target.value;
                          setCompareToId(nextTo);
                          runCompareVersions(versionModalTour.id, compareFromId, nextTo);
                        }}
                      >
                        {(versionModalTour.versions || []).map(v => {
                          const labelMap = { draft: 'Bản nháp', submitted: 'Chờ duyệt', approved: 'Đã duyệt', rejected: 'Từ chối' };
                          return (
                            <option key={v.id} value={String(v.id)}>
                              Đích: v{v.versionNo} ({labelMap[v.status] || 'Bản nháp'})
                            </option>
                          );
                        })}
                      </select>
                    </div>
                  </div>

                  {loadingDiff ? (
                    <div style={{ fontSize: '0.82rem', color: 'var(--color-charcoal-500)' }}>Đang tính toán thay đổi giữa 2 phiên bản…</div>
                  ) : versionDiff ? (
                    <div style={{ display: 'flex', flexDirection: 'column', gap: '10px' }}>
                      <div style={{ padding: '8px 12px', background: '#FAF7F2', borderRadius: '6px', fontSize: '0.82rem', color: 'var(--color-charcoal-800)', fontWeight: '600' }}>
                        {versionDiff.summary}
                      </div>
                      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(200px, 1fr))', gap: '10px' }}>
                        {(versionDiff.addedStops || []).length > 0 && (
                          <div style={{ padding: '8px 10px', background: '#F0FDF4', borderRadius: '6px', border: '1px solid #BBF7D0', fontSize: '0.78rem' }}>
                            <strong style={{ color: '#166534', display: 'block', marginBottom: '4px' }}>+ Trạm thêm mới ({versionDiff.addedStops.length}):</strong>
                            {versionDiff.addedStops.map(s => (
                              <div key={s.artifactId} style={{ color: '#14532D', fontWeight: '600' }}>• Trạm {s.orderNo}: {s.artifactName}</div>
                            ))}
                          </div>
                        )}
                        {(versionDiff.removedStops || []).length > 0 && (
                          <div style={{ padding: '8px 10px', background: '#FEF2F2', borderRadius: '6px', border: '1px solid #FECACA', fontSize: '0.78rem' }}>
                            <strong style={{ color: '#991B1B', display: 'block', marginBottom: '4px' }}>- Trạm đã xóa ({versionDiff.removedStops.length}):</strong>
                            {versionDiff.removedStops.map(s => (
                              <div key={s.artifactId} style={{ color: '#7F1D1D', fontWeight: '600' }}>• {s.artifactName}</div>
                            ))}
                          </div>
                        )}
                        {(versionDiff.reorderedStops || []).length > 0 && (
                          <div style={{ padding: '8px 10px', background: '#FFFBEB', borderRadius: '6px', border: '1px solid #FDE68A', fontSize: '0.78rem' }}>
                            <strong style={{ color: '#92400E', display: 'block', marginBottom: '4px' }}>⇄ Đổi thứ tự ({versionDiff.reorderedStops.length}):</strong>
                            {versionDiff.reorderedStops.map(s => (
                              <div key={s.artifactId} style={{ color: '#78350F', fontWeight: '600' }}>• {s.artifactName}: #{s.fromOrderNo} → #{s.toOrderNo}</div>
                            ))}
                          </div>
                        )}
                      </div>
                    </div>
                  ) : (
                    <div style={{ fontSize: '0.8rem', color: 'var(--color-charcoal-500)' }}>Hãy chọn 2 phiên bản khác nhau để đối chiếu sự thay đổi.</div>
                  )}
                </div>
              )}

              {/* Khu vực 2: Danh sách toàn bộ lịch sử phiên bản */}
              <div>
                <strong style={{ display: 'block', fontSize: '0.9rem', color: 'var(--color-charcoal-900)', marginBottom: '10px' }}>
                  Danh sách Lịch sử Phiên bản ({(versionModalTour.versions || []).length})
                </strong>
                <div style={{ display: 'flex', flexDirection: 'column', gap: '10px' }}>
                  {(versionModalTour.versions || [])
                    .slice()
                    .sort((a, b) => (b.versionNo || 0) - (a.versionNo || 0))
                    .map(v => {
                      const statusMap = {
                        draft: { text: 'Bản nháp', bg: '#F1F5F9', color: '#475569' },
                        submitted: { text: 'Chờ Giám tuyển duyệt', bg: '#FEF3C7', color: '#B45309' },
                        approved: { text: 'Đã phê duyệt', bg: '#DCFCE7', color: '#166534' },
                        rejected: { text: 'Bị từ chối', bg: '#FEE2E2', color: '#991B1B' }
                      };
                      const st = statusMap[v.status] || { text: v.status, bg: '#F1F5F9', color: '#475569' };
                      const stopNames = (v.items || [])
                        .slice()
                        .sort((a, b) => a.orderNo - b.orderNo)
                        .map(i => museumArtifacts.find(a => a.id === i.artifactId)?.name || `Hiện vật #${i.artifactId}`);

                      return (
                        <div
                          key={v.id}
                          style={{
                            padding: '14px 16px',
                            borderRadius: '10px',
                            background: '#FFFFFF',
                            border: '1px solid var(--color-paper-border)',
                            display: 'flex',
                            flexDirection: 'column',
                            gap: '8px'
                          }}
                        >
                          <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: '8px' }}>
                            <div style={{ display: 'flex', alignItems: 'center', gap: '10px', flexWrap: 'wrap' }}>
                              <span style={{ fontWeight: '800', fontSize: '0.92rem', color: 'var(--color-burgundy-900)' }}>
                                Phiên bản v{v.versionNo}
                              </span>
                              <span style={{ fontSize: '0.73rem', fontWeight: '700', padding: '2px 9px', borderRadius: '12px', background: st.bg, color: st.color }}>
                                {st.text}
                              </span>
                              <span style={{ fontSize: '0.78rem', color: 'var(--color-charcoal-600)' }}>
                                {v.estimatedMinutes} phút · {(v.items || []).length} trạm dừng
                              </span>
                              {v.publicAt && (
                                <span style={{ fontSize: '0.73rem', color: '#1D4ED8', fontWeight: '600' }}>
                                  Công bố: {formatCurationDate(v.publicAt)}
                                </span>
                              )}
                            </div>

                            <div style={{ display: 'flex', alignItems: 'center', gap: '8px' }}>
                              {v.status === 'draft' && (
                                <button
                                  type="button"
                                  className="btn btn-primary btn-sm"
                                  onClick={async () => {
                                    await submitTourVersion(v.id);
                                    setVersionModalTour(null);
                                  }}
                                >
                                  <Send size={12} /> Gửi duyệt v{v.versionNo}
                                </button>
                              )}
                              <button
                                type="button"
                                className="btn btn-secondary btn-sm"
                                title="Nhân bản phiên bản này sang bản nháp mới để chỉnh sửa"
                                onClick={async () => {
                                  await createTourVersionDraft(versionModalTour.id, v.id);
                                  setVersionModalTour(null);
                                }}
                              >
                                <Copy size={12} /> Nhân bản sang bản nháp mới
                              </button>
                            </div>
                          </div>

                          <div style={{ fontSize: '0.82rem', color: 'var(--color-charcoal-800)' }}>
                            <strong>{v.title}</strong> — {v.description || 'Không có mô tả.'}
                          </div>

                          {stopNames.length > 0 && (
                            <div style={{ fontSize: '0.76rem', color: 'var(--color-charcoal-600)' }}>
                              <strong>Lộ trình:</strong> {stopNames.map((n, idx) => `${idx + 1}. ${n}`).join('  →  ')}
                            </div>
                          )}

                          {v.reviewNote && (
                            <div style={{
                              marginTop: '4px',
                              padding: '8px 12px',
                              borderRadius: '6px',
                              background: v.status === 'rejected' ? '#FEF2F2' : '#F8FAFC',
                              border: `1px solid ${v.status === 'rejected' ? '#FECACA' : 'var(--color-paper-border)'}`,
                              fontSize: '0.78rem',
                              color: v.status === 'rejected' ? '#991B1B' : 'var(--color-charcoal-700)'
                            }}>
                              <strong>Phản hồi Giám tuyển:</strong> {v.reviewNote}
                            </div>
                          )}
                        </div>
                      );
                    })}
                </div>
              </div>
            </div>

            <div className="modal-footer">
              <button type="button" className="btn btn-secondary" onClick={() => setVersionModalTour(null)}>Đóng</button>
            </div>
          </div>
        </div>,
        document.body
      )}
    </div>
  );
}

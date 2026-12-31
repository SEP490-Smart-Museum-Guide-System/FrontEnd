import React, { useState, useEffect, useRef } from 'react';
import ActionGroup from '../common/ActionGroup';
import WithdrawVersionModal from './WithdrawVersionModal';
import { createPortal } from 'react-dom';
import { alertAppDialog, confirmAppDialog } from '../common/appDialogs';
import { useApp, formatCurationDate } from '../../context/AppContext';
import { allPages, backend, getLiveApprovedVersion, summarizeTourActiveVersions } from '../../services/backend';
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
  Pencil,
  ZoomIn,
  ZoomOut,
  Maximize2,
  Trash2,
  GitBranch,
  PauseCircle,
  PlayCircle,
  Archive,
  RotateCcw,
  Map as MapIcon
} from 'lucide-react';

export default function TourManager() {
  const { tours, loading, addTour, updateTour, publishTour, deleteTour, deleteTourVersionDraft, submitTourVersion, createTourVersionDraft, updateTourVersionDraft, withdrawTourVersion, updateTourOperationalStatus, exhibitions, artifacts, museums, currentMuseum, setSelectedMuseumId, currentRole } = useApp();
  const canAuthorTour = currentRole === 'administrator' || currentRole === 'museumStaff';
  const canGovernPublished = currentRole === 'administrator' || currentRole === 'curator';
  const museumTours = tours.filter(item => String(item.museumId) === String(currentMuseum?.id));
  const museumExhibitions = exhibitions.filter(item => String(item.museumId) === String(currentMuseum?.id));
  const museumArtifacts = artifacts.filter(item => String(item.museumId) === String(currentMuseum?.id));
  const [activeSection, setActiveSection] = useState('tours'); // 'tours' | 'exhibitions'
  const [tourFilter, setTourFilterState] = useState(() => {
    try {
      const saved = sessionStorage.getItem('smgs_tour_filter');
      if (saved && ['public', 'unpublished', 'paused', 'archived', 'all'].includes(saved)) return saved;
    } catch (_) { }
    return 'public';
  });
  const [versionFilter, setVersionFilter] = useState(null); // null | 'draft' | 'submitted' | 'scheduled' | 'rejected'
  const setTourFilter = (next) => {
    setVersionFilter(null);
    setTourFilterState(next);
    try { sessionStorage.setItem('smgs_tour_filter', next); } catch (_) { }
  };
  const [isCreatingTour, setIsCreatingTour] = useState(false);
  const [contentLang, setContentLang] = useState('vi'); // 'vi' | 'en'
  const [editorTab, setEditorTab] = useState('info'); // 'info' | 'stops'
  const [artifactSearch, setArtifactSearch] = useState('');
  const [editingTour, setEditingTour] = useState(null);
  const [isSubmittingForm, setIsSubmittingForm] = useState(false);
  const [busyTourId, setBusyTourId] = useState(null);

  // Topics for the current museum
  const [topicsList, setTopicsList] = useState([]);
  const [statusSummary, setStatusSummary] = useState(null);
  const [versionModalTour, setVersionModalTour] = useState(null);
  const [withdrawTarget, setWithdrawTarget] = useState(null); // { tourTitle, versionId, versionNo, activeVisitorCount }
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
  const DURATION_PRESETS = [15, 30, 45, 60, 90, 120];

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

  const openVersionHistory = (tour, focusVersionId = null) => {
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
    if (focusVersionId != null) {
      setTimeout(() => {
        document.getElementById(`tour-version-card-${focusVersionId}`)?.scrollIntoView({ behavior: 'smooth', block: 'center' });
      }, 90);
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
      setEditorTab('stops');
      alertAppDialog('Vui lòng chọn ít nhất 1 hiện vật làm trạm dừng cho hành trình.', { title: 'Chưa chọn trạm dừng hiện vật' });
      return;
    }
    const maintenanceStops = tourForm.selectedArtifacts
      .map(id => museumArtifacts.find(a => a.id === id))
      .filter(a => !a || a.isActive === false);
    if (maintenanceStops.length > 0) {
      setEditorTab('stops');
      const names = maintenanceStops.map(a => a?.name).filter(Boolean).join(', ');
      alertAppDialog(
        `Lộ trình đang chứa ${maintenanceStops.length} hiện vật tạm bảo trì${names ? ` (${names})` : ''}. Vui lòng bấm "Gỡ ${maintenanceStops.length} trạm bảo trì" hoặc bỏ chọn hiện vật này trước khi lưu bản nháp.`,
        { title: 'Không thể lưu trạm đang tạm bảo trì' }
      );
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

  const openTourEditor = (tour, customSourceVersion = null) => {
    if ((tour.operationalStatus || 'active') === 'archived') {
      alertAppDialog(
        `Tuyến "${tour.title}" đang ở trạng thái Đã lưu trữ. Hãy khôi phục tuyến trước khi tạo hoặc chỉnh sửa bản nháp.`,
        { title: 'Tuyến đang được lưu trữ' }
      );
      return;
    }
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
    const editSource = customSourceVersion || draftVer || (latestVer?.status === 'rejected' ? latestVer : null);
    const sourceArtifacts = editSource?.items?.length
      ? editSource.items.slice().sort((a, b) => a.orderNo - b.orderNo).map(i => i.artifactId)
      : (tour.artifacts || []);
    const sourceDuration = editSource?.estimatedMinutes
      ? `${editSource.estimatedMinutes} phút`
      : tour.duration;

    setEditingTour(tour);
    setContentLang('vi');
    setArtifactSearch('');
    const hasInactiveStop = sourceArtifacts.some(id => {
      const found = museumArtifacts.find(a => a.id === id);
      return !found || found.isActive === false;
    });
    setEditorTab(hasInactiveStop ? 'stops' : 'info');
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
            {currentMuseum?.name ? `${currentMuseum.name} · ` : ''}Quản lý các tuyến tham quan và vòng đời phiên bản của bảo tàng.
          </p>
        </div>

        <div style={{ display: 'flex', gap: '12px', alignItems: 'center', flexWrap: 'wrap' }}>
          {currentRole === 'administrator' && museums.length > 0 && (
            <select
              className="form-select"
              aria-label="Chọn bảo tàng quản lý tuyến"
              value={currentMuseum?.id || ''}
              onChange={(e) => {
                setVersionFilter(null);
                setSelectedMuseumId(Number(e.target.value));
              }}
              style={{ minWidth: '250px', maxWidth: '320px' }}
            >
              <option value="" disabled>Chọn bảo tàng</option>
              {museums.map(m => {
                const count = tours.filter(t => String(t.museumId) === String(m.id)).length;
                return (
                  <option key={m.id} value={m.id}>
                    {m.name} ({count} tuyến)
                  </option>
                );
              })}
            </select>
          )}
          {canAuthorTour && (
            <button
              type="button"
              onClick={() => {
                setEditingTour(null);
                setContentLang('vi');
                setEditorTab('info');
                setArtifactSearch('');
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
          )}
        </div>
      </div>

      {/* Unified 2-Group Enterprise KPI Bar (WF-02 F04) */}
      {activeSection === 'tours' && statusSummary && (() => {
        const totalTours = museumTours.length > 0
          ? museumTours.length
          : (statusSummary.totalTours ?? 0);
        const totalActiveVisitors = museumTours.reduce((sum, t) => sum + (t.activeVisitorCount || 0), 0);
        const totalCompletedVisits = museumTours.reduce((sum, t) => sum + (t.completedVisitCount || 0), 0);

        const tourAndVisitorStats = [
          { label: 'Tổng số tuyến', value: totalTours, unit: 'tuyến', dot: '#6F221F', color: '#2C1810' },
          {
            label: 'Tổng khách đang đi',
            value: totalActiveVisitors,
            unit: 'khách',
            dot: '#16A34A',
            color: totalActiveVisitors > 0 ? '#15803D' : '#2C1810'
          },
          { label: 'Tổng lượt hoàn thành', value: totalCompletedVisits, unit: 'lượt', dot: '#9A6B2F', color: '#2C1810' }
        ];

        const versionStats = [
          { filterKey: 'draft', label: 'Bản nháp', value: statusSummary.draftCount ?? 0, unit: 'phiên bản', dot: '#64748B', color: '#334155' },
          { filterKey: 'submitted', label: 'Chờ phê duyệt', value: statusSummary.submittedCount ?? 0, unit: 'phiên bản', dot: '#D97706', color: '#B45309' },
          { filterKey: 'scheduled', label: 'Hẹn giờ công bố', value: statusSummary.scheduledApprovalCount ?? 0, unit: 'phiên bản', dot: '#2563EB', color: '#1D4ED8' },
          { filterKey: 'rejected', label: 'Bị từ chối', value: statusSummary.rejectedCount ?? 0, unit: 'phiên bản', dot: '#DC2626', color: '#991B1B' }
        ];

        const renderKpiGroup = (groupTitle, items, flexRule, interactive = false) => (
          <div
            style={{
              flex: flexRule,
              minWidth: 0,
              background: '#FFFFFF',
              border: '1px solid #EAE0D8',
              borderRadius: '12px',
              overflow: 'hidden',
              boxShadow: '0 1px 2px rgba(44, 24, 16, 0.04)',
              display: 'flex',
              flexDirection: 'column'
            }}
          >
            <div
              style={{
                padding: '7px 16px',
                background: '#FAF6F2',
                borderBottom: '1px solid #EFE7E1',
                fontSize: '0.67rem',
                fontWeight: '800',
                letterSpacing: '0.07em',
                textTransform: 'uppercase',
                color: '#7A6860',
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'space-between',
                gap: '8px'
              }}
            >
              <span>{groupTitle}</span>
              {interactive && (
                <span style={{ fontSize: '0.63rem', fontWeight: '600', textTransform: 'none', letterSpacing: 0, color: '#9A887E' }}>
                  Bấm để lọc nhanh
                </span>
              )}
            </div>
            <div
              style={{
                display: 'grid',
                gridTemplateColumns: `repeat(${items.length}, minmax(0, 1fr))`
              }}
            >
              {items.map((stat, idx) => {
                const isSelected = interactive && stat.filterKey && versionFilter === stat.filterKey;
                const cellStyle = {
                  padding: '12px 11px',
                  borderRight: idx < items.length - 1 ? '1px solid #F1E9E2' : 'none',
                  borderTop: 'none',
                  borderBottom: 'none',
                  borderLeft: 'none',
                  background: isSelected ? '#FDF6F0' : 'transparent',
                  boxShadow: isSelected ? 'inset 0 -2.5px 0 #6F221F' : 'none',
                  display: 'flex',
                  flexDirection: 'column',
                  justifyContent: 'space-between',
                  gap: '6px',
                  minWidth: 0,
                  textAlign: 'left',
                  cursor: interactive ? 'pointer' : 'default',
                  transition: 'background 0.15s ease'
                };
                const cellContent = (
                  <>
                    <div style={{ display: 'flex', alignItems: 'center', gap: '5px', minWidth: 0 }}>
                      <span style={{ width: '6px', height: '6px', borderRadius: '50%', background: stat.dot, flexShrink: 0 }} />
                      <span
                        style={{
                          fontSize: '0.66rem',
                          fontWeight: '700',
                          color: isSelected ? '#6F221F' : '#6B564D',
                          textTransform: 'uppercase',
                          letterSpacing: '0.015em',
                          lineHeight: 1.3
                        }}
                        title={stat.label}
                      >
                        {stat.label}
                      </span>
                    </div>
                    <div style={{ display: 'flex', alignItems: 'baseline', gap: '5px', flexWrap: 'wrap' }}>
                      <span style={{ fontSize: '1.4rem', fontWeight: '800', color: stat.color, lineHeight: 1.1 }}>
                        {stat.value}
                      </span>
                      <span style={{ fontSize: '0.75rem', fontWeight: '500', color: '#7A6860' }}>
                        {stat.unit}
                      </span>
                    </div>
                  </>
                );
                if (interactive && stat.filterKey) {
                  return (
                    <button
                      key={stat.label}
                      type="button"
                      onClick={() => setVersionFilter(prev => (prev === stat.filterKey ? null : stat.filterKey))}
                      title={isSelected ? `Bấm để bỏ lọc ${stat.label}` : `Lọc các tuyến đang có phiên bản ${stat.label.toLowerCase()}`}
                      style={cellStyle}
                    >
                      {cellContent}
                    </button>
                  );
                }
                return (
                  <div key={stat.label} style={cellStyle}>
                    {cellContent}
                  </div>
                );
              })}
            </div>
          </div>
        );

        return (
          <div
            style={{
              display: 'flex',
              flexWrap: 'wrap',
              gap: '14px',
              marginBottom: '20px'
            }}
          >
            {renderKpiGroup('Tổng quan tuyến tham quan', tourAndVisitorStats, '3.7 1 420px', false)}
            {renderKpiGroup('Tiến độ kiểm duyệt phiên bản', versionStats, '4.3 1 470px', true)}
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

      {activeSection === 'tours' && museumTours.length > 0 && (() => {
        const nowMs = Date.now();
        const hasLiveVersion = t =>
          (t.versions || []).some(v => v.status === 'approved' && v.publicAt && new Date(v.publicAt).getTime() <= nowMs)
          || t.status === 'published';

        const isTourArchived = t => (t.operationalStatus || 'active') === 'archived';
        const isTourPaused = t => !isTourArchived(t) && ((t.operationalStatus || 'active') === 'paused' || (hasLiveVersion(t) && (t.unavailableStopCount || 0) > 0));
        const isTourPublic = t => !isTourArchived(t) && !isTourPaused(t) && hasLiveVersion(t);
        const isTourUnpublished = t => !isTourArchived(t) && !isTourPaused(t) && !hasLiveVersion(t);

        const matchesVersionFilter = t => {
          if (!versionFilter || isTourArchived(t)) return false;
          const vers = t.versions || [];
          if (versionFilter === 'draft') return vers.some(v => v.status === 'draft');
          if (versionFilter === 'submitted') return vers.some(v => v.status === 'submitted');
          if (versionFilter === 'scheduled') {
            return vers.some(v => v.status === 'approved' && v.publicAt && new Date(v.publicAt).getTime() > nowMs);
          }
          if (versionFilter === 'rejected') return vers.some(v => v.status === 'rejected');
          return false;
        };

        const publicCount = museumTours.filter(isTourPublic).length;
        const unpublishedCount = museumTours.filter(isTourUnpublished).length;
        const pausedCount = museumTours.filter(isTourPaused).length;
        const archivedCount = museumTours.filter(isTourArchived).length;
        const visibleTours = versionFilter
          ? museumTours.filter(matchesVersionFilter)
          : (tourFilter === 'public'
            ? museumTours.filter(isTourPublic)
            : tourFilter === 'unpublished'
              ? museumTours.filter(isTourUnpublished)
              : tourFilter === 'paused'
                ? museumTours.filter(isTourPaused)
                : tourFilter === 'archived'
                  ? museumTours.filter(isTourArchived)
                  : museumTours);

        const versionFilterLabels = {
          draft: 'Bản nháp',
          submitted: 'Chờ phê duyệt',
          scheduled: 'Hẹn giờ công bố',
          rejected: 'Bị từ chối'
        };

        return (
          <>
            <div style={{ marginBottom: '16px' }}>
              <div style={{ display: 'flex', alignItems: 'center', gap: '8px', flexWrap: 'wrap' }}>
                {[
                  { key: 'public', label: `Đang công khai (${publicCount})` },
                  { key: 'unpublished', label: `Chưa công bố (${unpublishedCount})` },
                  { key: 'paused', label: `Tạm ngưng (${pausedCount})` },
                  { key: 'archived', label: `Đã lưu trữ (${archivedCount})` },
                  { key: 'all', label: `Tất cả (${museumTours.length})` }
                ].map(tab => {
                  const selected = !versionFilter && tourFilter === tab.key;
                  return (
                    <button
                      key={tab.key}
                      type="button"
                      onClick={() => setTourFilter(tab.key)}
                      style={{
                        padding: '6px 14px',
                        borderRadius: '999px',
                        fontSize: '0.8rem',
                        fontWeight: selected ? '700' : '600',
                        cursor: 'pointer',
                        border: selected ? '1px solid #6F221F' : '1px solid #E5D8D0',
                        background: selected ? '#6F221F' : '#FFFFFF',
                        color: selected ? '#FFFFFF' : '#5C4A42'
                      }}
                    >
                      {tab.label}
                    </button>
                  );
                })}
              </div>
              {versionFilter ? (
                <div style={{ marginTop: '8px', display: 'flex', alignItems: 'center', gap: '8px', flexWrap: 'wrap', fontSize: '0.78rem', color: '#5C4A42' }}>
                  <span>
                    Đang lọc các tuyến có phiên bản <strong style={{ color: '#6F221F' }}>{versionFilterLabels[versionFilter]}</strong> ({visibleTours.length} tuyến).
                  </span>
                  <button
                    type="button"
                    onClick={() => setVersionFilter(null)}
                    style={{
                      padding: '2px 9px',
                      borderRadius: '999px',
                      border: '1px solid #E5D8D0',
                      background: '#FFFFFF',
                      color: '#6F221F',
                      fontSize: '0.73rem',
                      fontWeight: '700',
                      cursor: 'pointer'
                    }}
                  >
                    Bỏ lọc ×
                  </button>
                </div>
              ) : (
                <p style={{ margin: '8px 2px 0', fontSize: '0.78rem', color: '#7A6860', lineHeight: 1.45 }}>
                  {{
                    public: 'Các tuyến đang mở và hiển thị cho khách tham quan.',
                    unpublished: 'Các tuyến chưa có phiên bản công khai nào (mới tạo bản nháp, chờ duyệt lần đầu, bị từ chối hoặc đã thu hồi toàn bộ).',
                    paused: 'Các tuyến tạm dừng nhận khách mới (do bảo tàng tạm ngưng hoặc có hiện vật bảo trì); khách đang đi vẫn tiếp tục đến hết hành trình.',
                    archived: 'Các tuyến đã đóng và ẩn khỏi ứng dụng khách, vẫn giữ nguyên lịch sử tham quan và số liệu thống kê để đối chiếu (có thể khôi phục khi cần).',
                    all: 'Toàn bộ các tuyến tham quan thuộc bảo tàng ở mọi trạng thái vận hành.'
                  }[tourFilter]}
                </p>
              )}
            </div>

            {visibleTours.length === 0 ? (
              <div className="card" style={{ padding: '32px 20px', textAlign: 'center', color: 'var(--color-charcoal-500)', fontSize: '0.86rem' }}>
                {versionFilter
                  ? `Hiện không có tuyến nào đang có phiên bản ở trạng thái "${versionFilterLabels[versionFilter]}".`
                  : ({
                    public: 'Hiện chưa có tuyến tham quan nào đang công khai.',
                    unpublished: 'Hiện không có tuyến nào đang ở trạng thái chưa công bố.',
                    paused: 'Hiện không có tuyến nào đang tạm ngưng.',
                    archived: 'Chưa có tuyến tham quan nào được lưu trữ.',
                    all: 'Bảo tàng chưa có tuyến tham quan nào.'
                  }[tourFilter] || 'Không có tuyến tham quan nào trong mục này.')}
              </div>
            ) : (
              <div className="business-grid">
                {visibleTours.map(tour => {
                  const sortedVersions = (tour.versions || []).slice().sort((a, b) => (b.versionNo || 0) - (a.versionNo || 0));
                  const draftVersion = sortedVersions.find(v => v.status === 'draft');
                  const submittedVersion = sortedVersions.find(v => v.status === 'submitted');
                  const liveApprovedVersion = getLiveApprovedVersion(sortedVersions, nowMs);
                  const scheduledApprovedVersion = sortedVersions.find(v => {
                    if (v.status !== 'approved' || !v.publicAt) return false;
                    const ms = new Date(v.publicAt).getTime();
                    return Number.isFinite(ms) && ms > nowMs;
                  }) || null;
                  const approvedVersion = liveApprovedVersion || scheduledApprovedVersion;
                  const latestVersion = sortedVersions[0] || null;
                  const hasSubmittedVersion = !!submittedVersion;
                  const latestRejectedVersion = !draftVersion && !submittedVersion && latestVersion?.status === 'rejected'
                    ? latestVersion
                    : null;
                  const latestWithdrawnVersion = !draftVersion && !submittedVersion && !approvedVersion && latestVersion?.status === 'withdrawn'
                    ? latestVersion
                    : null;
                  const isScheduledFuture = !!scheduledApprovedVersion;
                  const copySourceVersion = draftVersion || latestRejectedVersion || liveApprovedVersion || scheduledApprovedVersion || latestVersion || null;
                  const isTourBusy = busyTourId === tour.id;
                  const opStatus = tour.operationalStatus || 'active';
                  const isArchivedTour = opStatus === 'archived';
                  const isManualPaused = opStatus === 'paused';
                  const unavailableStops = liveApprovedVersion
                    ? (liveApprovedVersion.unavailableStopCount ?? tour.unavailableStopCount ?? 0)
                    : 0;
                  const draftUnavailableStops = draftVersion
                    ? (draftVersion.unavailableStopCount ?? 0)
                    : (!liveApprovedVersion && !submittedVersion && !scheduledApprovedVersion
                      ? (tour.unavailableStopCount || 0)
                      : 0);
                  const submittedUnavailableStops = submittedVersion
                    ? (submittedVersion.unavailableStopCount ?? 0)
                    : 0;
                  const hasMaintenancePause = !!liveApprovedVersion && unavailableStops > 0;
                  const hasDraftMaintenanceWarning = (!!draftVersion && draftUnavailableStops > 0)
                    || (!liveApprovedVersion && !draftVersion && draftUnavailableStops > 0);
                  const hasSubmittedMaintenanceWarning = !!submittedVersion && submittedUnavailableStops > 0;
                  // Prioritize the live public version's content on the card when the tour is already published,
                  // so card title/duration/stops always match its primary operational badge.
                  const displayVersion = liveApprovedVersion || draftVersion || submittedVersion || scheduledApprovedVersion || latestVersion || null;
                  const displayTitle = displayVersion?.title || tour.title;
                  const displayDescription = displayVersion?.description ?? (tour.description || '');
                  const displayMinutes = displayVersion?.estimatedMinutes ?? tour.estimatedMinutes;
                  const displayDuration = displayMinutes ? `${displayMinutes} phút` : tour.duration;
                  const displayArtifactIds = displayVersion?.items?.length
                    ? displayVersion.items.slice().sort((a, b) => a.orderNo - b.orderNo).map(i => i.artifactId)
                    : (tour.artifacts || []);
                  const displayStopsCount = displayArtifactIds.length;
                  const topicText = getTourTopicNames({ ...tour, artifacts: displayArtifactIds }).join(' • ') || 'Tuyến tổng quát';

                  return (
                    <div key={tour.id} className="card business-card" style={{ display: 'flex', flexDirection: 'column' }}>
                      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', marginBottom: '12px', gap: '12px' }}>
                        <div
                          style={{ display: 'flex', alignItems: 'flex-start', gap: '6px', flex: 1, minWidth: 0 }}
                          title={topicText}
                        >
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
                            {topicText}
                          </span>
                        </div>
                        <div style={{ display: 'flex', flexDirection: 'column', alignItems: 'flex-end', gap: '4px', flexShrink: 0 }}>
                          {isArchivedTour ? (
                            <span className="badge-status" style={{ whiteSpace: 'nowrap', background: '#F3F4F6', color: '#374151', border: '1px solid #D1D5DB' }}>
                              Đã lưu trữ{approvedVersion ? ` (v${approvedVersion.versionNo})` : ''}
                            </span>
                          ) : (isManualPaused || hasMaintenancePause) ? (
                            <span className="badge-status" style={{ whiteSpace: 'nowrap', background: '#FEF3C7', color: '#92400E', border: '1px solid #FCD34D' }}>
                              Tạm ngưng{liveApprovedVersion ? ` (v${liveApprovedVersion.versionNo})` : ''}
                            </span>
                          ) : liveApprovedVersion ? (
                            <span className="badge-status badge-published" style={{ whiteSpace: 'nowrap' }}>
                              Đang công khai (v{liveApprovedVersion.versionNo})
                            </span>
                          ) : draftVersion ? (
                            <span className="badge-status badge-draft" style={{ whiteSpace: 'nowrap' }}>
                              Bản nháp (v{draftVersion.versionNo})
                            </span>
                          ) : hasSubmittedVersion ? (
                            <span className="badge-status badge-gold" style={{ whiteSpace: 'nowrap' }}>
                              Chờ duyệt (v{submittedVersion.versionNo})
                            </span>
                          ) : latestRejectedVersion ? (
                            <span className="badge-status" style={{ whiteSpace: 'nowrap', background: '#FEE2E2', color: '#B91C1C', border: '1px solid #FCA5A5' }}>
                              Bị từ chối (v{latestRejectedVersion.versionNo})
                            </span>
                          ) : latestWithdrawnVersion ? (
                            <span className="badge-status" style={{ whiteSpace: 'nowrap', background: '#FEF2F2', color: '#991B1B', border: '1px solid #FCA5A5' }}>
                              Đã thu hồi (v{latestWithdrawnVersion.versionNo})
                            </span>
                          ) : scheduledApprovedVersion ? (
                            <span className="badge-status badge-gold" style={{ whiteSpace: 'nowrap' }}>
                              Hẹn giờ công bố (v{scheduledApprovedVersion.versionNo})
                            </span>
                          ) : (
                            <span className={`badge-status ${tour.status === 'published' ? 'badge-published' : 'badge-draft'}`} style={{ whiteSpace: 'nowrap' }}>
                              {tour.status === 'published' ? 'Đang công khai' : 'Bản nháp'}
                            </span>
                          )}
                        </div>
                      </div>

                      <div style={{ flex: 1, display: 'flex', flexDirection: 'column' }}>
                        <h3 style={{ fontSize: '1.125rem', fontWeight: '700', marginBottom: '8px', color: 'var(--color-charcoal-900)' }}>
                          {displayTitle}
                        </h3>

                        {isArchivedTour && (
                          <div style={{ marginBottom: '12px', padding: '8px 10px', borderRadius: '6px', background: '#F3F4F6', border: '1px solid #D1D5DB', fontSize: '0.77rem', color: '#374151', lineHeight: 1.45 }}>
                            <strong>Đã lưu trữ:</strong> Tuyến không còn mở cho khách mới; lịch sử và số liệu vẫn được giữ nguyên để đối chiếu.
                          </div>
                        )}

                        {!isArchivedTour && (hasMaintenancePause || isManualPaused) && (
                          <div style={{ marginBottom: '12px', padding: '8px 10px', borderRadius: '6px', background: '#FFFBEB', border: '1px solid #FDE68A', fontSize: '0.77rem', color: '#92400E', lineHeight: 1.45 }}>
                            {hasMaintenancePause ? (
                              <><strong>⚠ {unavailableStops} trạm đang tạm bảo trì:</strong> Tuyến tạm ngưng nhận khách mới (khách đang đi được miễn trạm bảo trì). Hãy mở lại hiện vật hoặc tạo phiên bản mới thay thế.</>
                            ) : (
                              <><strong>Tuyến đang tạm ngưng:</strong> Không nhận lượt khách mới cho đến khi được mở lại.</>
                            )}
                          </div>
                        )}

                        {!isArchivedTour && hasDraftMaintenanceWarning && (
                          <div style={{ marginBottom: '12px', padding: '8px 10px', borderRadius: '6px', background: '#FFFBEB', border: '1px solid #FDE68A', fontSize: '0.77rem', color: '#92400E', lineHeight: 1.45 }}>
                            <strong>⚠ Bản nháp{draftVersion ? ` v${draftVersion.versionNo}` : ''} có {draftUnavailableStops} trạm đang tạm bảo trì:</strong> Hãy thay thế hiện vật đang tạm bảo trì trong bản nháp trước khi gửi Giám tuyển phê duyệt.
                          </div>
                        )}

                        {!isArchivedTour && !hasDraftMaintenanceWarning && hasSubmittedMaintenanceWarning && (
                          <div style={{ marginBottom: '12px', padding: '8px 10px', borderRadius: '6px', background: '#FFFBEB', border: '1px solid #FDE68A', fontSize: '0.77rem', color: '#92400E', lineHeight: 1.45 }}>
                            <strong>⚠ Bản chờ duyệt v{submittedVersion.versionNo} có {submittedUnavailableStops} trạm đang tạm bảo trì:</strong> Cần mở trưng bày lại hiện vật hoặc hiệu đính trước khi phê duyệt công bố.
                          </div>
                        )}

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

                        {latestWithdrawnVersion && (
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
                            <strong>Giám tuyển đã thu hồi v{latestWithdrawnVersion.versionNo}:</strong>{' '}
                            {latestWithdrawnVersion.withdrawReason || 'Phiên bản này đã bị thu hồi; hãy tạo bản nháp mới để hiệu đính và gửi duyệt lại.'}
                          </div>
                        )}

                        {isScheduledFuture && scheduledApprovedVersion && (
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
                            <strong>Đã duyệt v{scheduledApprovedVersion.versionNo} · Hẹn công bố:</strong>{' '}
                            {formatCurationDate(scheduledApprovedVersion.publicAt)}
                          </div>
                        )}

                        {liveApprovedVersion && draftVersion && (
                          <div style={{
                            marginBottom: '12px',
                            padding: '7px 10px',
                            borderRadius: '6px',
                            background: '#F8FAFC',
                            border: '1px solid #E2E8F0',
                            fontSize: '0.76rem',
                            color: '#334155',
                            lineHeight: 1.45
                          }}>
                            <strong>Bản nháp v{draftVersion.versionNo}:</strong>{' '}
                            {draftVersion.title && draftVersion.title !== displayTitle ? `${draftVersion.title} · ` : ''}
                            {draftVersion.estimatedMinutes || displayMinutes} phút · {(draftVersion.items || []).length} trạm dừng
                          </div>
                        )}

                        {liveApprovedVersion && !draftVersion && submittedVersion && (
                          <div style={{
                            marginBottom: '12px',
                            padding: '7px 10px',
                            borderRadius: '6px',
                            background: '#FFFBEB',
                            border: '1px solid #FDE68A',
                            fontSize: '0.76rem',
                            color: '#92400E',
                            lineHeight: 1.45
                          }}>
                            <strong>Chờ duyệt v{submittedVersion.versionNo}:</strong>{' '}
                            {submittedVersion.title && submittedVersion.title !== displayTitle ? `${submittedVersion.title} · ` : ''}
                            {submittedVersion.estimatedMinutes || displayMinutes} phút · {(submittedVersion.items || []).length} trạm dừng
                          </div>
                        )}

                        <p
                          title={displayDescription || undefined}
                          style={{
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
                          {displayDescription}
                        </p>

                        <div style={{ display: 'flex', flexDirection: 'column', gap: '8px', fontSize: '0.8125rem', color: 'var(--color-charcoal-700)', background: '#F8F5EE', padding: '12px 14px', borderRadius: '8px', marginBottom: '16px' }}>
                          <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: '8px' }}>
                            <div style={{ display: 'flex', alignItems: 'center', gap: '6px' }}>
                              <Clock size={14} color="var(--color-burgundy-700)" style={{ flexShrink: 0 }} />
                              <span>{displayDuration}</span>
                            </div>
                            <div style={{ display: 'flex', alignItems: 'center', gap: '6px' }}>
                              <Layers size={14} color="var(--color-burgundy-700)" style={{ flexShrink: 0 }} />
                              <span>{displayStopsCount} trạm dừng</span>
                            </div>
                          </div>
                          <div style={{ display: 'flex', alignItems: 'center', gap: '6px' }}>
                            <GitBranch size={14} color="var(--color-burgundy-700)" style={{ flexShrink: 0 }} />
                            <span>Tổng số phiên bản của tuyến: <strong style={{ color: 'var(--color-charcoal-900)' }}>{sortedVersions.length}</strong></span>
                          </div>
                          {(() => {
                            const activeCount = tour.activeVisitorCount || 0;
                            const completedCount = tour.completedVisitCount || 0;
                            const liveLabel = isArchivedTour
                              ? 'lưu trữ'
                              : ((isManualPaused || hasMaintenancePause) ? 'tạm ngưng' : 'công khai');
                            const activeSummary = summarizeTourActiveVersions(
                              sortedVersions,
                              liveApprovedVersion?.id ?? null,
                              { liveLabel }
                            );
                            return (
                              <>
                                <div style={{ display: 'flex', alignItems: 'center', gap: '6px', flexWrap: 'wrap' }}>
                                  <Users size={14} color={activeCount > 0 ? '#16A34A' : 'var(--color-burgundy-700)'} style={{ flexShrink: 0 }} />
                                  <span style={{ lineHeight: 1.35 }}>
                                    <span>{completedCount} lượt hoàn thành · </span>
                                    {activeCount > 0 ? (
                                      <button
                                        type="button"
                                        onClick={() => openVersionHistory(tour)}
                                        title={activeSummary.tooltip}
                                        style={{
                                          background: 'none',
                                          border: 'none',
                                          padding: 0,
                                          margin: 0,
                                          font: 'inherit',
                                          fontWeight: '700',
                                          color: '#15803D',
                                          cursor: 'pointer'
                                        }}
                                      >
                                        {activeCount} khách đang đi
                                      </button>
                                    ) : (
                                      <span>0 khách đang đi</span>
                                    )}
                                  </span>
                                </div>
                                {activeSummary.cardBadges.length > 0 && (
                                  <div
                                    title={activeSummary.tooltip}
                                    style={{
                                      display: 'flex',
                                      alignItems: 'center',
                                      justifyContent: 'space-between',
                                      gap: '8px',
                                      paddingTop: '8px',
                                      marginTop: '2px',
                                      borderTop: '1px solid #EAE0D5'
                                    }}
                                  >
                                    <div style={{ display: 'flex', alignItems: 'center', flexWrap: 'wrap', gap: '6px', minWidth: 0 }}>
                                      {activeSummary.cardBadges.map(badge => {
                                        const toneStyles = {
                                          live: { bg: '#ECFDF3', color: '#15803D', border: '#BBF7D0' },
                                          paused: { bg: '#FFFBEB', color: '#92400E', border: '#FDE68A' },
                                          archived: { bg: '#F3F4F6', color: '#374151', border: '#D1D5DB' },
                                          old: { bg: '#FFFBEB', color: '#B45309', border: '#FDE68A' },
                                          withdrawn: { bg: '#FEF2F2', color: '#B91C1C', border: '#FECACA' }
                                        }[badge.tone] || { bg: '#FFFBEB', color: '#B45309', border: '#FDE68A' };
                                        return (
                                          <button
                                            key={badge.key}
                                            type="button"
                                            title={badge.title}
                                            onClick={() => openVersionHistory(tour, badge.versionId)}
                                            style={{
                                              display: 'inline-flex',
                                              alignItems: 'center',
                                              padding: '2px 8px',
                                              borderRadius: '999px',
                                              background: toneStyles.bg,
                                              color: toneStyles.color,
                                              border: `1px solid ${toneStyles.border}`,
                                              fontSize: '0.71rem',
                                              fontWeight: '700',
                                              lineHeight: 1.4,
                                              cursor: 'pointer',
                                              whiteSpace: 'nowrap'
                                            }}
                                          >
                                            {badge.text}
                                          </button>
                                        );
                                      })}
                                    </div>
                                    <button
                                      type="button"
                                      onClick={() => openVersionHistory(tour, activeSummary.nonLiveActiveVersions[0]?.id ?? activeSummary.liveActiveVersion?.id ?? null)}
                                      style={{
                                        background: 'none',
                                        border: 'none',
                                        padding: 0,
                                        margin: 0,
                                        font: 'inherit',
                                        fontSize: '0.72rem',
                                        fontWeight: '600',
                                        color: '#7A6860',
                                        cursor: 'pointer',
                                        flexShrink: 0,
                                        whiteSpace: 'nowrap'
                                      }}
                                    >
                                      Xem ›
                                    </button>
                                  </div>
                                )}
                              </>
                            );
                          })()}
                        </div>

                        <div className="tour-card-footer" style={{ borderTop: '1px solid var(--color-paper-border)', paddingTop: '12px', display: 'flex', alignItems: 'center', width: '100%' }}>
                          <ActionGroup visible={canAuthorTour ? 2 : 1}>
                            {canAuthorTour && (
                              <button
                                type="button"
                                className="btn btn-secondary btn-sm"
                                style={{ flex: 1, justifyContent: 'center', whiteSpace: 'nowrap' }}
                                disabled={isTourBusy || isArchivedTour}
                                onClick={() => openTourEditor(tour, draftVersion ? null : copySourceVersion)}
                              >
                                {latestRejectedVersion
                                  ? 'Hiệu đính lại'
                                  : (hasSubmittedVersion && !draftVersion
                                    ? 'Đang chờ duyệt'
                                    : (draftVersion
                                      ? (liveApprovedVersion ? `Chỉnh sửa v${draftVersion.versionNo}` : 'Chỉnh sửa')
                                      : 'Tạo bản mới'))}
                              </button>
                            )}
                            <button
                              type="button"
                              className="btn btn-secondary btn-sm"
                              style={{ flex: 1, justifyContent: 'center', whiteSpace: 'nowrap', display: 'inline-flex', alignItems: 'center', gap: '5px' }}
                              onClick={() => openVersionHistory(tour)}
                            >
                              <Eye size={13} /> Lịch sử
                            </button>
                            {canAuthorTour && !isArchivedTour && draftVersion && (
                              <button
                                type="button"
                                className="btn btn-primary btn-sm"
                                style={{ display: 'inline-flex', alignItems: 'center', gap: '8px' }}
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
                                <Send size={13} /> {isTourBusy ? 'Đang xử lý…' : `Gửi duyệt (v${draftVersion.versionNo})`}
                              </button>
                            )}
                            {canAuthorTour && !isArchivedTour && draftVersion && (tour.versions || []).length > 1 && (
                              <button
                                type="button"
                                className="btn btn-secondary btn-sm"
                                style={{ display: 'inline-flex', alignItems: 'center', gap: '8px', color: 'var(--color-danger)' }}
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
                                <Trash2 size={13} /> Hủy bản nháp (v{draftVersion.versionNo})
                              </button>
                            )}
                            {!isArchivedTour && (isManualPaused || (!!liveApprovedVersion && unavailableStops === 0)) && (
                              <button
                                type="button"
                                className="btn btn-secondary btn-sm"
                                style={{ display: 'inline-flex', alignItems: 'center', gap: '8px' }}
                                disabled={isTourBusy}
                                onClick={async () => {
                                  const nextStatus = isManualPaused ? 'active' : 'paused';
                                  const msg = isManualPaused
                                    ? `Mở lại hoạt động cho tuyến "${tour.title}"?`
                                    : `Tạm ngưng nhận khách mới cho tuyến "${tour.title}"? Khách đang đi dở vẫn có thể hoàn thành lượt hiện tại.`;
                                  if (await confirmAppDialog(msg, { title: isManualPaused ? 'Mở lại tuyến' : 'Tạm ngưng tuyến', confirmText: isManualPaused ? 'Mở lại' : 'Tạm ngưng' })) {
                                    setBusyTourId(tour.id);
                                    try {
                                      await updateTourOperationalStatus(tour.id, nextStatus, isManualPaused ? null : 'Bảo tàng chủ động tạm ngưng');
                                    } finally {
                                      setBusyTourId(null);
                                    }
                                  }
                                }}
                              >
                                {isManualPaused ? <PlayCircle size={13} color="#15803D" /> : <PauseCircle size={13} color="#B45309" />}
                                {isManualPaused ? 'Mở lại tuyến' : 'Tạm ngưng tuyến'}
                              </button>
                            )}
                            {isArchivedTour && canGovernPublished && (
                              <button
                                type="button"
                                className="btn btn-secondary btn-sm"
                                style={{ display: 'inline-flex', alignItems: 'center', gap: '8px', color: '#15803D' }}
                                disabled={isTourBusy}
                                onClick={async () => {
                                  if (await confirmAppDialog(`Khôi phục tuyến "${tour.title}" từ mục Đã lưu trữ về Đang hoạt động?`, { title: 'Khôi phục tuyến', confirmText: 'Khôi phục' })) {
                                    setBusyTourId(tour.id);
                                    try {
                                      await updateTourOperationalStatus(tour.id, 'active', 'Khôi phục tuyến từ kho lưu trữ');
                                    } finally {
                                      setBusyTourId(null);
                                    }
                                  }
                                }}
                              >
                                <RotateCcw size={13} /> Khôi phục tuyến
                              </button>
                            )}
                            {!isArchivedTour && canGovernPublished && (!!approvedVersion || tour.status === 'published' || (tour.completedVisitCount || 0) > 0) && (
                              <button
                                type="button"
                                className="btn btn-secondary btn-sm"
                                style={{ display: 'inline-flex', alignItems: 'center', gap: '8px' }}
                                disabled={isTourBusy}
                                onClick={async () => {
                                  const completedMsg = (tour.completedVisitCount || 0) > 0
                                    ? `Tuyến "${tour.title}" đã có ${tour.completedVisitCount} lượt hoàn thành. `
                                    : '';
                                  if (await confirmAppDialog(
                                    `${completedMsg}Chuyển tuyến "${tour.title}" sang mục "Đã lưu trữ" để ngừng mở cho khách mới mà vẫn giữ nguyên lịch sử phiên bản và số liệu đối chiếu?`,
                                    { title: 'Lưu trữ tuyến tham quan', confirmText: 'Lưu trữ tuyến' }
                                  )) {
                                    setBusyTourId(tour.id);
                                    try {
                                      await updateTourOperationalStatus(tour.id, 'archived', 'Đóng tuyến và lưu trữ lịch sử');
                                    } finally {
                                      setBusyTourId(null);
                                    }
                                  }
                                }}
                              >
                                <Archive size={13} /> Lưu trữ tuyến
                              </button>
                            )}
                            {(tour.completedVisitCount || 0) === 0 && (canGovernPublished || !(tour.status === 'published' || !!approvedVersion)) && (
                              <button
                                type="button"
                                className="btn btn-secondary btn-sm"
                                style={{ display: 'inline-flex', alignItems: 'center', gap: '8px', color: 'var(--color-danger)' }}
                                disabled={isTourBusy}
                                onClick={async () => {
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
                                <Trash2 size={13} /> {(tour.status === 'published' || !!approvedVersion) ? 'Gỡ hành trình' : 'Xóa hành trình nháp'}
                              </button>
                            )}
                          </ActionGroup>
                        </div>
                      </div>
                    </div>
                  );
                })}
              </div>
            )}
          </>
        );
      })()}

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
                          Tuyến hiện có {existingVersions.length} phiên bản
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
                  gridTemplateColumns: 'minmax(420px, 490px) 1fr',
                  gap: '20px',
                  flex: 1,
                  minHeight: 0,
                  overflow: 'hidden',
                  padding: '18px 20px',
                  background: '#FDFBF9'
                }}
              >
                {/* CỘT TRÁI: WORKSPACE 2 BƯỚC GỌN GÀNG (KHÔNG CUỘN LỒNG NHAU) */}
                {(() => {
                  const inactiveSelectedIds = tourForm.selectedArtifacts.filter(id => {
                    const found = museumArtifacts.find(a => a.id === id);
                    return !found || found.isActive === false;
                  });
                  const searchQuery = artifactSearch.trim().toLowerCase();
                  const filteredArtifacts = museumArtifacts.filter(art => {
                    if (!searchQuery) return true;
                    const topicsStr = getArtifactTopicNames(art).join(' ').toLowerCase();
                    return (art.name || '').toLowerCase().includes(searchQuery) || topicsStr.includes(searchQuery);
                  });

                  return (
                    <div style={{ display: 'flex', flexDirection: 'column', minHeight: 0, overflow: 'hidden', gap: '14px' }}>
                      {/* Thanh chuyển 2 bước gọn gàng */}
                      <div style={{
                        display: 'grid',
                        gridTemplateColumns: '1fr 1fr',
                        gap: '6px',
                        padding: '4px',
                        borderRadius: '10px',
                        background: '#F1EAE2',
                        border: '1px solid #E5DBD0',
                        flexShrink: 0
                      }}>
                        <button
                          type="button"
                          onClick={() => setEditorTab('info')}
                          style={{
                            border: 'none',
                            borderRadius: '7px',
                            padding: '8px 12px',
                            fontSize: '0.8rem',
                            fontWeight: '700',
                            cursor: 'pointer',
                            display: 'flex',
                            alignItems: 'center',
                            justifyContent: 'center',
                            gap: '7px',
                            background: editorTab === 'info' ? '#FFFFFF' : 'transparent',
                            color: editorTab === 'info' ? '#6F221F' : '#6B564D',
                            boxShadow: editorTab === 'info' ? '0 1px 3px rgba(44,24,16,0.1)' : 'none',
                            transition: 'all 0.15s'
                          }}
                        >
                          <span style={{
                            width: '18px',
                            height: '18px',
                            borderRadius: '50%',
                            fontSize: '0.7rem',
                            display: 'inline-flex',
                            alignItems: 'center',
                            justifyContent: 'center',
                            background: editorTab === 'info' ? '#6F221F' : '#DCD0C4',
                            color: editorTab === 'info' ? '#FFFFFF' : '#5C4A42'
                          }}>1</span>
                          <span>Thông tin hành trình</span>
                        </button>
                        <button
                          type="button"
                          onClick={() => setEditorTab('stops')}
                          style={{
                            border: 'none',
                            borderRadius: '7px',
                            padding: '8px 12px',
                            fontSize: '0.8rem',
                            fontWeight: '700',
                            cursor: 'pointer',
                            display: 'flex',
                            alignItems: 'center',
                            justifyContent: 'center',
                            gap: '7px',
                            background: editorTab === 'stops' ? '#FFFFFF' : 'transparent',
                            color: editorTab === 'stops' ? '#6F221F' : '#6B564D',
                            boxShadow: editorTab === 'stops' ? '0 1px 3px rgba(44,24,16,0.1)' : 'none',
                            transition: 'all 0.15s'
                          }}
                        >
                          <span style={{
                            width: '18px',
                            height: '18px',
                            borderRadius: '50%',
                            fontSize: '0.7rem',
                            display: 'inline-flex',
                            alignItems: 'center',
                            justifyContent: 'center',
                            background: editorTab === 'stops' ? '#6F221F' : '#DCD0C4',
                            color: editorTab === 'stops' ? '#FFFFFF' : '#5C4A42'
                          }}>2</span>
                          <span>Điểm dừng ({tourForm.selectedArtifacts.length})</span>
                          {inactiveSelectedIds.length > 0 && (
                            <span style={{ width: '7px', height: '7px', borderRadius: '50%', background: '#DC2626' }} title="Có hiện vật đang bảo trì" />
                          )}
                        </button>
                      </div>

                      {editorTab === 'info' ? (
                        <div style={{
                          flex: 1,
                          minHeight: 0,
                          overflowY: 'auto',
                          display: 'flex',
                          flexDirection: 'column',
                          gap: '16px',
                          padding: '16px',
                          borderRadius: '12px',
                          background: '#FFFFFF',
                          border: '1px solid #EAE0D8'
                        }}>
                          {/* Language Header */}
                          <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: '10px', paddingBottom: '12px', borderBottom: '1px solid #F2EAE3' }}>
                            <div>
                              <div style={{ fontSize: '0.84rem', fontWeight: '700', color: '#2C1810' }}>
                                Thông tin hiển thị
                              </div>
                              <div style={{ fontSize: '0.74rem', color: '#7A6860' }}>
                                Hỗ trợ song ngữ Tiếng Việt và Tiếng Anh
                              </div>
                            </div>
                            <div style={{ display: 'inline-flex', background: '#F3ECE4', borderRadius: '8px', padding: '3px', gap: '3px' }}>
                              <button
                                type="button"
                                onClick={() => setContentLang('vi')}
                                style={{
                                  border: 'none',
                                  borderRadius: '6px',
                                  padding: '5px 10px',
                                  fontSize: '0.74rem',
                                  fontWeight: '700',
                                  cursor: 'pointer',
                                  display: 'inline-flex',
                                  alignItems: 'center',
                                  gap: '5px',
                                  background: contentLang === 'vi' ? '#6F221F' : 'transparent',
                                  color: contentLang === 'vi' ? '#FFFFFF' : '#5C4A42'
                                }}
                              >
                                <span>Tiếng Việt</span>
                                {tourForm.title?.trim() && (
                                  <span style={{ width: '5px', height: '5px', borderRadius: '50%', background: contentLang === 'vi' ? '#86EFAC' : '#16A34A' }} />
                                )}
                              </button>
                              <button
                                type="button"
                                onClick={() => setContentLang('en')}
                                style={{
                                  border: 'none',
                                  borderRadius: '6px',
                                  padding: '5px 10px',
                                  fontSize: '0.74rem',
                                  fontWeight: '700',
                                  cursor: 'pointer',
                                  display: 'inline-flex',
                                  alignItems: 'center',
                                  gap: '5px',
                                  background: contentLang === 'en' ? '#6F221F' : 'transparent',
                                  color: contentLang === 'en' ? '#FFFFFF' : '#5C4A42'
                                }}
                              >
                                <span>English</span>
                                {(tourForm.titleEn?.trim() || tourForm.descriptionEn?.trim()) && (
                                  <span style={{ width: '5px', height: '5px', borderRadius: '50%', background: contentLang === 'en' ? '#86EFAC' : '#16A34A' }} />
                                )}
                              </button>
                            </div>
                          </div>

                          {contentLang === 'vi' ? (
                            <>
                              <div className="form-group" style={{ marginBottom: 0 }}>
                                <label className="form-label" style={{ fontSize: '0.82rem', fontWeight: '700', color: '#2C1810', marginBottom: '6px' }}>
                                  Tên hành trình (Tiếng Việt) <span style={{ color: '#B42318' }}>*</span>
                                </label>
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
                                <label className="form-label" style={{ fontSize: '0.82rem', fontWeight: '700', color: '#2C1810', marginBottom: '6px' }}>
                                  Mô tả lộ trình (Tiếng Việt)
                                </label>
                                <textarea
                                  className="form-textarea"
                                  rows={4}
                                  maxLength={4000}
                                  value={tourForm.description}
                                  onChange={(e) => setTourForm(prev => ({ ...prev, description: e.target.value }))}
                                  placeholder="Mô tả ý nghĩa, điểm nhấn nổi bật của tuyến tham quan này..."
                                />
                              </div>
                            </>
                          ) : (
                            <>
                              <div className="form-group" style={{ marginBottom: 0 }}>
                                <label className="form-label" style={{ fontSize: '0.82rem', fontWeight: '700', color: '#2C1810', marginBottom: '6px' }}>
                                  Tour Title (English) <span style={{ fontWeight: '400', color: '#8C7A70' }}>(Tùy chọn)</span>
                                </label>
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
                                <label className="form-label" style={{ fontSize: '0.82rem', fontWeight: '700', color: '#2C1810', marginBottom: '6px' }}>
                                  Route Description (English) <span style={{ fontWeight: '400', color: '#8C7A70' }}>(Tùy chọn)</span>
                                </label>
                                <textarea
                                  className="form-textarea"
                                  lang="en"
                                  rows={4}
                                  maxLength={4000}
                                  value={tourForm.descriptionEn ?? ''}
                                  onChange={(e) => setTourForm(prev => ({ ...prev, descriptionEn: e.target.value }))}
                                  placeholder="Describe the highlights and story of this tour in English..."
                                />
                              </div>
                            </>
                          )}

                          {/* Thời lượng ước tính: 1 hàng đều tăm tắp 6 mốc + Stepper */}
                          <div style={{ paddingTop: '12px', borderTop: '1px solid #F2EAE3' }}>
                            {(() => {
                              const rawMins = parseInt(String(tourForm.duration || ''), 10);
                              const currentMins = Number.isFinite(rawMins) && rawMins > 0 ? rawMins : 0;
                              const setMinutes = (val) => {
                                const clamped = Math.max(5, Math.min(1440, val));
                                setTourForm(prev => ({ ...prev, duration: `${clamped} phút` }));
                              };
                              return (
                                <>
                                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '10px', gap: '10px' }}>
                                    <label className="form-label" style={{ marginBottom: 0, fontSize: '0.82rem', fontWeight: '700', color: '#2C1810' }}>
                                      Thời lượng ước tính <span style={{ color: '#B42318' }}>*</span>
                                    </label>
                                    <div style={{
                                      display: 'inline-flex',
                                      alignItems: 'center',
                                      background: '#FFFFFF',
                                      border: '1px solid #DFD3C9',
                                      borderRadius: '8px',
                                      overflow: 'hidden',
                                      height: '32px'
                                    }}>
                                      <button
                                        type="button"
                                        aria-label="Giảm 5 phút"
                                        onClick={() => setMinutes((currentMins || 15) - 5)}
                                        style={{
                                          width: '30px',
                                          height: '100%',
                                          border: 'none',
                                          borderRight: '1px solid #EFE7E1',
                                          background: '#FAF7F5',
                                          color: '#5C4A42',
                                          fontWeight: '700',
                                          fontSize: '0.95rem',
                                          cursor: 'pointer'
                                        }}
                                      >
                                        −
                                      </button>
                                      <input
                                        type="number"
                                        aria-label="Số phút ước tính"
                                        min={1}
                                        max={1440}
                                        value={currentMins || ''}
                                        onChange={(e) => {
                                          const clean = e.target.value.replace(/[^0-9]/g, '');
                                          setTourForm(prev => ({ ...prev, duration: clean ? `${clean} phút` : '' }));
                                        }}
                                        style={{
                                          width: '50px',
                                          height: '100%',
                                          border: 'none',
                                          outline: 'none',
                                          textAlign: 'center',
                                          fontSize: '0.84rem',
                                          fontWeight: '700',
                                          color: '#2C1810',
                                          background: 'transparent'
                                        }}
                                      />
                                      <span style={{ fontSize: '0.75rem', color: '#7A6860', paddingRight: '8px', userSelect: 'none' }}>
                                        phút
                                      </span>
                                      <button
                                        type="button"
                                        aria-label="Tăng 5 phút"
                                        onClick={() => setMinutes((currentMins || 10) + 5)}
                                        style={{
                                          width: '30px',
                                          height: '100%',
                                          border: 'none',
                                          borderLeft: '1px solid #EFE7E1',
                                          background: '#FAF7F5',
                                          color: '#5C4A42',
                                          fontWeight: '700',
                                          fontSize: '0.95rem',
                                          cursor: 'pointer'
                                        }}
                                      >
                                        +
                                      </button>
                                    </div>
                                  </div>

                                  <div style={{ display: 'grid', gridTemplateColumns: 'repeat(6, minmax(0, 1fr))', gap: '6px' }}>
                                    {DURATION_PRESETS.map(mins => {
                                      const active = currentMins === mins;
                                      return (
                                        <button
                                          key={mins}
                                          type="button"
                                          onClick={() => setTourForm(prev => ({ ...prev, duration: `${mins} phút` }))}
                                          style={{
                                            padding: '6px 4px',
                                            borderRadius: '8px',
                                            fontSize: '0.75rem',
                                            fontWeight: active ? '700' : '600',
                                            cursor: 'pointer',
                                            transition: 'all 0.15s',
                                            border: active ? '1px solid #6F221F' : '1px solid #E5D8D0',
                                            background: active ? '#6F221F' : '#FAF7F2',
                                            color: active ? '#FFFFFF' : '#5C4A42',
                                            textAlign: 'center'
                                          }}
                                        >
                                          {mins}p
                                        </button>
                                      );
                                    })}
                                  </div>
                                </>
                              );
                            })()}
                          </div>

                          {/* Gợi ý chuyển sang Bước 2 */}
                          <div style={{
                            marginTop: 'auto',
                            padding: '12px 14px',
                            borderRadius: '10px',
                            background: '#FAF6F0',
                            border: '1px solid #EBE0D3',
                            display: 'flex',
                            alignItems: 'center',
                            justifyContent: 'space-between',
                            gap: '12px'
                          }}>
                            <div style={{ fontSize: '0.76rem', color: '#6B564D', lineHeight: 1.45 }}>
                              Đã chọn <strong style={{ color: '#2C1810' }}>{tourForm.selectedArtifacts.length} điểm dừng</strong>. Bạn có thể chọn ở bước 2 hoặc bấm trực tiếp ghim trên sơ đồ bên phải.
                            </div>
                            <button
                              type="button"
                              className="btn btn-secondary btn-sm"
                              style={{ whiteSpace: 'nowrap', flexShrink: 0 }}
                              onClick={() => setEditorTab('stops')}
                            >
                              Chọn điểm dừng →
                            </button>
                          </div>
                        </div>
                      ) : (
                        /* BƯỚC 2: ĐIỂM DỪNG & LỘ TRÌNH (TOÀN BỘ CHIỀU CAO CỘT TRÁI) */
                        <div style={{
                          flex: 1,
                          minHeight: 0,
                          display: 'flex',
                          flexDirection: 'column',
                          gap: '12px',
                          padding: '14px 16px',
                          borderRadius: '12px',
                          background: '#FFFFFF',
                          border: '1px solid #EAE0D8',
                          overflow: 'hidden'
                        }}>
                          {/* Tìm kiếm + Lọc nhanh chủ đề */}
                          <div style={{ display: 'flex', flexDirection: 'column', gap: '8px', flexShrink: 0 }}>
                            <input
                              type="text"
                              className="form-input"
                              value={artifactSearch}
                              onChange={(e) => setArtifactSearch(e.target.value)}
                              placeholder="Tìm hiện vật theo tên hoặc chủ đề…"
                              style={{ fontSize: '0.82rem', padding: '7px 11px' }}
                            />
                            {topicsList.length > 0 && (
                              <div style={{ display: 'flex', flexWrap: 'wrap', gap: '5px' }}>
                                {topicsList.map(t => {
                                  const active = (tourForm.selectedTopics || []).includes(t.name);
                                  return (
                                    <button
                                      key={t.id}
                                      type="button"
                                      onClick={() => toggleTopicInTour(t.name)}
                                      style={{
                                        padding: '3px 10px',
                                        borderRadius: '999px',
                                        fontSize: '0.72rem',
                                        fontWeight: active ? '700' : '500',
                                        cursor: 'pointer',
                                        border: active ? '1px solid #6F221F' : '1px solid #E5D8D0',
                                        background: active ? '#6F221F' : '#FAF7F2',
                                        color: active ? '#FFFFFF' : '#5C4A42',
                                        transition: 'all 0.15s'
                                      }}
                                    >
                                      {t.name}
                                    </button>
                                  );
                                })}
                              </div>
                            )}
                          </div>

                          {/* Cảnh báo trạm bảo trì (nếu có) */}
                          {inactiveSelectedIds.length > 0 && (
                            <div style={{
                              padding: '9px 11px',
                              borderRadius: '8px',
                              background: '#FFFBEB',
                              border: '1px solid #FDE68A',
                              display: 'flex',
                              alignItems: 'center',
                              justifyContent: 'space-between',
                              gap: '8px',
                              fontSize: '0.76rem',
                              color: '#92400E',
                              flexShrink: 0
                            }}>
                              <span>
                                Có <strong>{inactiveSelectedIds.length} trạm đang bảo trì</strong> cần gỡ trước khi lưu.
                              </span>
                              <button
                                type="button"
                                className="btn btn-secondary btn-sm"
                                style={{ padding: '3px 9px', fontSize: '0.72rem', color: '#92400E', borderColor: '#FCD34D', whiteSpace: 'nowrap' }}
                                onClick={() => setTourForm(prev => ({
                                  ...prev,
                                  selectedArtifacts: prev.selectedArtifacts.filter(id => !inactiveSelectedIds.includes(id))
                                }))}
                              >
                                Gỡ {inactiveSelectedIds.length} trạm bảo trì
                              </button>
                            </div>
                          )}

                          {/* Lộ trình đã chọn dạng chip gọn */}
                          {tourForm.selectedArtifacts.length > 0 && (
                            <div style={{
                              padding: '8px 10px',
                              borderRadius: '8px',
                              background: '#FAF6F0',
                              border: '1px solid #EBE0D3',
                              flexShrink: 0
                            }}>
                              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '6px' }}>
                                <span style={{ fontSize: '0.73rem', fontWeight: '700', color: '#5C4A42' }}>
                                  Thứ tự lộ trình ({tourForm.selectedArtifacts.length} trạm)
                                </span>
                                <button
                                  type="button"
                                  onClick={() => setTourForm(prev => ({ ...prev, selectedArtifacts: [] }))}
                                  style={{ border: 'none', background: 'transparent', color: '#B42318', fontSize: '0.72rem', fontWeight: '600', cursor: 'pointer', padding: 0 }}
                                >
                                  Bỏ chọn tất cả
                                </button>
                              </div>
                              <div style={{ display: 'flex', flexWrap: 'wrap', gap: '5px' }}>
                                {tourForm.selectedArtifacts.map((artId, idx) => {
                                  const art = museumArtifacts.find(a => a.id === artId);
                                  const isMaint = !art || art.isActive === false;
                                  return (
                                    <span
                                      key={artId}
                                      style={{
                                        display: 'inline-flex',
                                        alignItems: 'center',
                                        gap: '5px',
                                        padding: '3px 8px',
                                        borderRadius: '999px',
                                        fontSize: '0.72rem',
                                        fontWeight: '600',
                                        background: isMaint ? '#FEF2F2' : '#FFFFFF',
                                        border: isMaint ? '1px solid #FCA5A5' : '1px solid #DFD3C9',
                                        color: isMaint ? '#991B1B' : '#2C1810'
                                      }}
                                    >
                                      <span style={{
                                        width: '16px',
                                        height: '16px',
                                        borderRadius: '50%',
                                        fontSize: '0.66rem',
                                        fontWeight: '800',
                                        display: 'inline-flex',
                                        alignItems: 'center',
                                        justifyContent: 'center',
                                        background: isMaint ? '#DC2626' : '#6F221F',
                                        color: '#FFFFFF'
                                      }}>{idx + 1}</span>
                                      <span style={{ maxWidth: '140px', overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                                        {art?.name || `Hiện vật #${artId}`}
                                      </span>
                                      <button
                                        type="button"
                                        aria-label="Gỡ trạm"
                                        onClick={() => toggleArtifactInTour(artId)}
                                        style={{ border: 'none', background: 'transparent', color: '#8C7A70', cursor: 'pointer', padding: 0, lineHeight: 1, fontSize: '0.82rem' }}
                                      >
                                        ×
                                      </button>
                                    </span>
                                  );
                                })}
                              </div>
                            </div>
                          )}

                          {/* Danh sách hiện vật toàn chiều cao còn lại */}
                          <div style={{ flex: 1, minHeight: 0, overflowY: 'auto', display: 'flex', flexDirection: 'column', gap: '4px', paddingRight: '2px' }}>
                            {filteredArtifacts.map(art => {
                              const isSelected = tourForm.selectedArtifacts.includes(art.id);
                              const isMaintenance = art.isActive === false;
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
                                    padding: '8px 10px',
                                    borderRadius: '8px',
                                    cursor: (isMaintenance && !isSelected) ? 'not-allowed' : 'pointer',
                                    opacity: (isMaintenance && !isSelected) ? 0.58 : 1,
                                    fontSize: '0.8125rem',
                                    background: isMaintenance && isSelected
                                      ? '#FEF2F2'
                                      : (isSelected ? '#FEF9EC' : (matchesSelectedTopic ? '#FAF5EB' : '#FFFFFF')),
                                    border: isMaintenance && isSelected
                                      ? '1px solid #FCA5A5'
                                      : (isSelected ? '1px solid #E5B95C' : '1px solid #EFE7E1'),
                                    transition: 'all 0.12s'
                                  }}
                                >
                                  <div style={{ display: 'flex', alignItems: 'center', gap: '8px', minWidth: 0, flex: 1 }}>
                                    <input
                                      type="checkbox"
                                      checked={isSelected}
                                      disabled={isMaintenance && !isSelected}
                                      onChange={() => {
                                        if (isMaintenance && !isSelected) return;
                                        toggleArtifactInTour(art.id);
                                      }}
                                      style={{ flexShrink: 0, accentColor: '#6F221F' }}
                                    />
                                    {isSelected && (
                                      <span style={{
                                        width: '20px',
                                        height: '20px',
                                        borderRadius: '50%',
                                        background: isMaintenance ? '#DC2626' : '#6F221F',
                                        color: '#FFFFFF',
                                        fontSize: '0.68rem',
                                        fontWeight: '800',
                                        display: 'inline-flex',
                                        alignItems: 'center',
                                        justifyContent: 'center',
                                        flexShrink: 0
                                      }}>
                                        {stopOrder + 1}
                                      </span>
                                    )}
                                    <span style={{ fontWeight: isSelected ? '700' : '500', color: '#2C1810', overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }} title={art.name}>
                                      {art.name}
                                    </span>
                                    {isMaintenance && (
                                      <span style={{ fontSize: '0.67rem', fontWeight: '700', padding: '1px 7px', borderRadius: '999px', background: '#FEF3C7', color: '#92400E', border: '1px solid #FCD34D', flexShrink: 0 }}>
                                        Tạm bảo trì
                                      </span>
                                    )}
                                  </div>

                                  <div style={{ display: 'flex', alignItems: 'center', gap: '4px', flexShrink: 0 }}>
                                    {artTopics.slice(0, 2).map(topicName => (
                                      <span
                                        key={topicName}
                                        style={{
                                          fontSize: '0.67rem',
                                          fontWeight: '600',
                                          padding: '2px 7px',
                                          borderRadius: '999px',
                                          background: (tourForm.selectedTopics || []).includes(topicName) ? '#6F221F' : '#F3ECE4',
                                          color: (tourForm.selectedTopics || []).includes(topicName) ? '#FFFFFF' : '#6B564D',
                                          whiteSpace: 'nowrap'
                                        }}
                                      >
                                        {topicName}
                                      </span>
                                    ))}
                                  </div>
                                </label>
                              );
                            })}
                            {filteredArtifacts.length === 0 && (
                              <div style={{ fontSize: '0.8rem', color: '#7A6860', padding: '24px 8px', textAlign: 'center' }}>
                                Không tìm thấy hiện vật phù hợp.
                              </div>
                            )}
                          </div>
                        </div>
                      )}
                    </div>
                  );
                })()}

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
                          const markerArtifact = marker.artifactId ? museumArtifacts.find(a => a.id === marker.artifactId) : null;
                          const isMarkerMaintenance = !!marker.artifactId && (!markerArtifact || markerArtifact.isActive === false || marker.underMaintenance === true);

                          return (
                            <g
                              key={marker.id}
                              style={{
                                cursor: marker.artifactId
                                  ? (isMarkerMaintenance && !isSelected ? 'not-allowed' : 'pointer')
                                  : 'default',
                                opacity: isMarkerMaintenance && !isSelected ? 0.65 : 1
                              }}
                              onClick={(e) => {
                                e.stopPropagation();
                                if (!marker.artifactId) return;
                                if (isMarkerMaintenance && !isSelected) {
                                  alertAppDialog(
                                    `Hiện vật "${markerArtifact?.name || marker.label}" hiện đang tạm bảo trì nên không thể chọn làm trạm dừng mới.`,
                                    { title: 'Hiện vật đang tạm bảo trì' }
                                  );
                                  return;
                                }
                                toggleArtifactInTour(marker.artifactId);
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
                                fill={isSelected
                                  ? (isMarkerMaintenance ? '#DC2626' : '#F59E0B')
                                  : (isMarkerMaintenance ? '#9CA3AF' : (marker.type === 'artifact' ? '#873C32' : '#2563EB'))}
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
                                fill={isSelected
                                  ? (isMarkerMaintenance ? '#B91C1C' : '#B45309')
                                  : (isMarkerMaintenance ? '#6B7280' : (marker.type === 'artifact' ? '#800020' : '#1E40AF'))}
                                stroke="#FFF"
                                strokeWidth={2.5 / mapZoom}
                                paintOrder="stroke"
                              >
                                {isSelected
                                  ? `[Trạm ${stopIndex + 1}] ${marker.label}`
                                  : (isMarkerMaintenance ? `${marker.label} (Bảo trì)` : marker.label)}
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

              <div className="modal-footer" style={{ flexShrink: 0, justifyContent: 'space-between', alignItems: 'center', padding: '12px 20px', background: '#FFFFFF' }}>
                <div style={{ display: 'flex', alignItems: 'center', gap: '12px', fontSize: '0.8rem', color: '#6B564D' }}>
                  <span style={{ display: 'inline-flex', alignItems: 'center', gap: '5px', padding: '4px 10px', borderRadius: '999px', background: '#FAF6F0', border: '1px solid #EBE0D3', fontWeight: '600', color: '#2C1810' }}>
                    <Clock size={13} color="#6F221F" /> {tourForm.duration || '—'}
                  </span>
                  <span style={{ display: 'inline-flex', alignItems: 'center', gap: '5px', padding: '4px 10px', borderRadius: '999px', background: '#FAF6F0', border: '1px solid #EBE0D3', fontWeight: '600', color: '#2C1810' }}>
                    <Layers size={13} color="#6F221F" /> {tourForm.selectedArtifacts.length} trạm dừng
                  </span>
                </div>
                <div style={{ display: 'flex', alignItems: 'center', gap: '10px' }}>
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
              </div>
            </form>
          </div>
        </div>,
        document.body
      )}

      {/* Version History & Diff Comparison Modal (WF-02 F04) */}
      {versionModalTour && typeof document !== 'undefined' && (() => {
        const activeModalTour = museumTours.find(t => t.id === versionModalTour.id) || versionModalTour;
        return createPortal(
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
                  QUẢN TRỊ VÒNG ĐỜI PHIÊN BẢN · TUYẾN #{activeModalTour.id}
                </span>
                <h3 className="modal-title font-serif" style={{ marginTop: '2px' }}>
                  {activeModalTour.title}
                </h3>
              </div>
              <button aria-label="Đóng" type="button" onClick={() => setVersionModalTour(null)} className="dialog-icon-close btn btn-secondary btn-sm">✕</button>
            </div>

            <div className="modal-body" style={{ flex: 1, minHeight: 0, overflowY: 'auto', padding: '20px 24px', display: 'flex', flexDirection: 'column', gap: '20px', background: '#FAF8F6' }}>
              {(() => {
                const allVersions = (activeModalTour.versions || []).slice().sort((a, b) => (b.versionNo || 0) - (a.versionNo || 0));
                const nowMs = Date.now();
                const liveVersion = getLiveApprovedVersion(allVersions, nowMs);
                const liveVersionId = liveVersion?.id ?? null;
                const modalOpStatus = activeModalTour.operationalStatus || 'active';

                const getVersionBadge = (v) => {
                  if (v.status === 'approved') {
                    if (v.id === liveVersionId) {
                      if (modalOpStatus === 'archived') {
                        return { text: 'Đã lưu trữ', bg: '#F3F4F6', color: '#374151', border: '#D1D5DB' };
                      }
                      if (modalOpStatus === 'paused' || (v.unavailableStopCount || 0) > 0) {
                        return { text: 'Tạm ngưng', bg: '#FEF3C7', color: '#92400E', border: '#FCD34D' };
                      }
                      return { text: 'Đang công khai', bg: '#ECFDF3', color: '#027A48', border: '#ABEFC6' };
                    }
                    if (v.publicAt && new Date(v.publicAt).getTime() > nowMs) {
                      return { text: 'Hẹn giờ công bố', bg: '#EFF6FF', color: '#1D4ED8', border: '#BFDBFE' };
                    }
                    return { text: 'Phiên bản cũ', bg: '#F3F4F6', color: '#4B5563', border: '#E5E7EB' };
                  }
                  if (v.status === 'submitted') return { text: 'Chờ phê duyệt', bg: '#FFFAEB', color: '#B54708', border: '#FEDF89' };
                  if (v.status === 'rejected') return { text: 'Bị từ chối', bg: '#FEF3F2', color: '#B42318', border: '#FECDCA' };
                  if (v.status === 'withdrawn') return { text: 'Đã thu hồi', bg: '#FEF2F2', color: '#991B1B', border: '#FCA5A5' };
                  return { text: 'Bản nháp', bg: '#F8FAFC', color: '#475569', border: '#E2E8F0' };
                };

                const addedCount = (versionDiff?.addedStops || []).length;
                const removedCount = (versionDiff?.removedStops || []).length;
                const reorderedCount = (versionDiff?.reorderedStops || []).length;
                const minutesDelta = versionDiff?.estimatedMinutesDelta ?? 0;
                const hasStopChanges = addedCount > 0 || removedCount > 0 || reorderedCount > 0;
                const contentChanges = [
                  versionDiff?.titleChanged ? 'tiêu đề' : null,
                  versionDiff?.descriptionChanged ? 'mô tả' : null
                ].filter(Boolean);

                return (
                  <>
                    {/* Khu vực 1: Đối chiếu 2 phiên bản */}
                    {allVersions.length >= 2 && (
                      <section style={{ background: '#FFFFFF', border: '1px solid #E7DDD5', borderRadius: '12px', padding: '16px 18px' }}>
                        <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', flexWrap: 'wrap', gap: '10px', marginBottom: '14px', paddingBottom: '12px', borderBottom: '1px solid #F1E9E2' }}>
                          <div>
                            <h4 style={{ margin: 0, fontSize: '0.95rem', fontWeight: '700', color: '#2C1810' }}>
                              So sánh thay đổi giữa 2 phiên bản
                            </h4>
                            <p style={{ margin: '2px 0 0', fontSize: '0.76rem', color: '#7A6860' }}>
                              Chọn 2 phiên bản để xem điểm dừng và thời lượng thay đổi.
                            </p>
                          </div>
                          <div style={{ display: 'flex', alignItems: 'center', gap: '8px', flexWrap: 'wrap' }}>
                            <select
                              className="form-select form-select-sm"
                              style={{ width: 'auto', fontSize: '0.8rem' }}
                              value={compareFromId}
                              onChange={(e) => {
                                const nextFrom = e.target.value;
                                setCompareFromId(nextFrom);
                                runCompareVersions(versionModalTour.id, nextFrom, compareToId);
                              }}
                            >
                              {allVersions.slice().reverse().map(v => (
                                <option key={v.id} value={String(v.id)}>
                                  Bản gốc: v{v.versionNo} ({getVersionBadge(v).text})
                                </option>
                              ))}
                            </select>
                            <span style={{ fontWeight: '700', color: '#9A887E' }}>→</span>
                            <select
                              className="form-select form-select-sm"
                              style={{ width: 'auto', fontSize: '0.8rem' }}
                              value={compareToId}
                              onChange={(e) => {
                                const nextTo = e.target.value;
                                setCompareToId(nextTo);
                                runCompareVersions(versionModalTour.id, compareFromId, nextTo);
                              }}
                            >
                              {allVersions.slice().reverse().map(v => (
                                <option key={v.id} value={String(v.id)}>
                                  So sánh: v{v.versionNo} ({getVersionBadge(v).text})
                                </option>
                              ))}
                            </select>
                          </div>
                        </div>

                        {loadingDiff ? (
                          <div style={{ fontSize: '0.82rem', color: '#7A6860', padding: '8px 0' }}>Đang so sánh dữ liệu giữa 2 phiên bản…</div>
                        ) : versionDiff ? (
                          <div style={{ display: 'flex', flexDirection: 'column', gap: '12px' }}>
                            <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(170px, 1fr))', gap: '10px' }}>
                              <div style={{ padding: '10px 12px', borderRadius: '8px', background: '#FAF7F5', border: '1px solid #EDE2DC' }}>
                                <div style={{ fontSize: '0.7rem', fontWeight: '700', color: '#7A6860', textTransform: 'uppercase' }}>Thời lượng</div>
                                <div style={{ fontSize: '0.85rem', fontWeight: '700', color: minutesDelta === 0 ? '#2C1810' : (minutesDelta > 0 ? '#166534' : '#B45309'), marginTop: '3px' }}>
                                  {minutesDelta === 0
                                    ? `Không đổi (${versionDiff.toEstimatedMinutes} phút)`
                                    : `${versionDiff.fromEstimatedMinutes} → ${versionDiff.toEstimatedMinutes} phút (${minutesDelta > 0 ? `+${minutesDelta}` : minutesDelta} phút)`}
                                </div>
                              </div>
                              <div style={{ padding: '10px 12px', borderRadius: '8px', background: addedCount > 0 ? '#ECFDF3' : '#FAF7F5', border: `1px solid ${addedCount > 0 ? '#ABEFC6' : '#EDE2DC'}` }}>
                                <div style={{ fontSize: '0.7rem', fontWeight: '700', color: '#7A6860', textTransform: 'uppercase' }}>Trạm thêm mới</div>
                                <div style={{ fontSize: '0.85rem', fontWeight: '700', color: addedCount > 0 ? '#027A48' : '#2C1810', marginTop: '3px' }}>
                                  {addedCount > 0 ? `+${addedCount} trạm` : 'Không có'}
                                </div>
                              </div>
                              <div style={{ padding: '10px 12px', borderRadius: '8px', background: removedCount > 0 ? '#FEF3F2' : '#FAF7F5', border: `1px solid ${removedCount > 0 ? '#FECDCA' : '#EDE2DC'}` }}>
                                <div style={{ fontSize: '0.7rem', fontWeight: '700', color: '#7A6860', textTransform: 'uppercase' }}>Trạm đã gỡ</div>
                                <div style={{ fontSize: '0.85rem', fontWeight: '700', color: removedCount > 0 ? '#B42318' : '#2C1810', marginTop: '3px' }}>
                                  {removedCount > 0 ? `-${removedCount} trạm` : 'Không có'}
                                </div>
                              </div>
                              <div style={{ padding: '10px 12px', borderRadius: '8px', background: '#FAF7F5', border: '1px solid #EDE2DC' }}>
                                <div style={{ fontSize: '0.7rem', fontWeight: '700', color: '#7A6860', textTransform: 'uppercase' }}>Nội dung mô tả</div>
                                <div style={{ fontSize: '0.85rem', fontWeight: '700', color: contentChanges.length > 0 ? '#1D4ED8' : '#2C1810', marginTop: '3px' }}>
                                  {contentChanges.length > 0 ? `Đã sửa ${contentChanges.join(' & ')}` : 'Không đổi'}
                                </div>
                              </div>
                            </div>

                            {hasStopChanges ? (
                              <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(220px, 1fr))', gap: '10px' }}>
                                {addedCount > 0 && (
                                  <div style={{ padding: '10px 12px', background: '#ECFDF3', borderRadius: '8px', border: '1px solid #ABEFC6', fontSize: '0.8rem' }}>
                                    <strong style={{ color: '#027A48', display: 'block', marginBottom: '6px' }}>Trạm thêm mới ({addedCount})</strong>
                                    {versionDiff.addedStops.map(s => (
                                      <div key={s.artifactId} style={{ color: '#065F46', fontWeight: '600', padding: '2px 0' }}>+ Trạm {s.orderNo}: {s.artifactName}</div>
                                    ))}
                                  </div>
                                )}
                                {removedCount > 0 && (
                                  <div style={{ padding: '10px 12px', background: '#FEF3F2', borderRadius: '8px', border: '1px solid #FECDCA', fontSize: '0.8rem' }}>
                                    <strong style={{ color: '#B42318', display: 'block', marginBottom: '6px' }}>Trạm đã gỡ ({removedCount})</strong>
                                    {versionDiff.removedStops.map(s => (
                                      <div key={s.artifactId} style={{ color: '#7F1D1D', fontWeight: '600', padding: '2px 0' }}>− {s.artifactName}</div>
                                    ))}
                                  </div>
                                )}
                                {reorderedCount > 0 && (
                                  <div style={{ padding: '10px 12px', background: '#FFFAEB', borderRadius: '8px', border: '1px solid #FEDF89', fontSize: '0.8rem' }}>
                                    <strong style={{ color: '#B54708', display: 'block', marginBottom: '6px' }}>Thay đổi thứ tự ({reorderedCount})</strong>
                                    {versionDiff.reorderedStops.map(s => (
                                      <div key={s.artifactId} style={{ color: '#78350F', fontWeight: '600', padding: '2px 0' }}>⇄ {s.artifactName}: vị trí {s.fromOrderNo} → {s.toOrderNo}</div>
                                    ))}
                                  </div>
                                )}
                              </div>
                            ) : (
                              <div style={{ fontSize: '0.8rem', color: '#7A6860', padding: '8px 12px', background: '#FAF7F5', borderRadius: '8px' }}>
                                Danh sách và thứ tự các trạm dừng giữ nguyên giữa 2 phiên bản.
                              </div>
                            )}
                          </div>
                        ) : (
                          <div style={{ fontSize: '0.8rem', color: '#7A6860' }}>Hãy chọn 2 phiên bản khác nhau để so sánh sự thay đổi.</div>
                        )}
                      </section>
                    )}

                    {/* Khu vực 2: Danh sách toàn bộ lịch sử phiên bản */}
                    <section>
                      <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', flexWrap: 'wrap', gap: '8px', marginBottom: '12px' }}>
                        <h4 style={{ margin: 0, fontSize: '0.95rem', fontWeight: '700', color: '#2C1810' }}>
                          Danh sách phiên bản ({allVersions.length})
                        </h4>
                        <span style={{ fontSize: '0.78rem', color: '#6B564D', fontWeight: '600' }}>
                          Tổng tuyến: <strong style={{ color: (activeModalTour.activeVisitorCount || 0) > 0 ? '#15803D' : '#2C1810' }}>{activeModalTour.activeVisitorCount || 0} khách đang đi</strong> · {activeModalTour.completedVisitCount || 0} lượt hoàn thành
                        </span>
                      </div>
                      {(() => {
                        const modalLiveLabel = modalOpStatus === 'archived'
                          ? 'lưu trữ'
                          : ((modalOpStatus === 'paused' || (liveVersion?.unavailableStopCount || 0) > 0) ? 'tạm ngưng' : 'công khai');
                        const modalActiveSummary = summarizeTourActiveVersions(allVersions, liveVersionId, { liveLabel: modalLiveLabel });
                        if (modalActiveSummary.activeVersions.length === 0) return null;
                        return (
                          <div style={{
                            marginBottom: '12px',
                            padding: '10px 14px',
                            borderRadius: '10px',
                            background: modalActiveSummary.hasNonLiveActive ? '#FFFBEB' : '#ECFDF3',
                            border: `1px solid ${modalActiveSummary.hasNonLiveActive ? '#FCD34D' : '#ABEFC6'}`,
                            display: 'flex',
                            alignItems: 'center',
                            flexWrap: 'wrap',
                            gap: '8px'
                          }}>
                            <span style={{ fontSize: '0.76rem', fontWeight: '700', color: modalActiveSummary.hasNonLiveActive ? '#92400E' : '#027A48', display: 'inline-flex', alignItems: 'center', gap: '5px' }}>
                              <Users size={13} />
                              Phiên bản đang có khách tham quan:
                            </span>
                            {modalActiveSummary.activeVersions.map(av => {
                              const isAvLive = av.id === liveVersionId;
                              const avBadge = getVersionBadge(av);
                              return (
                                <button
                                  key={av.id}
                                  type="button"
                                  onClick={() => {
                                    document.getElementById(`tour-version-card-${av.id}`)?.scrollIntoView({ behavior: 'smooth', block: 'center' });
                                  }}
                                  style={{
                                    display: 'inline-flex',
                                    alignItems: 'center',
                                    gap: '5px',
                                    padding: '3px 10px',
                                    borderRadius: '999px',
                                    background: '#FFFFFF',
                                    border: `1px solid ${isAvLive ? '#86EFAC' : '#F59E0B'}`,
                                    color: isAvLive ? '#15803D' : '#92400E',
                                    fontSize: '0.74rem',
                                    fontWeight: '700',
                                    cursor: 'pointer'
                                  }}
                                >
                                  v{av.versionNo} ({avBadge.text}): {av.activeVisitorCount} khách
                                </button>
                              );
                            })}
                          </div>
                        );
                      })()}
                      <div style={{ display: 'flex', flexDirection: 'column', gap: '12px' }}>
                        {(() => {
                          const modalSubmittedVer = allVersions.find(ver => ver.status === 'submitted');
                          const modalDraftVer = allVersions.find(ver => ver.status === 'draft');
                          return allVersions.map(v => {
                          const st = getVersionBadge(v);
                          const isLive = v.id === liveVersionId;
                          const verActive = v.activeVisitorCount || 0;
                          const verCompleted = v.completedVisitCount || 0;
                          const stopNames = (v.items || [])
                            .slice()
                            .sort((a, b) => a.orderNo - b.orderNo)
                            .map(i => museumArtifacts.find(a => a.id === i.artifactId)?.name || `Hiện vật #${i.artifactId}`);

                          return (
                            <article
                              key={v.id}
                              id={`tour-version-card-${v.id}`}
                              style={{
                                padding: '16px 18px',
                                borderRadius: '12px',
                                background: '#FFFFFF',
                                border: isLive
                                  ? '1.5px solid #ABEFC6'
                                  : (verActive > 0 ? '1.5px solid #FCD34D' : '1px solid #E7DDD5'),
                                display: 'flex',
                                flexDirection: 'column',
                                gap: '10px'
                              }}
                            >
                              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: '10px' }}>
                                <div style={{ display: 'flex', alignItems: 'center', gap: '8px', flexWrap: 'wrap' }}>
                                  <span style={{ fontWeight: '800', fontSize: '0.95rem', color: '#2C1810' }}>
                                    Phiên bản v{v.versionNo}
                                  </span>
                                  <span style={{ fontSize: '0.73rem', fontWeight: '700', padding: '2px 10px', borderRadius: '999px', background: st.bg, color: st.color, border: `1px solid ${st.border}` }}>
                                    {st.text}
                                  </span>
                                  <span style={{ fontSize: '0.78rem', color: '#6B564D' }}>
                                    · {v.estimatedMinutes} phút · {(v.items || []).length} trạm dừng
                                  </span>
                                  {v.publicAt && (
                                    <span style={{ fontSize: '0.75rem', color: '#7A6860' }}>
                                      · Công bố: {formatCurationDate(v.publicAt)}
                                    </span>
                                  )}
                                </div>

                                <div style={{ display: 'flex', alignItems: 'center', gap: '8px' }}>
                                  {canAuthorTour && (activeModalTour.operationalStatus || 'active') !== 'archived' && v.status === 'draft' && (
                                    <button
                                      type="button"
                                      className="btn btn-primary btn-sm"
                                      disabled={busyTourId === activeModalTour.id}
                                      onClick={async () => {
                                        if (busyTourId === activeModalTour.id) return;
                                        setBusyTourId(activeModalTour.id);
                                        try {
                                          const res = await submitTourVersion(v.id);
                                          if (res?.success) {
                                            setVersionModalTour(null);
                                          }
                                        } finally {
                                          setBusyTourId(null);
                                        }
                                      }}
                                    >
                                      <Send size={12} /> {busyTourId === activeModalTour.id ? 'Đang gửi…' : `Gửi duyệt v${v.versionNo}`}
                                    </button>
                                  )}
                                  {v.status === 'approved' && canGovernPublished && (activeModalTour.operationalStatus || 'active') !== 'archived' && (
                                    <button
                                      type="button"
                                      className="btn btn-secondary btn-sm"
                                      style={{ color: '#B42318', borderColor: '#FCA5A5', display: 'inline-flex', alignItems: 'center', gap: '5px' }}
                                      onClick={() => {
                                        setWithdrawTarget({
                                          tourTitle: v.title || activeModalTour.title,
                                          versionId: v.id,
                                          versionNo: v.versionNo,
                                          activeVisitorCount: v.activeVisitorCount || 0
                                        });
                                      }}
                                    >
                                      <RotateCcw size={12} /> Thu hồi v{v.versionNo}
                                    </button>
                                  )}
                                  {canAuthorTour && (activeModalTour.operationalStatus || 'active') !== 'archived' && v.status === 'draft' && (
                                    <button
                                      type="button"
                                      className="btn btn-secondary btn-sm"
                                      title="Mở trình soạn thảo để tiếp tục chỉnh sửa bản nháp này"
                                      onClick={() => {
                                        const targetTour = activeModalTour;
                                        setVersionModalTour(null);
                                        openTourEditor(targetTour, v);
                                      }}
                                    >
                                      <Pencil size={12} /> Chỉnh sửa v{v.versionNo}
                                    </button>
                                  )}
                                  {canAuthorTour && (activeModalTour.operationalStatus || 'active') !== 'archived' && v.status !== 'draft' && v.status !== 'submitted' && (
                                    <button
                                      type="button"
                                      className="btn btn-secondary btn-sm"
                                      disabled={!!modalSubmittedVer && !modalDraftVer}
                                      title={modalSubmittedVer && !modalDraftVer
                                        ? `Đang có phiên bản v${modalSubmittedVer.versionNo} chờ Giám tuyển phê duyệt`
                                        : 'Mở trình soạn thảo bản nháp mới sao chép từ phiên bản này'}
                                      onClick={() => {
                                        const targetTour = activeModalTour;
                                        setVersionModalTour(null);
                                        openTourEditor(targetTour, v);
                                      }}
                                    >
                                      <Copy size={12} /> Tạo bản nháp từ v{v.versionNo}
                                    </button>
                                  )}
                                </div>
                              </div>

                              <div style={{ display: 'flex', alignItems: 'center', gap: '8px', flexWrap: 'wrap', fontSize: '0.76rem', color: '#6B564D' }}>
                                <span style={{
                                  display: 'inline-flex',
                                  alignItems: 'center',
                                  gap: '5px',
                                  padding: '2px 9px',
                                  borderRadius: '999px',
                                  background: verActive > 0 ? '#ECFDF3' : '#F8FAFC',
                                  color: verActive > 0 ? '#15803D' : '#64748B',
                                  border: `1px solid ${verActive > 0 ? '#BBF7D0' : '#E2E8F0'}`,
                                  fontWeight: '700'
                                }}>
                                  <Users size={11} />
                                  {verActive} khách đang đi
                                </span>
                                <span>· {verCompleted} lượt hoàn thành</span>
                              </div>

                              <div>
                                <div style={{ fontSize: '0.86rem', fontWeight: '700', color: '#2C1810', marginBottom: '3px' }}>
                                  {v.title}
                                </div>
                                <p style={{
                                  margin: 0,
                                  fontSize: '0.8rem',
                                  color: '#5C4A42',
                                  lineHeight: 1.5,
                                  display: '-webkit-box',
                                  WebkitLineClamp: 2,
                                  WebkitBoxOrient: 'vertical',
                                  overflow: 'hidden'
                                }}>
                                  {v.description || 'Chưa có mô tả.'}
                                </p>
                              </div>

                              {stopNames.length > 0 && (
                                <div style={{ display: 'flex', flexWrap: 'wrap', alignItems: 'center', gap: '6px' }}>
                                  <span style={{ fontSize: '0.74rem', fontWeight: '700', color: '#7A6860', marginRight: '2px' }}>Lộ trình:</span>
                                  {stopNames.map((name, idx) => (
                                    <React.Fragment key={`${v.id}-${idx}`}>
                                      <span style={{ fontSize: '0.75rem', fontWeight: '600', padding: '3px 9px', borderRadius: '6px', background: '#FAF7F5', border: '1px solid #EDE2DC', color: '#3E2E26' }}>
                                        {idx + 1}. {name}
                                      </span>
                                      {idx < stopNames.length - 1 && <span style={{ fontSize: '0.75rem', color: '#B0A095' }}>→</span>}
                                    </React.Fragment>
                                  ))}
                                </div>
                              )}

                              {v.withdrawReason && (
                                <div style={{
                                  padding: '8px 12px',
                                  borderRadius: '8px',
                                  background: '#FEF2F2',
                                  borderLeft: '3px solid #DC2626',
                                  fontSize: '0.78rem',
                                  color: '#991B1B'
                                }}>
                                  <strong>Lý do thu hồi:</strong> {v.withdrawReason}
                                </div>
                              )}

                              {v.reviewNote && (
                                <div style={{
                                  padding: '8px 12px',
                                  borderRadius: '8px',
                                  background: v.status === 'rejected' ? '#FEF3F2' : '#FAF7F5',
                                  borderLeft: `3px solid ${v.status === 'rejected' ? '#DC2626' : '#C4A482'}`,
                                  fontSize: '0.78rem',
                                  color: v.status === 'rejected' ? '#991B1B' : '#5C4A42'
                                }}>
                                  <strong>Nhận xét Giám tuyển:</strong> {v.reviewNote}
                                </div>
                              )}
                            </article>
                          );
                        });
                        })()}
                      </div>
                    </section>
                  </>
                );
              })()}
            </div>

            <div className="modal-footer">
              <button type="button" className="btn btn-secondary" onClick={() => setVersionModalTour(null)}>Đóng</button>
            </div>
          </div>
        </div>,
        document.body
      );
      })()}
      {/* Enterprise Withdraw Version Modal */}
      {withdrawTarget && (
        <WithdrawVersionModal
          tourTitle={withdrawTarget.tourTitle}
          versionNo={withdrawTarget.versionNo}
          activeVisitorCount={withdrawTarget.activeVisitorCount}
          onClose={() => setWithdrawTarget(null)}
          onConfirm={async (reason, stopActiveVisits) => {
            const res = await withdrawTourVersion(withdrawTarget.versionId, reason, stopActiveVisits);
            if (res?.success) {
              setWithdrawTarget(null);
              setVersionModalTour(null);
            }
          }}
        />
      )}
    </div>
  );
}

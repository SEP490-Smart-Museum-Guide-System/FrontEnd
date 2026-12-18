import ArtifactThumbnail from './ArtifactThumbnail';
import ActionGroup from '../common/ActionGroup';
import { confirmAppDialog } from '../common/appDialogs';
import { artifactReviewLabels, backend } from '../../services/backend';
import { containsPoint } from '../indoor_maps/roomZones';
import React, { useEffect, useMemo, useState } from 'react';
import { createPortal } from 'react-dom';
import { useApp } from '../../context/AppContext';
import {
  Layers,
  Search,
  Filter,
  Plus,
  Box,
  QrCode,
  Sparkles,
  Eye,
  Edit2,
  EyeOff,
  CheckCircle2,
  MapPin,
  Grid,
  List,
  Images,
  Globe,
  AlertTriangle,
  Wrench,
  Compass,
  Users,
  Calendar,
  X
} from 'lucide-react';
import ArtifactDetailModal from './ArtifactDetailModal';
import ArtifactEditModal from './ArtifactEditModal';
import ArtifactPhotoGalleryModal from './ArtifactPhotoGalleryModal';
import ArtifactTranslationModal from './ArtifactTranslationModal';

const EMPTY_LOCATION_LOOKUP = { key: '', galleries: {}, floors: {}, placements: {} };

export default function ArtifactList({ onOpenAIStudio }) {
  const {
    artifacts,
    artifactReviewStatus,
    addArtifact,
    updateArtifact,
    setArtifactVisibility,
    deleteArtifact,
    loadArtifacts,
    selectedMuseumId,
    currentRole,
    showToast
  } = useApp();

  const [searchTerm, setSearchTerm] = useState('');
  const [selectedGallery, setSelectedGallery] = useState('all');
  const [selectedStatus, setSelectedStatus] = useState('all');
  const [selectedDisplayState, setSelectedDisplayState] = useState('all');
  const [viewMode, setViewMode] = useState('table'); // 'table' | 'grid'
  const [showFilters, setShowFilters] = useState(false);
  const activeFilterCount = (selectedGallery !== 'all' ? 1 : 0) + (selectedStatus !== 'all' ? 1 : 0) + (selectedDisplayState !== 'all' ? 1 : 0);

  // Modals state
  const [selectedArtifact, setSelectedArtifact] = useState(null);
  const [editingArtifact, setEditingArtifact] = useState(null);
  const [translatingArtifact, setTranslatingArtifact] = useState(null);
  const [isCreatingNew, setIsCreatingNew] = useState(false);
  const [galleryArtifact, setGalleryArtifact] = useState(null);
  const [maintenanceModal, setMaintenanceModal] = useState(null); // { artifact, impact, loadingImpact, reason, expectedReturnAt, submitting }
  const [locationLookup, setLocationLookup] = useState(EMPTY_LOCATION_LOOKUP);

  // Filter artifacts by museum scope
  const scopedArtifacts = useMemo(() => (
    currentRole === 'administrator'
      ? artifacts
      : artifacts.filter(art => String(art.museumId) === String(selectedMuseumId) || art.museumId === selectedMuseumId)
  ), [artifacts, currentRole, selectedMuseumId]);

  const museumIdsKey = useMemo(() => {
    if (!['administrator', 'museumStaff'].includes(currentRole)) return '';
    if (currentRole === 'museumStaff') {
      return selectedMuseumId ? String(selectedMuseumId) : '';
    }
    return Array.from(
      new Set(
        scopedArtifacts
          .map(a => a.museumId)
          .filter(id => id !== null && id !== undefined && id !== '')
          .map(String)
      )
    ).sort().join(',');
  }, [currentRole, selectedMuseumId, scopedArtifacts]);

  useEffect(() => {
    if (!museumIdsKey) return undefined;
    const controller = new AbortController();
    let cancelled = false;
    const museumIds = museumIdsKey.split(',').filter(Boolean);

    (async () => {
      const galleries = {};
      const floors = {};
      const placements = {};

      await Promise.all(museumIds.map(async (mid) => {
        const [galleryRows, structure, mapRows] = await Promise.all([
          backend(`museums/${mid}/galleries`, { signal: controller.signal }).catch(() => []),
          backend(`museums/${mid}/indoor-structure`, { signal: controller.signal }).catch(() => null),
          backend(`museums/${mid}/indoor-maps`, { signal: controller.signal }).catch(() => [])
        ]);
        if (cancelled || controller.signal.aborted) return;

        for (const f of structure?.floors || []) {
          if (f?.id != null) floors[f.id] = f;
        }
        for (const g of [...(structure?.galleries || []), ...(Array.isArray(galleryRows) ? galleryRows : [])]) {
          if (g?.id != null) galleries[g.id] = g;
        }

        const maps = Array.isArray(mapRows) ? mapRows : [];
        const drafts = await Promise.all(
          maps.map(m =>
            backend(`indoor-maps/${m.id}/draft`, { signal: controller.signal })
              .then(draft => ({ map: m, draft }))
              .catch(() => null)
          )
        );
        if (cancelled || controller.signal.aborted) return;

        for (const entry of drafts) {
          if (!entry?.draft) continue;
          const { map, draft } = entry;
          const mapFloorId = draft.floorId ?? map.floorId ?? null;
          const mapFloor = mapFloorId != null ? floors[mapFloorId] : null;
          const mapFloorName = mapFloor?.name || (mapFloor?.levelNo != null ? `Tầng ${mapFloor.levelNo}` : '');
          const zones = Array.isArray(draft.roomZones) ? draft.roomZones : [];

          for (const marker of draft.markers || []) {
            if (marker?.artifactId == null) continue;
            const matchedZone = zones.find(
              z => Array.isArray(z?.points) && z.points.length >= 3 && containsPoint(z.points, marker)
            );
            const zoneGalleryId = marker.galleryId ?? matchedZone?.galleryId ?? null;
            const zoneGallery = zoneGalleryId != null ? galleries[zoneGalleryId] : null;
            const zoneGalleryFloor = zoneGallery?.floorId != null ? floors[zoneGallery.floorId] : null;
            const zoneGalleryName = zoneGallery?.name || matchedZone?.galleryName || '';
            const candidate = {
              mapId: map.id,
              mapName: draft.name || map.name || '',
              isPublished: Boolean(draft.publishedAt || map.publishedAt),
              isActive: marker.isActive !== false,
              floorName:
                mapFloorName ||
                zoneGalleryFloor?.name ||
                (zoneGallery?.levelNo != null ? `Tầng ${zoneGallery.levelNo}` : ''),
              zoneGalleryId,
              zoneGalleryName
            };
            const existing = placements[marker.artifactId];
            const shouldReplace =
              !existing ||
              (candidate.isActive && !existing.isActive) ||
              (candidate.isActive === existing.isActive && candidate.isPublished && !existing.isPublished) ||
              (candidate.isActive === existing.isActive &&
                candidate.isPublished === existing.isPublished &&
                Boolean(candidate.zoneGalleryName) &&
                !existing.zoneGalleryName);
            if (shouldReplace) {
              placements[marker.artifactId] = candidate;
            }
          }
        }
      }));

      if (!cancelled && !controller.signal.aborted) {
        setLocationLookup({ key: museumIdsKey, galleries, floors, placements });
      }
    })();

    return () => {
      cancelled = true;
      controller.abort();
    };
  }, [museumIdsKey]);

  const activeLocationLookup = locationLookup.key === museumIdsKey ? locationLookup : EMPTY_LOCATION_LOOKUP;

  const enrichedArtifacts = useMemo(() => scopedArtifacts.map(art => {
    const galleryRecord = art.galleryId != null ? activeLocationLookup.galleries[art.galleryId] : null;
    const placement = activeLocationLookup.placements[art.id] || null;
    const resolvedGalleryName = art.galleryName || galleryRecord?.name || placement?.zoneGalleryName || '';
    const galleryFloor = galleryRecord?.floorId != null ? activeLocationLookup.floors[galleryRecord.floorId] : null;
    const resolvedFloorName =
      art.floorName ||
      galleryFloor?.name ||
      (galleryRecord?.levelNo != null ? `Tầng ${galleryRecord.levelNo}` : '') ||
      placement?.floorName ||
      '';
    const resolvedMapName = art.indoorMapName || placement?.mapName || '';
    const floorAlreadyInGallery = Boolean(
      resolvedFloorName &&
      resolvedGalleryName &&
      resolvedGalleryName.toLowerCase().includes(resolvedFloorName.toLowerCase())
    );
    const floorAlreadyInMap = Boolean(
      resolvedFloorName &&
      resolvedMapName &&
      resolvedMapName.toLowerCase().includes(resolvedFloorName.toLowerCase())
    );
    return {
      ...art,
      galleryName: resolvedGalleryName,
      floorName: resolvedFloorName,
      indoorMapName: resolvedMapName,
      _floorAlreadyInGallery: floorAlreadyInGallery,
      _floorAlreadyInMap: floorAlreadyInMap,
      _placementPublished: placement ? placement.isPublished : null,
      _roomFromMapZone: !art.galleryName && !galleryRecord?.name && Boolean(placement?.zoneGalleryName)
    };
  }), [scopedArtifacts, activeLocationLookup]);

  const filteredArtifacts = enrichedArtifacts.filter(art => {
    if (selectedGallery === '__unassigned__') {
      if (art.galleryName || art.indoorMapName) return false;
    } else if (selectedGallery.startsWith('__map__:')) {
      const targetMap = selectedGallery.slice(8);
      if (art.galleryName || art.indoorMapName !== targetMap) return false;
    } else if (selectedGallery !== 'all' && art.galleryName !== selectedGallery) {
      return false;
    }
    if (selectedStatus !== 'all' && artifactReviewStatus(art.id) !== selectedStatus) {
      return false;
    }
    if (selectedDisplayState === 'active' && art.isActive === false) {
      return false;
    }
    if (selectedDisplayState === 'maintenance' && art.isActive !== false) {
      return false;
    }
    if (selectedDisplayState === 'unassigned_gallery' && art.galleryName) {
      return false;
    }
    if (selectedDisplayState === 'unpinned' && art.indoorMapName) {
      return false;
    }
    if (searchTerm.trim()) {
      const q = searchTerm.toLowerCase();
      const matchName = art.name.toLowerCase().includes(q);
      const matchCode = art.code.toLowerCase().includes(q);
      const matchQR = art.qrCode.toLowerCase().includes(q);
      const matchGallery =
        (art.galleryName || '').toLowerCase().includes(q) ||
        (art.floorName || '').toLowerCase().includes(q) ||
        (art.indoorMapName || '').toLowerCase().includes(q);
      const matchTheme = art.category.toLowerCase().includes(q);
      return matchName || matchCode || matchQR || matchGallery || matchTheme;
    }
    return true;
  });

  // Unique galleries & map placements for filter
  const galleryList = Array.from(new Set(enrichedArtifacts.map(a => a.galleryName))).filter(Boolean);
  const mapOnlyList = Array.from(new Set(enrichedArtifacts.filter(a => !a.galleryName && a.indoorMapName).map(a => a.indoorMapName))).filter(Boolean);
  const hasUnassignedLocation = enrichedArtifacts.some(a => !a.galleryName && !a.indoorMapName);

  const totalPublishedCount = scopedArtifacts.filter(a => a.isActive !== false && artifactReviewStatus(a.id) === 'published').length;
  const total3DCount = scopedArtifacts.filter(a => a.has3DModel).length;
  const totalActiveDisplayCount = scopedArtifacts.filter(a => a.isActive !== false).length;

  function formatShortDate(value) {
    if (!value) return '';
    const ts = Date.parse(value);
    if (!Number.isFinite(ts)) return '';
    return new Date(ts).toLocaleDateString('vi-VN', { day: '2-digit', month: '2-digit', year: 'numeric' });
  }

  async function openMaintenanceModal(art) {
    setMaintenanceModal({
      artifact: art,
      impact: null,
      loadingImpact: true,
      reason: 'Bảo dưỡng định kỳ',
      expectedReturnAt: '',
      submitting: false
    });
    try {
      const impact = await backend(`tours/artifact-impact/${art.id}`);
      setMaintenanceModal(prev => (prev && prev.artifact.id === art.id ? { ...prev, impact, loadingImpact: false } : prev));
    } catch (_) {
      setMaintenanceModal(prev => (prev && prev.artifact.id === art.id ? { ...prev, impact: null, loadingImpact: false } : prev));
    }
  }

  async function confirmMaintenance() {
    if (!maintenanceModal || maintenanceModal.submitting) return;
    const { artifact, reason, expectedReturnAt } = maintenanceModal;
    const cleanReason = reason.trim() || 'Đang bảo trì / tạm ngừng trưng bày';
    const returnIso = expectedReturnAt ? new Date(`${expectedReturnAt}T09:00:00Z`).toISOString() : null;
    setMaintenanceModal(prev => (prev ? { ...prev, submitting: true } : prev));
    try {
      await setArtifactVisibility(artifact.id, false, cleanReason, returnIso);
      setMaintenanceModal(null);
    } catch (_) {
      setMaintenanceModal(prev => (prev ? { ...prev, submitting: false } : prev));
    }
  }

  function visibilityAction(art) {
    if (!['administrator', 'museumStaff'].includes(currentRole)) return null;
    const show = art.isActive === false;
    const label = show ? 'Mở lại trưng bày' : 'Tạm bảo trì';
    return <><button type="button" className="btn btn-secondary btn-sm" title={label}
      onClick={async () => {
        if (show) {
          if (await confirmAppDialog('Khách tham quan sẽ xem và quét QR lại được hiện vật này. Các tuyến trước đó bị tạm ngưng vì hiện vật này cũng sẽ tự động mở lại (nếu không còn trạm bảo trì khác).', { title: `Mở lại trưng bày “${art.name}”?`, confirmText: 'Mở lại trưng bày' })) {
            await setArtifactVisibility(art.id, true);
          }
          return;
        }
        openMaintenanceModal(art);
      }}>
      {show ? <Eye size={14} /> : <EyeOff size={14} />}{label}
    </button>
      {show && currentRole === 'administrator' && <button type="button" className="btn btn-secondary btn-sm" title="Xóa hiện vật"
        onClick={async () => {
          if (await confirmAppDialog(`Xóa vĩnh viễn hiện vật “${art.name}”? Hiện vật sẽ bị gỡ khỏi kho và các điểm dừng đang phục vụ khách. Tuyến thiếu hiện vật sẽ tự tạm ngưng nhận khách mới; lịch sử tham quan đã hoàn thành vẫn được giữ nguyên.`,
            { title: 'Xóa hiện vật đã ẩn', destructive: true, confirmText: 'Xóa vĩnh viễn' })) {
            await deleteArtifact(art.id);
          }
        }}>Xóa hiện vật</button>}
    </>;
  }
  return (
    <div>

      {/* Page Header */}
      <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', marginBottom: '24px', flexWrap: 'wrap', gap: '16px' }}>
        <div>
          <h2 style={{ fontSize: '1.625rem', fontWeight: '700', color: 'var(--color-burgundy-900)' }} className="font-serif">
            Kho Quản Lý Hiện Vật & Mã QR
          </h2>
          <p style={{ fontSize: '0.875rem', color: 'var(--color-charcoal-500)', marginTop: '4px' }}>
            Hệ thống quản lý định danh số, tư liệu thuyết minh, mã QR và mô hình 3D cho các hiện vật bảo tàng
          </p>
        </div>

        {['administrator', 'museumStaff'].includes(currentRole) && <div style={{ display: 'flex', gap: '12px' }}>
          <button
            type="button"
            onClick={() => setIsCreatingNew(true)}
            className="btn btn-primary"
          >
            <Plus size={16} /> Thêm hiện vật mới
          </button>
        </div>}
      </div>

      {/* Metrics Row */}
      <div className="stat-grid" style={{ marginBottom: '24px' }}>
        <div className="stat-card stat-card-burgundy">
          <div className="stat-icon-wrapper">
            <Layers size={24} />
          </div>
          <div>
            <div className="stat-value">{scopedArtifacts.length}</div>
            <div className="stat-label">Tổng số hiện vật số hóa</div>
          </div>
        </div>

        <div className="stat-card stat-card-gold">
          <div className="stat-icon-wrapper">
            <CheckCircle2 size={24} />
          </div>
          <div>
            <div className="stat-value">{totalPublishedCount}</div>
            <div className="stat-label">Đã duyệt &amp; xuất bản</div>
          </div>
        </div>

        <div className="stat-card stat-card-blue">
          <div className="stat-icon-wrapper">
            <Box size={24} />
          </div>
          <div>
            <div className="stat-value">{total3DCount}</div>
            <div className="stat-label">Mô hình 3D tương tác (AR)</div>
          </div>
        </div>

        <div className="stat-card stat-card-green">
          <div className="stat-icon-wrapper">
            <MapPin size={24} />
          </div>
          <div>
            <div className="stat-value">{totalActiveDisplayCount}</div>
            <div className="stat-label">Đang trưng bày</div>
          </div>
        </div>
      </div>

      {/* Compact Search + Filter Bar */}
      <div className="card filter-bar" style={{ padding: '12px 20px', marginBottom: '24px' }}>
        {/* Primary row: Search + Quick filters + View toggle */}
        <div style={{ display: 'flex', alignItems: 'center', gap: '12px' }}>
          {/* Search box */}
          <div style={{ position: 'relative', flex: 1, minWidth: '200px' }}>
            <Search size={16} color="var(--color-charcoal-400)" style={{ position: 'absolute', left: '12px', top: '50%', transform: 'translateY(-50%)' }} />
            <input
              type="text"
              className="form-input"
              style={{ paddingLeft: '36px', paddingRight: '36px' }}
              placeholder="Tìm hiện vật, mã, QR, phòng trưng bày..."
              value={searchTerm}
              onChange={(e) => setSearchTerm(e.target.value)}
            />
            {searchTerm && <button type="button" onClick={() => setSearchTerm('')} style={{ position: 'absolute', right: '10px', top: '50%', transform: 'translateY(-50%)', color: 'var(--color-charcoal-400)', padding: '4px' }} title="Xóa tìm kiếm">✕</button>}
          </div>

          {/* Filter toggle button */}
          <button
            type="button"
            className={`btn btn-secondary btn-sm ${showFilters ? 'filter-active' : ''}`}
            onClick={() => setShowFilters(!showFilters)}
            style={{ gap: '6px', position: 'relative' }}
          >
            <Filter size={15} />
            <span>Lọc</span>
            {activeFilterCount > 0 && <span className="filter-count">{activeFilterCount}</span>}
          </button>

          {/* View Mode Switcher */}
          <div className="view-switcher">
            <button
              type="button"
              onClick={() => setViewMode('table')}
              className={viewMode === 'table' ? 'active' : ''}
              title="Xem dạng Bảng"
            >
              <List size={15} />
            </button>
            <button
              type="button"
              onClick={() => setViewMode('grid')}
              className={viewMode === 'grid' ? 'active' : ''}
              title="Xem dạng Thẻ ảnh"
            >
              <Grid size={15} />
            </button>
          </div>
        </div>

        {/* Expandable filter panel */}
        {showFilters && (
          <div className="filter-panel">
            <div className="filter-panel-row">
              <div className="filter-chip-group">
                {(galleryList.length > 0 || mapOnlyList.length > 0 || hasUnassignedLocation) && (
                  <select
                    className="form-select form-select-sm"
                    value={selectedGallery}
                    onChange={(e) => setSelectedGallery(e.target.value)}
                  >
                    <option value="all">Tất cả phòng / vị trí</option>
                    {galleryList.map(g => (
                      <option key={g} value={g}>{g}</option>
                    ))}
                    {mapOnlyList.map(m => (
                      <option key={`__map__:${m}`} value={`__map__:${m}`}>{m} (chưa gán phòng)</option>
                    ))}
                    {hasUnassignedLocation && (
                      <option value="__unassigned__">Chưa phân phòng</option>
                    )}
                  </select>
                )}

                <select
                  className="form-select form-select-sm"
                  value={selectedStatus}
                  onChange={(e) => setSelectedStatus(e.target.value)}
                >
                  <option value="all">Tất cả trạng thái duyệt</option>
                  {Object.entries(artifactReviewLabels).map(([status, label]) => <option key={status} value={status}>{label}</option>)}
                </select>

                <select
                  className="form-select form-select-sm"
                  value={selectedDisplayState}
                  onChange={(e) => setSelectedDisplayState(e.target.value)}
                >
                  <option value="all">Tất cả trạng thái trưng bày</option>
                  <option value="active">Đang trưng bày</option>
                  <option value="maintenance">Tạm bảo trì / Đang ẩn</option>
                  <option value="unassigned_gallery">Chưa phân phòng</option>
                  <option value="unpinned">Chưa gắn sơ đồ</option>
                </select>
              </div>

              {activeFilterCount > 0 && (
                <button
                  type="button"
                  className="btn-link-reset"
                  onClick={() => { setSelectedGallery('all'); setSelectedStatus('all'); setSelectedDisplayState('all'); }}
                >
                  Xóa bộ lọc
                </button>
              )}
            </div>
          </div>
        )}
      </div>

      {/* Artifacts Display: Table View */}
      {viewMode === 'table' ? (
        <div className="card">
          <div className="table-container">
            <table className="data-table">
              <thead>
                <tr>
                  <th style={{ width: '76px', whiteSpace: 'nowrap' }}>Ảnh</th>
                  <th style={{ minWidth: '235px', whiteSpace: 'nowrap' }}>Tên hiện vật &amp; Mã định danh</th>
                  <th style={{ width: '220px', maxWidth: '220px', whiteSpace: 'nowrap' }}>Vị trí &amp; Trưng bày</th>
                  <th style={{ minWidth: '155px', whiteSpace: 'nowrap' }}>Chủ đề hiện vật</th>
                  <th style={{ textAlign: 'center', whiteSpace: 'nowrap' }}>Tính năng số</th>
                  <th style={{ minWidth: '155px', whiteSpace: 'nowrap' }}>Kiểm duyệt nội dung</th>
                  <th style={{ textAlign: 'right', whiteSpace: 'nowrap' }}>Thao tác</th>
                </tr>
              </thead>
              <tbody>
                {filteredArtifacts.length > 0 ? (
                  filteredArtifacts.map(art => (
                    <tr key={art.id}>
                      {/* Image Thumbnail with +N Facebook-style badge & Lightbox click */}
                      <td>
                        <div
                          style={{
                            width: '56px',
                            height: '56px',
                            borderRadius: '8px',
                            overflow: 'hidden',
                            border: '1px solid var(--color-paper-border)',
                            background: '#1A1F26',
                            cursor: 'pointer',
                            position: 'relative'
                          }}
                          onClick={(e) => {
                            e.stopPropagation();
                            setGalleryArtifact(art);
                          }}
                          title="Nhấn để xem từng ảnh (như bài đăng Facebook)"
                        >
                          <ArtifactThumbnail
                            src={art.image || '/assets/images/placeholder.svg'}
                            alt={art.name}
                            style={{ width: '100%', height: '100%', objectFit: 'cover' }}
                          />
                          {art.images && art.images.length > 1 && (
                            <div style={{
                              position: 'absolute',
                              bottom: '2px',
                              right: '2px',
                              background: 'rgba(0, 0, 0, 0.78)',
                              color: '#fff',
                              fontSize: '0.68rem',
                              fontWeight: 700,
                              padding: '1px 5px',
                              borderRadius: '4px',
                              lineHeight: '1.2',
                              pointerEvents: 'none',
                              border: '1px solid rgba(255, 255, 255, 0.25)',
                              backdropFilter: 'blur(2px)'
                            }}>
                              +{art.images.length - 1}
                            </div>
                          )}
                        </div>
                      </td>

                      {/* Name & Code */}
                      <td style={{ minWidth: '235px' }}>
                        <div style={{ display: 'flex', alignItems: 'center', gap: '6px' }}>
                          <button
                            type="button"
                            onClick={() => setSelectedArtifact(art)}
                            style={{ fontWeight: '600', fontSize: '0.9375rem', lineHeight: 1.35, color: 'var(--color-burgundy-800)', textAlign: 'left' }}
                          >
                            {art.name}
                          </button>
                        </div>
                        <div style={{ fontSize: '0.75rem', color: 'var(--color-charcoal-500)', marginTop: '4px', display: 'flex', flexWrap: 'wrap', alignItems: 'center', gap: '3px 10px' }}>
                          <span style={{ whiteSpace: 'nowrap' }}>Mã: <code style={{ color: 'var(--color-charcoal-800)' }}>{art.code}</code></span>
                          {art.qrCode && (
                            <span style={{ whiteSpace: 'nowrap' }}>QR: <code style={{ color: 'var(--color-burgundy-700)' }}>{art.qrCode}</code></span>
                          )}
                        </div>
                      </td>

                      {/* Location & Display Status */}
                      <td style={{ width: '220px', maxWidth: '220px' }}>
                        <div style={{ display: 'flex', flexDirection: 'column', gap: '5px', minWidth: 0 }}>
                          <div style={{ display: 'flex', alignItems: 'center', minWidth: 0 }}>
                            {art.galleryName ? (
                              <span
                                title={art.floorName && !art._floorAlreadyInGallery ? `${art.galleryName} (${art.floorName})` : art.galleryName}
                                style={{
                                  display: 'inline-flex',
                                  alignItems: 'center',
                                  gap: '5px',
                                  maxWidth: '100%',
                                  minWidth: 0,
                                  fontSize: '0.74rem',
                                  fontWeight: '600',
                                  padding: '2px 9px',
                                  borderRadius: '999px',
                                  background: '#F1F5F9',
                                  color: '#334155',
                                  border: '1px solid #CBD5E1'
                                }}
                              >
                                <MapPin size={11} style={{ flexShrink: 0 }} />
                                <span style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                                  {art.galleryName}
                                </span>
                              </span>
                            ) : art.indoorMapName ? (
                              <span
                                title={`Đã gắn trên ${art.indoorMapName}${art._placementPublished === false ? ' (Bản nháp)' : ''} · Chưa chọn phòng trưng bày trong hồ sơ hiện vật`}
                                style={{
                                  display: 'inline-flex',
                                  alignItems: 'center',
                                  gap: '5px',
                                  maxWidth: '100%',
                                  minWidth: 0,
                                  fontSize: '0.74rem',
                                  fontWeight: '600',
                                  padding: '2px 9px',
                                  borderRadius: '999px',
                                  background: '#EFF6FF',
                                  color: '#1D4ED8',
                                  border: '1px solid #BFDBFE'
                                }}
                              >
                                <Compass size={11} style={{ flexShrink: 0 }} />
                                <span style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                                  {art.indoorMapName}
                                </span>
                              </span>
                            ) : (
                              <span
                                style={{
                                  display: 'inline-flex',
                                  alignItems: 'center',
                                  gap: '4px',
                                  fontSize: '0.72rem',
                                  fontWeight: '500',
                                  padding: '2px 8px',
                                  borderRadius: '999px',
                                  background: '#FAF8F5',
                                  color: '#78716C',
                                  border: '1px dashed #D6D3D1',
                                  whiteSpace: 'nowrap'
                                }}
                              >
                                Chưa phân phòng
                              </span>
                            )}
                          </div>

                          <div
                            title={formatShortDate(art.createdAt) ? `Ngày tạo: ${formatShortDate(art.createdAt)}` : undefined}
                            style={{
                              fontSize: '0.73rem',
                              color: art.isActive === false ? '#B45309' : 'var(--color-charcoal-500)',
                              display: 'flex',
                              alignItems: 'center',
                              gap: '6px',
                              whiteSpace: 'nowrap',
                              minWidth: 0
                            }}
                          >
                            <span style={{ display: 'inline-flex', alignItems: 'center', gap: '5px', flexShrink: 0 }}>
                              <span
                                aria-hidden="true"
                                style={{
                                  width: '6px',
                                  height: '6px',
                                  borderRadius: '50%',
                                  background: art.isActive === false ? '#D97706' : '#16A34A',
                                  flexShrink: 0
                                }}
                              />
                              <span style={{ fontWeight: art.isActive === false ? '600' : '400' }}>
                                {art.isActive === false ? 'Tạm bảo trì' : 'Đang trưng bày'}
                              </span>
                            </span>
                            {art.isActive === false && formatShortDate(art.expectedReturnAt) ? (
                              <span style={{ overflow: 'hidden', textOverflow: 'ellipsis' }}>· Dự kiến {formatShortDate(art.expectedReturnAt)}</span>
                            ) : art.floorName && (art.galleryName ? !art._floorAlreadyInGallery : !art._floorAlreadyInMap) ? (
                              <span style={{ color: '#64748B', overflow: 'hidden', textOverflow: 'ellipsis' }}>· {art.floorName}</span>
                            ) : !art.galleryName && !art.indoorMapName && formatShortDate(art.createdAt) ? (
                              <span>· {formatShortDate(art.createdAt)}</span>
                            ) : null}
                            {art.galleryName && art.indoorMapName && (
                              <span
                                title={art._roomFromMapZone
                                  ? `Gắn trên ${art.indoorMapName} (nhận diện từ vùng phòng trên sơ đồ)`
                                  : `Đã gắn trên ${art.indoorMapName}${art._placementPublished === false ? ' (Bản nháp)' : ''}`}
                                style={{
                                  display: 'inline-flex',
                                  alignItems: 'center',
                                  gap: '3px',
                                  fontSize: '0.67rem',
                                  fontWeight: '600',
                                  padding: '1px 6px',
                                  borderRadius: '999px',
                                  background: '#ECFDF5',
                                  color: '#047857',
                                  border: '1px solid #A7F3D0',
                                  flexShrink: 0
                                }}
                              >
                                <Compass size={10} />
                                <span>Sơ đồ</span>
                              </span>
                            )}
                          </div>
                        </div>
                      </td>

                      {/* Period & Material & Topics */}
                      <td style={{ minWidth: '155px' }}>
                        {art.category ? (
                          <div style={{ display: 'flex', flexWrap: 'wrap', gap: '5px', marginBottom: (art.period || art.material) ? '4px' : 0 }}>
                            {art.category.split(',').map(t => t.trim()).filter(Boolean).map(topicName => (
                              <span
                                key={topicName}
                                style={{
                                  display: 'inline-flex',
                                  alignItems: 'center',
                                  fontSize: '0.72rem',
                                  fontWeight: '600',
                                  lineHeight: 1.3,
                                  padding: '3px 9px',
                                  borderRadius: '999px',
                                  background: '#F8F1E7',
                                  color: 'var(--color-burgundy-800)',
                                  border: '1px solid var(--color-paper-border)',
                                  whiteSpace: 'nowrap'
                                }}
                              >
                                {topicName}
                              </span>
                            ))}
                          </div>
                        ) : (
                          <div style={{ fontSize: '0.75rem', color: 'var(--color-charcoal-400)', fontStyle: 'italic', whiteSpace: 'nowrap' }}>Chưa gán chủ đề</div>
                        )}
                        {art.period && <div style={{ fontSize: '0.8125rem' }}>{art.period}</div>}
                        {art.material && <div style={{ fontSize: '0.75rem', color: 'var(--color-charcoal-500)' }}>{art.material}</div>}
                      </td>

                      {/* Digital Features */}
                      <td>
                        <div style={{ display: 'flex', gap: '6px', justifyContent: 'center', flexWrap: 'nowrap' }}>
                          {art.has3DModel ? (
                            <span title="Có mô hình 3D AR" style={{ background: '#DCFCE7', color: '#166534', padding: '4px 6px', borderRadius: '4px', fontSize: '0.7rem', display: 'inline-flex', alignItems: 'center', gap: '3px', whiteSpace: 'nowrap' }}>
                              <Box size={12} /> 3D
                            </span>
                          ) : (
                            <span title="Chưa có 3D" style={{ background: '#F1F5F9', color: '#94A3B8', padding: '4px 6px', borderRadius: '4px', fontSize: '0.7rem', whiteSpace: 'nowrap' }}>
                              Chưa có 3D
                            </span>
                          )}

                          <span title="Mã QR định danh" style={{ background: 'var(--color-burgundy-50)', color: 'var(--color-burgundy-700)', padding: '4px 6px', borderRadius: '4px', fontSize: '0.7rem', display: 'inline-flex', alignItems: 'center', gap: '3px', whiteSpace: 'nowrap' }}>
                            <QrCode size={12} /> QR
                          </span>

                          {art.quizzes && art.quizzes.length > 0 && (
                            <span title={`${art.quizzes.length} câu hỏi trắc nghiệm`} style={{ background: 'var(--color-gold-50)', color: 'var(--color-gold-700)', padding: '4px 6px', borderRadius: '4px', fontSize: '0.7rem', display: 'inline-flex', alignItems: 'center', gap: '3px', whiteSpace: 'nowrap' }}>
                              Câu hỏi: {art.quizzes.length}
                            </span>
                          )}
                        </div>
                      </td>

                      {/* Status */}
                      <td>
                        <span className={`badge-status badge-${artifactReviewStatus(art.id) ?? "draft"}`} style={{ whiteSpace: 'nowrap' }}>
                          {art.isActive === false ? 'Đã ẩn' : artifactReviewLabels[artifactReviewStatus(art.id)] ?? 'Chưa tải được trạng thái'}
                        </span>
                      </td>

                      {/* Actions - hover to reveal, condensed */}
                      <td className="row-actions-cell">
                        <ActionGroup visible={1}>
                          <button
                            type="button"
                            onClick={() => setSelectedArtifact(art)}
                            className="btn btn-secondary btn-sm"
                            title="Xem chi tiết & QR"
                          >
                            <Eye size={14} /> Xem
                          </button>
                          {['administrator', 'museumStaff'].includes(currentRole) && <button
                            type="button"
                            onClick={() => setEditingArtifact(art)}
                            className="btn btn-secondary btn-sm"
                            title="Chỉnh sửa hiện vật"
                          >
                            <Edit2 size={14} /> Sửa
                          </button>}
                          {['administrator', 'museumStaff'].includes(currentRole) && <button
                            type="button"
                            onClick={() => setTranslatingArtifact(art)}
                            className="btn btn-secondary btn-sm"
                            title="Dịch tên tiếng Anh"
                            style={{ display: 'flex', alignItems: 'center', gap: '4px' }}
                          >
                            <Globe size={14} /> Dịch tên
                          </button>}
                          {['administrator', 'museumStaff'].includes(currentRole) && <button
                            type="button"
                            onClick={() => onOpenAIStudio(art)}
                            className="btn btn-gold btn-sm"
                            title="Mở xưởng nội dung AI"
                          >
                            <Sparkles size={14} /> AI Studio
                          </button>}
                          {['administrator', 'museumStaff'].includes(currentRole) && <button
                            type="button"
                            onClick={() => setGalleryArtifact(art)}
                            className="btn btn-secondary btn-sm"
                            title="Xem thư viện ảnh"
                          >
                            <Images size={14} /> Thư viện ảnh
                          </button>}
                          {visibilityAction(art)}
                        </ActionGroup>
                      </td>
                    </tr>
                  ))
                ) : (
                  <tr>
                    <td colSpan={7} style={{ textAlign: 'center', padding: '40px', color: 'var(--color-charcoal-500)' }}>
                      Không tìm thấy hiện vật nào phù hợp với bộ lọc.
                    </td>
                  </tr>
                )}
              </tbody>
            </table>
          </div>
        </div>
      ) : (
        /* Artifacts Display: Grid View */
        <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fill, minmax(300px, 1fr))', gap: '24px' }}>
          {filteredArtifacts.map(art => (
            <div key={art.id} className="card" style={{ display: 'flex', flexDirection: 'column' }}>
              <div
                style={{
                  position: 'relative',
                  height: '180px',
                  background: '#1A1F26',
                  overflow: 'hidden',
                  cursor: 'pointer'
                }}
                onClick={(e) => {
                  e.stopPropagation();
                  setGalleryArtifact(art);
                }}
                title="Nhấn để xem từng ảnh (như bài đăng Facebook)"
              >
                <ArtifactThumbnail
                  src={art.image || '/assets/images/placeholder.svg'}
                  alt={art.name}
                  style={{ width: '100%', height: '100%', objectFit: 'cover' }}
                />
                <div style={{ position: 'absolute', top: '12px', left: '12px', maxWidth: '58%', display: 'flex', gap: '6px' }}>
                  <span
                    className="badge-status"
                    title={art.galleryName || art.indoorMapName || 'Chưa phân phòng'}
                    style={{
                      display: 'inline-flex',
                      alignItems: 'center',
                      gap: '4px',
                      maxWidth: '100%',
                      minWidth: 0,
                      background: 'rgba(255,255,255,0.92)',
                      color: art.galleryName ? '#334155' : (art.indoorMapName ? '#1D4ED8' : '#78716C')
                    }}
                  >
                    {art.galleryName ? (
                      <><MapPin size={11} style={{ flexShrink: 0 }} /><span style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>{art.galleryName}</span></>
                    ) : art.indoorMapName ? (
                      <><Compass size={11} style={{ flexShrink: 0 }} /><span style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>{art.indoorMapName}</span></>
                    ) : (
                      <><MapPin size={11} style={{ flexShrink: 0 }} /><span>Chưa phân phòng</span></>
                    )}
                  </span>
                </div>
                <div style={{ position: 'absolute', top: '12px', right: '12px' }}>
                  <span className={`badge-status badge-${artifactReviewStatus(art.id) ?? "draft"}`}>
                    {art.isActive === false ? 'Đã ẩn' : artifactReviewLabels[artifactReviewStatus(art.id)] ?? 'Chưa tải được trạng thái'}
                  </span>
                </div>
                {art.images && art.images.length > 1 && (
                  <div style={{
                    position: 'absolute',
                    bottom: '10px',
                    left: '10px',
                    background: 'rgba(0,0,0,0.76)',
                    color: '#FFF',
                    fontSize: '0.74rem',
                    fontWeight: 700,
                    padding: '3px 8px',
                    borderRadius: '6px',
                    display: 'flex',
                    alignItems: 'center',
                    gap: '4px',
                    border: '1px solid rgba(255, 255, 255, 0.2)',
                    backdropFilter: 'blur(3px)'
                  }}>
                    <Images size={13} />
                    <span>+{art.images.length - 1} ảnh</span>
                  </div>
                )}
                {art.has3DModel && (
                  <div style={{
                    position: 'absolute',
                    bottom: '10px',
                    right: '10px',
                    background: 'rgba(0,0,0,0.7)',
                    color: '#FFF',
                    fontSize: '0.7rem',
                    padding: '3px 8px',
                    borderRadius: '4px',
                    display: 'flex',
                    alignItems: 'center',
                    gap: '4px'
                  }}>
                    <Box size={12} color="var(--color-gold-400)" /> 3D AR
                  </div>
                )}
              </div>

              <div style={{ padding: '16px', flex: 1, display: 'flex', flexDirection: 'column' }}>
                <h4 style={{ fontSize: '1rem', fontWeight: '700', marginBottom: '4px', color: 'var(--color-charcoal-950)' }}>
                  {art.name}
                </h4>
                <p style={{ fontSize: '0.75rem', color: 'var(--color-burgundy-700)', fontWeight: '600', marginBottom: '8px' }}>
                  {art.galleryName
                    ? (art.floorName && !art._floorAlreadyInGallery ? `${art.galleryName} · ${art.floorName}` : art.galleryName)
                    : art.indoorMapName
                      ? (art.floorName && !art._floorAlreadyInMap ? `${art.indoorMapName} · ${art.floorName}` : art.indoorMapName)
                      : 'Chưa phân phòng'}
                </p>
                <p style={{ fontSize: '0.8125rem', color: 'var(--color-charcoal-600)', lineHeight: '1.5', flex: 1, marginBottom: '16px', display: '-webkit-box', WebkitLineClamp: 2, WebkitBoxOrient: 'vertical', overflow: 'hidden' }}>
                  {art.shortDesc}
                </p>

                <ActionGroup visible={1}>
                  <button
                    type="button"
                    onClick={() => setSelectedArtifact(art)}
                    className="btn btn-secondary btn-sm"
                    style={{ flex: 1 }}
                  >
                    <Eye size={14} /> Xem chi tiết
                  </button>
                  {['administrator', 'museumStaff'].includes(currentRole) && <button
                    type="button"
                    onClick={() => setEditingArtifact(art)}
                    className="btn btn-secondary btn-sm"
                    title="Sửa"
                  >
                    <Edit2 size={14} /> Sửa
                  </button>}
                  {['administrator', 'museumStaff'].includes(currentRole) && <button
                    type="button"
                    onClick={() => setTranslatingArtifact(art)}
                    className="btn btn-secondary btn-sm"
                    title="Dịch tên tiếng Anh"
                  >
                    <Globe size={14} /> Dịch tên
                  </button>}
                  {['administrator', 'museumStaff'].includes(currentRole) && <button
                    type="button"
                    onClick={() => onOpenAIStudio(art)}
                    className="btn btn-gold btn-sm"
                    title="Xưởng nội dung AI"
                  >
                    <Sparkles size={14} /> AI
                  </button>}
                  {visibilityAction(art)}
                </ActionGroup>
              </div>
            </div>
          ))}
        </div>
      )}

      {/* Artifact Detail Modal */}
      {selectedArtifact && (
        <ArtifactDetailModal
          artifact={selectedArtifact}
          readOnly={!['administrator', 'museumStaff'].includes(currentRole)}
          onClose={() => { setSelectedArtifact(null); loadArtifacts(); }}
          onOpenAIStudio={(art) => {
            setSelectedArtifact(null);
            onOpenAIStudio(art);
          }}
        />
      )}

      {/* Artifact Edit / Create Modal */}
      {(editingArtifact || isCreatingNew) && (
        <ArtifactEditModal
          artifact={editingArtifact}
          onClose={() => {
            setEditingArtifact(null);
            setIsCreatingNew(false);
          }}
          onSave={async (artData) => {
            if (!artData.id) {
              return await addArtifact(artData, { notify: false });
            } else {
              return await updateArtifact(artData, { notify: false });
            }
          }}
        />
      )}

      {/* Facebook-style Photo Gallery Modal */}
      {galleryArtifact && (
        <ArtifactPhotoGalleryModal
          artifact={galleryArtifact}
          onClose={() => setGalleryArtifact(null)}
        />
      )}

      {/* English Name Translation Modal */}
      {translatingArtifact && (
        <ArtifactTranslationModal
          artifact={translatingArtifact}
          onClose={() => setTranslatingArtifact(null)}
          onSuccess={loadArtifacts}
          showToast={showToast}
        />
      )}

      {/* Enterprise Artifact Maintenance Modal */}
      {maintenanceModal && typeof document !== 'undefined' && createPortal(
        <div
          className="modal-overlay"
          style={{ zIndex: 10050 }}
          onClick={() => !maintenanceModal.submitting && setMaintenanceModal(null)}
        >
          <div
            className="modal-dialog"
            style={{
              maxWidth: '580px',
              width: '94vw',
              borderRadius: '16px',
              overflow: 'hidden',
              background: '#FFFFFF',
              boxShadow: '0 24px 48px rgba(44, 24, 16, 0.22)'
            }}
            onClick={(e) => e.stopPropagation()}
          >
            {/* Header */}
            <div style={{
              padding: '20px 24px 16px',
              borderBottom: '1px solid #EFE7E1',
              display: 'flex',
              alignItems: 'flex-start',
              justifyContent: 'space-between',
              gap: '14px',
              background: '#FCF9F6'
            }}>
              <div style={{ display: 'flex', alignItems: 'flex-start', gap: '12px', minWidth: 0 }}>
                <div style={{
                  width: '40px',
                  height: '40px',
                  borderRadius: '12px',
                  background: '#FEF3C7',
                  border: '1px solid #FDE68A',
                  color: '#B45309',
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  flexShrink: 0
                }}>
                  <Wrench size={20} />
                </div>
                <div style={{ minWidth: 0 }}>
                  <div style={{ fontSize: '0.68rem', fontWeight: '700', letterSpacing: '0.07em', textTransform: 'uppercase', color: '#92400E', marginBottom: '2px' }}>
                    Quản lý trưng bày hiện vật
                  </div>
                  <h3 className="font-serif" style={{ margin: 0, fontSize: '1.15rem', fontWeight: '700', color: '#2C1810', lineHeight: 1.3 }}>
                    Chuyển hiện vật sang tạm bảo trì
                  </h3>
                  <div style={{ marginTop: '6px', display: 'flex', alignItems: 'center', gap: '8px', flexWrap: 'wrap' }}>
                    <span style={{ fontSize: '0.78rem', fontWeight: '700', padding: '2px 10px', borderRadius: '999px', background: '#F5EDE8', color: '#6F221F' }}>
                      {maintenanceModal.artifact.name}
                    </span>
                    {maintenanceModal.artifact.code && (
                      <span style={{ fontSize: '0.75rem', color: '#7A6860' }}>
                        Mã: {maintenanceModal.artifact.code}
                      </span>
                    )}
                  </div>
                </div>
              </div>
              <button
                type="button"
                aria-label="Đóng"
                disabled={maintenanceModal.submitting}
                onClick={() => setMaintenanceModal(null)}
                style={{
                  border: '1px solid #E7DDD5',
                  background: '#FFFFFF',
                  color: '#6B564D',
                  width: '32px',
                  height: '32px',
                  borderRadius: '8px',
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  cursor: 'pointer',
                  flexShrink: 0
                }}
              >
                <X size={16} />
              </button>
            </div>

            {/* Body */}
            <div style={{ padding: '20px 24px', display: 'flex', flexDirection: 'column', gap: '16px', maxHeight: '72vh', overflowY: 'auto' }}>
              {/* Impact Assessment */}
              {maintenanceModal.loadingImpact ? (
                <div style={{ padding: '14px 16px', borderRadius: '10px', background: '#F8F5EE', border: '1px solid #EAE0D8', fontSize: '0.82rem', color: '#6B564D' }}>
                  Đang kiểm tra mức độ ảnh hưởng đến các tuyến tham quan và khách đang đi…
                </div>
              ) : (() => {
                const impact = maintenanceModal.impact;
                const tourCount = impact?.affectedTourCount || 0;
                const visitCount = impact?.activeVisitCount || 0;
                const affectedTours = impact?.affectedTours || [];
                const hasImpact = tourCount > 0 || visitCount > 0;

                if (!hasImpact) {
                  return (
                    <div style={{
                      padding: '12px 14px',
                      borderRadius: '10px',
                      background: '#F0FDF4',
                      border: '1px solid #BBF7D0',
                      display: 'flex',
                      alignItems: 'flex-start',
                      gap: '10px',
                      fontSize: '0.82rem',
                      color: '#166534'
                    }}>
                      <CheckCircle2 size={17} style={{ flexShrink: 0, marginTop: '1px' }} />
                      <span>Hiện vật này hiện chưa thuộc tuyến công khai nào và không có khách đang tham quan bị ảnh hưởng.</span>
                    </div>
                  );
                }

                return (
                  <div style={{
                    padding: '14px 16px',
                    borderRadius: '12px',
                    background: '#FFFBEB',
                    border: '1px solid #FDE68A',
                    display: 'flex',
                    flexDirection: 'column',
                    gap: '12px'
                  }}>
                    <div style={{ display: 'flex', alignItems: 'center', gap: '8px', color: '#92400E', fontWeight: '700', fontSize: '0.82rem' }}>
                      <AlertTriangle size={16} />
                      <span>Đánh giá ảnh hưởng đến hành trình đang vận hành</span>
                    </div>

                    <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: '10px' }}>
                      <div style={{ padding: '10px 12px', borderRadius: '9px', background: '#FFFFFF', border: '1px solid #FDE68A' }}>
                        <div style={{ display: 'flex', alignItems: 'center', gap: '6px', fontSize: '0.73rem', color: '#78350F', fontWeight: '600' }}>
                          <Compass size={13} /> Tuyến đang công khai
                        </div>
                        <div style={{ fontSize: '1.25rem', fontWeight: '800', color: '#92400E', marginTop: '2px' }}>
                          {tourCount} <span style={{ fontSize: '0.78rem', fontWeight: '500' }}>tuyến</span>
                        </div>
                      </div>
                      <div style={{ padding: '10px 12px', borderRadius: '9px', background: '#FFFFFF', border: '1px solid #FDE68A' }}>
                        <div style={{ display: 'flex', alignItems: 'center', gap: '6px', fontSize: '0.73rem', color: '#78350F', fontWeight: '600' }}>
                          <Users size={13} /> Khách đang đi chưa qua trạm
                        </div>
                        <div style={{ fontSize: '1.25rem', fontWeight: '800', color: visitCount > 0 ? '#B91C1C' : '#92400E', marginTop: '2px' }}>
                          {visitCount} <span style={{ fontSize: '0.78rem', fontWeight: '500' }}>khách</span>
                        </div>
                      </div>
                    </div>

                    {affectedTours.length > 0 && (
                      <div>
                        <div style={{ fontSize: '0.74rem', fontWeight: '600', color: '#78350F', marginBottom: '6px' }}>
                          Các tuyến sẽ tạm ngưng nhận khách mới:
                        </div>
                        <div style={{ display: 'flex', flexWrap: 'wrap', gap: '6px' }}>
                          {affectedTours.map(t => (
                            <span
                              key={`${t.tourId}-${t.versionNo}`}
                              style={{
                                fontSize: '0.75rem',
                                fontWeight: '600',
                                padding: '3px 9px',
                                borderRadius: '999px',
                                background: '#FFFFFF',
                                border: '1px solid #FCD34D',
                                color: '#78350F'
                              }}
                            >
                              {t.title} · v{t.versionNo}
                            </span>
                          ))}
                        </div>
                      </div>
                    )}

                    {(() => {
                      const liveTourVisits = affectedTours.reduce((sum, t) => sum + (t.activeVisitCount || 0), 0);
                      const pinnedOrAiVisits = Math.max(0, visitCount - liveTourVisits);
                      if (pinnedOrAiVisits <= 0) return null;
                      return (
                        <div style={{ fontSize: '0.74rem', color: '#92400E', background: '#FFFFFF', border: '1px dashed #FCD34D', borderRadius: '8px', padding: '7px 10px', lineHeight: 1.45 }}>
                          Bao gồm <strong>{pinnedOrAiVisits} khách</strong> đang tham quan trên <strong>phiên bản cũ</strong> (hoặc lộ trình AI cá nhân) có chứa hiện vật này — các tuyến đã cập nhật bản mới bỏ trạm này sẽ không bị tạm ngưng.
                        </div>
                      );
                    })()}

                    <div style={{ fontSize: '0.77rem', color: '#78350F', lineHeight: 1.5, borderTop: '1px dashed #FCD34D', paddingTop: '10px' }}>
                      • <strong>Khách mới:</strong> Các tuyến trên sẽ tạm ngưng nhận lượt bắt đầu mới cho đến khi hiện vật mở lại.<br />
                      • <strong>Khách đang đi dở:</strong> Tự động nhận thông báo bảo trì, được miễn quét trạm này và tiếp tục hoàn thành hành trình.
                    </div>
                  </div>
                );
              })()}

              {/* Maintenance Reason */}
              <div>
                <label style={{ display: 'block', fontSize: '0.82rem', fontWeight: '700', color: '#2C1810', marginBottom: '8px' }}>
                  Lý do tạm bảo trì
                </label>
                <div style={{ display: 'flex', flexWrap: 'wrap', gap: '6px', marginBottom: '10px' }}>
                  {['Bảo dưỡng định kỳ', 'Phục chế / sửa chữa', 'Di chuyển kho lưu trữ', 'Thay đổi trưng bày'].map(preset => {
                    const active = maintenanceModal.reason === preset;
                    return (
                      <button
                        key={preset}
                        type="button"
                        onClick={() => setMaintenanceModal(prev => (prev ? { ...prev, reason: preset } : prev))}
                        style={{
                          padding: '4px 10px',
                          borderRadius: '999px',
                          fontSize: '0.75rem',
                          fontWeight: active ? '700' : '500',
                          cursor: 'pointer',
                          border: active ? '1px solid #6F221F' : '1px solid #E5D8D0',
                          background: active ? '#6F221F' : '#FAF7F5',
                          color: active ? '#FFFFFF' : '#5C4A42'
                        }}
                      >
                        {preset}
                      </button>
                    );
                  })}
                </div>
                <textarea
                  className="form-input"
                  rows={2}
                  maxLength={500}
                  value={maintenanceModal.reason}
                  onChange={(e) => setMaintenanceModal(prev => (prev ? { ...prev, reason: e.target.value } : prev))}
                  placeholder="Nhập lý do hiển thị cho nhân viên và khách tham quan…"
                  style={{ width: '100%', resize: 'vertical', fontSize: '0.84rem' }}
                />
              </div>

              {/* Optional Expected Return Date */}
              <div>
                <label style={{ display: 'flex', alignItems: 'center', gap: '6px', fontSize: '0.82rem', fontWeight: '600', color: '#5C4A42', marginBottom: '6px' }}>
                  <Calendar size={14} /> Dự kiến mở lại trưng bày <span style={{ fontWeight: '400', color: '#8C7A70' }}>(không bắt buộc)</span>
                </label>
                <input
                  type="date"
                  className="form-input"
                  value={maintenanceModal.expectedReturnAt}
                  onChange={(e) => setMaintenanceModal(prev => (prev ? { ...prev, expectedReturnAt: e.target.value } : prev))}
                  style={{ maxWidth: '220px', fontSize: '0.84rem' }}
                />
              </div>
            </div>

            {/* Footer */}
            <div style={{
              padding: '14px 24px',
              borderTop: '1px solid #EFE7E1',
              background: '#FCF9F6',
              display: 'flex',
              justifyContent: 'flex-end',
              alignItems: 'center',
              gap: '10px'
            }}>
              <button
                type="button"
                className="btn btn-secondary"
                disabled={maintenanceModal.submitting}
                onClick={() => setMaintenanceModal(null)}
              >
                Hủy bỏ
              </button>
              <button
                type="button"
                className="btn btn-primary"
                disabled={maintenanceModal.submitting || maintenanceModal.loadingImpact}
                onClick={confirmMaintenance}
                style={{ background: '#B45309', borderColor: '#B45309', display: 'inline-flex', alignItems: 'center', gap: '6px' }}
              >
                <Wrench size={14} />
                {maintenanceModal.submitting ? 'Đang xử lý…' : 'Xác nhận tạm bảo trì'}
              </button>
            </div>
          </div>
        </div>,
        document.body
      )}
    </div>
  );
}

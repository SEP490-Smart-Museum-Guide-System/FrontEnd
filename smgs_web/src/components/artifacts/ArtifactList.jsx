import ArtifactThumbnail from './ArtifactThumbnail';
import ActionGroup from '../common/ActionGroup';
import { confirmAppDialog } from '../common/appDialogs';
import { artifactReviewLabels, backend } from '../../services/backend';
import React, { useState } from 'react';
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
  Crown,
  Grid,
  List,
  Images,
  Globe
} from 'lucide-react';
import ArtifactDetailModal from './ArtifactDetailModal';
import ArtifactEditModal from './ArtifactEditModal';
import ArtifactPhotoGalleryModal from './ArtifactPhotoGalleryModal';
import ArtifactTranslationModal from './ArtifactTranslationModal';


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
  const [selectedAccessLevel, setSelectedAccessLevel] = useState('all');
  const [viewMode, setViewMode] = useState('table'); // 'table' | 'grid'
  const [showFilters, setShowFilters] = useState(false);
  const activeFilterCount = (selectedGallery !== 'all' ? 1 : 0) + (selectedStatus !== 'all' ? 1 : 0) + (selectedAccessLevel !== 'all' ? 1 : 0);

  // Modals state
  const [selectedArtifact, setSelectedArtifact] = useState(null);
  const [editingArtifact, setEditingArtifact] = useState(null);
  const [translatingArtifact, setTranslatingArtifact] = useState(null);
  const [isCreatingNew, setIsCreatingNew] = useState(false);
  const [galleryArtifact, setGalleryArtifact] = useState(null);

  // Filter artifacts
  const scopedArtifacts = currentRole === 'administrator' 
    ? artifacts 
    : artifacts.filter(art => String(art.museumId) === String(selectedMuseumId) || art.museumId === selectedMuseumId);
  const filteredArtifacts = scopedArtifacts.filter(art => {
    if (selectedGallery !== 'all' && art.galleryName !== selectedGallery) {
      return false;
    }
    if (selectedStatus !== 'all' && artifactReviewStatus(art.id) !== selectedStatus) {
      return false;
    }
    if (selectedAccessLevel !== 'all') {
      const level = (art.accessLevel || 'free').toLowerCase();
      if (level !== selectedAccessLevel) return false;
    }
    if (searchTerm.trim()) {
      const q = searchTerm.toLowerCase();
      const matchName = art.name.toLowerCase().includes(q);
      const matchCode = art.code.toLowerCase().includes(q);
      const matchQR = art.qrCode.toLowerCase().includes(q);
      const matchMaterial = art.material.toLowerCase().includes(q);
      const matchTheme = art.category.toLowerCase().includes(q);
      return matchName || matchCode || matchQR || matchMaterial || matchTheme;
    }
    return true;
  });

  // Unique galleries list for filter
  const galleryList = Array.from(new Set(scopedArtifacts.map(a => a.galleryName))).filter(Boolean);

  const totalPublishedCount = scopedArtifacts.filter(a => a.isActive !== false && artifactReviewStatus(a.id) === 'published').length;
  const total3DCount = scopedArtifacts.filter(a => a.has3DModel).length;
  const totalPremiumCount = scopedArtifacts.filter(a => (a.accessLevel || 'free').toLowerCase() === 'premium').length;

  function formatShortDate(value) {
    if (!value) return '';
    const ts = Date.parse(value);
    if (!Number.isFinite(ts)) return '';
    return new Date(ts).toLocaleDateString('vi-VN', { day: '2-digit', month: '2-digit', year: 'numeric' });
  }

  function visibilityAction(art) {
    if (!['administrator', 'museumStaff'].includes(currentRole)) return null;
    const show = art.isActive === false;
    const label = show ? 'Mở lại trưng bày' : 'Tạm bảo trì';
    return <><button type="button" className="btn btn-secondary btn-sm" title={label}
      onClick={async () => {
        if (show) {
          if (await confirmAppDialog('Khách tham quan sẽ xem và quét QR lại được hiện vật này.', { title: `Mở lại trưng bày “${art.name}”?`, confirmText: 'Mở lại trưng bày' })) {
            await setArtifactVisibility(art.id, true);
          }
          return;
        }

        let impactNote = 'Hiện vật sẽ tạm ngừng trưng bày cho khách tham quan.';
        try {
          const impact = await backend(`tours/artifact-impact/${art.id}`);
          if (impact && (impact.affectedTourCount > 0 || impact.activeVisitCount > 0)) {
            const tourNames = (impact.affectedTours || []).map(t => `${t.title} (v${t.versionNo})`).join(', ');
            impactNote = `CẢNH BÁO ẢNH HƯỞNG:\n• Thuộc ${impact.affectedTourCount} tuyến đang công khai${tourNames ? ` (${tourNames})` : ''}.\n• Hiện có ${impact.activeVisitCount} khách đang tham quan trực tiếp chưa qua trạm này.\n\nKhi chuyển sang tạm bảo trì: các tuyến trên sẽ tạm ngưng nhận khách mới; khách đang đi sẽ nhận thông báo và được miễn quét trạm này.`;
          }
        } catch (_) {}

        if (await confirmAppDialog(impactNote, { title: `Chuyển “${art.name}” sang tạm bảo trì?`, destructive: true, confirmText: 'Xác nhận tạm bảo trì' })) {
          await setArtifactVisibility(art.id, false, 'Đang bảo trì / tạm ngừng trưng bày');
        }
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
            <Crown size={24} />
          </div>
          <div>
            <div className="stat-value">{totalPremiumCount}</div>
            <div className="stat-label">Hiện vật gói Premium</div>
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
              placeholder="Tìm hiện vật, mã, QR, chất liệu..."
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
                {galleryList.length > 0 && (
                  <select
                    className="form-select form-select-sm"
                    value={selectedGallery}
                    onChange={(e) => setSelectedGallery(e.target.value)}
                  >
                    <option value="all">Tất cả phòng trưng bày</option>
                    {galleryList.map(g => (
                      <option key={g} value={g}>{g}</option>
                    ))}
                  </select>
                )}

                <select
                  className="form-select form-select-sm"
                  value={selectedStatus}
                  onChange={(e) => setSelectedStatus(e.target.value)}
                >
                  <option value="all">Tất cả trạng thái</option>
                  {Object.entries(artifactReviewLabels).map(([status, label]) => <option key={status} value={status}>{label}</option>)}
                </select>

                <select
                  className="form-select form-select-sm"
                  value={selectedAccessLevel}
                  onChange={(e) => setSelectedAccessLevel(e.target.value)}
                >
                  <option value="all">Tất cả phân hạng</option>
                  <option value="free">Miễn phí</option>
                  <option value="premium">Premium (Gói số)</option>
                </select>
              </div>

              {activeFilterCount > 0 && (
                <button
                  type="button"
                  className="btn-link-reset"
                  onClick={() => { setSelectedGallery('all'); setSelectedStatus('all'); setSelectedAccessLevel('all'); }}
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
                  <th style={{ width: '80px' }}>Ảnh</th>
                  <th>Tên hiện vật &amp; Mã định danh</th>
                  <th>Phân hạng &amp; Hiển thị</th>
                  <th>Chủ đề hiện vật</th>
                  <th style={{ textAlign: 'center' }}>Tính năng số</th>
                  <th style={{ minWidth: '205px', whiteSpace: 'nowrap' }}>Kiểm duyệt nội dung</th>
                  <th style={{ textAlign: 'right' }}>Thao tác</th>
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
                      <td>
                        <div style={{ display: 'flex', alignItems: 'center', gap: '6px' }}>
                          <button
                            type="button"
                            onClick={() => setSelectedArtifact(art)}
                            style={{ fontWeight: '600', fontSize: '0.9375rem', color: 'var(--color-burgundy-800)', textAlign: 'left' }}
                          >
                            {art.name}
                          </button>
                        </div>
                        <div style={{ fontSize: '0.75rem', color: 'var(--color-charcoal-500)', marginTop: '2px', display: 'flex', gap: '8px' }}>
                          <span>Mã: <code style={{ color: 'var(--color-charcoal-800)' }}>{art.code}</code></span>
                          <span>•</span>
                          <span>QR: <code style={{ color: 'var(--color-burgundy-700)' }}>{art.qrCode}</code></span>
                        </div>
                      </td>

                      {/* Access Level & Visibility */}
                      <td>
                        <div style={{ display: 'flex', alignItems: 'center', gap: '6px', flexWrap: 'wrap' }}>
                          {(art.accessLevel || 'free').toLowerCase() === 'premium' ? (
                            <span
                              style={{
                                display: 'inline-flex',
                                alignItems: 'center',
                                gap: '4px',
                                fontSize: '0.72rem',
                                fontWeight: '700',
                                padding: '2px 8px',
                                borderRadius: '999px',
                                background: '#FEF3C7',
                                color: '#92400E',
                                border: '1px solid #FDE68A'
                              }}
                            >
                              <Crown size={11} /> Premium
                            </span>
                          ) : (
                            <span
                              style={{
                                display: 'inline-flex',
                                alignItems: 'center',
                                fontSize: '0.72rem',
                                fontWeight: '600',
                                padding: '2px 8px',
                                borderRadius: '999px',
                                background: '#F1F5F9',
                                color: '#475569',
                                border: '1px solid #E2E8F0'
                              }}
                            >
                              Miễn phí
                            </span>
                          )}
                        </div>
                        <div style={{ fontSize: '0.74rem', color: 'var(--color-charcoal-500)', marginTop: '4px' }}>
                          {art.isActive === false ? 'Đang ẩn' : 'Đang hiển thị'}
                          {formatShortDate(art.createdAt) ? ` · ${formatShortDate(art.createdAt)}` : ''}
                        </div>
                      </td>

                      {/* Period & Material & Topics */}
                      <td>
                        {art.category ? (
                          <div style={{ display: 'flex', flexWrap: 'wrap', gap: '4px', marginBottom: (art.period || art.material) ? '4px' : 0 }}>
                            {art.category.split(',').map(t => t.trim()).filter(Boolean).map(topicName => (
                              <span
                                key={topicName}
                                style={{
                                  fontSize: '0.7rem',
                                  fontWeight: '600',
                                  padding: '2px 8px',
                                  borderRadius: '10px',
                                  background: '#F8F1E7',
                                  color: 'var(--color-burgundy-800)',
                                  border: '1px solid var(--color-paper-border)'
                                }}
                              >
                                {topicName}
                              </span>
                            ))}
                          </div>
                        ) : (
                          <div style={{ fontSize: '0.75rem', color: 'var(--color-charcoal-400)', fontStyle: 'italic' }}>Chưa gán chủ đề</div>
                        )}
                        {art.period && <div style={{ fontSize: '0.8125rem' }}>{art.period}</div>}
                        {art.material && <div style={{ fontSize: '0.75rem', color: 'var(--color-charcoal-500)' }}>{art.material}</div>}
                      </td>

                      {/* Digital Features */}
                      <td>
                        <div style={{ display: 'flex', gap: '6px', justifyContent: 'center' }}>
                          {art.has3DModel ? (
                            <span title="Có mô hình 3D AR" style={{ background: '#DCFCE7', color: '#166534', padding: '4px 6px', borderRadius: '4px', fontSize: '0.7rem', display: 'flex', alignItems: 'center', gap: '3px' }}>
                              <Box size={12} /> 3D
                            </span>
                          ) : (
                            <span title="Chưa có 3D" style={{ background: '#F1F5F9', color: '#94A3B8', padding: '4px 6px', borderRadius: '4px', fontSize: '0.7rem' }}>
                              Chưa có 3D
                            </span>
                          )}

                          <span title="Mã QR định danh" style={{ background: 'var(--color-burgundy-50)', color: 'var(--color-burgundy-700)', padding: '4px 6px', borderRadius: '4px', fontSize: '0.7rem', display: 'flex', alignItems: 'center', gap: '3px' }}>
                            <QrCode size={12} /> QR
                          </span>

                          {art.quizzes && art.quizzes.length > 0 && (
                            <span title={`${art.quizzes.length} câu hỏi trắc nghiệm`} style={{ background: 'var(--color-gold-50)', color: 'var(--color-gold-700)', padding: '4px 6px', borderRadius: '4px', fontSize: '0.7rem', display: 'flex', alignItems: 'center', gap: '3px' }}>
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
                <div style={{ position: 'absolute', top: '12px', left: '12px', display: 'flex', gap: '6px' }}>
                  {(art.accessLevel || 'free').toLowerCase() === 'premium' ? (
                    <span className="badge-status badge-treasure" style={{ display: 'inline-flex', alignItems: 'center', gap: '4px' }}>
                      <Crown size={11} /> Premium
                    </span>
                  ) : (
                    <span className="badge-status" style={{ background: 'rgba(255,255,255,0.9)', color: '#334155' }}>
                      Miễn phí
                    </span>
                  )}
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
                  {art.galleryName}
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
    </div>
  );
}

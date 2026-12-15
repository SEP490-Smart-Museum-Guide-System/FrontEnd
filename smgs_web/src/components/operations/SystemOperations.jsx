import { backend } from '../../services/backend';
import { Modal, LoadState, ErrorNotice, useData } from '../common/BusinessUI';
import React, { useState, useEffect } from 'react';
import { useApp } from '../../context/AppContext';
import AiClusterHealthPanel from './AiClusterHealthPanel';
import AiActivityConsole from './AiActivityConsole';
import { RefundsPanel, ReconciliationPanel } from './RefundsAndReconciliation';
import {
  Activity,
  AlertTriangle,
  CheckCircle2,
  Headset,
  RotateCcw,
  ShieldCheck,
  Sparkles,
  MessageSquare
} from 'lucide-react';

const groups = {
  support: {
    title: 'Hỗ trợ Khách & Xử lý Khiếu nại',
    description: 'Tiếp nhận và giải quyết phản ánh của Khách tham quan di động trên toàn hệ thống.',
    types: ['support', 'complaint'],
    icon: Headset
  },
  refunds: {
    title: 'Xử lý Yêu cầu Hoàn tiền Vé & Dịch vụ',
    description: 'Tiếp nhận, đối soát và phê duyệt hoặc từ chối yêu cầu hoàn tiền vé và gói dịch vụ.',
    types: ['refund'],
    icon: RotateCcw
  },
  operations: {
    title: 'Lỗi Vận hành & Giám sát Chất lượng AI',
    description: 'Theo dõi sự cố ứng dụng di động, tỷ lệ suy diễn AI và các phản hồi cần kiểm tra nguồn.',
    types: ['operations', 'ai_quality'],
    icon: Activity
  }
};

const typeLabels = {
  support: 'Hỗ trợ khách',
  complaint: 'Khiếu nại dịch vụ',
  refund: 'Yêu cầu hoàn tiền',
  operations: 'Sự cố vận hành',
  ai_quality: 'Chất lượng AI'
};

const statusLabels = {
  new: 'Mới tiếp nhận',
  in_progress: 'Đang xử lý',
  resolved: 'Đã giải quyết',
  closed: 'Đã đóng'
};

function extractOrderRef(text) {
  if (!text) return '';
  const tagMatch = String(text).match(/\[Mã đơn(?: hàng)?:\s*#?([0-9a-f]{8}(?:-[0-9a-f-]+)?)\]/i);
  if (tagMatch) return tagMatch[1].toLowerCase();
  const uuidMatch = String(text).match(/\b([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\b/i);
  if (uuidMatch) return uuidMatch[1].toLowerCase();
  const hashMatch = String(text).match(/#([0-9a-f]{8})\b/i);
  return hashMatch ? hashMatch[1].toLowerCase() : '';
}

function formatComplaintBody(text) {
  return String(text || '').replace(
    /\[Mã đơn(?: hàng)?:\s*#?([0-9a-f]{8})(?:-[0-9a-f-]+)?\]/gi,
    (_, shortId) => `[Mã đơn: #${shortId.toLowerCase()}]`
  );
}

export default function SystemOperations({ mode = 'support' }) {
  const {
    currentRole,
    currentMuseum,
    systemCases,
    updateSystemCase,
    setActiveTab,
    transactions,
    reviews,
    moderateReview,
    showToast,
    logAction,
    pendingNotificationTarget,
    setPendingNotificationTarget
  } = useApp();

  const canManageSupport = currentRole === 'systemStaff';
  const [selectedCase, setSelectedCase] = useState(null);

  useEffect(() => {
    if (!pendingNotificationTarget) return;
    const { type, referenceType, referenceId } = pendingNotificationTarget;
    if (referenceId && (referenceType === 'Complaint' || type === 'COMPLAINT_CREATED' || type === 'COMPLAINT_STATUS_UPDATED')) {
      setFilter('all');
      setSelectedCase(Number(referenceId) || referenceId);
      if (typeof setPendingNotificationTarget === 'function') {
        setPendingNotificationTarget(null);
      }
    }
  }, [pendingNotificationTarget, setPendingNotificationTarget]);
  const [filter, setFilter] = useState('open');
  const [notes, setNotes] = useState({});
  const [modNotes, setModNotes] = useState({});
  const [busyCaseId, setBusyCaseId] = useState(null);
  const [busyReviewId, setBusyReviewId] = useState(null);
  const [searchQuery, setSearchQuery] = useState('');
  const [modFilter, setModFilter] = useState('all'); // 'all' | 'visible' | 'hidden'
  const [modConfirm, setModConfirm] = useState(null); // { item, nextHidden, note }
  const [logFilter, setLogFilter] = useState('unsupported'); // 'unsupported' | 'all' | 'supported'
  const [logPage, setLogPage] = useState(1);

  const shouldLoadAiLogs = mode === 'operations' || mode === 'guide_logs';
  const scopedMuseumId = mode === 'guide_logs' && currentMuseum?.id ? String(currentMuseum.id) : '';
  const aiLogsData = useData(
    shouldLoadAiLogs ? `guide-logs:${mode}:${scopedMuseumId}:${logFilter}:${logPage}` : 'guide-logs:idle',
    async signal => {
      if (!shouldLoadAiLogs) return { items: [], totalCount: 0 };
      const qs = new URLSearchParams({ page: String(logPage), pageSize: '20' });
      if (scopedMuseumId) qs.set('museumId', scopedMuseumId);
      if (logFilter === 'unsupported') qs.set('supported', 'false');
      if (logFilter === 'supported') qs.set('supported', 'true');
      return await backend(`guide/logs?${qs.toString()}`, { signal });
    },
    { items: [], totalCount: 0 }
  );

  // 0. REFUNDS & RECONCILIATION MODES [F15]
  if (mode === 'refunds') return <RefundsPanel />;
  if (mode === 'reconciliation') return <ReconciliationPanel />;

  // 1. REVIEW MODERATION MODE [WEB-O05]
  if (mode === 'review_moderation') {
    const visibleItems = reviews.filter(item => !item.hidden);
    const hiddenCount = reviews.length - visibleItems.length;
    const query = searchQuery.trim().toLowerCase();
    const visibleReviews = reviews.filter(r => {
      if (modFilter === 'visible' && r.hidden) return false;
      if (modFilter === 'hidden' && !r.hidden) return false;
      if (!query) return true;
      return (
        (r.visitorName || '').toLowerCase().includes(query) ||
        (r.comment || '').toLowerCase().includes(query) ||
        (r.museumName || '').toLowerCase().includes(query)
      );
    });

    const handleRequestModeration = item => {
      const nextHidden = !item.hidden;
      const typedNote = (modNotes[item.id] || '').trim();
      if (nextHidden && typedNote.length < 3) {
        showToast('Vui lòng nhập lý do ẩn phản hồi (tối thiểu 3 ký tự).', 'warning');
        return;
      }
      setModConfirm({ item, nextHidden, note: typedNote });
    };

    const handleConfirmModeration = async () => {
      if (!modConfirm || busyReviewId === modConfirm.item.id) return;
      const { item, nextHidden, note } = modConfirm;
      setBusyReviewId(item.id);
      try {
        const result = await moderateReview(item.id, nextHidden, note || null);
        if (result?.success) {
          setModNotes(prev => ({ ...prev, [item.id]: '' }));
          setModConfirm(null);
        }
      } finally {
        setBusyReviewId(null);
      }
    };

    return (
      <div className="operations-page">
        <section className="role-dashboard-hero" style={{ marginBottom: '24px' }}>
          <div className="role-dashboard-eyebrow">NHÂN VIÊN HỆ THỐNG · KIỂM DUYỆT NỘI DUNG TOÀN HỆ THỐNG</div>
          <div style={{ display: 'flex', alignItems: 'center', gap: '12px' }}>
            <ShieldCheck size={28} color="var(--color-burgundy-700)" />
            <h1 style={{ margin: 0 }}>Kiểm duyệt Phản hồi & Đánh giá của Khách</h1>
          </div>
          <p>
            Rà soát các phản hồi có ngôn từ không phù hợp hoặc vi phạm tiêu chuẩn cộng đồng. Việc phản hồi chuyên môn vẫn do Nhân viên bảo tàng phụ trách.
          </p>
        </section>

        {/* Metric summary */}
        <div className="stat-grid" style={{ marginBottom: '20px' }}>
          <div className="stat-card stat-card-burgundy">
            <div className="stat-icon-wrapper"><MessageSquare size={22} /></div>
            <div>
              <div className="stat-value">{reviews.length}</div>
              <div className="stat-label">Tổng phản hồi</div>
              <small>Từ khách tham quan</small>
            </div>
          </div>
          <div className="stat-card stat-card-green">
            <div className="stat-icon-wrapper"><CheckCircle2 size={22} /></div>
            <div>
              <div className="stat-value">{visibleItems.length}</div>
              <div className="stat-label">Đang hiển thị</div>
              <small>Đạt chuẩn cộng đồng</small>
            </div>
          </div>
          <div className="stat-card stat-card-gold">
            <div className="stat-icon-wrapper"><AlertTriangle size={22} /></div>
            <div>
              <div className="stat-value">{hiddenCount}</div>
              <div className="stat-label">Đã ẩn / Vi phạm</div>
              <small>Cần theo dõi</small>
            </div>
          </div>
        </div>

        {/* List of reviews */}
        <div className="card" style={{ padding: '0', overflow: 'hidden' }}>
          <div className="card-header" style={{ padding: '16px 20px', borderBottom: '1px solid var(--color-paper-border)', flexWrap: 'wrap', gap: '12px' }}>
            <div style={{ display: 'flex', alignItems: 'center', gap: '10px', flexWrap: 'wrap' }}>
              <h2 className="card-title" style={{ fontSize: '1rem', margin: 0 }}>Danh sách phản hồi tham quan</h2>
              <div style={{ display: 'flex', gap: '6px', flexWrap: 'wrap' }}>
                {[
                  ['all', `Tất cả (${reviews.length})`],
                  ['visible', `Đang hiển thị (${visibleItems.length})`],
                  ['hidden', `Đã ẩn (${hiddenCount})`]
                ].map(([id, label]) => (
                  <button
                    key={id}
                    type="button"
                    className={`btn btn-sm ${modFilter === id ? 'btn-primary' : 'btn-secondary'}`}
                    onClick={() => setModFilter(id)}
                  >
                    {label}
                  </button>
                ))}
              </div>
            </div>
            <input
              type="text"
              className="form-input"
              style={{ width: '260px', minHeight: '38px', padding: '6px 12px', fontSize: '0.8rem' }}
              placeholder="Tìm theo tên khách, nội dung..."
              value={searchQuery}
              onChange={(e) => setSearchQuery(e.target.value)}
            />
          </div>

          <div className="operations-list" style={{ padding: '16px 20px' }}>
            {visibleReviews.length > 0 ? visibleReviews.map(item => (
              <article className="card operations-case" key={item.id} style={{ marginBottom: '14px' }}>
                <div className="operations-case-top">
                  <span className="operations-tag">{item.museumName}</span>
                  <span className={`badge-status ${item.hidden ? 'badge-rejected' : 'badge-approved'}`}>
                    {item.hidden ? 'Đã ẩn vì vi phạm' : 'Đang hiển thị công khai'}
                  </span>
                </div>
                <div style={{ display: 'flex', alignItems: 'center', gap: '8px', margin: '4px 0' }}>
                  <strong style={{ fontSize: '0.95rem', color: 'var(--color-charcoal-900)' }}>
                    {item.visitorName}
                  </strong>
                  <span style={{ color: 'var(--color-gold-600)', fontWeight: '700', fontSize: '0.85rem' }}>
                    ★ {item.rating}/5 sao
                  </span>
                </div>
                <p style={{ margin: '4px 0 10px', fontSize: '0.85rem', color: 'var(--color-charcoal-800)', lineHeight: 1.5 }}>
                  "{item.comment}"
                </p>
                {item.moderationNote && (
                  <p style={{ margin: '0 0 10px', fontSize: '0.8rem', color: 'var(--color-burgundy-800)', background: '#FFFDF8', padding: '6px 10px', borderRadius: '6px', border: '1px solid var(--color-paper-border)' }}>
                    <strong>Ghi chú kiểm duyệt:</strong> {item.moderationNote}
                  </p>
                )}
                <div className="operations-case-footer" style={{ borderTop: '1px solid var(--color-paper-border)', paddingTop: '10px', display: 'flex', gap: '8px', alignItems: 'center', flexWrap: 'wrap' }}>
                  <small style={{ color: 'var(--color-charcoal-500)', marginRight: 'auto' }}>
                    {item.targetName || `Lượt tham quan #${item.visitId}`} · Ngày gửi: {item.createdAt ? new Date(item.createdAt).toLocaleString('vi-VN') : (item.date || '—')}
                  </small>
                  <input
                    type="text"
                    className="form-input"
                    style={{ minWidth: '220px', maxWidth: '300px', minHeight: '38px', padding: '6px 12px', fontSize: '0.8rem' }}
                    placeholder={item.hidden ? 'Ghi chú khôi phục (tùy chọn)...' : 'Lý do ẩn phản hồi (bắt buộc)...'}
                    value={modNotes[item.id] || ''}
                    onChange={e => setModNotes(prev => ({ ...prev, [item.id]: e.target.value }))}
                  />
                  <button
                    className={`btn btn-sm ${item.hidden ? 'btn-primary' : 'btn-secondary'}`}
                    type="button"
                    disabled={busyReviewId === item.id}
                    onClick={() => handleRequestModeration(item)}
                  >
                    {busyReviewId === item.id ? 'Đang cập nhật…' : (item.hidden ? 'Hiện lại phản hồi' : 'Ẩn phản hồi')}
                  </button>
                </div>
              </article>
            )) : (
              <div style={{ textAlign: 'center', padding: '32px 20px', color: 'var(--color-charcoal-500)' }}>
                Không có phản hồi nào khớp với bộ lọc hiện tại.
              </div>
            )}
          </div>
        </div>

        {modConfirm && (
          <Modal
            title={modConfirm.nextHidden ? 'Xác nhận ẩn phản hồi' : 'Xác nhận khôi phục phản hồi'}
            busy={busyReviewId === modConfirm.item.id}
            onClose={() => setModConfirm(null)}
          >
            <div style={{ display: 'flex', flexDirection: 'column', gap: '12px' }}>
              <p style={{ margin: 0, fontSize: '0.9rem', color: 'var(--color-charcoal-800)' }}>
                {modConfirm.nextHidden
                  ? 'Phản hồi này sẽ bị ẩn khỏi danh sách hiển thị công khai và khỏi màn hình của Nhân viên bảo tàng.'
                  : 'Phản hồi này sẽ được hiển thị lại công khai và xuất hiện trở lại tại màn hình của Nhân viên bảo tàng.'}
              </p>
              <div style={{ background: 'var(--color-paper-light)', padding: '10px 12px', borderRadius: '8px', border: '1px solid var(--color-paper-border)', fontSize: '0.85rem' }}>
                <div><strong>{modConfirm.item.visitorName}</strong> · {modConfirm.item.museumName} · ★ {modConfirm.item.rating}/5</div>
                <div style={{ marginTop: '4px', color: 'var(--color-charcoal-700)' }}>"{modConfirm.item.comment || 'Không có bình luận'}"</div>
                {modConfirm.note && (
                  <div style={{ marginTop: '6px', color: 'var(--color-burgundy-800)' }}>
                    <strong>Ghi chú kiểm duyệt:</strong> {modConfirm.note}
                  </div>
                )}
              </div>
              <div style={{ display: 'flex', justifyContent: 'flex-end', gap: '8px', marginTop: '4px' }}>
                <button
                  type="button"
                  className="btn btn-secondary btn-sm"
                  disabled={busyReviewId === modConfirm.item.id}
                  onClick={() => setModConfirm(null)}
                >
                  Hủy
                </button>
                <button
                  type="button"
                  className="btn btn-primary btn-sm"
                  disabled={busyReviewId === modConfirm.item.id}
                  onClick={handleConfirmModeration}
                >
                  {busyReviewId === modConfirm.item.id
                    ? 'Đang lưu…'
                    : (modConfirm.nextHidden ? 'Xác nhận ẩn' : 'Xác nhận hiện lại')}
                </button>
              </div>
            </div>
          </Modal>
        )}
      </div>
    );
  }

  // 3. SUPPORT & OPERATIONS CASE RENDERING [WEB-O02]
  const handleOpenRefundForComplaint = (item, orderRef) => {
    setPendingNotificationTarget({
      type: 'COMPLAINT_REFUND_LOOKUP',
      orderRef,
      complaintId: item.id,
      reason: `Đối soát hoàn tiền theo hồ sơ khiếu nại #${item.id}`
    });
    setActiveTab('refunds');
  };

  const handleCaseAction = async (id, status, note, clearNote = true) => {
    if (busyCaseId === id) return;
    setBusyCaseId(id);
    try {
      const res = await updateSystemCase(id, status, note);
      if (res?.success && clearNote) {
        setNotes(prev => ({ ...prev, [id]: '' }));
      }
    } finally {
      setBusyCaseId(null);
    }
  };

  const handleSendProgress = async (item) => {
    const text = (notes[item.id] || '').trim();
    if (text.length < 3) {
      showToast('Vui lòng nhập nội dung phản hồi / cập nhật tiến độ cho khách hàng (tối thiểu 3 ký tự).', 'warning');
      return;
    }
    await handleCaseAction(item.id, 'in_progress', text, true);
  };

  const isTerminal = st => st === 'resolved' || st === 'closed';

  const renderCaseCards = (caseList, emptyText) => (
    <div className="operations-list">
      {caseList.map(item => {
        const orderRef = item.orderRef || extractOrderRef(`${item.title} ${item.detail}`);
        return (
          <article className="card operations-case" key={item.id} style={{ marginBottom: '16px' }}>
            <div className="operations-case-top">
              <div style={{ display: 'flex', gap: '8px', alignItems: 'center', flexWrap: 'wrap' }}>
                <span className="operations-tag">{typeLabels[item.type] || 'Yêu cầu hỗ trợ'}</span>
                {item.museumName && (
                  <span className="operations-tag">{item.museumName}</span>
                )}
                {orderRef && (
                  <span className="operations-tag" style={{ background: '#F4EAE4', color: '#6B2D2F' }}>
                    Đơn #{orderRef.slice(0, 8)}
                  </span>
                )}
              </div>
              <span className={`badge-status ${item.status === 'resolved' ? 'badge-approved' : item.status === 'closed' ? 'badge-rejected' : 'badge-pending'}`}>
                {statusLabels[item.status] || item.status}
              </span>
            </div>

            <h2 style={{ fontSize: '1.05rem', margin: '6px 0', color: 'var(--color-charcoal-900)' }}>
              {item.title}
            </h2>
            <button className="btn btn-secondary btn-sm" onClick={() => setSelectedCase(item.id)}>Xem hồ sơ chi tiết</button>
            <p style={{ fontSize: '0.875rem', color: 'var(--color-charcoal-700)', margin: '8px 0 10px', lineHeight: 1.5, whiteSpace: 'pre-wrap' }}>
              {formatComplaintBody(item.detail)}
            </p>

            <div className="operations-meta" style={{ display: 'flex', gap: '16px', flexWrap: 'wrap', fontSize: '0.8rem', color: 'var(--color-charcoal-500)' }}>
              <span>Mã hồ sơ: <strong>#{item.id}</strong></span>
              {item.museumName && <span>Bảo tàng: <strong>{item.museumName}</strong></span>}
              <span>Khách hàng: <strong>{item.visitor}</strong></span>
              <span>Ngày gửi: {item.createdAt ? new Date(item.createdAt).toLocaleString('vi-VN') : '—'}</span>
            </div>

            {canManageSupport && !isTerminal(item.status) && (
              <div className="operations-actions" style={{ marginTop: '14px', display: 'flex', gap: '8px', alignItems: 'center', flexWrap: 'wrap' }}>
                <input
                  className="form-input"
                  style={{ flex: 1, minWidth: '240px', fontSize: '0.82rem' }}
                  value={notes[item.id] || ''}
                  onChange={(e) => setNotes(prev => ({ ...prev, [item.id]: e.target.value }))}
                  placeholder="Nhập phản hồi cho khách hoặc lý do đóng/xử lý..."
                />
                {item.status === 'new' && (
                  <button
                    type="button"
                    className="btn btn-secondary btn-sm"
                    disabled={busyCaseId === item.id}
                    onClick={() => handleCaseAction(item.id, 'in_progress', notes[item.id] || '', Boolean(notes[item.id]))}
                  >
                    {busyCaseId === item.id ? 'Đang xử lý…' : 'Tiếp nhận'}
                  </button>
                )}
                {item.status === 'in_progress' && (
                  <button
                    type="button"
                    className="btn btn-secondary btn-sm"
                    disabled={busyCaseId === item.id}
                    onClick={() => handleSendProgress(item)}
                  >
                    {busyCaseId === item.id ? 'Đang gửi…' : 'Cập nhật tiến độ'}
                  </button>
                )}
                {orderRef && (
                  <button
                    type="button"
                    className="btn btn-secondary btn-sm"
                    onClick={() => handleOpenRefundForComplaint(item, orderRef)}
                  >
                    <RotateCcw size={13} /> Kiểm tra / Hoàn tiền #{orderRef.slice(0, 8)}
                  </button>
                )}
                {mode !== 'operations' && (
                  <button
                    type="button"
                    className="btn btn-secondary btn-sm"
                    onClick={() => setActiveTab('operations')}
                  >
                    <Activity size={13} /> Kiểm tra AI / Sự cố
                  </button>
                )}
                {item.status === 'in_progress' && (
                  <button
                    type="button"
                    className="btn btn-primary btn-sm"
                    disabled={busyCaseId === item.id}
                    onClick={() => handleCaseAction(item.id, 'resolved', notes[item.id] || 'Đã xác minh và giải quyết cho khách hàng.', true)}
                  >
                    {busyCaseId === item.id ? 'Đang lưu…' : 'Hoàn tất hỗ trợ'}
                  </button>
                )}
                <button
                  type="button"
                  className="btn btn-secondary btn-sm"
                  style={{ color: 'var(--color-danger)', borderColor: 'var(--color-danger)' }}
                  disabled={busyCaseId === item.id}
                  onClick={() => handleCaseAction(item.id, 'closed', notes[item.id] || 'Đã đóng hồ sơ hỗ trợ.', true)}
                >
                  {busyCaseId === item.id ? 'Đang đóng…' : 'Đóng / Từ chối'}
                </button>
              </div>
            )}

            {item.status === 'resolved' && canManageSupport && (
              <div style={{ marginTop: '12px', display: 'flex', gap: '8px', flexWrap: 'wrap' }}>
                <button
                  type="button"
                  className="btn btn-secondary btn-sm"
                  disabled={busyCaseId === item.id}
                  onClick={() => handleCaseAction(item.id, 'in_progress', notes[item.id] || 'Mở lại hồ sơ để kiểm tra bổ sung.', true)}
                >
                  {busyCaseId === item.id ? 'Đang xử lý…' : 'Mở lại xử lý'}
                </button>
                <button
                  type="button"
                  className="btn btn-secondary btn-sm"
                  disabled={busyCaseId === item.id}
                  onClick={() => handleCaseAction(item.id, 'closed', notes[item.id] || 'Xác nhận hoàn tất và đóng hồ sơ.', true)}
                >
                  {busyCaseId === item.id ? 'Đang đóng…' : 'Đóng hồ sơ'}
                </button>
              </div>
            )}

            {item.note && (
              <div className="operations-note" style={{ marginTop: '10px', fontSize: '0.825rem' }}>
                <strong>Biên bản xử lý:</strong> {item.note}
              </div>
            )}
          </article>
        );
      })}

      {!caseList.length && (
        <div className="card operations-empty" style={{ padding: '40px', textAlign: 'center', color: 'var(--color-charcoal-500)' }}>
          <Sparkles size={24} style={{ marginBottom: '8px' }} />
          <p>{emptyText}</p>
        </div>
      )}
    </div>
  );

  const renderGuideLogsSection = () => {
    const logs = aiLogsData.data?.items || [];
    const totalCount = aiLogsData.data?.totalCount || 0;
    return (
      <>
        {aiLogsData.error && (
          <div style={{ marginBottom: '16px', display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: '12px', flexWrap: 'wrap' }}>
            <ErrorNotice>{aiLogsData.error}</ErrorNotice>
            <button type="button" className="btn btn-secondary btn-sm" onClick={aiLogsData.reload}>Thử lại</button>
          </div>
        )}

        {/* Filter Toolbar */}
        <div className="card" style={{ padding: '14px 20px', marginBottom: '16px', display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: '12px' }}>
          <div style={{ display: 'flex', gap: '8px', alignItems: 'center', flexWrap: 'wrap' }}>
            <strong style={{ fontSize: '0.9rem', color: 'var(--color-charcoal-900)' }}>Bộ lọc nhật ký:</strong>
            <button
              type="button"
              className={`btn btn-sm ${logFilter === 'unsupported' ? 'btn-primary' : 'btn-secondary'}`}
              onClick={() => { setLogFilter('unsupported'); setLogPage(1); }}
            >
              Chưa có tài liệu
            </button>
            <button
              type="button"
              className={`btn btn-sm ${logFilter === 'all' ? 'btn-primary' : 'btn-secondary'}`}
              onClick={() => { setLogFilter('all'); setLogPage(1); }}
            >
              Tất cả câu hỏi
            </button>
            <button
              type="button"
              className={`btn btn-sm ${logFilter === 'supported' ? 'btn-primary' : 'btn-secondary'}`}
              onClick={() => { setLogFilter('supported'); setLogPage(1); }}
            >
              Đã giải đáp tốt
            </button>
            <button
              type="button"
              className="btn btn-sm btn-secondary"
              onClick={aiLogsData.reload}
            >
              Tải lại
            </button>
          </div>
          <span style={{ fontSize: '0.85rem', color: 'var(--color-charcoal-500)' }}>
            Tổng cộng: <strong>{totalCount}</strong> lượt hỏi đáp
          </span>
        </div>

        {/* Cases */}
        <div className="card" style={{ padding: '0', overflow: 'hidden' }}>
          <div className="card-header" style={{ padding: '16px 20px', borderBottom: '1px solid var(--color-paper-border)' }}>
            <h2 className="card-title" style={{ fontSize: '1rem', margin: 0 }}>
              Danh sách câu hỏi của Khách tham quan ({logs.length})
            </h2>
          </div>
          <div className="operations-list" style={{ padding: '16px 20px' }}>
            {logs.length > 0 ? logs.map(item => (
              <article className="card operations-case" key={item.id} style={{ marginBottom: '14px' }}>
                <div className="operations-case-top">
                  <span className="operations-tag">{item.museumName || `Bảo tàng #${item.museumId}`}</span>
                  <span className={`badge-status ${item.supported ? 'badge-approved' : 'badge-rejected'}`}>
                    {item.supported ? 'Đã giải đáp từ tài liệu' : 'Chưa có tài liệu thuyết minh'}
                  </span>
                </div>
                <h3 style={{ fontSize: '0.98rem', margin: '6px 0', color: 'var(--color-charcoal-900)' }}>
                  {item.question}
                </h3>
                <p style={{ fontSize: '0.875rem', color: 'var(--color-charcoal-700)', margin: '4px 0 10px', background: 'var(--color-paper-light)', padding: '10px 12px', borderRadius: '6px' }}>
                  <strong>Trả lời:</strong> {item.answer}
                </p>
                <div className="operations-meta" style={{ display: 'flex', gap: '16px', flexWrap: 'wrap', fontSize: '0.8rem', color: 'var(--color-charcoal-500)' }}>
                  <span>Hiện vật: <strong>{item.artifactName || `#${item.artifactId}`}</strong></span>
                  {item.contentVersionNo != null && <span>Nguồn tham chiếu: <strong>Phiên bản v{item.contentVersionNo}</strong></span>}
                  <span>Thời gian: {item.createdAt ? new Date(item.createdAt).toLocaleString('vi-VN') : '—'}</span>
                  <span>Ngôn ngữ: <strong style={{ textTransform: 'uppercase' }}>{item.languageCode || 'vi'}</strong></span>
                </div>
              </article>
            )) : (
              <div style={{ textAlign: 'center', padding: '36px 20px', color: 'var(--color-charcoal-500)' }}>
                <CheckCircle2 size={32} color="var(--color-success)" style={{ marginBottom: '8px' }} />
                <p>Không có câu hỏi nào trong danh mục này.</p>
              </div>
            )}
          </div>
          {totalCount > 20 && (
            <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: '12px', padding: '12px 20px', borderTop: '1px solid var(--color-paper-border)', flexWrap: 'wrap' }}>
              <small style={{ color: 'var(--color-charcoal-500)' }}>
                Trang {logPage}/{Math.max(1, Math.ceil(totalCount / 20))} · Tổng {totalCount} câu hỏi
              </small>
              <div style={{ display: 'flex', gap: '8px' }}>
                <button
                  type="button"
                  className="btn btn-secondary btn-sm"
                  disabled={logPage <= 1}
                  onClick={() => setLogPage(p => Math.max(1, p - 1))}
                >
                  Trang trước
                </button>
                <button
                  type="button"
                  className="btn btn-secondary btn-sm"
                  disabled={logPage >= Math.max(1, Math.ceil(totalCount / 20))}
                  onClick={() => setLogPage(p => p + 1)}
                >
                  Trang sau
                </button>
              </div>
            </div>
          )}
        </div>
      </>
    );
  };

  // 2A. CURATOR / STAFF GUIDE LOGS MODE (Hậu kiểm câu trả lời Trợ lý AI)
  if (mode === 'guide_logs') {
    return (
      <div className="operations-page">
        <section className="role-dashboard-hero" style={{ marginBottom: '24px' }}>
          <div className="role-dashboard-eyebrow">
            GIÁM TUYỂN · HẬU KIỂM TRỢ LÝ AI{currentMuseum?.shortName || currentMuseum?.name ? ` · ${currentMuseum.shortName || currentMuseum.name}` : ''}
          </div>
          <div style={{ display: 'flex', alignItems: 'center', gap: '12px' }}>
            <MessageSquare size={28} color="var(--color-burgundy-700)" />
            <h1 style={{ margin: 0 }}>Nhật ký Hỏi đáp Trợ lý AI</h1>
          </div>
          <p style={{ marginTop: '8px', marginBottom: 0 }}>
            Rà soát các câu hỏi của Khách tham quan và câu trả lời của Trợ lý AI trong phạm vi phụ trách để phát hiện nội dung lịch sử cần bổ sung hoặc hiệu đính.
          </p>
        </section>
        {renderGuideLogsSection()}
      </div>
    );
  }

  // 2B. OPERATIONS & AI QUALITY MODE [WEB-O06]
  if (mode === 'operations') {
    const technicalCases = systemCases.filter(item => item.type === 'operations' || item.type === 'ai_quality');
    const shownTechnicalCases = filter === 'all'
      ? technicalCases
      : technicalCases.filter(item => filter === 'open' ? !isTerminal(item.status) : item.status === filter);

    return (
      <div className="operations-page">
        <section className="role-dashboard-hero" style={{ marginBottom: '24px' }}>
          <div className="role-dashboard-eyebrow">NHÂN VIÊN HỆ THỐNG · GIÁM SÁT KỸ THUẬT & AI</div>
          <div style={{ display: 'flex', alignItems: 'center', gap: '12px' }}>
            <Activity size={28} color="var(--color-burgundy-700)" />
            <h1 style={{ margin: 0 }}>Nhật ký Hỏi đáp AI & Giám sát Chất lượng Thuyết minh</h1>
          </div>
        </section>

        {/* Live AI Cluster Health Monitor & Diagnostics */}
        <AiClusterHealthPanel />

        {/* Live AI Activity Console (Terminal Stream) & Operational Incidents */}
        <AiActivityConsole />

        {/* Báo cáo lỗi kỹ thuật / AI do Khách tham quan gửi */}
        <section style={{ marginBottom: '24px' }}>
          <div className="operations-toolbar card" style={{ marginBottom: '12px', display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: '12px' }}>
            <div>
              <strong style={{ fontSize: '0.95rem' }}>Báo cáo Lỗi kỹ thuật / AI từ Khách tham quan</strong>
              <span style={{ marginLeft: '8px', color: 'var(--color-charcoal-500)', fontSize: '0.8rem' }}>
                ({shownTechnicalCases.length} mục)
              </span>
            </div>
            <select
              className="form-select form-select-sm"
              style={{ width: '190px' }}
              value={filter}
              onChange={(e) => setFilter(e.target.value)}
            >
              <option value="open">Chưa hoàn tất</option>
              <option value="new">Mới tiếp nhận</option>
              <option value="in_progress">Đang xử lý</option>
              <option value="resolved">Đã giải quyết</option>
              <option value="closed">Đã đóng</option>
              <option value="all">Tất cả</option>
            </select>
          </div>
          {selectedCase && <ComplaintDetail id={selectedCase} onClose={() => setSelectedCase(null)} />}
          {renderCaseCards(shownTechnicalCases, 'Hiện chưa có báo cáo lỗi kỹ thuật / AI nào từ Khách tham quan ở trạng thái này.')}
        </section>

        {renderGuideLogsSection()}
      </div>
    );
  }

  // 3. SUPPORT MODE [WEB-O02]
  const config = groups[mode] || groups.support;
  const cases = systemCases.filter(item => config.types.includes(item.type));
  const shown = filter === 'all'
    ? cases
    : cases.filter(item => filter === 'open' ? !isTerminal(item.status) : item.status === filter);

  return (
    <div className="operations-page">
      <section className="role-dashboard-hero" style={{ marginBottom: '24px' }}>
        <div className="role-dashboard-eyebrow">NHÂN VIÊN HỆ THỐNG · CHĂM SÓC KHÁCH HÀNG</div>
        <div style={{ display: 'flex', alignItems: 'center', gap: '12px' }}>
          <Headset size={28} color="var(--color-burgundy-700)" />
          <h1 style={{ margin: 0 }}>{config.title}</h1>
        </div>
        <p>{config.description}</p>
      </section>

      {/* Metrics */}
      <div className="operations-metrics" style={{ marginBottom: '20px' }}>
        <div className="card">
          <AlertTriangle size={20} color="var(--color-danger)" />
          <strong>{cases.filter(item => item.status === 'new').length}</strong>
          <span>Mới tiếp nhận</span>
        </div>
        <div className="card">
          <Activity size={20} color="var(--color-gold-600)" />
          <strong>{cases.filter(item => item.status === 'in_progress').length}</strong>
          <span>Đang xử lý</span>
        </div>
        <div className="card">
          <CheckCircle2 size={20} color="var(--color-success)" />
          <strong>{cases.filter(item => isTerminal(item.status)).length}</strong>
          <span>Đã hoàn tất / Đóng</span>
        </div>
      </div>

      {/* Filter Toolbar */}
      <div className="operations-toolbar card" style={{ marginBottom: '16px', display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
        <div>
          <strong style={{ fontSize: '0.9rem' }}>Hồ sơ cần xử lý</strong>
          <span style={{ marginLeft: '8px', color: 'var(--color-charcoal-500)', fontSize: '0.8rem' }}>
            ({shown.length} mục)
          </span>
        </div>
        <select
          className="form-select form-select-sm"
          style={{ width: '190px' }}
          value={filter}
          onChange={(e) => setFilter(e.target.value)}
        >
          <option value="open">Chưa hoàn tất</option>
          <option value="new">Mới tiếp nhận</option>
          <option value="in_progress">Đang xử lý</option>
          <option value="resolved">Đã giải quyết</option>
          <option value="closed">Đã đóng</option>
          <option value="all">Tất cả</option>
        </select>
      </div>

      {!canManageSupport && mode === 'support' && (
        <div className="card" style={{ marginBottom: '16px', padding: '10px 14px', background: '#FFFDF8', borderColor: 'var(--color-gold-300)', fontSize: '0.85rem', color: 'var(--color-charcoal-700)' }}>
          Chế độ chỉ đọc (Quản trị viên): Nhân viên hệ thống chịu trách nhiệm tiếp nhận và cập nhật trạng thái khiếu nại.
        </div>
      )}

      {selectedCase && <ComplaintDetail id={selectedCase} onClose={() => setSelectedCase(null)} />}
      {renderCaseCards(shown, 'Hiện không có công việc hoặc hồ sơ nào ở trạng thái này.')}
    </div>
  );
}

function ComplaintDetail({ id, onClose }) {
  const data = useData(`complaint:${id}`, signal => backend(`complaints/${id}`, { signal }));
  const statusMap = {
    New: 'Mới tiếp nhận',
    Open: 'Mới tiếp nhận',
    InProgress: 'Đang xử lý',
    Resolved: 'Đã giải quyết',
    Closed: 'Đã đóng'
  };
  const histories = data.data?.statusHistories || [];
  return (
    <Modal title="Hồ sơ khiếu nại" onClose={onClose}>
      <LoadState resource={data}>
        {data.data && (
          <div style={{ display: 'flex', flexDirection: 'column', gap: '12px' }}>
            <div>
              <h3 style={{ margin: '0 0 6px' }}>{data.data.subject}</h3>
              <p style={{ whiteSpace: 'pre-wrap', margin: '0 0 8px' }}>{data.data.body}</p>
              <div style={{ fontSize: '0.85rem', color: 'var(--color-charcoal-600)', display: 'flex', gap: '16px', flexWrap: 'wrap' }}>
                {(data.data.museumName || data.data.museumId) && (
                  <span>Bảo tàng: <strong>{data.data.museumName || `Bảo tàng #${data.data.museumId}`}</strong></span>
                )}
                {data.data.visitorName && <span>Khách hàng: <strong>{data.data.visitorName}</strong></span>}
                <span>Trạng thái: <strong>{statusMap[data.data.status] || data.data.status}</strong></span>
                <span>Ngày gửi: {new Date(data.data.createdAt).toLocaleString('vi-VN')}</span>
              </div>
              {data.data.resolutionNote && (
                <p style={{ marginTop: '8px', padding: '10px 12px', background: '#F0FDF4', borderRadius: '6px', border: '1px solid #BBF7D0', fontSize: '0.85rem' }}>
                  <strong>Phản hồi xử lý:</strong> {data.data.resolutionNote}
                </p>
              )}
            </div>

            <div style={{ borderTop: '1px solid var(--color-paper-border)', paddingTop: '12px' }}>
              <strong style={{ fontSize: '0.88rem', display: 'block', marginBottom: '8px' }}>
                Lịch sử chuyển trạng thái ({histories.length})
              </strong>
              {histories.length > 0 ? (
                <div style={{ display: 'flex', flexDirection: 'column', gap: '8px' }}>
                  {histories.map(h => (
                    <div key={h.id} style={{ padding: '8px 12px', background: 'var(--color-paper-light)', borderRadius: '6px', borderLeft: '3px solid var(--color-burgundy-700)', fontSize: '0.82rem' }}>
                      <div style={{ display: 'flex', justifyContent: 'space-between', gap: '8px', flexWrap: 'wrap' }}>
                        <strong>
                          {h.fromStatus ? `${statusMap[h.fromStatus] || h.fromStatus} → ` : ''}
                          {statusMap[h.toStatus] || h.toStatus}
                        </strong>
                        <span style={{ color: 'var(--color-charcoal-500)' }}>{new Date(h.changedAt).toLocaleString('vi-VN')}</span>
                      </div>
                      {h.note && <div style={{ marginTop: '4px', color: 'var(--color-charcoal-700)' }}>{h.note}</div>}
                    </div>
                  ))}
                </div>
              ) : (
                <p style={{ margin: 0, fontSize: '0.82rem', color: 'var(--color-charcoal-500)' }}>
                  Chưa có bản ghi lịch sử chi tiết cho hồ sơ này.
                </p>
              )}
            </div>
          </div>
        )}
      </LoadState>
    </Modal>
  );
}

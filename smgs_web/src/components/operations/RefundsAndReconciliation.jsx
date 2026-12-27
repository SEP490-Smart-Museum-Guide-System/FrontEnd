import React, { useEffect, useState } from 'react';
import { allPages, backend } from '../../services/backend';
import { isoToViDate } from '../../utils/viDate';
import { ErrorNotice, LoadState, useData } from '../common/BusinessUI';
import { confirmAppDialog } from '../common/appDialogs';
import { useApp } from '../../context/AppContext';
import {
  Activity,
  AlertTriangle,
  Check,
  CheckCircle2,
  CreditCard,
  Percent,
  RefreshCw,
  RotateCcw,
  X
} from 'lucide-react';

const money = (value, currency = 'VND') =>
  `${new Intl.NumberFormat('vi-VN', { maximumFractionDigits: 2 }).format(value ?? 0)} ${currency}`;

const shortOrder = id => (id ? String(id).split('-')[0] : '');

const toVietnamDateStr = value => {
  const date = value ? new Date(value) : new Date();
  const safeDate = Number.isNaN(date.getTime()) ? new Date() : date;
  return new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Asia/Ho_Chi_Minh',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit'
  }).format(safeDate);
};

function computeSuggestedPolicy(visitDateStr, requestedAtStr) {
  if (!visitDateStr) return { rate: 0, text: 'Không có ngày tham quan' };
  const target = new Date(`${visitDateStr}T00:00:00Z`);
  if (Number.isNaN(target.getTime())) return { rate: 0, text: 'Ngày tham quan không hợp lệ' };
  const refDateStr = toVietnamDateStr(requestedAtStr);
  const reference = new Date(`${refDateStr}T00:00:00Z`);
  const daysBefore = Math.round((target.getTime() - reference.getTime()) / (24 * 60 * 60 * 1000));
  const refLabel = requestedAtStr
    ? `tính theo ngày gửi ${new Date(requestedAtStr).toLocaleDateString('vi-VN', { timeZone: 'Asia/Ho_Chi_Minh' })}`
    : 'tính theo hôm nay';
  if (daysBefore >= 3) return { rate: 100, text: `Còn ${daysBefore} ngày (${refLabel} · ≥ 3 ngày: hoàn 100%)` };
  if (daysBefore === 2) return { rate: 50, text: `Còn đúng 2 ngày (${refLabel} · hoàn 50%)` };
  return {
    rate: 0,
    text: daysBefore < 0
      ? `Đã qua ngày tham quan (${refLabel} · 0%)`
      : `Còn ${daysBefore} ngày (${refLabel} · < 2 ngày: không đủ điều kiện hoàn)`
  };
}

export function RefundsPanel() {
  const { showToast, reload: reloadApp, setActiveTab, pendingNotificationTarget, setPendingNotificationTarget } = useApp();
  const [scope, setScope] = useState('requested');
  const [page, setPage] = useState(1);
  const PAGE_SIZE = 20;
  const [orderSearch, setOrderSearch] = useState('');
  const [reasons, setReasons] = useState({});
  const [busyOrderId, setBusyOrderId] = useState(null);

  const normalizedQuery = orderSearch.trim().toLowerCase().replace(/^#/, '');

  const refundsData = useData(
    normalizedQuery ? `commerce-refunds:${scope}:all` : `commerce-refunds:${scope}:${page}`,
    async signal => {
      if (normalizedQuery) {
        const allItems = await allPages(`commerce/refunds?scope=${encodeURIComponent(scope)}`, { signal });
        return { items: allItems, totalCount: allItems.length };
      }
      return backend(`commerce/refunds?scope=${encodeURIComponent(scope)}&page=${page}&pageSize=${PAGE_SIZE}`, { signal });
    },
    { items: [], totalCount: 0 }
  );

  const requestedSummary = useData(
    'commerce-refunds:summary:requested',
    signal => backend('commerce/refunds?scope=requested&page=1&pageSize=1', { signal }),
    { items: [], totalCount: 0 }
  );
  const refundedSummary = useData(
    'commerce-refunds:summary:refunded',
    signal => backend('commerce/refunds?scope=refunded&page=1&pageSize=1', { signal }),
    { items: [], totalCount: 0 }
  );

  const rawItems = refundsData.data?.items || [];
  const totalCount = refundsData.data?.totalCount ?? rawItems.length;
  const totalPages = Math.max(1, Math.ceil(totalCount / PAGE_SIZE));

  useEffect(() => {
    if (pendingNotificationTarget?.type !== 'COMPLAINT_REFUND_LOOKUP') return;
    setScope('requested');
    setPage(1);
    if (pendingNotificationTarget.orderRef) {
      setOrderSearch(pendingNotificationTarget.orderRef);
    }
    if (typeof setPendingNotificationTarget === 'function') {
      setPendingNotificationTarget(null);
    }
  }, [pendingNotificationTarget, setPendingNotificationTarget]);

  const items = normalizedQuery
    ? rawItems.filter(x =>
        `${x.orderId} ${x.buyerName} ${x.productName} ${x.museumName}`.toLowerCase().includes(normalizedQuery)
      )
    : rawItems;
  const pendingRequestCount = requestedSummary.data?.totalCount ?? (scope === 'requested' ? totalCount : 0);
  const refundedTotalCount = refundedSummary.data?.totalCount ?? (scope === 'refunded' ? totalCount : 0);
  const cancelledCount = rawItems.filter(x => x.status === 'cancelled').length;

  const submitRefundDecision = async (item, { approved, reason, fallbackSuccessMessage }) => {
    setBusyOrderId(item.orderId);
    try {
      const res = await backend(`commerce/orders/${item.orderId}/refund`, {
        method: 'POST',
        body: {
          approved,
          overridePercentage: null,
          reason,
          complaintId: item.complaintId ?? null
        }
      });
      showToast(res?.message || fallbackSuccessMessage);
      setReasons(prev => ({ ...prev, [item.orderId]: '' }));
      refundsData.reload();
      requestedSummary.reload();
      refundedSummary.reload();
      reloadApp();
    } catch (err) {
      showToast(err.message || 'Không thể xử lý yêu cầu hoàn tiền.', 'warning');
    } finally {
      setBusyOrderId(null);
    }
  };

  const handleApproveRefund = async (item, previewAmount) => {
    if (previewAmount <= 0) {
      showToast('Đơn này không đủ điều kiện hoàn tiền theo chính sách thời hạn.', 'warning');
      return;
    }
    const typedReason = (reasons[item.orderId] || '').trim();
    if (typedReason.length > 0 && typedReason.length < 3) {
      showToast('Ghi chú duyệt hoàn phải có tối thiểu 3 ký tự (hoặc để trống để dùng mẫu mặc định).', 'warning');
      return;
    }
    const confirmed = await confirmAppDialog(
      `Xác nhận duyệt hoàn ${money(previewAmount, item.currency)} vào ví SMGS cho đơn #${shortOrder(item.orderId)} của khách "${item.buyerName}"?`,
      { title: 'Xác nhận duyệt hoàn tiền', confirmText: 'Duyệt hoàn tiền' }
    );
    if (!confirmed) return;
    const reason = typedReason || `Đã duyệt hoàn tiền theo chính sách cho đơn #${shortOrder(item.orderId)}`;
    await submitRefundDecision(item, {
      approved: true,
      reason,
      fallbackSuccessMessage: 'Đã duyệt hoàn tiền vào ví khách tham quan.'
    });
  };

  const handleCloseIneligibleRefund = async item => {
    const typedReason = (reasons[item.orderId] || '').trim();
    if (typedReason.length > 0 && typedReason.length < 3) {
      showToast('Lý do đóng yêu cầu phải có tối thiểu 3 ký tự (hoặc để trống để dùng mẫu mặc định).', 'warning');
      return;
    }
    const confirmed = await confirmAppDialog(
      `Xác nhận từ chối và đóng yêu cầu hoàn tiền cho đơn #${shortOrder(item.orderId)} của khách "${item.buyerName}"?`,
      { title: 'Xác nhận đóng yêu cầu', destructive: true, confirmText: 'Đóng yêu cầu' }
    );
    if (!confirmed) return;
    const reason = typedReason || `Đơn #${shortOrder(item.orderId)} đã quá hạn hoặc không đủ điều kiện hoàn tiền theo quy chế.`;
    await submitRefundDecision(item, {
      approved: false,
      reason,
      fallbackSuccessMessage: 'Đã đóng yêu cầu hoàn tiền không đủ điều kiện.'
    });
  };

  return (
    <div className="operations-page">
      <section className="role-dashboard-hero" style={{ marginBottom: '24px' }}>
        <div className="role-dashboard-eyebrow">NHÂN VIÊN HỆ THỐNG · TÀI CHÍNH & HOÀN TIỀN</div>
        <div style={{ display: 'flex', alignItems: 'center', gap: '12px' }}>
          <RotateCcw size={28} color="var(--color-burgundy-700)" />
          <h1 style={{ margin: 0 }}>Xử lý Yêu cầu Hoàn tiền Vé & Dịch vụ</h1>
        </div>
        <p>Tiếp nhận các yêu cầu hoàn tiền do khách gửi lên và hoàn tự động vào ví SMGS theo đúng mốc thời hạn khi khách gửi đơn.</p>
      </section>

      <div style={{
        background: '#FFFDF8',
        border: '1.5px solid var(--color-gold-400)',
        borderRadius: '10px',
        padding: '16px 20px',
        marginBottom: '20px',
        boxShadow: 'var(--shadow-sm)'
      }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: '8px', marginBottom: '8px' }}>
          <Percent size={18} color="var(--color-burgundy-700)" />
          <strong style={{ fontSize: '0.9rem', color: 'var(--color-burgundy-900)' }}>
            QUY CHẾ HOÀN TIỀN CỐ ĐỊNH (TÍNH THEO NGÀY KHÁCH GỬI YÊU CẦU):
          </strong>
        </div>
        <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(240px, 1fr))', gap: '12px', fontSize: '0.82rem' }}>
          <div style={{ background: '#FFF', padding: '10px 12px', borderRadius: '6px', border: '1px solid var(--color-gold-200)' }}>
            <span style={{ color: 'var(--color-success)', fontWeight: '700' }}>✓ HOÀN 100%:</span> Hủy trước ngày tham quan từ 3 ngày trở lên (≥ 3 ngày) → Hoàn 100% vào ví SMGS.
          </div>
          <div style={{ background: '#FFF', padding: '10px 12px', borderRadius: '6px', border: '1px solid var(--color-gold-200)' }}>
            <span style={{ color: 'var(--color-warning)', fontWeight: '700' }}>⚠ HOÀN 50%:</span> Gửi yêu cầu trước ngày tham quan đúng 2 ngày → Hoàn 50% vào ví SMGS.
          </div>
          <div style={{ background: '#FFF', padding: '10px 12px', borderRadius: '6px', border: '1px solid var(--color-gold-200)' }}>
            <span style={{ color: 'var(--color-danger)', fontWeight: '700' }}>✕ HOÀN 0%:</span> Dưới 2 ngày trước ngày tham quan (hoặc đã dùng) → Chặn ngay trên ứng dụng Khách, không phát sinh hoàn 0%.
          </div>
        </div>
      </div>

      <div className="operations-metrics" style={{ marginBottom: '20px' }}>
        <div className="card">
          <CreditCard size={20} color="var(--color-burgundy-700)" />
          <strong>{pendingRequestCount}</strong>
          <span>Yêu cầu hoàn đang chờ duyệt</span>
        </div>
        <div className="card">
          <CheckCircle2 size={20} color="var(--color-success)" />
          <strong>{refundedTotalCount}</strong>
          <span>Tổng đơn đã hoàn vào ví</span>
        </div>
        <div className="card">
          <Activity size={20} color="var(--color-gold-600)" />
          <strong>{scope === 'refunded' ? cancelledCount : refundedTotalCount}</strong>
          <span>{scope === 'refunded' ? 'Đơn đã hủy hiệu lực (trang hiện tại)' : 'Đơn đã xử lý hoàn tiền'}</span>
        </div>
      </div>

      <div className="operations-toolbar card" style={{ marginBottom: '16px', display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: '12px' }}>
        <div style={{ display: 'flex', gap: '8px', flexWrap: 'wrap' }}>
          {[
            ['requested', 'Yêu cầu chờ hoàn tiền'],
            ['refunded', 'Đã hoàn tiền']
          ].map(([id, label]) => (
            <button
              key={id}
              type="button"
              className={`btn btn-sm ${scope === id ? 'btn-primary' : 'btn-secondary'}`}
              onClick={() => { setScope(id); setPage(1); }}
            >
              {label}
            </button>
          ))}
        </div>
        <div style={{ display: 'flex', gap: '8px', alignItems: 'center', flexWrap: 'wrap' }}>
          <input
            type="text"
            className="form-input"
            style={{ width: '210px', minHeight: '38px', padding: '6px 12px', fontSize: '0.8rem' }}
            placeholder="Tìm bảo tàng, mã đơn, khách..."
            value={orderSearch}
            onChange={e => setOrderSearch(e.target.value)}
          />
          <button type="button" className="btn btn-secondary btn-sm" onClick={refundsData.reload}>
            <RefreshCw size={14} /> Tải lại
          </button>
          <button type="button" className="btn btn-secondary btn-sm" onClick={() => setActiveTab('transactions')}>
            Xem đối soát thất bại
          </button>
        </div>
      </div>

      {refundsData.error && <ErrorNotice>{refundsData.error}</ErrorNotice>}

      <LoadState resource={refundsData}>
        <div className="operations-list">
          {items.map(item => {
            const suggested = computeSuggestedPolicy(item.visitDate, item.requestedAt);
            const remaining = Math.max(0, (item.originalAmount || 0) - (item.refundedAmount || 0));
            const previewAmount = Math.min(remaining, Math.round(((item.originalAmount || 0) * suggested.rate) / 100));
            const isPaidOpen = item.status === 'paid' && item.refundedAmount < item.originalAmount;
            const canApprove = isPaidOpen && previewAmount > 0;
            const canCloseIneligible = scope === 'requested' && !canApprove && Boolean(item.complaintId);

            return (
              <article className="card operations-case" key={item.orderId} style={{ marginBottom: '16px' }}>
                <div className="operations-case-top">
                  <div style={{ display: 'flex', gap: '8px', alignItems: 'center', flexWrap: 'wrap' }}>
                    <span className="operations-tag">{item.museumName || `Bảo tàng #${item.museumId}`}</span>
                    {item.complaintId && (
                      <span className="operations-tag" style={{ background: '#F4EAE4', color: '#6B2D2F' }}>
                        Yêu cầu #{item.complaintId}
                      </span>
                    )}
                  </div>
                  <span className={`badge-status ${item.status === 'cancelled' ? 'badge-rejected' : item.refundedAmount > 0 ? 'badge-pending' : 'badge-approved'}`}>
                    {item.status === 'cancelled' ? 'Đã hoàn & hủy vé' : item.refundedAmount > 0 ? 'Đã hoàn một phần' : 'Chờ duyệt hoàn'}
                  </span>
                </div>

                <h2 style={{ fontSize: '1.02rem', margin: '6px 0', color: 'var(--color-charcoal-900)' }}>
                  {item.productName} · {item.buyerName}
                </h2>

                <div className="operations-meta" style={{ display: 'flex', gap: '16px', flexWrap: 'wrap', fontSize: '0.8rem', color: 'var(--color-charcoal-600)' }}>
                  <span>Bảo tàng: <strong>{item.museumName || `Bảo tàng #${item.museumId}`}</strong></span>
                  <span>Mã đơn: <code title={item.orderId}>#{shortOrder(item.orderId)}</code></span>
                  <span>Ngày tham quan: <strong>{isoToViDate(item.visitDate) || item.visitDate}</strong></span>
                  {item.requestedAt && (
                    <span>Ngày gửi yêu cầu: <strong>{new Date(item.requestedAt).toLocaleString('vi-VN')}</strong></span>
                  )}
                  <span>Giá trị đơn: <strong>{money(item.originalAmount, item.currency)}</strong></span>
                  <span>Đã hoàn: <strong style={{ color: 'var(--color-burgundy-700)' }}>{money(item.refundedAmount, item.currency)}</strong></span>
                </div>

                {item.requestReason && (
                  <p style={{ margin: '8px 0 0', fontSize: '0.82rem', color: 'var(--color-charcoal-800)', background: '#FFFDF8', padding: '8px 12px', borderRadius: '6px', border: '1px solid var(--color-paper-border)' }}>
                    <strong>Lý do khách gửi:</strong> {item.requestReason}
                  </p>
                )}

                {item.latestReason && (
                  <p style={{ margin: '8px 0 0', fontSize: '0.82rem', color: 'var(--color-charcoal-700)', background: 'var(--color-paper-light)', padding: '8px 12px', borderRadius: '6px' }}>
                    <strong>Ghi chú hoàn gần nhất:</strong> {item.latestReason}
                  </p>
                )}

                {(canApprove || canCloseIneligible) && (
                  <div style={{ marginTop: '12px', padding: '12px', background: 'var(--color-paper-card)', borderRadius: '8px', border: '1px solid var(--color-paper-border)', display: 'flex', flexDirection: 'column', gap: '10px' }}>
                    <div style={{ fontSize: '0.8rem', color: 'var(--color-charcoal-600)' }}>
                      {canApprove
                        ? <>Chính sách áp dụng: <strong>{suggested.text}</strong> · Mức hoàn vào ví: <strong>{money(previewAmount, item.currency)}</strong></>
                        : <>Đơn không đủ điều kiện hoàn tiền (<strong>{item.status === 'cancelled' || item.refundedAmount >= item.originalAmount ? 'Đã hủy/hoàn trước đó' : suggested.text}</strong>) — có thể đóng yêu cầu tồn đọng này.</>}
                    </div>
                    <div style={{ display: 'flex', gap: '10px', alignItems: 'center', flexWrap: 'wrap' }}>
                      <input
                        className="form-input"
                        style={{ flex: 1, minWidth: '240px' }}
                        type="text"
                        placeholder={canApprove
                          ? 'Ghi chú duyệt hoàn gửi khách (không bắt buộc)...'
                          : 'Lý do đóng yêu cầu gửi khách (không bắt buộc)...'}
                        value={reasons[item.orderId] || ''}
                        onChange={e => setReasons(prev => ({ ...prev, [item.orderId]: e.target.value }))}
                      />
                      {canApprove ? (
                        <button
                          type="button"
                          className="btn btn-primary btn-sm"
                          style={{ background: 'var(--color-success)', borderColor: 'var(--color-success)' }}
                          disabled={busyOrderId === item.orderId}
                          onClick={() => handleApproveRefund(item, previewAmount)}
                        >
                          <Check size={14} /> {busyOrderId === item.orderId ? 'Đang xử lý...' : `Duyệt hoàn ${money(previewAmount, item.currency)}`}
                        </button>
                      ) : (
                        <button
                          type="button"
                          className="btn btn-secondary btn-sm"
                          style={{ color: 'var(--color-danger)', borderColor: 'var(--color-danger)' }}
                          disabled={busyOrderId === item.orderId}
                          onClick={() => handleCloseIneligibleRefund(item)}
                        >
                          <X size={14} /> {busyOrderId === item.orderId ? 'Đang đóng...' : 'Đóng yêu cầu không đủ điều kiện'}
                        </button>
                      )}
                    </div>
                  </div>
                )}
              </article>
            );
          })}

          {!items.length && (
            <div className="card operations-empty" style={{ padding: '40px', textAlign: 'center', color: 'var(--color-charcoal-500)' }}>
              {normalizedQuery ? (
                <>
                  <p style={{ marginBottom: '10px' }}>Không tìm thấy đơn hàng khớp với "{orderSearch.trim()}".</p>
                  <button type="button" className="btn btn-secondary btn-sm" onClick={() => setOrderSearch('')}>
                    Xóa từ khóa tìm kiếm
                  </button>
                </>
              ) : (
                <p>
                  {scope === 'requested'
                    ? 'Hiện chưa có yêu cầu hoàn tiền nào từ khách tham quan đang chờ duyệt.'
                    : 'Chưa có đơn hàng nào đã hoàn tiền.'}
                </p>
              )}
            </div>
          )}
        </div>

        {totalPages > 1 && (
          <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: '12px', marginTop: '16px', flexWrap: 'wrap' }}>
            <small style={{ color: 'var(--color-charcoal-500)' }}>
              Trang {page}/{totalPages} · Tổng {totalCount} đơn đối soát
            </small>
            <div style={{ display: 'flex', gap: '8px' }}>
              <button
                type="button"
                className="btn btn-secondary btn-sm"
                disabled={page <= 1}
                onClick={() => setPage(p => Math.max(1, p - 1))}
              >
                Trang trước
              </button>
              <button
                type="button"
                className="btn btn-secondary btn-sm"
                disabled={page >= totalPages}
                onClick={() => setPage(p => Math.min(totalPages, p + 1))}
              >
                Trang sau
              </button>
            </div>
          </div>
        )}
      </LoadState>
    </div>
  );
}

export function ReconciliationPanel() {
  const { setActiveTab, museums = [] } = useApp();
  const resolveMuseumName = museumId =>
    museums.find(m => m.id === museumId)?.name || `Bảo tàng #${museumId}`;
  const staffDash = useData('staff-reconciliation', signal => backend('dashboard/staff', { signal }), null);
  const refundsData = useData('staff-reconciliation-refunds', signal => backend('commerce/refunds?scope=refunded&page=1&pageSize=20', { signal }), { items: [] });

  const recon = staffDash.data?.paymentReconciliation;
  const failedPayments = recon?.recentFailedPayments || [];
  const refundItems = refundsData.data?.items || [];

  return (
    <div className="operations-page">
      <section className="role-dashboard-hero" style={{ marginBottom: '24px' }}>
        <div className="role-dashboard-eyebrow">NHÂN VIÊN HỆ THỐNG · ĐỐI SOÁT GIAO DỊCH</div>
        <div style={{ display: 'flex', alignItems: 'center', gap: '12px' }}>
          <CreditCard size={28} color="var(--color-burgundy-700)" />
          <h1 style={{ margin: 0 }}>Đối soát Thanh toán Thất bại & Hoàn tiền</h1>
        </div>
        <p>Theo dõi các lần thanh toán cổng thất bại, đơn hủy và tổng tiền hoàn theo từng loại tiền tệ trên toàn hệ thống.</p>
        <div className="role-dashboard-actions">
          <button type="button" className="btn btn-primary btn-sm" onClick={() => setActiveTab('refunds')}>
            <RotateCcw size={14} /> Mở xử lý hoàn tiền
          </button>
        </div>
      </section>

      {staffDash.error && <ErrorNotice>{staffDash.error}</ErrorNotice>}

      <LoadState resource={staffDash}>
        {recon && (
          <>
            <div className="stat-grid" style={{ marginBottom: '20px' }}>
              <div className="stat-card stat-card-green">
                <div className="stat-icon-wrapper"><CheckCircle2 size={22} /></div>
                <div>
                  <div className="stat-value">{recon.paidOrdersCount}</div>
                  <div className="stat-label">Đơn đã thanh toán</div>
                </div>
              </div>
              <div className="stat-card stat-card-burgundy">
                <div className="stat-icon-wrapper"><AlertTriangle size={22} /></div>
                <div>
                  <div className="stat-value">{recon.failedPaymentAttemptsCount}</div>
                  <div className="stat-label">Lần thanh toán thất bại</div>
                </div>
              </div>
              <div className="stat-card stat-card-gold">
                <div className="stat-icon-wrapper"><RotateCcw size={22} /></div>
                <div>
                  <div className="stat-value">{recon.cancelledOrRefundedOrdersCount}</div>
                  <div className="stat-label">Đơn hủy / có hoàn tiền</div>
                  <small>{(recon.refundsByCurrency || []).map(r => `${money(r.amount, r.currency)} (${r.count})`).join(' · ') || 'Chưa phát sinh hoàn'}</small>
                </div>
              </div>
            </div>

            <div className="card" style={{ marginBottom: '20px' }}>
              <div className="card-header">
                <h2 className="card-title" style={{ margin: 0 }}>Giao dịch thanh toán thất bại gần đây ({failedPayments.length})</h2>
                <button type="button" className="btn btn-secondary btn-sm" onClick={staffDash.reload}>Tải lại</button>
              </div>
              <div className="table-container">
                <table className="data-table">
                  <thead>
                    <tr>
                      <th>Mã đơn</th>
                      <th>Bảo tàng</th>
                      <th>Sản phẩm</th>
                      <th>Số tiền</th>
                      <th>Lý do lỗi</th>
                      <th>Thời gian</th>
                    </tr>
                  </thead>
                  <tbody>
                    {failedPayments.length ? failedPayments.map(f => (
                      <tr key={f.attemptId}>
                        <td><code title={f.orderId}>#{shortOrder(f.orderId)}</code></td>
                        <td>{resolveMuseumName(f.museumId)}</td>
                        <td>{f.productName}</td>
                        <td>{money(f.amount, f.currency)}</td>
                        <td style={{ color: 'var(--color-danger)' }}>{f.failureReason || 'Không rõ lý do'}</td>
                        <td>{new Date(f.createdAt).toLocaleString('vi-VN')}</td>
                      </tr>
                    )) : (
                      <tr><td colSpan={6} style={{ textAlign: 'center', padding: '24px' }}>Chưa ghi nhận giao dịch thất bại nào.</td></tr>
                    )}
                  </tbody>
                </table>
              </div>
            </div>

            <div className="card">
              <div className="card-header">
                <h2 className="card-title" style={{ margin: 0 }}>Đơn đã hủy / hoàn tiền gần đây ({refundItems.length})</h2>
              </div>
              <div className="table-container">
                <table className="data-table">
                  <thead>
                    <tr>
                      <th>Mã đơn</th>
                      <th>Bảo tàng</th>
                      <th>Khách</th>
                      <th>Tiền gốc</th>
                      <th>Đã hoàn</th>
                      <th>Trạng thái</th>
                    </tr>
                  </thead>
                  <tbody>
                    {refundItems.length ? refundItems.map(r => (
                      <tr key={r.orderId}>
                        <td><code title={r.orderId}>#{shortOrder(r.orderId)}</code></td>
                        <td>{r.museumName}</td>
                        <td>{r.buyerName}</td>
                        <td>{money(r.originalAmount, r.currency)}</td>
                        <td><strong>{money(r.refundedAmount, r.currency)}</strong></td>
                        <td>{r.status === 'cancelled' ? 'Đã hủy' : 'Hoàn một phần'}</td>
                      </tr>
                    )) : (
                      <tr><td colSpan={6} style={{ textAlign: 'center', padding: '24px' }}>Chưa có đơn hủy hoặc hoàn tiền.</td></tr>
                    )}
                  </tbody>
                </table>
              </div>
            </div>
          </>
        )}
      </LoadState>
    </div>
  );
}

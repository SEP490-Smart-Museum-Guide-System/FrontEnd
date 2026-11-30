import React, { useEffect, useState } from 'react';
import { backend } from '../../services/backend';
import { ErrorNotice, LoadState, useData } from '../common/BusinessUI';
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

function computeSuggestedPolicy(visitDateStr) {
  if (!visitDateStr) return { rate: 0, text: 'Không có ngày tham quan' };
  const target = new Date(`${visitDateStr}T00:00:00Z`);
  if (Number.isNaN(target.getTime())) return { rate: 0, text: 'Ngày tham quan không hợp lệ' };
  const vnTodayStr = new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Asia/Ho_Chi_Minh',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit'
  }).format(new Date());
  const today = new Date(`${vnTodayStr}T00:00:00Z`);
  const daysBefore = Math.round((target.getTime() - today.getTime()) / (24 * 60 * 60 * 1000));
  if (daysBefore >= 3) return { rate: 100, text: `Còn ${daysBefore} ngày (≥ 3 ngày: hoàn 100%)` };
  if (daysBefore === 2) return { rate: 50, text: 'Còn đúng 2 ngày (hoàn 50%)' };
  return { rate: 0, text: daysBefore < 0 ? 'Đã qua ngày tham quan (0%)' : `Còn ${daysBefore} ngày (< 2 ngày: 0%)` };
}

export function RefundsPanel() {
  const { showToast, reload: reloadApp, setActiveTab, pendingNotificationTarget, setPendingNotificationTarget } = useApp();
  const [scope, setScope] = useState('all');
  const [page, setPage] = useState(1);
  const PAGE_SIZE = 20;
  const [orderSearch, setOrderSearch] = useState('');
  const [pendingComplaintContext, setPendingComplaintContext] = useState(null);
  const [reasons, setReasons] = useState({});
  const [overrides, setOverrides] = useState({});
  const [complaintIds, setComplaintIds] = useState({});
  const [busyOrderId, setBusyOrderId] = useState(null);

  const refundsData = useData(
    `commerce-refunds:${scope}:${page}`,
    signal => backend(`commerce/refunds?scope=${encodeURIComponent(scope)}&page=${page}&pageSize=${PAGE_SIZE}`, { signal }),
    { items: [], totalCount: 0 }
  );

  const rawItems = refundsData.data?.items || [];
  const totalCount = refundsData.data?.totalCount ?? rawItems.length;
  const totalPages = Math.max(1, Math.ceil(totalCount / PAGE_SIZE));

  useEffect(() => {
    if (pendingNotificationTarget?.type !== 'COMPLAINT_REFUND_LOOKUP') return;
    setScope('all');
    setPage(1);
    if (pendingNotificationTarget.orderRef) {
      setOrderSearch(pendingNotificationTarget.orderRef);
    }
    setPendingComplaintContext({
      orderRef: pendingNotificationTarget.orderRef || '',
      complaintId: pendingNotificationTarget.complaintId,
      reason: pendingNotificationTarget.reason || ''
    });
    if (typeof setPendingNotificationTarget === 'function') {
      setPendingNotificationTarget(null);
    }
  }, [pendingNotificationTarget, setPendingNotificationTarget]);

  useEffect(() => {
    if (!pendingComplaintContext || !rawItems.length) return;
    const ref = pendingComplaintContext.orderRef.toLowerCase();
    const matched = ref
      ? rawItems.filter(x => String(x.orderId).toLowerCase().startsWith(ref))
      : [];
    if (!matched.length) return;
    setComplaintIds(prev => {
      const next = { ...prev };
      matched.forEach(m => {
        if (!next[m.orderId] && pendingComplaintContext.complaintId) {
          next[m.orderId] = String(pendingComplaintContext.complaintId);
        }
      });
      return next;
    });
    setReasons(prev => {
      const next = { ...prev };
      matched.forEach(m => {
        if (!next[m.orderId] && pendingComplaintContext.reason) {
          next[m.orderId] = pendingComplaintContext.reason;
        }
      });
      return next;
    });
  }, [pendingComplaintContext, rawItems]);

  const normalizedQuery = orderSearch.trim().toLowerCase().replace(/^#/, '');
  const items = normalizedQuery
    ? rawItems.filter(x =>
        `${x.orderId} ${x.buyerName} ${x.productName} ${x.museumName}`.toLowerCase().includes(normalizedQuery)
      )
    : rawItems;
  const refundedCount = rawItems.filter(x => x.refundedAmount > 0).length;
  const cancelledCount = rawItems.filter(x => x.status === 'cancelled').length;
  const eligibleCount = rawItems.filter(x => x.status === 'paid' && x.refundedAmount < x.originalAmount).length;

  const handleProcess = async (item, approved) => {
    const reason = (reasons[item.orderId] || '').trim();
    if (reason.length < 3) {
      showToast('Vui lòng nhập lý do xử lý hoàn tiền (tối thiểu 3 ký tự).', 'warning');
      return;
    }

    const rawOverride = overrides[item.orderId];
    let overridePercentage = null;
    if (approved && rawOverride !== undefined && String(rawOverride).trim() !== '') {
      const parsed = Number(rawOverride);
      if (!Number.isFinite(parsed) || parsed < 0 || parsed > 100) {
        showToast('Tỷ lệ hoàn tiền tùy chỉnh phải nằm trong khoảng 0–100%.', 'warning');
        return;
      }
      overridePercentage = parsed;
    }

    const rawComplaintId = complaintIds[item.orderId];
    let complaintId = null;
    if (rawComplaintId !== undefined && String(rawComplaintId).trim() !== '') {
      const parsedId = Number(rawComplaintId);
      if (!Number.isInteger(parsedId) || parsedId <= 0) {
        showToast('Mã khiếu nại liên kết phải là số nguyên dương.', 'warning');
        return;
      }
      complaintId = parsedId;
    }

    setBusyOrderId(item.orderId);
    try {
      const res = await backend(`commerce/orders/${item.orderId}/refund`, {
        method: 'POST',
        body: {
          approved,
          overridePercentage,
          reason,
          complaintId
        }
      });
      showToast(res?.message || (approved ? 'Đã duyệt hoàn tiền vào ví.' : 'Đã từ chối yêu cầu hoàn tiền.'));
      setReasons(prev => ({ ...prev, [item.orderId]: '' }));
      refundsData.reload();
      reloadApp();
    } catch (err) {
      showToast(err.message || 'Không thể xử lý hoàn tiền.', 'warning');
    } finally {
      setBusyOrderId(null);
    }
  };

  return (
    <div className="operations-page">
      <section className="role-dashboard-hero" style={{ marginBottom: '24px' }}>
        <div className="role-dashboard-eyebrow">NHÂN VIÊN HỆ THỐNG · TÀI CHÍNH & HOÀN TIỀN</div>
        <div style={{ display: 'flex', alignItems: 'center', gap: '12px' }}>
          <RotateCcw size={28} color="var(--color-burgundy-700)" />
          <h1 style={{ margin: 0 }}>Đối soát & Xử lý Hoàn tiền Vé & Dịch vụ</h1>
        </div>
        <p>Theo dõi các đơn đã hủy/hoàn tiền và xử lý hoàn tiền vào ví SMGS theo hồ sơ hỗ trợ hoặc quy chế thời hạn.</p>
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
            QUY CHẾ TÍNH TỶ LỆ HOÀN TIỀN MẶC ĐỊNH:
          </strong>
        </div>
        <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(240px, 1fr))', gap: '12px', fontSize: '0.82rem' }}>
          <div style={{ background: '#FFF', padding: '10px 12px', borderRadius: '6px', border: '1px solid var(--color-gold-200)' }}>
            <span style={{ color: 'var(--color-success)', fontWeight: '700' }}>✓ HOÀN 100%:</span> Hủy trước ngày tham quan từ 3 ngày trở lên (≥ 3 ngày).
          </div>
          <div style={{ background: '#FFF', padding: '10px 12px', borderRadius: '6px', border: '1px solid var(--color-gold-200)' }}>
            <span style={{ color: 'var(--color-warning)', fontWeight: '700' }}>⚠ HOÀN 50%:</span> Hủy trước ngày tham quan đúng 2 ngày.
          </div>
          <div style={{ background: '#FFF', padding: '10px 12px', borderRadius: '6px', border: '1px solid var(--color-gold-200)' }}>
            <span style={{ color: 'var(--color-danger)', fontWeight: '700' }}>✕ HOÀN 0%:</span> Dưới 2 ngày trước ngày tham quan (trừ khi Nhân viên nhập tỷ lệ ngoại lệ).
          </div>
        </div>
      </div>

      <div className="operations-metrics" style={{ marginBottom: '20px' }}>
        <div className="card">
          <CreditCard size={20} color="var(--color-burgundy-700)" />
          <strong>{eligibleCount}</strong>
          <span>Đơn đã thanh toán có thể xử lý hoàn</span>
        </div>
        <div className="card">
          <CheckCircle2 size={20} color="var(--color-success)" />
          <strong>{refundedCount}</strong>
          <span>Đơn đã có khoản hoàn vào ví</span>
        </div>
        <div className="card">
          <Activity size={20} color="var(--color-gold-600)" />
          <strong>{cancelledCount}</strong>
          <span>Đơn đã hủy toàn phần</span>
        </div>
      </div>

      <div className="operations-toolbar card" style={{ marginBottom: '16px', display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: '12px' }}>
        <div style={{ display: 'flex', gap: '8px', flexWrap: 'wrap' }}>
          {[
            ['all', 'Tất cả đơn đối soát'],
            ['refunded', 'Đã hủy / đã hoàn tiền'],
            ['eligible', 'Đơn đang hoạt động (có thể hoàn)']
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
            style={{ width: '210px', height: '36px', fontSize: '0.8rem' }}
            placeholder="Tìm mã đơn (vd: 7fc845ba), khách..."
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
            const canProcess = item.status === 'paid' && item.refundedAmount < item.originalAmount;
            const suggested = computeSuggestedPolicy(item.visitDate);
            const overrideVal = overrides[item.orderId];
            const effectiveRate = overrideVal !== undefined && String(overrideVal).trim() !== '' && Number.isFinite(Number(overrideVal))
              ? Number(overrideVal)
              : suggested.rate;
            const remaining = Math.max(0, (item.originalAmount || 0) - (item.refundedAmount || 0));
            const previewAmount = Math.min(remaining, Math.round(((item.originalAmount || 0) * effectiveRate) / 100));

            return (
              <article className="card operations-case" key={item.orderId} style={{ marginBottom: '16px' }}>
                <div className="operations-case-top">
                  <span className="operations-tag">{item.museumName}</span>
                  <span className={`badge-status ${item.status === 'cancelled' ? 'badge-rejected' : item.refundedAmount > 0 ? 'badge-pending' : 'badge-approved'}`}>
                    {item.status === 'cancelled' ? 'Đã hủy' : item.refundedAmount > 0 ? 'Đã hoàn một phần' : 'Đã thanh toán'}
                  </span>
                </div>

                <h2 style={{ fontSize: '1.02rem', margin: '6px 0', color: 'var(--color-charcoal-900)' }}>
                  {item.productName} · {item.buyerName}
                </h2>

                <div className="operations-meta" style={{ display: 'flex', gap: '16px', flexWrap: 'wrap', fontSize: '0.8rem', color: 'var(--color-charcoal-600)' }}>
                  <span>Mã đơn: <code title={item.orderId}>#{shortOrder(item.orderId)}</code></span>
                  <span>Ngày tham quan: <strong>{item.visitDate}</strong></span>
                  <span>Giá trị đơn: <strong>{money(item.originalAmount, item.currency)}</strong></span>
                  <span>Đã hoàn: <strong style={{ color: 'var(--color-burgundy-700)' }}>{money(item.refundedAmount, item.currency)}</strong></span>
                </div>

                {item.latestReason && (
                  <p style={{ margin: '8px 0 0', fontSize: '0.82rem', color: 'var(--color-charcoal-700)', background: 'var(--color-paper-light)', padding: '8px 12px', borderRadius: '6px' }}>
                    <strong>Ghi chú hoàn gần nhất:</strong> {item.latestReason}
                  </p>
                )}

                {canProcess && (
                  <div style={{ marginTop: '12px', padding: '12px', background: 'var(--color-paper-card)', borderRadius: '8px', border: '1px solid var(--color-paper-border)', display: 'flex', flexDirection: 'column', gap: '10px' }}>
                    <div style={{ fontSize: '0.8rem', color: 'var(--color-charcoal-600)' }}>
                      Chính sách mặc định: <strong>{suggested.text}</strong> · Dự kiến hoàn: <strong>{money(previewAmount, item.currency)}</strong>
                    </div>
                    <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(180px, 1fr))', gap: '10px' }}>
                      <input
                        className="form-input"
                        type="text"
                        placeholder="Lý do duyệt / từ chối hoàn tiền (bắt buộc)..."
                        value={reasons[item.orderId] || ''}
                        onChange={e => setReasons(prev => ({ ...prev, [item.orderId]: e.target.value }))}
                      />
                      <input
                        className="form-input"
                        type="number"
                        min="0"
                        max="100"
                        placeholder={`Tỷ lệ % tùy chỉnh (mặc định ${suggested.rate}%)`}
                        value={overrides[item.orderId] ?? ''}
                        onChange={e => setOverrides(prev => ({ ...prev, [item.orderId]: e.target.value }))}
                      />
                      <input
                        className="form-input"
                        type="number"
                        min="1"
                        placeholder="Mã khiếu nại liên kết (nếu có)"
                        value={complaintIds[item.orderId] ?? ''}
                        onChange={e => setComplaintIds(prev => ({ ...prev, [item.orderId]: e.target.value }))}
                      />
                    </div>
                    <div style={{ display: 'flex', gap: '10px', flexWrap: 'wrap' }}>
                      <button
                        type="button"
                        className="btn btn-secondary btn-sm"
                        style={{ color: 'var(--color-danger)', borderColor: 'var(--color-danger)' }}
                        disabled={busyOrderId === item.orderId}
                        onClick={() => handleProcess(item, false)}
                      >
                        <X size={14} /> Từ chối hoàn
                      </button>
                      <button
                        type="button"
                        className="btn btn-primary btn-sm"
                        style={{ background: 'var(--color-success)', borderColor: 'var(--color-success)' }}
                        disabled={busyOrderId === item.orderId}
                        onClick={() => handleProcess(item, true)}
                      >
                        <Check size={14} /> {busyOrderId === item.orderId ? 'Đang xử lý...' : `Duyệt hoàn ${money(previewAmount, item.currency)}`}
                      </button>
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
                  <p style={{ marginBottom: '10px' }}>Không tìm thấy đơn hàng khớp với "{orderSearch.trim()}" trên trang hiện tại.</p>
                  <button type="button" className="btn btn-secondary btn-sm" onClick={() => setOrderSearch('')}>
                    Xóa từ khóa tìm kiếm
                  </button>
                </>
              ) : (
                <p>Chưa có đơn hàng nào trong danh mục này.</p>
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
  const { setActiveTab } = useApp();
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
                        <td>#{f.museumId}</td>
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

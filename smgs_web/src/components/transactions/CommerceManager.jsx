import React, { useState, useEffect } from 'react';
import { useApp } from '../../context/AppContext';
import { backend, allPages } from '../../services/backend';
import { apiErrorMessage } from '../../services/apiErrors';
import { getAuthToken } from '../../services/auth';
import { Field, Modal, PageTitle, LoadState, ErrorNotice, Empty, useData, useAction, statusLabels } from '../common/BusinessUI';
import { confirmAppDialog } from '../common/appDialogs';
const money = (value, currency) => `${new Intl.NumberFormat('vi-VN', { maximumFractionDigits: 2 }).format(value)} ${currency}`;
export default function CommerceManager() {
  const { museums, currentMuseum, currentRole } = useApp();
  const [selected, setSelected] = useState('');
  const museumId = currentRole === 'museumStaff' ? currentMuseum?.id : museums.find(m => String(m.id) === selected)?.id ?? museums[0]?.id;
  return <div><PageTitle description="Cấu hình dịch vụ, theo dõi đơn mua, xác nhận đối soát và báo cáo theo từng loại tiền.">Dịch vụ & giao dịch</PageTitle>
    {currentRole === 'administrator' && <select className="form-select" aria-label="Bảo tàng kinh doanh" value={museumId || ''} onChange={e => setSelected(e.target.value)}><option value="" disabled>Chọn bảo tàng</option>{museums.map(m => <option key={m.id} value={m.id}>{m.name}</option>)}</select>}
    {museumId ? <MuseumCommerce key={museumId} museumId={museumId} /> : <Empty>Chưa có bảo tàng để quản lý.</Empty>}
  </div>;
}
function MuseumCommerce({ museumId }) {
  const { artifacts, reload: reloadApp, pendingNotificationTarget, setPendingNotificationTarget } = useApp();
  const [tab, setTab] = useState('orders'), [modal, setModal] = useState(null), [orderId, setOrderId] = useState(null);

  useEffect(() => {
    if (!pendingNotificationTarget) return;
    const { type, referenceType, referenceId } = pendingNotificationTarget;
    if (referenceId && (referenceType === 'PurchaseOrder' || type === 'PAYMENT_SUCCEEDED')) {
      setTab('orders');
      setOrderId(String(referenceId));
      if (typeof setPendingNotificationTarget === 'function') {
        setPendingNotificationTarget(null);
      }
    }
  }, [pendingNotificationTarget, setPendingNotificationTarget]);
  const data = useData(`commerce:${museumId}`, signal => Promise.all([
    backend(`commerce/museums/${museumId}/resources`, { signal }),
    backend(`commerce/museums/${museumId}/products/manage`, { signal }),
    allPages(`commerce/museums/${museumId}/orders`, { signal, pagedArray: true }),
    backend(`commerce/museums/${museumId}/admission-offers/manage`, { signal })
  ]), [[], [], [], []]);
  const [query, setQuery] = useState(''), action = useAction('Đã lưu thay đổi dịch vụ và giao dịch.');
  const refresh = () => { data.reload(); reloadApp(); };
  return <><div className="business-toolbar section-tabs" aria-label="Các mục dịch vụ">{[['orders', 'Đơn hàng'], ['admissions', 'Vé vào cổng'], ['products', 'Gói thuyết minh số'], ['resources', 'Nội dung & quyền'], ['revenue', 'Báo cáo doanh thu'], ['visits', 'Thống kê tham quan']].map(([id, name]) => <button className={`section-tab ${tab === id ? 'is-active' : ''}`} aria-pressed={tab === id} key={id} onClick={() => setTab(id)}>{name}</button>)}<button className="btn btn-secondary" onClick={data.reload}>Tải lại</button></div>
    <ErrorNotice>{action.error}</ErrorNotice>{tab === 'revenue' ? <Revenue museumId={museumId} /> : tab === 'visits' ? <VisitReport museumId={museumId} /> : <LoadState resource={data}>
    {tab === 'orders' && <><input className="form-input" aria-label="Tìm đơn hàng" placeholder="Tìm mã đơn, người mua, gói dịch vụ" value={query} onChange={e => setQuery(e.target.value)} /><div className="business-list">{data.data[2].filter(o => `${o.id} ${o.buyerName} ${o.productName}`.toLocaleLowerCase('vi').includes(query.toLocaleLowerCase('vi'))).map(o => <article key={o.id} className="card business-card"><h3>{o.productName}</h3><p>{o.buyerName} · {money(o.amount, o.currency)}</p><p>{statusLabels[o.status] || o.status} · {new Date(o.createdAt).toLocaleString('vi-VN')}</p><p className="business-muted">Mã đơn: {o.id}</p><button className="btn btn-secondary" onClick={() => setOrderId(o.id)}>Chi tiết đơn hàng</button></article>)}{!data.data[2].length && <Empty>Chưa có đơn hàng.</Empty>}</div></>}
    {tab === 'admissions' && <><div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '1rem', flexWrap: 'wrap', gap: '0.5rem' }}><p className="business-muted" style={{ margin: 0 }}>Cấu hình vé vào cổng bán theo lượt/người cho khách tham quan tại bảo tàng.</p><button className="btn btn-primary" onClick={() => setModal({ type: 'admission' })}>Thêm loại vé vào cổng</button></div><div className="business-grid">{(data.data[3] || []).map(a => <article key={a.id} className="card business-card"><h3>{a.name}</h3><p style={{ fontWeight: 700, color: 'var(--color-primary, #6d3032)', fontSize: '1.2rem', margin: '0.25rem 0' }}>{money(a.price, 'VND')} / người</p><p><span className={`badge badge-${a.isActive ? 'success' : 'secondary'}`}>{a.isActive ? 'Đang mở bán' : 'Tạm ẩn'}</span></p><p className="business-muted">Mã cấu hình vé: #{a.id}</p><button className="btn btn-secondary" onClick={() => setModal({ type: 'admission', value: a })}>Chỉnh sửa vé</button></article>)}</div>{!(data.data[3] || []).length && <Empty>Chưa có cấu hình vé vào cổng.</Empty>}</>}
    {tab === 'products' && <><button className="btn btn-primary" onClick={() => setModal({ type: 'product' })}>Thêm gói dịch vụ</button><div className="business-grid">{data.data[1].map(p => <article key={p.id} className="card business-card"><h3>{p.name}</h3><p>{money(p.price, p.currency)} · {p.seats} người</p><p>{p.validityHours ? `${p.validityHours} giờ từ lúc thanh toán` : 'Chưa cấu hình thời hạn mua'}</p><p>{p.isActive ? 'Đang bán' : 'Tạm ẩn'}</p><p>{p.resourceIds.map(id => data.data[0].find(r => r.id === id)?.name || `Nội dung #${id}`).join(', ')}</p><button className="btn btn-secondary" onClick={() => setModal({ type: 'product', value: p })}>Chỉnh sửa</button></article>)}</div>{!data.data[1].length && <Empty>Chưa có gói dịch vụ.</Empty>}</>}
    {tab === 'resources' && <><button className="btn btn-primary" onClick={() => setModal({ type: 'resource' })}>Thêm nội dung / quyền</button><div className="business-list">{data.data[0].map(r => <article key={r.id} className="card business-card"><h3>{r.name}</h3><p>Nội dung số · {r.accessLevel === 'premium' ? 'Trả phí' : 'Miễn phí'}</p><p>{artifacts.find(a => a.id === r.artifactId)?.name || r.scopeReference || 'Toàn phạm vi dịch vụ'}</p><button className="btn btn-secondary" onClick={() => setModal({ type: 'resource', value: r })}>Chỉnh sửa</button></article>)}</div>{!data.data[0].length && <Empty>Chưa có nội dung / quyền.</Empty>}</>}
    </LoadState>}
    {modal && <CommerceForm key={`${modal.type}:${modal.value?.id || 'new'}`} modal={modal} museumId={museumId} resources={data.data[0]} artifacts={artifacts.filter(a => a.museumId === museumId)} onClose={() => setModal(null)} onSaved={() => { setModal(null); refresh(); }} />}
    {orderId && <ManagedOrder key={orderId} id={orderId} onClose={() => setOrderId(null)} />}
  </>;
}
function CommerceForm({ modal, museumId, resources, artifacts, onClose, onSaved }) {
  const { showToast } = useApp();
  const r = modal.value,
        product = modal.type === 'product',
        admission = modal.type === 'admission';
  const [form, setForm] = useState({
    name: r?.name || '',
    kind: 'digital',
    accessLevel: r?.accessLevel || 'free',
    artifactId: r?.artifactId || '',
    scopeReference: r?.scopeReference || '',
    price: r?.price ?? '',
    currency: r?.currency || 'VND',
    seats: r?.seats ?? 1,
    validityHours: r?.validityHours ?? '',
    isActive: r?.isActive ?? true,
    resourceIds: r?.resourceIds || []
  });
  const action = useAction('Đã lưu thay đổi dịch vụ và giao dịch.');
  const change = (key, value) => setForm(p => ({ ...p, [key]: value }));
  async function save(e) {
    e.preventDefault();
    if (admission) {
      if (!form.name.trim()) {
        showToast('Vui lòng nhập tên loại vé vào cổng.', 'warning');
        return;
      }
      if (form.price === '' || Number(form.price) < 0) {
        showToast('Đơn giá vé vào cổng phải lớn hơn hoặc bằng 0 đ.', 'warning');
        return;
      }
      const body = {
        name: form.name.trim(),
        price: Number(form.price),
        isActive: Boolean(form.isActive)
      };
      await action.run(() => backend(`commerce/museums/${museumId}/admission-offers${r ? `/${r.id}` : ''}`, {
        method: r ? 'PUT' : 'POST',
        body
      }), onSaved);
      return;
    }
    if (product) {
      if (!form.resourceIds.length) {
        showToast('Vui lòng tích chọn ít nhất một nội dung/quyền được cấp cho gói này.', 'warning');
        return;
      }
      if (form.isActive && (form.validityHours === '' || Number(form.validityHours) < 1)) {
        showToast('Khi công khai gói dịch vụ, bắt buộc phải nhập thời hạn sử dụng (giờ).', 'warning');
        return;
      }
    }
    const body = product ? { name: form.name.trim(), kind: 'digital', price: Number(form.price), currency: form.currency.toUpperCase(), seats: Number(form.seats), validityHours: form.validityHours === '' ? null : Number(form.validityHours), resourceIds: form.resourceIds, isActive: form.isActive } : { name: form.name.trim(), kind: 'digital', accessLevel: form.accessLevel, artifactId: form.artifactId ? Number(form.artifactId) : null, scopeReference: form.scopeReference.trim() || null };
    await action.run(() => backend(`commerce/museums/${museumId}/${product ? 'products' : 'resources'}${r ? `/${r.id}` : ''}`, { method: r ? 'PUT' : 'POST', body }), onSaved);
  }
  return (
    <Modal title={admission ? 'Cấu hình vé vào cổng' : product ? 'Cấu hình gói dịch vụ số' : 'Cấu hình nội dung / quyền'} onClose={onClose} busy={action.busy}>
      <form onSubmit={save}>
        <ErrorNotice>{action.error}</ErrorNotice>
        <Field label="Tên"><input className="form-input" required maxLength={200} placeholder={admission ? "Ví dụ: Vé tham quan tiêu chuẩn, Vé người lớn..." : "Tên dịch vụ"} value={form.name} onChange={e => change('name', e.target.value)} /></Field>
        {admission ? (
          <>
            <Field label="Loại hình"><input className="form-input" disabled value="Vé vào cổng bảo tàng (Admission)" /></Field>
            <Field label="Đơn giá mỗi người (VND)"><input className="form-input" type="number" min="0" max="999999999999" step="1000" required value={form.price} onChange={e => change('price', e.target.value)} /></Field>
            <label className="business-check"><input type="checkbox" checked={form.isActive} onChange={e => change('isActive', e.target.checked)} /><span>Mở bán vé này trên ứng dụng</span></label>
          </>
        ) : (
          <>
            <Field label="Loại hình"><input className="form-input" disabled value="Nội dung số (Digital)" /></Field>
            {product ? <><Field label="Giá"><input className="form-input" type="number" min="0.01" max="999999999999" step="0.01" required value={form.price} onChange={e => change('price', e.target.value)} /></Field><Field label="Loại tiền"><input className="form-input" required pattern="[A-Za-z]{3}" maxLength={3} value={form.currency} onChange={e => change('currency', e.target.value)} /></Field><Field label="Số người"><input className="form-input" type="number" required min={1} max={1000} value={form.seats} onChange={e => change('seats', e.target.value)} /></Field><Field label="Thời hạn tính từ lúc thanh toán (giờ)"><input className="form-input" type="number" min="1" max={87600} required={form.isActive} value={form.validityHours} onChange={e => change('validityHours', e.target.value)} /></Field><p className="business-muted">{form.isActive ? 'Bắt buộc nhập số giờ khi mở bán công khai.' : 'Để trống thời hạn nếu gói chưa sẵn sàng cho khách mua.'}</p><label className="business-check"><input type="checkbox" checked={form.isActive} onChange={e => change('isActive', e.target.checked)} />Công khai gói dịch vụ</label><h4>Nội dung được cấp quyền</h4>{resources.map(r => <label className="business-check" key={r.id}><input type="checkbox" checked={form.resourceIds.includes(r.id)} onChange={e => change('resourceIds', e.target.checked ? [...form.resourceIds, r.id] : form.resourceIds.filter(id => id !== r.id))} /><span>{r.name}</span></label>)}{!resources.length && <Empty>Tạo nội dung / quyền trước khi tạo gói dịch vụ.</Empty>}</> : <><Field label="Mức truy cập"><select className="form-select" value={form.accessLevel} onChange={e => change('accessLevel', e.target.value)}><option value="free">Miễn phí</option><option value="premium">Trả phí</option></select></Field><Field label="Hiện vật liên quan"><select className="form-select" value={form.artifactId} onChange={e => change('artifactId', e.target.value)}><option value="">Không gắn hiện vật</option>{artifacts.map(a => <option value={a.id} key={a.id}>{a.name}</option>)}</select></Field><Field label="Tham chiếu phạm vi (nếu có)"><input className="form-input" maxLength={200} value={form.scopeReference} onChange={e => change('scopeReference', e.target.value)} /></Field></>}
          </>
        )}
        <button className="btn btn-primary" disabled={action.busy || (product && !form.resourceIds.length)}>{action.busy ? 'Đang lưu…' : 'Lưu cấu hình'}</button>
      </form>
    </Modal>
  );
}
function ManagedOrder({ id, onClose }) {
  const detail = useData(`order:${id}`, signal => backend(`commerce/orders/${id}/manage`, { signal }));
  return (
    <Modal title="Chi tiết đơn hàng" onClose={onClose}>
      <LoadState resource={detail}>
        {detail.data && (() => {
          const o = detail.data.order;
          const buyerDetails = o.buyerDetails || {};
          return (
            <div style={{ display: 'flex', flexDirection: 'column', gap: '1rem' }}>
              <div className="card business-card" style={{ padding: '1.25rem' }}>
                <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', flexWrap: 'wrap', gap: '0.5rem' }}>
                  <div>
                    <h3 style={{ margin: '0 0 0.25rem 0' }}>{o.productName}</h3>
                    <p style={{ margin: 0, fontWeight: 700, color: 'var(--color-primary, #6d3032)', fontSize: '1.2rem' }}>
                      {money(o.amount, o.currency)}
                    </p>
                  </div>
                  <span className={`badge badge-${o.status === 'paid' ? 'success' : o.status === 'cancelled' ? 'danger' : 'warning'}`} style={{ padding: '0.35rem 0.75rem', borderRadius: '999px', fontSize: '0.85rem', fontWeight: 600 }}>
                    {statusLabels[o.status] || o.status}
                  </span>
                </div>
                <hr style={{ margin: '1rem 0', borderColor: 'var(--border, #eee)' }} />
                <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(200px, 1fr))', gap: '0.75rem', fontSize: '0.9rem' }}>
                  <div><strong>Mã đơn hàng:</strong> <span style={{ wordBreak: 'break-all' }}>{id}</span></div>
                  <div><strong>Người mua:</strong> {o.buyerName}</div>
                  {buyerDetails.email && <div><strong>Email:</strong> {buyerDetails.email}</div>}
                  {buyerDetails.phone && <div><strong>Số điện thoại:</strong> {buyerDetails.phone}</div>}
                  <div><strong>Số người:</strong> {o.seats} người</div>
                  <div><strong>Thời hạn:</strong> {o.validityHours} giờ</div>
                  <div><strong>Ngày tham quan:</strong> {o.visitDate || 'Trong ngày'}</div>
                  <div><strong>Ngày tạo:</strong> {new Date(o.createdAt).toLocaleString('vi-VN')}</div>
                  {o.paidAt && <div><strong>Thời gian thanh toán:</strong> {new Date(o.paidAt).toLocaleString('vi-VN')}</div>}
                </div>
              </div>

              <section>
                <h4 style={{ margin: '0.5rem 0' }}>Lịch sử thanh toán & Giao dịch</h4>
                {!detail.data.transactions.length ? (
                  <Empty>Chưa có giao dịch thanh toán nào được ghi nhận.</Empty>
                ) : (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: '0.5rem' }}>
                    {detail.data.transactions.map(t => (
                      <article className="card business-card" key={t.id} style={{ padding: '0.85rem' }}>
                        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '0.35rem' }}>
                          <span style={{ fontWeight: 600, color: t.status === 'succeeded' ? '#2e7d32' : t.status === 'failed' ? '#c62828' : '#e65100' }}>
                            {statusLabels[t.status] || t.status}
                          </span>
                          <span className="business-muted" style={{ fontSize: '0.85rem' }}>
                            {new Date(t.createdAt).toLocaleString('vi-VN')}
                          </span>
                        </div>
                        {t.reference && (
                          <p style={{ margin: '0.2rem 0', fontSize: '0.85rem' }}>
                            <strong>Mã tham chiếu:</strong> <code>{t.reference}</code>
                          </p>
                        )}
                        {t.failureReason && (
                          <p style={{ margin: '0.2rem 0', fontSize: '0.85rem', color: '#c62828' }}>
                            <strong>Lý do thất bại:</strong> {t.failureReason}
                          </p>
                        )}
                      </article>
                    ))}
                  </div>
                )}
              </section>

              {detail.data.invoice && (
                <section className="card business-card" style={{ padding: '1rem' }}>
                  <h4 style={{ margin: '0 0 0.5rem 0' }}>Hóa đơn điện tử</h4>
                  <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(180px, 1fr))', gap: '0.5rem', fontSize: '0.9rem' }}>
                    <div><strong>Số hóa đơn:</strong> {detail.data.invoice.number}</div>
                    <div><strong>Người nhận:</strong> {detail.data.invoice.buyerName}</div>
                    <div><strong>Số tiền:</strong> {money(detail.data.invoice.amount, detail.data.invoice.currency)}</div>
                    <div><strong>Ngày xuất:</strong> {new Date(detail.data.invoice.issuedAt).toLocaleString('vi-VN')}</div>
                  </div>
                </section>
              )}

              <div style={{ display: 'flex', justifyContent: 'flex-end', marginTop: '0.5rem' }}>
                <button type="button" className="btn btn-secondary" onClick={onClose}>
                  Đóng
                </button>
              </div>
            </div>
          );
        })()}
      </LoadState>
    </Modal>
  );
}
const exportStatusLabels = {
  Requested: 'Đang tạo',
  Ready: 'Sẵn sàng',
  Failed: 'Thất bại'
};

function validateDateRange(from, to) {
  if (!from || !to) return 'Vui lòng chọn đầy đủ từ ngày và đến ngày.';
  const start = new Date(`${from}T00:00:00Z`);
  const end = new Date(`${to}T00:00:00Z`);
  if (Number.isNaN(start.getTime()) || Number.isNaN(end.getTime())) {
    return 'Định dạng ngày không hợp lệ.';
  }
  if (end < start) return 'Đến ngày phải lớn hơn hoặc bằng từ ngày.';
  const days = (end.getTime() - start.getTime()) / 86400000 + 1;
  if (days > 366) return 'Khoảng thời gian báo cáo tối đa là 366 ngày.';
  return '';
}

function toUtcEndIso(dateStr) {
  const end = new Date(`${dateStr}T00:00:00Z`);
  if (Number.isNaN(end.getTime())) return '';
  end.setUTCDate(end.getUTCDate() + 1);
  return end.toISOString();
}

function ExportRequestsCard({ requests, reportType }) {
  const list = (requests || []).filter(r => !reportType || r.reportType === reportType).slice(0, 5);
  if (!list.length) return null;
  return (
    <div className="card" style={{ marginTop: '16px', padding: '14px 16px' }}>
      <strong style={{ fontSize: '0.88rem', display: 'block', marginBottom: '8px' }}>Lịch sử yêu cầu xuất báo cáo gần đây</strong>
      <div style={{ display: 'flex', flexDirection: 'column', gap: '4px', fontSize: '0.8rem' }}>
        {list.map(req => (
          <div key={req.id} style={{ display: 'flex', justifyContent: 'space-between', gap: '8px', flexWrap: 'wrap' }}>
            <span>{req.reportType === 'revenue' ? 'Doanh thu' : 'Tham quan'} ({req.format.toUpperCase()}) · {new Date(req.createdAt).toLocaleString('vi-VN')}</span>
            <span className={`badge-status ${req.status === 'Ready' ? 'badge-approved' : req.status === 'Failed' ? 'badge-rejected' : 'badge-pending'}`}>
              {exportStatusLabels[req.status] || req.status}
            </span>
          </div>
        ))}
      </div>
    </div>
  );
}

async function downloadCsvReport(museumId, payload) {
  const base = (import.meta.env?.VITE_API_BASE_URL ?? '/api').replace(/\/+$/, '');
  const token = getAuthToken();
  const res = await fetch(`${base}/commerce/museums/${museumId}/reports/export`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      ...(token ? { Authorization: `Bearer ${token}` } : {})
    },
    body: JSON.stringify(payload)
  });
  if (!res.ok) {
    if (res.status === 401 && typeof window !== 'undefined') {
      window.dispatchEvent(new CustomEvent('smgs:unauthorized'));
    }
    const errJson = await res.json().catch(() => null);
    throw new Error(apiErrorMessage(errJson, res.status));
  }
  const blob = await res.blob();
  const disposition = res.headers.get('content-disposition') || '';
  const match = /filename="?([^"]+)"?/i.exec(disposition);
  const fileName = match?.[1] || `smgs-${payload.reportType}-museum-${museumId}.csv`;
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = fileName;
  document.body.appendChild(a);
  a.click();
  a.remove();
  URL.revokeObjectURL(url);
  return {
    requestId: res.headers.get('X-Report-Request-Id'),
    status: res.headers.get('X-Report-Request-Status') || 'Ready'
  };
}

function Revenue({ museumId }) {
  const { showToast } = useApp();
  const now = new Date(), start = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), 1));
  const [from, setFrom] = useState(start.toISOString().slice(0, 10));
  const [to, setTo] = useState(now.toISOString().slice(0, 10));
  const [range, setRange] = useState({ from: start.toISOString().slice(0, 10), to: now.toISOString().slice(0, 10) });
  const [selectedCurrency, setSelectedCurrency] = useState(null);
  const [exporting, setExporting] = useState(false);

  const endIso = toUtcEndIso(range.to);
  const fromIso = `${range.from}T00:00:00Z`;

  const report = useData(
    `revenue:${museumId}:${range.from}:${range.to}`,
    signal => backend(`commerce/museums/${museumId}/revenue?from=${encodeURIComponent(fromIso)}&to=${encodeURIComponent(endIso)}`, { signal }),
    []
  );

  const sourceOrders = useData(
    `revenue-orders:${museumId}:${range.from}:${range.to}:${selectedCurrency || 'none'}`,
    signal => selectedCurrency
      ? backend(`commerce/museums/${museumId}/revenue/orders?from=${encodeURIComponent(fromIso)}&to=${encodeURIComponent(endIso)}&currency=${encodeURIComponent(selectedCurrency)}&page=1&pageSize=50`, { signal })
      : Promise.resolve(null),
    null
  );

  const requestsData = useData(
    `report-requests:${museumId}`,
    signal => backend(`commerce/museums/${museumId}/reports/requests`, { signal }),
    []
  );

  const handleExport = async () => {
    const errMsg = validateDateRange(from, to);
    if (errMsg) {
      showToast(errMsg, 'warning');
      return;
    }
    const exportFromIso = `${from}T00:00:00Z`;
    const exportEndIso = toUtcEndIso(to);
    setExporting(true);
    try {
      await downloadCsvReport(museumId, { reportType: 'revenue', format: 'csv', from: exportFromIso, to: exportEndIso });
      showToast('Đã tạo và tải xuống báo cáo doanh thu CSV.');
      requestsData.reload();
    } catch (err) {
      showToast(err.message || 'Không thể xuất báo cáo.', 'warning');
      requestsData.reload();
    } finally {
      setExporting(false);
    }
  };

  return (
    <>
      <form className="filter-form-grid card" style={{ padding: '16px', marginBottom: '16px' }} onSubmit={e => {
        e.preventDefault();
        const errMsg = validateDateRange(from, to);
        if (errMsg) {
          showToast(errMsg, 'warning');
          return;
        }
        setRange({ from, to });
        setSelectedCurrency(null);
      }}>
        <Field label="Từ ngày (UTC)">
          <input
            className="form-input"
            type="date"
            required
            value={from}
            max={to || undefined}
            onChange={e => {
              const nextFrom = e.target.value;
              setFrom(nextFrom);
              if (nextFrom && to && nextFrom > to) setTo(nextFrom);
            }}
          />
        </Field>
        <Field label="Đến ngày (UTC)">
          <input
            className="form-input"
            type="date"
            required
            value={to}
            min={from || undefined}
            onChange={e => {
              const nextTo = e.target.value;
              setTo(nextTo);
              if (nextTo && from && nextTo < from) setFrom(nextTo);
            }}
          />
        </Field>
        <div className="filter-form-actions">
          <button className="btn btn-primary" type="submit">Xem báo cáo</button>
          <button className="btn btn-secondary" type="button" disabled={exporting} onClick={handleExport}>
            {exporting ? 'Đang xuất CSV...' : 'Xuất báo cáo CSV'}
          </button>
        </div>
      </form>

      <LoadState resource={report}>
        <div className="business-grid">
          {report.data.map(r => {
            const gross = r.grossRevenue ?? r.revenue ?? 0;
            const refunded = r.refundedAmount ?? 0;
            const net = r.netRevenue ?? r.revenue ?? 0;
            return (
              <article className="card business-card" key={r.currency}>
                <h3>{r.currency}</h3>
                <p className="business-stat">{money(net, r.currency)}</p>
                <p style={{ margin: '4px 0', fontSize: '0.85rem' }}>
                  Tổng thu: <strong>{money(gross, r.currency)}</strong> · Đã hoàn: <strong>{money(refunded, r.currency)}</strong>
                </p>
                <p style={{ margin: '4px 0 10px', fontSize: '0.85rem' }}>
                  {r.paidOrders} đơn đã thanh toán · {r.failedAttempts} lần thanh toán thất bại
                </p>
                <button
                  type="button"
                  className="btn btn-secondary btn-sm"
                  onClick={() => setSelectedCurrency(prev => prev === r.currency ? null : r.currency)}
                >
                  {selectedCurrency === r.currency ? 'Ẩn đơn nguồn' : 'Đối soát đơn nguồn'}
                </button>
              </article>
            );
          })}
        </div>
        {!report.data.length && <Empty>Không có doanh thu trong khoảng đã chọn.</Empty>}
      </LoadState>

      {selectedCurrency && (
        <div className="card" style={{ marginTop: '16px', padding: '16px' }}>
          <h3 style={{ marginTop: 0 }}>Đơn hàng nguồn đối soát ({selectedCurrency})</h3>
          <LoadState resource={sourceOrders}>
            {sourceOrders.data?.items?.length ? (
              <div className="table-container">
                <table className="data-table">
                  <thead>
                    <tr>
                      <th>Mã đơn</th>
                      <th>Người mua</th>
                      <th>Dịch vụ</th>
                      <th>Giá trị đơn</th>
                      <th>Đã hoàn</th>
                      <th>Thực thu</th>
                      <th>Trạng thái</th>
                      <th>Thanh toán (UTC)</th>
                    </tr>
                  </thead>
                  <tbody>
                    {sourceOrders.data.items.map(o => (
                      <tr key={o.orderId}>
                        <td><code title={o.orderId}>#{String(o.orderId || '').split('-')[0]}</code></td>
                        <td>{o.buyerName}</td>
                        <td>{o.productName}</td>
                        <td>{money(o.amount, o.currency)}</td>
                        <td>{money(o.refundedAmount, o.currency)}</td>
                        <td><strong>{money(o.netAmount, o.currency)}</strong></td>
                        <td>{statusLabels[o.status] || o.status}</td>
                        <td>{o.paidAt ? new Date(o.paidAt).toLocaleString('vi-VN') : '—'}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            ) : <Empty>Không có đơn hàng đã thanh toán trong khoảng lọc này.</Empty>}
          </LoadState>
        </div>
      )}

      <ExportRequestsCard requests={requestsData.data} reportType="revenue" />
    </>
  );
}

function VisitReport({ museumId }) {
  const { tours, showToast } = useApp();
  const now = new Date(), start = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), 1));
  const [from, setFrom] = useState(start.toISOString().slice(0, 10));
  const [to, setTo] = useState(now.toISOString().slice(0, 10));
  const [tourId, setTourId] = useState('');
  const [visitStatus, setVisitStatus] = useState('');
  const [range, setRange] = useState({ from: start.toISOString().slice(0, 10), to: now.toISOString().slice(0, 10), tourId: '', visitStatus: '' });
  const [exporting, setExporting] = useState(false);

  const museumTours = (tours || []).filter(t => String(t.museumId) === String(museumId));
  const fromIso = `${range.from}T00:00:00Z`;
  const endIso = toUtcEndIso(range.to);

  const report = useData(
    `visit-report:${museumId}:${range.from}:${range.to}:${range.tourId}:${range.visitStatus}`,
    signal => {
      const qs = new URLSearchParams({ from: fromIso, to: endIso });
      if (range.tourId) qs.set('tourId', range.tourId);
      if (range.visitStatus) qs.set('status', range.visitStatus);
      return backend(`commerce/museums/${museumId}/visits/report?${qs.toString()}`, { signal });
    }
  );

  const requestsData = useData(
    `report-requests:${museumId}:visits`,
    signal => backend(`commerce/museums/${museumId}/reports/requests`, { signal }),
    []
  );

  const handleExport = async () => {
    const errMsg = validateDateRange(from, to);
    if (errMsg) {
      showToast(errMsg, 'warning');
      return;
    }
    const exportFromIso = `${from}T00:00:00Z`;
    const exportEndIso = toUtcEndIso(to);
    setExporting(true);
    try {
      await downloadCsvReport(museumId, {
        reportType: 'visits',
        format: 'csv',
        from: exportFromIso,
        to: exportEndIso,
        tourId: tourId ? Number(tourId) : null,
        visitStatus: visitStatus || null
      });
      showToast('Đã tạo và tải xuống báo cáo tham quan CSV.');
      requestsData.reload();
    } catch (err) {
      showToast(err.message || 'Không thể xuất báo cáo tham quan.', 'warning');
      requestsData.reload();
    } finally {
      setExporting(false);
    }
  };

  return (
    <>
      <form className="filter-form-grid card" style={{ padding: '16px', marginBottom: '16px' }} onSubmit={e => {
        e.preventDefault();
        const errMsg = validateDateRange(from, to);
        if (errMsg) {
          showToast(errMsg, 'warning');
          return;
        }
        setRange({ from, to, tourId, visitStatus });
      }}>
        <Field label="Từ ngày (UTC)">
          <input
            className="form-input"
            type="date"
            required
            value={from}
            max={to || undefined}
            onChange={e => {
              const nextFrom = e.target.value;
              setFrom(nextFrom);
              if (nextFrom && to && nextFrom > to) setTo(nextFrom);
            }}
          />
        </Field>
        <Field label="Đến ngày (UTC)">
          <input
            className="form-input"
            type="date"
            required
            value={to}
            min={from || undefined}
            onChange={e => {
              const nextTo = e.target.value;
              setTo(nextTo);
              if (nextTo && from && nextTo < from) setFrom(nextTo);
            }}
          />
        </Field>
        <Field label="Tuyến tham quan">
          <select className="form-select" value={tourId} onChange={e => setTourId(e.target.value)}>
            <option value="">Tất cả tuyến</option>
            {museumTours.map(t => <option key={t.id} value={t.id}>{t.title}</option>)}
          </select>
        </Field>
        <Field label="Trạng thái lượt">
          <select className="form-select" value={visitStatus} onChange={e => setVisitStatus(e.target.value)}>
            <option value="">Tất cả trạng thái</option>
            <option value="InProgress">Đang tham quan</option>
            <option value="Completed">Đã hoàn thành</option>
          </select>
        </Field>
        <div className="filter-form-actions">
          <button className="btn btn-primary" type="submit">Xem thống kê</button>
          <button className="btn btn-secondary" type="button" disabled={exporting} onClick={handleExport}>
            {exporting ? 'Đang xuất CSV...' : 'Xuất báo cáo CSV'}
          </button>
        </div>
      </form>
      <p className="business-muted">
        Các chỉ số tính trên lượt tham quan bắt đầu trong khoảng ngày đã chọn (UTC). Lượt theo tour gồm tuyến tiêu chuẩn và lộ trình cá nhân hóa; mỗi hiện vật được tính tối đa 1 lần trong mỗi lượt.
      </p>
      <LoadState resource={report}>
        {report.data && (
          <>
            <div className="business-grid">
              {[
                [report.data.totalVisits, 'Lượt tham quan'],
                [report.data.uniqueVisitors, 'Khách duy nhất'],
                [report.data.guidedVisits, 'Lượt theo tour (Tổng)'],
                ...(typeof report.data.standardTourVisits === 'number'
                  ? [[report.data.standardTourVisits, 'Lượt tour tiêu chuẩn'], [report.data.personalizedTourVisits ?? 0, 'Lượt lộ trình cá nhân hóa']]
                  : []),
                [report.data.completedVisits, 'Lượt hoàn thành'],
                [report.data.artifactViews, 'Lượt ghi nhận hiện vật']
              ].map(([value, label]) => (
                <article className="card business-card" key={label}><p className="business-stat">{value}</p><p>{label}</p></article>
              ))}
            </div>
            <p>Tỷ lệ hoàn thành: {report.data.totalVisits ? `${((report.data.completedVisits / report.data.totalVisits) * 100).toFixed(1)}%` : 'Chưa có dữ liệu'}</p>
            <h3>Hiện vật được ghi nhận nhiều</h3>
            {Array.isArray(report.data.popularArtifacts) && report.data.popularArtifacts.length ? (
              <div className="business-list">
                {report.data.popularArtifacts.map(a => (
                  <article className="card business-card" key={a.artifactId}>
                    <strong>{a.artifactName}</strong>
                    <p>{a.visitCount} lượt tham quan</p>
                  </article>
                ))}
              </div>
            ) : <Empty>Chưa có hiện vật được ghi nhận trong khoảng đã chọn.</Empty>}
          </>
        )}
      </LoadState>
      <ExportRequestsCard requests={requestsData.data} reportType="visits" />
    </>
  );
}

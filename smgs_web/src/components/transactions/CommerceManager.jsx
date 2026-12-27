import React, { useState, useEffect } from 'react';
import { useApp } from '../../context/AppContext';
import { backend, allPages } from '../../services/backend';
import { apiErrorMessage } from '../../services/apiErrors';
import { getAuthToken } from '../../services/auth';
import { DateInput, Field, Modal, PageTitle, LoadState, ErrorNotice, Empty, useData, useAction, statusLabels } from '../common/BusinessUI';
import { isoToViDate } from '../../utils/viDate';
import { confirmAppDialog } from '../common/appDialogs';
const money = (value, currency) => `${new Intl.NumberFormat('vi-VN', { maximumFractionDigits: 2 }).format(value)} ${currency}`;
const ALL_COMMERCE_TABS = [
  ['orders', 'Đơn hàng'],
  ['admissions', 'Vé vào cổng'],
  ['products', 'Gói thuyết minh số'],
  ['resources', 'Nội dung & quyền'],
  ['revenue', 'Báo cáo doanh thu'],
  ['visits', 'Thống kê tham quan']
];
const STAFF_HIDDEN_TABS = new Set(['orders', 'admissions', 'products', 'resources']);

export default function CommerceManager() {
  const { museums, currentMuseum, currentRole } = useApp();
  const [selected, setSelected] = useState('');
  const isMuseumStaff = currentRole === 'museumStaff';
  const [tab, setTab] = useState(() => (isMuseumStaff ? 'revenue' : 'orders'));
  const museumId = isMuseumStaff ? currentMuseum?.id : museums.find(m => String(m.id) === selected)?.id ?? museums[0]?.id;
  return <div>
    <PageTitle
      description={isMuseumStaff
        ? 'Theo dõi báo cáo doanh thu, đối soát đơn nguồn và thống kê tham quan theo bảo tàng.'
        : 'Cấu hình dịch vụ, theo dõi đơn mua, xác nhận đối soát và báo cáo theo từng loại tiền.'}
    >
      {isMuseumStaff ? 'Doanh thu bảo tàng' : 'Dịch vụ & giao dịch'}
    </PageTitle>
    {currentRole === 'administrator' && <select className="form-select" aria-label="Bảo tàng kinh doanh" value={museumId || ''} onChange={e => setSelected(e.target.value)}><option value="" disabled>Chọn bảo tàng</option>{museums.map(m => <option key={m.id} value={m.id}>{m.name}</option>)}</select>}
    {museumId ? <MuseumCommerce key={`${museumId}:${isMuseumStaff ? 'staff' : 'admin'}`} museumId={museumId} isMuseumStaff={isMuseumStaff} tab={tab} onTabChange={setTab} /> : <Empty>Chưa có bảo tàng để quản lý.</Empty>}
  </div>;
}
function MuseumCommerce({ museumId, isMuseumStaff = false, tab, onTabChange }) {
  const { artifacts, reload: reloadApp, pendingNotificationTarget, setPendingNotificationTarget } = useApp();
  const visibleTabs = isMuseumStaff
    ? ALL_COMMERCE_TABS.filter(([id]) => !STAFF_HIDDEN_TABS.has(id))
    : ALL_COMMERCE_TABS;
  const activeTab = isMuseumStaff && STAFF_HIDDEN_TABS.has(tab) ? 'revenue' : tab;
  const [modal, setModal] = useState(null);
  const [orderId, setOrderId] = useState(null);
  const [reloadNonce, setReloadNonce] = useState(0);

  useEffect(() => {
    if (!pendingNotificationTarget) return;
    const { type, referenceType, referenceId } = pendingNotificationTarget;
    if (referenceId && (referenceType === 'PurchaseOrder' || type === 'PAYMENT_SUCCEEDED')) {
      if (!isMuseumStaff) {
        onTabChange('orders');
      }
      setOrderId(String(referenceId));
      if (typeof setPendingNotificationTarget === 'function') {
        setPendingNotificationTarget(null);
      }
    }
  }, [pendingNotificationTarget, setPendingNotificationTarget, isMuseumStaff, onTabChange]);
  const data = useData(
    `commerce:${museumId}:${isMuseumStaff ? 'staff' : 'admin'}`,
    signal => isMuseumStaff
      ? Promise.resolve([[], [], [], []])
      : Promise.all([
          backend(`commerce/museums/${museumId}/resources`, { signal }),
          backend(`commerce/museums/${museumId}/products/manage`, { signal }),
          allPages(`commerce/museums/${museumId}/orders`, { signal, pagedArray: true }),
          backend(`commerce/museums/${museumId}/admission-offers/manage`, { signal })
        ]),
    [[], [], [], []]
  );
  const [query, setQuery] = useState(''), action = useAction('Đã lưu thay đổi dịch vụ và giao dịch.');
  const refresh = () => {
    data.reload();
    setReloadNonce(n => n + 1);
    reloadApp();
  };
  return <><div className="business-toolbar section-tabs" aria-label="Các mục dịch vụ">{visibleTabs.map(([id, name]) => <button className={`section-tab ${activeTab === id ? 'is-active' : ''}`} aria-pressed={activeTab === id} key={id} onClick={() => onTabChange(id)}>{name}</button>)}<button className="btn btn-secondary" onClick={refresh}>Tải lại</button></div>
    <ErrorNotice>{action.error}</ErrorNotice>{activeTab === 'revenue' ? <Revenue key={`revenue:${museumId}:${reloadNonce}`} museumId={museumId} /> : activeTab === 'visits' ? <VisitReport key={`visits:${museumId}:${reloadNonce}`} museumId={museumId} /> : <LoadState resource={data}>
    {activeTab === 'orders' && <><input className="form-input" aria-label="Tìm đơn hàng" placeholder="Tìm mã đơn, người mua, gói dịch vụ" value={query} onChange={e => setQuery(e.target.value)} /><div className="business-list">{data.data[2].filter(o => `${o.id} ${o.buyerName} ${o.productName}`.toLocaleLowerCase('vi').includes(query.toLocaleLowerCase('vi'))).map(o => <article key={o.id} className="card business-card"><h3>{o.productName}</h3><p>{o.buyerName} · {money(o.amount, o.currency)}</p><p>{statusLabels[o.status] || o.status} · {new Date(o.createdAt).toLocaleString('vi-VN')}</p><p className="business-muted" title={o.id}>Mã đơn: #{String(o.id).split('-')[0].toUpperCase()}</p><button className="btn btn-secondary" onClick={() => setOrderId(o.id)}>Chi tiết đơn hàng</button></article>)}{!data.data[2].length && <Empty>Chưa có đơn hàng.</Empty>}</div></>}
    {activeTab === 'admissions' && <><div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '1rem', flexWrap: 'wrap', gap: '0.5rem' }}><p className="business-muted" style={{ margin: 0 }}>Cấu hình vé vào cổng cá nhân và vé nhóm theo số người cho khách tham quan tại bảo tàng.</p><button className="btn btn-primary" onClick={() => setModal({ type: 'admission' })}>Thêm loại vé vào cổng</button></div><div className="business-grid">{(data.data[3] || []).map(a => { const seats = Math.max(1, Number(a.seats) || 1); const isGroup = seats > 1; return <article key={a.id} className="card business-card"><h3>{a.name}</h3><p style={{ margin: '0.2rem 0' }}><span className={`badge badge-${isGroup ? 'info' : 'secondary'}`}>{isGroup ? `Vé nhóm · ${seats} người` : 'Vé cá nhân · 1 người'}</span></p><p style={{ fontWeight: 700, color: 'var(--color-primary, #6d3032)', fontSize: '1.2rem', margin: '0.25rem 0' }}>{money(a.price, a.currency || 'VND')} / {isGroup ? `nhóm ${seats} người` : 'người'}</p>{isGroup && <p className="business-muted" style={{ margin: '0 0 0.25rem 0' }}>≈ {money(Math.round(a.price / seats), a.currency || 'VND')} / người</p>}<p><span className={`badge badge-${a.isActive ? 'success' : 'secondary'}`}>{a.isActive ? 'Đang mở bán' : 'Tạm ẩn'}</span></p><p className="business-muted">Mã cấu hình vé: #{a.id}</p><button className="btn btn-secondary" onClick={() => setModal({ type: 'admission', value: a })}>Chỉnh sửa vé</button></article>; })}</div>{!(data.data[3] || []).length && <Empty>Chưa có cấu hình vé vào cổng.</Empty>}</>}
    {activeTab === 'products' && <><button className="btn btn-primary" onClick={() => setModal({ type: 'product' })}>Thêm gói dịch vụ</button><div className="business-grid">{data.data[1].map(p => <article key={p.id} className="card business-card"><h3>{p.name}</h3><p>{money(p.price, p.currency)} · {p.seats} người</p><p>{p.validityHours ? `${p.validityHours} giờ tính từ ngày tham quan` : 'Chưa cấu hình thời hạn mua'}</p><p>{p.isActive ? 'Đang bán' : 'Tạm ẩn'}</p><p>{p.resourceIds.map(id => data.data[0].find(r => r.id === id)?.name || `Nội dung #${id}`).join(', ')}</p><button className="btn btn-secondary" onClick={() => setModal({ type: 'product', value: p })}>Chỉnh sửa</button></article>)}</div>{!data.data[1].length && <Empty>Chưa có gói dịch vụ.</Empty>}</>}
    {activeTab === 'resources' && <><button className="btn btn-primary" onClick={() => setModal({ type: 'resource' })}>Thêm nội dung / quyền</button><div className="business-list">{data.data[0].map(r => <article key={r.id} className="card business-card"><h3>{r.name}</h3><p>Nội dung số · {r.accessLevel === 'premium' ? 'Trả phí' : 'Miễn phí'}</p><p>{artifacts.find(a => a.id === r.artifactId)?.name || r.scopeReference || 'Toàn phạm vi dịch vụ'}</p><button className="btn btn-secondary" onClick={() => setModal({ type: 'resource', value: r })}>Chỉnh sửa</button></article>)}</div>{!data.data[0].length && <Empty>Chưa có nội dung / quyền.</Empty>}</>}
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
    admissionGroup: (Number(r?.seats) || 1) > 1,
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
      const priceNum = Number(form.price);
      if (form.price === '' || !Number.isFinite(priceNum) || priceNum < 1) {
        showToast('Giá vé vào cổng phải lớn hơn hoặc bằng 1 VND.', 'warning');
        return;
      }
      const seatsNum = form.admissionGroup ? Number(form.seats) : 1;
      if (form.admissionGroup && (!Number.isInteger(seatsNum) || seatsNum < 2 || seatsNum > 1000)) {
        showToast('Vé nhóm phải có số người nguyên từ 2 đến 1000.', 'warning');
        return;
      }
      const body = {
        name: form.name.trim(),
        price: Math.round(priceNum),
        seats: seatsNum,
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
            <Field label="Phân loại vé vào cổng">
              <select
                className="form-select"
                value={form.admissionGroup ? 'group' : 'single'}
                onChange={e => {
                  const isGroup = e.target.value === 'group';
                  setForm(p => ({ ...p, admissionGroup: isGroup, seats: isGroup ? Math.max(2, Number(p.seats) > 1 ? Number(p.seats) : 5) : 1 }));
                }}
              >
                <option value="single">Vé cá nhân (1 người / vé)</option>
                <option value="group">Vé nhóm (nhiều người / vé)</option>
              </select>
            </Field>
            {form.admissionGroup && (
              <Field label="Số người trong 1 vé nhóm">
                <input
                  className="form-input"
                  type="number"
                  min={2}
                  max={1000}
                  step={1}
                  required
                  value={form.seats}
                  onChange={e => change('seats', e.target.value === '' ? '' : Number(e.target.value))}
                />
              </Field>
            )}
            <Field label={form.admissionGroup ? `Giá trọn gói 1 vé nhóm (${form.seats || '?'} người) (VND)` : 'Đơn giá mỗi người (VND)'}>
              <input className="form-input" type="number" min="1" max="999999999" step="1" required value={form.price} onChange={e => change('price', e.target.value)} />
            </Field>
            {form.admissionGroup && Number(form.seats) >= 2 && Number(form.price) > 0 && (
              <p className="business-muted" style={{ marginTop: '-0.5rem', marginBottom: '0.75rem' }}>
                Quy đổi: ≈ {money(Math.round(Number(form.price) / Number(form.seats)), 'VND')} / người · Khi khách mua 1 vé nhóm, mã QR sẽ cấp {form.seats} lượt check-in vào cổng.
              </p>
            )}
            <label className="business-check"><input type="checkbox" checked={form.isActive} onChange={e => change('isActive', e.target.checked)} /><span>Mở bán vé này trên ứng dụng</span></label>
          </>
        ) : (
          <>
            <Field label="Loại hình"><input className="form-input" disabled value="Nội dung số (Digital)" /></Field>
            {product ? <><Field label="Giá"><input className="form-input" type="number" min="0.01" max="999999999999" step="0.01" required value={form.price} onChange={e => change('price', e.target.value)} /></Field><Field label="Loại tiền"><input className="form-input" required pattern="[A-Za-z]{3}" maxLength={3} value={form.currency} onChange={e => change('currency', e.target.value)} /></Field><Field label="Số người"><input className="form-input" type="number" required min={1} max={1000} value={form.seats} onChange={e => change('seats', e.target.value)} /></Field><Field label="Thời hạn tính từ ngày tham quan (giờ)"><input className="form-input" type="number" min="1" max={87600} required={form.isActive} value={form.validityHours} onChange={e => change('validityHours', e.target.value)} /></Field><p className="business-muted">{form.isActive ? 'Bắt buộc nhập số giờ khi mở bán công khai.' : 'Để trống thời hạn nếu gói chưa sẵn sàng cho khách mua.'}</p><label className="business-check"><input type="checkbox" checked={form.isActive} onChange={e => change('isActive', e.target.checked)} />Công khai gói dịch vụ</label><h4>Nội dung được cấp quyền</h4>{resources.map(r => <label className="business-check" key={r.id}><input type="checkbox" checked={form.resourceIds.includes(r.id)} onChange={e => change('resourceIds', e.target.checked ? [...form.resourceIds, r.id] : form.resourceIds.filter(id => id !== r.id))} /><span>{r.name}</span></label>)}{!resources.length && <Empty>Tạo nội dung / quyền trước khi tạo gói dịch vụ.</Empty>}</> : <><Field label="Mức truy cập"><select className="form-select" value={form.accessLevel} onChange={e => change('accessLevel', e.target.value)}><option value="free">Miễn phí</option><option value="premium">Trả phí</option></select></Field><Field label="Hiện vật liên quan"><select className="form-select" value={form.artifactId} onChange={e => change('artifactId', e.target.value)}><option value="">Không gắn hiện vật</option>{artifacts.map(a => <option value={a.id} key={a.id}>{a.name}</option>)}</select></Field><Field label="Tham chiếu phạm vi (nếu có)"><input className="form-input" maxLength={200} value={form.scopeReference} onChange={e => change('scopeReference', e.target.value)} /></Field></>}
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
                  <div><strong>Mã đơn hàng:</strong> <span title={id}>#{String(id).split('-')[0].toUpperCase()}</span></div>
                  <div><strong>Người mua:</strong> {o.buyerName}</div>
                  {buyerDetails.email && <div><strong>Email:</strong> {buyerDetails.email}</div>}
                  {buyerDetails.phone && <div><strong>Số điện thoại:</strong> {buyerDetails.phone}</div>}
                  <div><strong>Số người:</strong> {o.seats} người</div>
                  <div><strong>Thời hạn:</strong> {o.validityHours ? `${o.validityHours} giờ` : 'Trong ngày tham quan'}</div>
                  <div><strong>Ngày tham quan:</strong> {o.visitDate ? (isoToViDate(o.visitDate) || o.visitDate) : 'Trong ngày'}</div>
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

const SOURCE_ORDERS_PAGE_SIZE = 10;

function Revenue({ museumId }) {
  const { showToast } = useApp();
  const todayVn = todayVnIso();
  const monthStartVn = `${todayVn.slice(0, 7)}-01`;
  const allTimeStartVn = shiftIsoDate(todayVn, -364);
  const [from, setFrom] = useState(allTimeStartVn);
  const [to, setTo] = useState(todayVn);
  const [range, setRange] = useState({ from: allTimeStartVn, to: todayVn });
  const [selectedCurrency, setSelectedCurrency] = useState(null);
  const [sourcePage, setSourcePage] = useState(1);
  const [exporting, setExporting] = useState(false);

  const { fromUtc, endUtc } = toVnUtcBounds(range.from, range.to);

  const presets = [
    { id: 'all', label: 'Toàn thời gian', from: allTimeStartVn, to: todayVn },
    { id: 'month', label: 'Tháng này', from: monthStartVn, to: todayVn },
    { id: '30d', label: '30 ngày qua', from: shiftIsoDate(todayVn, -29), to: todayVn },
    { id: '7d', label: '7 ngày qua', from: shiftIsoDate(todayVn, -6), to: todayVn },
    { id: 'today', label: 'Hôm nay', from: todayVn, to: todayVn }
  ];

  const applyPreset = preset => {
    setFrom(preset.from);
    setTo(preset.to);
    setRange({ from: preset.from, to: preset.to });
    setSelectedCurrency(null);
    setSourcePage(1);
  };

  const report = useData(
    `revenue:${museumId}:${range.from}:${range.to}`,
    signal => backend(`commerce/museums/${museumId}/revenue?from=${encodeURIComponent(fromUtc)}&to=${encodeURIComponent(endUtc)}`, { signal }),
    []
  );

  const sourceOrders = useData(
    `revenue-orders:${museumId}:${range.from}:${range.to}:${selectedCurrency || 'none'}:${sourcePage}`,
    signal => selectedCurrency
      ? backend(`commerce/museums/${museumId}/revenue/orders?from=${encodeURIComponent(fromUtc)}&to=${encodeURIComponent(endUtc)}&currency=${encodeURIComponent(selectedCurrency)}&page=${sourcePage}&pageSize=${SOURCE_ORDERS_PAGE_SIZE}`, { signal })
      : Promise.resolve(null),
    null
  );

  const handleExport = async () => {
    const errMsg = validateDateRange(from, to);
    if (errMsg) {
      showToast(errMsg, 'warning');
      return;
    }
    const exportBounds = toVnUtcBounds(from, to);
    setExporting(true);
    try {
      await downloadCsvReport(museumId, { reportType: 'revenue', format: 'csv', from: exportBounds.fromUtc, to: exportBounds.endUtc });
      showToast('Đã tạo và tải xuống báo cáo doanh thu CSV.');
    } catch (err) {
      showToast(err.message || 'Không thể xuất báo cáo.', 'warning');
    } finally {
      setExporting(false);
    }
  };

  return (
    <>
      <div className="card" style={{ padding: '16px', marginBottom: '16px' }}>
        <div className="visit-presets" role="group" aria-label="Chọn nhanh khoảng thời gian doanh thu">
          <span className="business-muted" style={{ marginRight: '4px' }}>Xem nhanh:</span>
          {presets.map(p => {
            const active = range.from === p.from && range.to === p.to;
            return (
              <button
                key={p.id}
                type="button"
                className={`visit-preset-btn ${active ? 'is-active' : ''}`}
                aria-pressed={active}
                onClick={() => applyPreset(p)}
              >
                {p.label}
              </button>
            );
          })}
        </div>

        <form className="filter-form-grid" style={{ margin: 0 }} onSubmit={e => {
          e.preventDefault();
          const errMsg = validateDateRange(from, to);
          if (errMsg) {
            showToast(errMsg, 'warning');
            return;
          }
          setRange({ from, to });
          setSelectedCurrency(null);
          setSourcePage(1);
        }}>
          <Field label="Từ ngày (GMT+7)">
            <DateInput
              required
              value={from}
              max={to || undefined}
              onChange={nextFrom => {
                setFrom(nextFrom);
                if (nextFrom && to && nextFrom > to) setTo(nextFrom);
              }}
            />
          </Field>
          <Field label="Đến ngày (GMT+7)">
            <DateInput
              required
              value={to}
              min={from || undefined}
              onChange={nextTo => {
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
      </div>

      <LoadState resource={report}>
        <div className="business-grid">
          {report.data.map(r => {
            const gross = r.grossRevenue ?? r.revenue ?? 0;
            const refunded = r.refundedAmount ?? 0;
            const net = r.netRevenue ?? r.revenue ?? 0;
            return (
              <article className="card business-card" key={r.currency}>
                <h3>Doanh thu thực thu ({r.currency})</h3>
                <p className="business-stat">{money(net, r.currency)}</p>
                <p style={{ margin: '6px 0 12px', fontSize: '0.88rem' }}>
                  Tổng tiền đã thu: <strong>{money(gross, r.currency)}</strong> · Đã hoàn trả: <strong>{money(refunded, r.currency)}</strong>
                </p>
                <button
                  type="button"
                  className="btn btn-secondary btn-sm"
                  onClick={() => {
                    setSourcePage(1);
                    setSelectedCurrency(prev => prev === r.currency ? null : r.currency);
                  }}
                >
                  {selectedCurrency === r.currency ? 'Ẩn danh sách đơn đối soát' : 'Đối soát chi tiết đơn hàng'}
                </button>
              </article>
            );
          })}
        </div>
        {!report.data.length && <Empty>Không có doanh thu trong khoảng thời gian đã chọn.</Empty>}
      </LoadState>

      {selectedCurrency && (() => {
        const totalCount = sourceOrders.data?.totalCount ?? 0;
        const totalPages = Math.max(1, Math.ceil(totalCount / SOURCE_ORDERS_PAGE_SIZE));
        const currentPage = Math.min(sourcePage, totalPages);
        return (
          <div className="card" style={{ marginTop: '16px', padding: '16px' }}>
            <h3 style={{ marginTop: 0 }}>
              Danh sách đơn hàng đối soát ({selectedCurrency})
              {totalCount ? ` · ${totalCount} đơn` : ''}
            </h3>
            <LoadState resource={sourceOrders}>
              {sourceOrders.data?.items?.length ? (
                <>
                  <div className="table-container">
                    <table className="data-table">
                      <thead>
                        <tr>
                          <th>Mã đơn</th>
                          <th>Người mua</th>
                          <th>Dịch vụ</th>
                          <th>Số tiền thu</th>
                          <th>Tiền hoàn trả</th>
                          <th>Thực thu</th>
                          <th>Trạng thái</th>
                          <th>Thời điểm thanh toán (GMT+7)</th>
                        </tr>
                      </thead>
                      <tbody>
                        {sourceOrders.data.items.map(o => {
                          const rowStatusLabel = o.status === 'cancelled'
                            ? (o.refundedAmount > 0 ? 'Đã hoàn / hủy' : 'Đã hủy')
                            : o.status === 'paid'
                              ? (o.refundedAmount > 0 ? 'Đã thanh toán (hoàn một phần)' : 'Đã thanh toán')
                              : (statusLabels[o.status] || o.status);
                          return (
                            <tr key={o.orderId}>
                              <td><code title={o.orderId}>#{String(o.orderId || '').split('-')[0]}</code></td>
                              <td>{o.buyerName}</td>
                              <td>{o.productName}</td>
                              <td>{money(o.amount, o.currency)}</td>
                              <td>{money(o.refundedAmount, o.currency)}</td>
                              <td><strong>{money(o.netAmount, o.currency)}</strong></td>
                              <td>{rowStatusLabel}</td>
                              <td>{o.paidAt ? new Date(o.paidAt).toLocaleString('vi-VN', { timeZone: 'Asia/Ho_Chi_Minh' }) : '—'}</td>
                            </tr>
                          );
                        })}
                      </tbody>
                    </table>
                  </div>
                  {totalPages > 1 && (
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: '8px', marginTop: '12px' }}>
                      <span className="business-muted">
                        Trang {currentPage} / {totalPages} · {totalCount} đơn
                      </span>
                      <div style={{ display: 'flex', gap: '8px' }}>
                        <button
                          type="button"
                          className="btn btn-secondary btn-sm"
                          disabled={currentPage <= 1 || sourceOrders.busy}
                          onClick={() => setSourcePage(p => Math.max(1, p - 1))}
                        >
                          Trang trước
                        </button>
                        <button
                          type="button"
                          className="btn btn-secondary btn-sm"
                          disabled={currentPage >= totalPages || sourceOrders.busy}
                          onClick={() => setSourcePage(p => Math.min(totalPages, p + 1))}
                        >
                          Trang sau
                        </button>
                      </div>
                    </div>
                  )}
                </>
              ) : <Empty>Không có đơn hàng phát sinh doanh thu trong khoảng thời gian này.</Empty>}
            </LoadState>
          </div>
        );
      })()}
    </>
  );
}

function todayVnIso() {
  return new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Asia/Ho_Chi_Minh',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit'
  }).format(new Date());
}

function shiftIsoDate(isoDate, deltaDays) {
  const dt = new Date(`${isoDate}T00:00:00Z`);
  if (Number.isNaN(dt.getTime())) return isoDate;
  dt.setUTCDate(dt.getUTCDate() + deltaDays);
  return dt.toISOString().slice(0, 10);
}

function toVnUtcBounds(fromIsoDate, toIsoDate) {
  const start = new Date(`${fromIsoDate}T00:00:00+07:00`);
  const nextDay = shiftIsoDate(toIsoDate, 1);
  const end = new Date(`${nextDay}T00:00:00+07:00`);
  return {
    fromUtc: Number.isNaN(start.getTime()) ? `${fromIsoDate}T00:00:00Z` : start.toISOString(),
    endUtc: Number.isNaN(end.getTime()) ? toUtcEndIso(toIsoDate) : end.toISOString()
  };
}

function resolveRouteFilter(routeFilter) {
  if (routeFilter === '__standard__') return { visitMode: 'standard', tourId: '' };
  if (routeFilter === '__personalized__') return { visitMode: 'personalized', tourId: '' };
  if (routeFilter) return { visitMode: 'standard', tourId: routeFilter };
  return { visitMode: 'guided', tourId: '' };
}

function VisitReport({ museumId }) {
  const { tours, showToast } = useApp();
  const todayVn = todayVnIso();
  const monthStartVn = `${todayVn.slice(0, 7)}-01`;
  const allTimeStartVn = shiftIsoDate(todayVn, -364);
  const [from, setFrom] = useState(allTimeStartVn);
  const [to, setTo] = useState(todayVn);
  const [routeFilter, setRouteFilter] = useState('');
  const [visitStatus, setVisitStatus] = useState('');
  const [range, setRange] = useState({ from: allTimeStartVn, to: todayVn, routeFilter: '', visitStatus: '' });
  const [exporting, setExporting] = useState(false);

  const museumTours = (tours || []).filter(t => String(t.museumId) === String(museumId));
  const { fromUtc, endUtc } = toVnUtcBounds(range.from, range.to);
  const activeRoute = resolveRouteFilter(range.routeFilter);

  const presets = [
    { id: 'all', label: 'Toàn thời gian', from: allTimeStartVn, to: todayVn },
    { id: 'month', label: 'Tháng này', from: monthStartVn, to: todayVn },
    { id: '30d', label: '30 ngày qua', from: shiftIsoDate(todayVn, -29), to: todayVn },
    { id: '7d', label: '7 ngày qua', from: shiftIsoDate(todayVn, -6), to: todayVn },
    { id: 'today', label: 'Hôm nay', from: todayVn, to: todayVn }
  ];

  const applyPreset = preset => {
    setFrom(preset.from);
    setTo(preset.to);
    setRange({ from: preset.from, to: preset.to, routeFilter, visitStatus });
  };

  const report = useData(
    `visit-report:${museumId}:${range.from}:${range.to}:${activeRoute.visitMode}:${activeRoute.tourId}:${range.visitStatus}`,
    signal => {
      const qs = new URLSearchParams({ from: fromUtc, to: endUtc, visitMode: activeRoute.visitMode });
      if (activeRoute.tourId) qs.set('tourId', activeRoute.tourId);
      if (range.visitStatus) qs.set('status', range.visitStatus);
      return backend(`commerce/museums/${museumId}/visits/report?${qs.toString()}`, { signal });
    }
  );

  const handleExport = async () => {
    const errMsg = validateDateRange(from, to);
    if (errMsg) {
      showToast(errMsg, 'warning');
      return;
    }
    const exportBounds = toVnUtcBounds(from, to);
    const exportRoute = resolveRouteFilter(routeFilter);
    setExporting(true);
    try {
      await downloadCsvReport(museumId, {
        reportType: 'visits',
        format: 'csv',
        from: exportBounds.fromUtc,
        to: exportBounds.endUtc,
        visitMode: exportRoute.visitMode,
        tourId: exportRoute.tourId ? Number(exportRoute.tourId) : null,
        visitStatus: visitStatus || null
      });
      showToast('Đã tạo và tải xuống báo cáo tham quan CSV.');
    } catch (err) {
      showToast(err.message || 'Không thể xuất báo cáo tham quan.', 'warning');
    } finally {
      setExporting(false);
    }
  };

  return (
    <>
      <div className="card" style={{ padding: '16px', marginBottom: '14px' }}>
        <div className="visit-presets" role="group" aria-label="Chọn nhanh khoảng thời gian">
          <span className="business-muted" style={{ marginRight: '4px' }}>Xem nhanh:</span>
          {presets.map(p => {
            const active = range.from === p.from && range.to === p.to;
            return (
              <button
                key={p.id}
                type="button"
                className={`visit-preset-btn ${active ? 'is-active' : ''}`}
                aria-pressed={active}
                onClick={() => applyPreset(p)}
              >
                {p.label}
              </button>
            );
          })}
        </div>

        <form className="filter-form-grid" style={{ margin: 0 }} onSubmit={e => {
          e.preventDefault();
          const errMsg = validateDateRange(from, to);
          if (errMsg) {
            showToast(errMsg, 'warning');
            return;
          }
          setRange({ from, to, routeFilter, visitStatus });
        }}>
          <Field label="Từ ngày (GMT+7)">
            <DateInput
              required
              value={from}
              max={to || undefined}
              onChange={nextFrom => {
                setFrom(nextFrom);
                if (nextFrom && to && nextFrom > to) setTo(nextFrom);
              }}
            />
          </Field>
          <Field label="Đến ngày (GMT+7)">
            <DateInput
              required
              value={to}
              min={from || undefined}
              onChange={nextTo => {
                setTo(nextTo);
                if (nextTo && from && nextTo < from) setFrom(nextTo);
              }}
            />
          </Field>
          <Field label="Tuyến / Lộ trình">
            <select
              className="form-select"
              value={routeFilter}
              onChange={e => {
                const nextRoute = e.target.value;
                setRouteFilter(nextRoute);
                if (!validateDateRange(from, to)) {
                  setRange({ from, to, routeFilter: nextRoute, visitStatus });
                }
              }}
            >
              <option value="">Tất cả tuyến &amp; lộ trình AI</option>
              <option value="__standard__">Tất cả tuyến có sẵn</option>
              <option value="__personalized__">Lộ trình AI cá nhân hóa</option>
              {museumTours.length > 0 && (
                <optgroup label="Từng tuyến có sẵn của bảo tàng">
                  {museumTours.map(t => <option key={t.id} value={String(t.id)}>{t.title}</option>)}
                </optgroup>
              )}
            </select>
          </Field>
          <Field label="Trạng thái hành trình">
            <select
              className="form-select"
              value={visitStatus}
              onChange={e => {
                const nextStatus = e.target.value;
                setVisitStatus(nextStatus);
                if (!validateDateRange(from, to)) {
                  setRange({ from, to, routeFilter, visitStatus: nextStatus });
                }
              }}
            >
              <option value="">Tất cả trạng thái</option>
              <option value="Completed">Đã hoàn thành</option>
              <option value="InProgress">Đang tham quan</option>
              <option value="Abandoned">Đã bỏ dở / hết hạn</option>
            </select>
          </Field>
          <div className="filter-form-actions">
            <button className="btn btn-primary" type="submit">Xem thống kê</button>
            <button className="btn btn-secondary" type="button" disabled={exporting} onClick={handleExport}>
              {exporting ? 'Đang xuất CSV...' : 'Xuất báo cáo CSV'}
            </button>
          </div>
        </form>
      </div>

      <p className="business-muted" style={{ marginBottom: '12px' }}>
        Thống kê các lượt hành trình theo tuyến có sẵn và lộ trình AI bắt đầu trong khoảng ngày đã chọn (GMT+7). Mỗi hiện vật được tính tối đa 1 lần trong mỗi lượt.
      </p>

      <LoadState resource={report}>
        {report.data && (() => {
          const total = report.data.totalVisits || 0;
          const completed = report.data.completedVisits || 0;
          const inProgress = typeof report.data.inProgressVisits === 'number'
            ? report.data.inProgressVisits
            : 0;
          const abandoned = typeof report.data.abandonedVisits === 'number'
            ? report.data.abandonedVisits
            : Math.max(0, total - completed - inProgress);
          const views = report.data.artifactViews || 0;
          const routeBreakdown = Array.isArray(report.data.routeBreakdown) ? report.data.routeBreakdown : [];
          const popular = Array.isArray(report.data.popularArtifacts) ? report.data.popularArtifacts : [];
          const maxArtifactCount = Math.max(1, ...popular.map(a => a.visitCount || 0));

          const kpis = [
            { label: 'Tổng lượt hành trình', value: total },
            { label: 'Đã hoàn thành', value: completed },
            { label: 'Đang tham quan', value: inProgress },
            { label: 'Đã bỏ dở / hết hạn', value: abandoned }
          ];

          return (
            <>
              <div className="visit-kpi-grid">
                {kpis.map(item => (
                  <article className="card visit-kpi-card" key={item.label}>
                    <span className="visit-kpi-label">{item.label}</span>
                    <span className="visit-kpi-value">{item.value}</span>
                  </article>
                ))}
              </div>

              {routeBreakdown.length > 0 && (
                <section className="card visit-panel" style={{ marginBottom: '18px' }}>
                  <div className="visit-panel-head">
                    <h3>Thống kê theo từng tuyến &amp; lộ trình</h3>
                    {range.routeFilter && (
                      <button
                        type="button"
                        className="btn btn-secondary btn-sm"
                        onClick={() => {
                          setRouteFilter('');
                          if (!validateDateRange(from, to)) {
                            setRange({ from, to, routeFilter: '', visitStatus });
                          }
                        }}
                      >
                        Xem tất cả tuyến &amp; lộ trình
                      </button>
                    )}
                  </div>
                  <div className="table-container">
                    <table className="data-table">
                      <thead>
                        <tr>
                          <th>Tuyến / Lộ trình</th>
                          <th style={{ textAlign: 'right' }}>Tổng lượt</th>
                          <th style={{ textAlign: 'right' }}>Đã hoàn thành</th>
                          <th style={{ textAlign: 'right' }}>Đang tham quan</th>
                          <th style={{ textAlign: 'right' }}>Đã bỏ dở / hết hạn</th>
                          <th style={{ textAlign: 'right' }}>Hiện vật đã ghi nhận</th>
                        </tr>
                      </thead>
                      <tbody>
                        {routeBreakdown.map(row => {
                          const targetFilter = row.mode === 'personalized'
                            ? '__personalized__'
                            : row.tourId ? String(row.tourId) : '';
                          const isSelected = Boolean(targetFilter) && range.routeFilter === targetFilter;
                          return (
                            <tr
                              key={row.key}
                              onClick={() => {
                                if (!targetFilter) return;
                                const nextRoute = isSelected ? '' : targetFilter;
                                setRouteFilter(nextRoute);
                                if (!validateDateRange(from, to)) {
                                  setRange({ from, to, routeFilter: nextRoute, visitStatus });
                                }
                              }}
                              style={{
                                cursor: targetFilter ? 'pointer' : 'default',
                                background: isSelected ? 'rgba(109, 48, 50, 0.08)' : undefined,
                                fontWeight: isSelected ? 600 : undefined
                              }}
                            >
                              <td>{row.label}</td>
                              <td style={{ textAlign: 'right', fontWeight: 600 }}>{row.totalVisits}</td>
                              <td style={{ textAlign: 'right' }}>{row.completedVisits}</td>
                              <td style={{ textAlign: 'right' }}>{row.inProgressVisits}</td>
                              <td style={{ textAlign: 'right' }}>{row.abandonedVisits}</td>
                              <td style={{ textAlign: 'right' }}>{row.artifactViews}</td>
                            </tr>
                          );
                        })}
                      </tbody>
                      <tfoot>
                        <tr style={{ fontWeight: 700, borderTop: '2px solid var(--color-paper-border, #e5ddd0)' }}>
                          <td>Tổng cộng</td>
                          <td style={{ textAlign: 'right' }}>{total}</td>
                          <td style={{ textAlign: 'right' }}>{completed}</td>
                          <td style={{ textAlign: 'right' }}>{inProgress}</td>
                          <td style={{ textAlign: 'right' }}>{abandoned}</td>
                          <td style={{ textAlign: 'right' }}>{views}</td>
                        </tr>
                      </tfoot>
                    </table>
                  </div>
                </section>
              )}

              <section className="card visit-panel">
                <div className="visit-panel-head">
                  <h3>Hiện vật được ghi nhận trong hành trình</h3>
                  <span className="business-muted">{popular.length ? `${popular.length} hiện vật` : 'Chưa có dữ liệu'}</span>
                </div>
                {popular.length ? (
                  <div className="visit-rank-list">
                    {popular.map((a, idx) => {
                      const barPct = Math.round(((a.visitCount || 0) / maxArtifactCount) * 100);
                      return (
                        <div className="visit-rank-row" key={a.artifactId}>
                          <span className={`visit-rank-badge ${idx < 3 ? 'is-top' : ''}`}>#{idx + 1}</span>
                          <div style={{ minWidth: 0 }}>
                            <div className="visit-rank-name" title={a.artifactName}>{a.artifactName}</div>
                            <div className="visit-progress-track">
                              <div className="visit-progress-fill" style={{ width: `${Math.max(4, barPct)}%` }} />
                            </div>
                          </div>
                          <div className="visit-rank-count">
                            <strong>{a.visitCount} lượt</strong>
                          </div>
                        </div>
                      );
                    })}
                  </div>
                ) : (
                  <Empty>Chưa có hiện vật nào được ghi nhận trong bộ lọc này.</Empty>
                )}
              </section>
            </>
          );
        })()}
      </LoadState>
    </>
  );
}

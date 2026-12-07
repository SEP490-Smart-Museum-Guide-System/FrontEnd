import React, { useState } from 'react';
import { backend } from '../../services/backend';
import { useApp } from '../../context/AppContext';
import { ErrorNotice, Field, LoadState, Modal, useAction, useData } from '../common/BusinessUI';

export default function VoucherManager() {
  const { museums } = useApp();
  const offers = useData('voucher-offers', signal => backend('vouchers/manage', { signal }), []);
  const [editing, setEditing] = useState(null);
  const isOfferOpen = offer => offer.isActive && (!offer.redeemThrough || new Date(`${offer.redeemThrough}T23:59:59.999+07:00`) >= new Date());

  return (
    <section className="card business-card" style={{ padding: '20px 24px', marginBottom: 20 }}>
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 12, flexWrap: 'wrap', marginBottom: 16 }}>
        <div>
          <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
            <h3 style={{ margin: 0, fontSize: 16, fontWeight: 700, color: '#2C1810' }}>Voucher đổi bằng điểm</h3>
            <span style={{ fontSize: 12, fontWeight: 600, padding: '2px 10px', borderRadius: 999, background: '#F5EDE8', color: '#6F221F' }}>
              {offers.data.length} voucher
            </span>
          </div>
          <p style={{ margin: '4px 0 0', fontSize: 13, color: '#7A6860' }}>
            Quản lý các ưu đãi vé tham quan và dịch vụ số mà khách có thể đổi từ điểm tích lũy.
          </p>
        </div>
        <button className="btn btn-primary" onClick={() => setEditing({ target: 'ticket' })}>+ Tạo voucher</button>
      </div>

      <LoadState resource={offers}>
        {offers.data.length === 0 ? (
          <div style={{ padding: '24px 16px', textAlign: 'center', color: '#7A6860', background: '#FAF7F5', borderRadius: 10, border: '1px dashed #E5D8D0' }}>
            Chưa có voucher nào. Bấm <strong>+ Tạo voucher</strong> để thêm ưu đãi mới.
          </div>
        ) : (
          <div style={{ overflowX: 'auto', border: '1px solid #EDE2DC', borderRadius: 10 }}>
            <table style={{ width: '100%', borderCollapse: 'collapse', fontSize: 13.5 }}>
              <thead>
                <tr style={{ background: '#FAF7F5', borderBottom: '1px solid #EDE2DC', textAlign: 'left', color: '#6B564D' }}>
                  <th style={{ padding: '10px 14px', fontWeight: 600 }}>Tên voucher</th>
                  <th style={{ padding: '10px 14px', fontWeight: 600 }}>Phạm vi</th>
                  <th style={{ padding: '10px 14px', fontWeight: 600 }}>Điểm đổi</th>
                  <th style={{ padding: '10px 14px', fontWeight: 600 }}>Trạng thái</th>
                  <th style={{ padding: '10px 14px', fontWeight: 600, textAlign: 'right' }}>Thao tác</th>
                </tr>
              </thead>
              <tbody>
                {offers.data.map((offer, idx) => {
                  const open = isOfferOpen(offer);
                  return (
                    <tr
                      key={offer.id}
                      style={{
                        borderBottom: idx < offers.data.length - 1 ? '1px solid #F3EAE5' : 'none',
                        background: '#FFFFFF',
                      }}
                    >
                      <td style={{ padding: '12px 14px', fontWeight: 600, color: '#2C1810' }}>{offer.name}</td>
                      <td style={{ padding: '12px 14px', color: '#5C4A42' }}>
                        {offer.target === 'digital' ? 'Dịch vụ của app' : 'Vé bảo tàng'}
                      </td>
                      <td style={{ padding: '12px 14px' }}>
                        <span style={{ fontWeight: 700, color: '#6F221F' }}>{offer.pointsCost}</span>{' '}
                        <span style={{ color: '#7A6860', fontSize: 12.5 }}>điểm</span>
                      </td>
                      <td style={{ padding: '12px 14px' }}>
                        <span
                          style={{
                            display: 'inline-flex',
                            alignItems: 'center',
                            gap: 6,
                            fontSize: 12,
                            fontWeight: 600,
                            padding: '3px 10px',
                            borderRadius: 999,
                            background: open ? '#ECFDF3' : '#F3F4F6',
                            color: open ? '#027A48' : '#4B5563',
                            border: `1px solid ${open ? '#ABEFC6' : '#E5E7EB'}`,
                          }}
                        >
                          <span style={{ width: 6, height: 6, borderRadius: '50%', background: open ? '#12B76A' : '#9CA3AF' }} />
                          {open ? 'Đang mở đổi' : 'Đã đóng đổi'}
                        </span>
                      </td>
                      <td style={{ padding: '12px 14px', textAlign: 'right' }}>
                        <button className="btn btn-secondary" style={{ padding: '5px 12px', fontSize: 12.5 }} onClick={() => setEditing(offer)}>
                          Chỉnh sửa
                        </button>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        )}
      </LoadState>

      {editing && (
        <VoucherForm
          offer={editing}
          museums={museums}
          onClose={() => setEditing(null)}
          onSaved={() => {
            setEditing(null);
            offers.reload();
          }}
        />
      )}
    </section>
  );
}

function VoucherForm({ offer, museums, onClose, onSaved }) {
  const [target, setTarget] = useState(offer.target);
  const [type, setType] = useState(offer.discountType ?? 'percent');
  const action = useAction('Đã lưu voucher.');
  return <Modal title={offer.id ? 'Chỉnh sửa voucher' : 'Tạo voucher'} busy={action.busy} onClose={onClose}>
    <form onSubmit={event => {
      event.preventDefault();
      const data = new FormData(event.currentTarget);
      const body = {
        name: data.get('name').trim(),
        target,
        museumId: target === 'ticket' ? Number(data.get('museumId')) : null,
        discountType: type,
        discountValue: Number(data.get('discountValue')),
        pointsCost: Number(data.get('pointsCost')),
        isActive: data.has('isActive'),
        redeemThrough: data.get('redeemThrough'),
        validDays: Number(data.get('validDays')),
      };
      const path = offer.id ? `vouchers/manage/${offer.id}` : 'vouchers/manage';
      action.run(() => backend(path, { method: offer.id ? 'PUT' : 'POST', body }), onSaved);
    }}>
      <ErrorNotice>{action.error}</ErrorNotice>
      <Field label="Tên voucher"><input name="name" className="form-input" required maxLength={120} defaultValue={offer.name} /></Field>
      <Field label="Khoản phí được giảm"><select className="form-select" value={target} onChange={e => setTarget(e.target.value)}>
        <option value="ticket">Vé bảo tàng</option><option value="digital">Dịch vụ của app</option>
      </select></Field>
      {target === 'ticket' && <Field label="Bảo tàng áp dụng"><select className="form-select" name="museumId" required defaultValue={offer.museumId ?? ''}>
        <option value="">Chọn bảo tàng</option>
        {museums.map(museum => <option key={museum.id} value={museum.id}>{museum.name}</option>)}
      </select></Field>}
      <Field label="Cách giảm"><select className="form-select" value={type} onChange={e => setType(e.target.value)}>
        <option value="percent">Theo phần trăm</option><option value="fixed">Số tiền cố định</option>
      </select></Field>
      <Field label={type === 'percent' ? 'Phần trăm giảm' : 'Số tiền giảm (đồng)'}>
        <input name="discountValue" className="form-input" type="number" min="1" max={type === 'percent' ? 100 : 2147483647} required defaultValue={offer.discountValue} />
      </Field>
      <Field label="Số điểm cần đổi"><input name="pointsCost" className="form-input" type="number" min="1" max="2147483647" required defaultValue={offer.pointsCost} /></Field>
      <Field label="Hạn đổi điểm (hết ngày, giờ Việt Nam)"><input name="redeemThrough" className="form-input" type="date" required defaultValue={offer.redeemThrough ?? ''} /></Field>
      <Field label="Số ngày sử dụng sau khi đổi"><input name="validDays" className="form-input" type="number" min="1" max="3650" required defaultValue={offer.validDays ?? 30} /></Field>
      <label><input name="isActive" type="checkbox" defaultChecked={offer.isActive ?? true} /> Mở đổi voucher</label>
      <button className="btn btn-primary" disabled={action.busy}>Lưu voucher</button>
    </form>
  </Modal>;
}

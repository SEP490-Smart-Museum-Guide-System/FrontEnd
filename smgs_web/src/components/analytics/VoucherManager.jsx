import React, { useState } from 'react';
import { backend } from '../../services/backend';
import { useApp } from '../../context/AppContext';
import { ErrorNotice, Field, LoadState, Modal, useAction, useData } from '../common/BusinessUI';

export default function VoucherManager() {
  const { museums } = useApp();
  const offers = useData('voucher-offers', signal => backend('vouchers/manage', { signal }), []);
  const [editing, setEditing] = useState(null);
  return <section className="card business-card">
    <h3>Voucher đổi bằng điểm</h3>
    <button className="btn btn-primary" onClick={() => setEditing({ target: 'ticket' })}>Tạo voucher</button>
    <LoadState resource={offers}>
      {offers.data.length === 0 && <p>Chưa có voucher.</p>}
      {offers.data.map(offer => <div className="business-toolbar" key={offer.id}>
        <span>{offer.name} · {offer.pointsCost} điểm · {offer.isActive && (!offer.redeemThrough || new Date(`${offer.redeemThrough}T23:59:59.999+07:00`) >= new Date()) ? 'Đang mở đổi' : 'Đã đóng đổi'}</span>
        <button className="btn btn-secondary" onClick={() => setEditing(offer)}>Chỉnh sửa</button>
      </div>)}
    </LoadState>
    {editing && <VoucherForm offer={editing} museums={museums} onClose={() => setEditing(null)}
      onSaved={() => { setEditing(null); offers.reload(); }} />}
  </section>;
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

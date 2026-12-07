import React, { useState } from 'react';
import { backend } from '../../services/backend';
import { useApp } from '../../context/AppContext';
import VoucherManager from './VoucherManager';
import { Field, Modal, PageTitle, LoadState, ErrorNotice, Empty, useData, useAction } from '../common/BusinessUI';
const metrics = { scan_artifacts: 'Số hiện vật đã quét', quiz_correct: 'Số câu trả lời đúng', tours_completed: 'Số tour khác nhau đã hoàn thành' };
const rateLabels = { scanPoints: 'Quét hiện vật mới', correctAnswerPoints: 'Trả lời đúng câu mới', tourPoints: 'Lần đầu hoàn thành tour' };

function RewardSettings() {
  const rates = useData('reward-settings', signal => backend('gamification/settings', { signal }));
  const action = useAction('Đã lưu mức điểm.');
  return (
    <section className="card business-card" style={{ padding: '20px 24px', marginBottom: 20 }}>
      <div style={{ marginBottom: 16 }}>
        <h3 style={{ margin: 0, fontSize: 16, fontWeight: 700, color: '#2C1810' }}>Điểm thưởng khám phá</h3>
        <p style={{ margin: '4px 0 0', fontSize: 13, color: '#7A6860' }}>
          Cấu hình số điểm cộng tự động khi khách tham quan thực hiện các hoạt động tương tác.
        </p>
      </div>
      <LoadState resource={rates}>
        {rates.data && (
          <form
            onSubmit={event => {
              event.preventDefault();
              const values = new FormData(event.currentTarget);
              const body = Object.fromEntries(Object.keys(rateLabels).map(key => [key, Number(values.get(key))]));
              action.run(() => backend('gamification/settings', { method: 'PUT', body }), rates.reload);
            }}
          >
            <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(210px, 1fr))', gap: 16 }}>
              {Object.entries(rateLabels).map(([key, label]) => (
                <div key={key} style={{ background: '#FAF7F5', padding: '12px 14px', borderRadius: 10, border: '1px solid #EDE2DC' }}>
                  <Field label={label}>
                    <input className="form-input" name={key} type="number" min="0" max="10000" required defaultValue={rates.data[key]} />
                  </Field>
                </div>
              ))}
            </div>
            <ErrorNotice>{action.error}</ErrorNotice>
            <div style={{ display: 'flex', justifyContent: 'flex-end', marginTop: 16 }}>
              <button className="btn btn-primary" disabled={action.busy}>Lưu mức điểm</button>
            </div>
          </form>
        )}
      </LoadState>
    </section>
  );
}

export default function BadgeManager() {
  const list = useData('badge-definitions', signal => backend('gamification/badges', { signal }), []);
  const [adding, setAdding] = useState(false);
  return (
    <>
      <PageTitle description="Thiết lập mức điểm thưởng khi tham quan, quản lý voucher đổi điểm và quy tắc trao huy hiệu tự động.">
        Điểm thưởng &amp; Voucher
      </PageTitle>
      <RewardSettings />
      <VoucherManager />
      <section className="card business-card" style={{ padding: '20px 24px' }}>
        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 12, flexWrap: 'wrap', marginBottom: 16 }}>
          <div>
            <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
              <h3 style={{ margin: 0, fontSize: 16, fontWeight: 700, color: '#2C1810' }}>Huy hiệu tự động</h3>
              <span style={{ fontSize: 12, fontWeight: 600, padding: '2px 10px', borderRadius: 999, background: '#F5EDE8', color: '#6F221F' }}>
                {list.data.length} huy hiệu
              </span>
            </div>
            <p style={{ margin: '4px 0 0', fontSize: 13, color: '#7A6860' }}>
              Hệ thống tự động trao huy hiệu khi khách đạt mốc quét hiện vật, trả lời câu hỏi hoặc hoàn thành tour.
            </p>
          </div>
          <div style={{ display: 'flex', gap: 8 }}>
            <button className="btn btn-secondary" onClick={list.reload}>Tải lại</button>
            <button className="btn btn-primary" onClick={() => setAdding(true)}>+ Tạo huy hiệu</button>
          </div>
        </div>
        <LoadState resource={list}>
          <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fill, minmax(240px, 1fr))', gap: 14 }}>
            {list.data.map(b => {
              let rule = {};
              try {
                rule = JSON.parse(b.ruleJson);
              } catch {}
              return (
                <article
                  key={b.id}
                  style={{
                    background: '#FAF7F5',
                    border: '1px solid #EDE2DC',
                    borderRadius: 10,
                    padding: '14px 16px',
                  }}
                >
                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8, marginBottom: 8 }}>
                    <h4 style={{ margin: 0, fontSize: 14.5, fontWeight: 700, color: '#2C1810' }}>{b.name}</h4>
                    <span style={{ fontSize: 11, fontWeight: 600, padding: '2px 8px', borderRadius: 6, background: '#FFFFFF', border: '1px solid #E5D8D0', color: '#6F221F' }}>
                      {b.code}
                    </span>
                  </div>
                  <p style={{ margin: 0, fontSize: 13, color: '#5C4A42' }}>
                    {metrics[rule.metric || rule.Metric]}: <strong>{rule.threshold ?? rule.Threshold}</strong>
                  </p>
                </article>
              );
            })}
          </div>
          {!list.data.length && <Empty>Chưa có huy hiệu.</Empty>}
        </LoadState>
      </section>
      {adding && (
        <BadgeForm
          onClose={() => setAdding(false)}
          onSaved={() => {
            setAdding(false);
            list.reload();
          }}
        />
      )}
    </>
  );
}
function BadgeForm({ onClose, onSaved }) {
  const { museums } = useApp();
  const [form, setForm] = useState({ code: '', name: '', museumId: '', metric: 'scan_artifacts', threshold: 1 }), action = useAction('Đã lưu huy hiệu.');
  const change = e => setForm(p => ({ ...p, [e.target.name]: e.target.value }));
  return <Modal title="Tạo huy hiệu" busy={action.busy} onClose={onClose}><form onSubmit={e => { e.preventDefault(); action.run(() => backend('gamification/badges', { method: 'POST', body: { ...form, code: form.code.trim(), name: form.name.trim(), museumId: form.museumId ? Number(form.museumId) : null, threshold: Number(form.threshold) } }), onSaved); }}><ErrorNotice>{action.error}</ErrorNotice><Field label="Mã huy hiệu"><input className="form-input" name="code" required maxLength={50} value={form.code} onChange={change} /></Field><Field label="Tên huy hiệu"><input className="form-input" name="name" required maxLength={200} value={form.name} onChange={change} /></Field><Field label="Phạm vi"><select className="form-select" name="museumId" value={form.museumId} onChange={change}><option value="">Toàn hệ thống</option>{museums.map(m => <option key={m.id} value={m.id}>{m.name}</option>)}</select></Field><Field label="Điều kiện"><select className="form-select" name="metric" value={form.metric} onChange={change}>{Object.entries(metrics).map(([key, label]) => <option key={key} value={key}>{label}</option>)}</select></Field><Field label="Mốc đạt"><input className="form-input" type="number" name="threshold" required min={1} max={100000} value={form.threshold} onChange={change} /></Field><button className="btn btn-primary" disabled={action.busy}>Tạo huy hiệu</button></form></Modal>;
}

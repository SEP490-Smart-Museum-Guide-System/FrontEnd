import React, { useEffect, useState } from 'react';
import { backend } from '../../services/backend';

const labels = { building: 'Tòa nhà', floor: 'Tầng', gallery: 'Phòng', topic: 'Chủ đề', admission: 'Vé vào cổng', digital: 'Gói dịch vụ' };

function TranslationForm({ row, museumId, onSaved }) {
  const [benefitsVi, setBenefitsVi] = useState(row.description ?? '');
  const [name, setName] = useState(row.nameEn ?? '');
  const [description, setDescription] = useState(row.descriptionEn ?? '');
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState('');
  async function save(event) {
    event.preventDefault();
    if (busy) return;
    setBusy(true);
    setMessage('');
    try {
      await backend(`museums/${museumId}/display-translations/${row.kind}/${row.id}`, {
        method: 'PUT', body: { nameEn: name.trim(), descriptionEn: description.trim(), benefitsVi: row.kind === 'digital' ? benefitsVi.trim() : null },
      });
      onSaved({ ...row, description: row.kind === 'digital' ? benefitsVi.trim() : row.description, nameEn: name.trim(), descriptionEn: description.trim() });
      setMessage('Đã lưu bản dịch.');
    } catch (error) { setMessage(error.message); }
    finally { setBusy(false); }
  }
  return <form onSubmit={save}>
    <label>Tên tiếng Anh<input className="form-input" lang="en" maxLength={300} disabled={busy} value={name} onChange={e => setName(e.target.value)} /></label>
    {row.kind === 'digital' && <label>Quyền lợi tiếng Việt<textarea className="form-input" maxLength={2000} disabled={busy} value={benefitsVi} onChange={e => setBenefitsVi(e.target.value)} /></label>}
    {['topic', 'gallery', 'digital'].includes(row.kind) && <>
      {row.kind !== 'digital' && <p>{row.description}</p>}
      <label>{row.kind === 'digital' ? 'Quyền lợi tiếng Anh' : 'Mô tả tiếng Anh'}<textarea className="form-input" lang="en" maxLength={2000} disabled={busy} value={description} onChange={e => setDescription(e.target.value)} /></label>
    </>}
    <button className="btn btn-primary" disabled={busy}>{busy ? 'Đang lưu…' : 'Lưu bản dịch'}</button>
    <span role="status">{message}</span>
  </form>;
}

export default function DisplayTranslations({ museumId }) {
  const [rows, setRows] = useState([]);
  const [error, setError] = useState('');
  const [selected, setSelected] = useState('');
  useEffect(() => {
    const controller = new AbortController();
    backend(`museums/${museumId}/display-translations`, { signal: controller.signal })
      .then(data => { if (!controller.signal.aborted) setRows(data); })
      .catch(e => { if (!controller.signal.aborted) setError(e.message); });
    return () => controller.abort();
  }, [museumId]);
  const row = rows.find(r => `${r.kind}/${r.id}` === selected);
  return <details className="card"><summary>Bản tiếng Anh của không gian, chủ đề, vé và gói</summary>
    {error && <p role="alert">{error}</p>}
    <label>Nội dung cần dịch<select className="form-select" value={selected} onChange={e => setSelected(e.target.value)}>
      <option value="">Chọn nội dung</option>
      {rows.map(r => <option key={`${r.kind}/${r.id}`} value={`${r.kind}/${r.id}`}>{labels[r.kind]} · {r.name || r.id} (#{r.id})</option>)}
    </select></label>
    {row && <TranslationForm key={selected} row={row} museumId={museumId}
      onSaved={saved => setRows(list => list.map(r => r.kind === saved.kind && r.id === saved.id ? saved : r))} />}
  </details>;
}

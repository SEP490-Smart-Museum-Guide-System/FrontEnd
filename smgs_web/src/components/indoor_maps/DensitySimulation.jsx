import React, { useEffect, useState } from 'react';
import { indoorApi } from '../../services/indoorMapApi';

const scenarios = {
  busy: 'Phòng đích đang đông',
  forecast: 'Sắp đông do khách đang đến',
  allBusy: 'Tất cả phòng đều đông',
};

export default function DensitySimulation({ path, galleries, data, setData }) {
  const active = data.simulation;
  const [email, setEmail] = useState(active?.settings.email ?? '');
  const [scenario, setScenario] = useState(active?.settings.scenario ?? 'busy');
  const [room, setRoom] = useState(active?.settings.galleryId ?? galleries[0]?.id);
  const [count, setCount] = useState(active?.settings.count ?? '');
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState('');
  const high = data.rooms.find(r => r.galleryId === room)?.limits.high;
  const forecast = scenario === 'forecast';
  const preset = forecast ? Math.max(high - 2, data.rooms.find(r => r.galleryId === room)?.limits.medium) : Math.min(2147483647, Math.ceil(high * 1.6));
  const valid = high && Number.isInteger(Number(count || preset)) &&
    (forecast ? Number(count || preset) > 0 && Number(count || preset) < high
      : Number(count || preset) >= high && Number(count || preset) <= 2147483647);
  const remaining = active && Math.max(0, Math.ceil((Date.parse(active.expires) - Date.parse(active.now)) / 1000));

  useEffect(() => {
    if (!active || busy) return;
    const controller = new AbortController();
    const interval = setInterval(async () => {
      try {
        const result = await indoorApi(path, { signal: controller.signal });
        if (!controller.signal.aborted) setData(result);
      } catch (error) {
        if (!controller.signal.aborted) setMessage(error.message);
      }
    }, 10000);
    return () => { controller.abort(); clearInterval(interval); };
  }, [active, busy, path, setData]);

  async function change(enable) {
    setBusy(true);
    setMessage('');
    try {
      await indoorApi(path + '/simulation', enable ? {
        method: 'PUT', body: { email: email.trim(), galleryId: room, scenario, count: Number(count || preset) },
      } : { method: 'DELETE' });
      setData(await indoorApi(path));
      setMessage(enable ? '' : 'Đã tắt giả lập. Visitor sẽ nhận mật độ thật ở lần tải tiếp theo.');
    } catch (error) { setMessage(error.message); }
    finally { setBusy(false); }
  }

  return <details className="indoor-box" open={!!active}>
    <summary style={{ cursor: 'pointer', fontWeight: 600 }}>Giả lập mật độ khách{active && ' · Đang bật'}</summary>
    <p>Chỉ Visitor có email bên dưới thấy dữ liệu giả lập tại bảo tàng này. Mỗi lần bật kéo dài 10 phút.</p>
    <fieldset disabled={busy}>
      <div className="indoor-row">
        <label>Email Visitor<input type="email" placeholder="visitor@example.com" value={email} onChange={e => setEmail(e.target.value)} /></label>
        <label>Phòng đích<select value={room ?? ''} onChange={e => { setRoom(Number(e.target.value)); setCount(''); }}>
          {galleries.map(g => <option key={g.id} value={g.id}>{g.name} · Tầng {g.levelNo}</option>)}
        </select></label>
      </div>
      <div className="indoor-row">
        <label>Kịch bản<select value={scenario} onChange={e => { setScenario(e.target.value); setCount(''); }}>
          {Object.entries(scenarios).map(([id, title]) => <option key={id} value={id}>{title}</option>)}
        </select></label>
        <label>Số khách ở phòng đích<input type="number" min={forecast ? 1 : high} max={forecast ? high - 1 : 2147483647}
          placeholder={high ? String(preset) : ''} value={count} onChange={e => setCount(e.target.value)} /></label>
      </div>
      {high ? <p>Ngưỡng đông từ {high} người. {valid
        ? (forecast ? 'Thêm ' + (high - Number(count || preset)) + ' khách đang đến. ' : '') +
          (scenario === 'allBusy' ? 'Các phòng khác bớt đông sau 1 phút. ' : '') + 'Phòng đích bớt đông sau 2 phút.'
        : forecast ? 'Nhập số nguyên từ 1 đến ' + (high - 1) + '.' : 'Nhập số nguyên từ ' + high + ' trở lên.'}</p>
        : <p>Chưa có phòng để giả lập.</p>}
      {active && <>
        <strong>{scenarios[active.settings.scenario]} · {active.settings.email} · Còn {Math.floor(remaining / 60)} phút {remaining % 60} giây</strong>
        <ul>{active.rooms.map(r => <li key={r.galleryId}>
          {galleries.find(g => g.id === r.galleryId)?.name ?? r.galleryId} · {r.count} khách · {({low:'Ít',medium:'Vừa',high:'Đông'})[r.level]}
          {r.incoming > 0 && ' · ' + r.incoming + ' đang đến'}
        </li>)}</ul>
      </>}
      <div className="indoor-row">
        <button type="button" disabled={!valid || !email.trim()} onClick={() => change(true)}>{active ? 'Thay phiên hiện tại' : 'Bật giả lập'}</button>
        {active && <button type="button" onClick={() => change(false)}>Tắt giả lập</button>}
      </div>
    </fieldset>
    <div role="status">{message}</div>
  </details>;
}

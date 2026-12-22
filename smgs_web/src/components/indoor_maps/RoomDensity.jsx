import React, { useEffect, useState } from 'react';
import { indoorApi } from '../../services/indoorMapApi';

import DensitySimulation from './DensitySimulation';

export default function RoomDensity({ museumId, galleries, simulation }) {
  const path = `museums/${museumId}/density`;
  const [data, setData] = useState(null);
  const [room, setRoom] = useState('');
  const [message, setMessage] = useState('');
  const [busy, setBusy] = useState(false);
  const [limits, setLimits] = useState(null);

  function select(id, result) {
    setRoom(id);
    setLimits(result.rooms.find(r => r.galleryId === Number(id))?.limits ?? result.defaults);
  }

  useEffect(() => {
    const controller = new AbortController();
    indoorApi(path, { signal: controller.signal }).then(result => {
      setData(result);
      select('', result);
    }).catch(e => { if (!controller.signal.aborted) setMessage(e.message); });
    return () => controller.abort();
  }, [path]);

  async function save(reset) {
    setBusy(true);
    setMessage('');
    try {
      await indoorApi(path + '/limits' + (room ? '/' + room : ''), reset
        ? { method: 'DELETE' } : { method: 'PUT', body: { medium, high } });
      const result = await indoorApi(path);
      setData(result);
      select(room, result);
      setMessage('Đã cập nhật ngưỡng mật độ.');
    } catch (error) { setMessage(error.message); }
    finally { setBusy(false); }
  }

  const medium = Number(limits?.medium);
  const high = Number(limits?.high);
  const valid = Number.isInteger(medium) && medium > 0 && Number.isInteger(high) && high > medium && high <= 2147483647;
  const custom = data?.rooms.find(r => r.galleryId === Number(room))?.custom;
  return <>
    <div hidden={!simulation}>{data && <DensitySimulation path={path} galleries={galleries} data={data} setData={setData} />}</div>
    <section className="map-operation" hidden={simulation}>
    <h2>Mật độ khách theo phòng</h2>
    {data && <fieldset disabled={busy}>
      <div className="indoor-row">
        <label>Áp dụng cho<select value={room} onChange={e => { select(e.target.value, data); setMessage(''); }}>
          <option value="">Mặc định toàn bảo tàng</option>
          {galleries.map(g => <option key={g.id} value={g.id}>{g.name} · {g.buildingName} · Tầng {g.levelNo}</option>)}
        </select></label>
        {['medium','high'].map(key => <label key={key}>{key === 'medium' ? 'Vừa từ (người)' : 'Đông từ (người)'}
          <input type="number" min="1" step="1" value={limits[key]} onChange={e => setLimits({...limits,[key]:e.target.value})} />
        </label>)}
      </div>
      <p>{valid ? `Ít dưới ${medium} · Vừa từ ${medium} đến ${high-1} · Đông từ ${high} người` : 'Nhập số nguyên dương, ngưỡng đông lớn hơn ngưỡng vừa.'}</p>
      <div className="indoor-row">
        <button type="button" disabled={!valid} onClick={() => save(false)}>{room ? 'Lưu riêng cho phòng' : 'Lưu mặc định'}</button>
        {custom && <button type="button" onClick={() => save(true)}>Dùng lại mặc định</button>}
        <small>{room ? (custom ? 'Đang dùng ngưỡng riêng' : 'Đang dùng mặc định') : 'Các phòng đã đặt ngưỡng riêng sẽ giữ cấu hình riêng.'}</small>
      </div>
      <p>Ước tính trong 10 phút gần nhất</p>
      <ul className="density-list">{data.rooms.map(r => <li key={r.galleryId}><span>{galleries.find(g => g.id === r.galleryId)?.name ?? r.galleryId}{r.custom && ' · Ngưỡng riêng'}</span><strong>{r.count} người</strong><span data-level={r.level}>{({none:'Chưa có tín hiệu',low:'Ít',medium:'Vừa',high:'Đông'})[r.level]}</span></li>)}</ul>
      <button type="button" onClick={() => indoorApi(path).then(setData).catch(e => setMessage(e.message))}>Cập nhật số người</button>
    </fieldset>}
  </section>
    <div role="status">{message}</div>
  </>;
}

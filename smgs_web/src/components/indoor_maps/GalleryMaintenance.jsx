import React, { useEffect, useState } from 'react';
import { indoorApi } from '../../services/indoorMapApi';

const minute = 60000;
const displayTime = value => new Date(value).toLocaleString('vi-VN', {
  timeZone: 'Asia/Ho_Chi_Minh', hour: '2-digit', minute: '2-digit',
  day: '2-digit', month: '2-digit', year: 'numeric',
});
const inputTime = ms => new Date(ms + 7 * 60 * minute).toISOString().slice(0, 16);

export default function GalleryMaintenance({ museumId, galleries }) {
  const path = 'museums/' + museumId + '/gallery-maintenance';
  const [status, setStatus] = useState(null);
  const [roomId, setRoomId] = useState('');
  const [mode, setMode] = useState('routine');
  const [reason, setReason] = useState('');
  const [estimate, setEstimate] = useState('');
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState('');
  const room = galleries.find(g => g.id === Number(roomId));
  const closure = status?.closures.find(c => c.galleryId === room?.id);
  const emergency = mode === 'emergency';
  const expectedEnd = estimate ? estimate + ':00+07:00' : null;
  const [now, setNow] = useState(Date.now);
  const previous = Date.parse(closure?.expectedEnd) || 0;
  const earliest = Math.max(now, previous);
  const invalid = !!estimate && !(Date.parse(expectedEnd) > earliest);
  const remaining = Math.ceil((previous - now) / minute);

  useEffect(() => {
    if (busy) return;
    const controller = new AbortController();
    async function refresh() {
      try {
        const next = await indoorApi(path, { signal: controller.signal });
        if (!controller.signal.aborted) {
          setStatus(next);
          setNow(Date.now());
        }
      } catch (error) {
        if (!controller.signal.aborted) setMessage(error.message);
      }
    }
    refresh();
    const timer = setInterval(refresh, 30000);
    return () => { controller.abort(); clearInterval(timer); };
  }, [path, busy]);

  function select(id) {
    setRoomId(id);
    setEstimate('');
    setReason('');
    setMessage('');
    setMode('routine');
  }

  async function extend() {
    setBusy(true);
    setMessage('');
    try {
      const next = await indoorApi(path + '/' + room.id + '/expected-end', {
        method: 'PUT', body: { startedAt: closure.startedAt, expectedEnd },
      });
      setStatus(next);
      setEstimate('');
      setMessage('Đã cập nhật thời gian dự kiến trên bản đồ.');
    } catch (error) { setMessage(error.message); }
    finally { setBusy(false); }
  }

  const timeField = <div>
    <label>{closure ? 'Dự kiến hoàn thành mới' : 'Dự kiến hoàn thành (không bắt buộc)'} · Giờ Việt Nam
      <input type="datetime-local" value={estimate} min={inputTime(earliest + minute)}
        onChange={event => setEstimate(event.target.value)} />
    </label>
    {invalid && <p role="alert">{closure ? 'Chọn mốc mới sau thời điểm hiện tại và muộn hơn dự kiến cũ.' : 'Chọn thời gian trong tương lai.'}</p>}
  </div>;

  async function change() {
    const action = closure ? 'Xác nhận đã hoàn tất bảo trì và mở lại'
      : emergency ? 'Đóng khẩn cấp' : 'Bắt đầu bảo trì';
    const note = closure ? 'Hiện vật đang bảo trì riêng vẫn tạm ngưng trưng bày.'
      : 'Tất cả hiện vật trong phòng sẽ ngừng đón khách. Hệ thống sẽ dừng chỉ đường vào phòng.';
    if (!window.confirm(action + ' phòng ' + room.name + '?\n' + note)) return;
    setBusy(true);
    setMessage('');
    try {
      const next = await indoorApi(path + '/' + room.id, closure ? { method: 'DELETE' }
        : { method: 'POST', body: { mode, reason: reason.trim(), confirmed: true, expectedEnd } });
      setStatus(next);
      setEstimate('');
      setReason('');
      setMode('routine');
      setMessage(closure ? 'Đã mở lại phòng ' + room.name + '.' : 'Đã đóng phòng ' + room.name + '.');
    } catch (error) { setMessage(error.message); }
    finally { setBusy(false); }
  }

  return <section className="map-operation">
    <h2>Bảo trì phòng trưng bày
      {!!status?.closures.length && ' · ' + status.closures.length + ' phòng đang đóng'}
    </h2>
    {status && <fieldset disabled={busy}>
      <p>Giờ đón khách · {status.openingHours || 'Chưa thiết lập'} · Giờ Việt Nam</p>
      <label>Phòng trưng bày
        <select value={roomId} onChange={e => select(e.target.value)}>
          <option value="">Chọn phòng</option>
          {galleries.map(g => <option key={g.id} value={g.id}>{g.name} · {g.buildingName} · Tầng {g.levelNo}
            {status.closures.some(c => c.galleryId === g.id) && ' · Đang bảo trì'}
          </option>)}
        </select>
      </label>
      {room && (closure ? <>
        <p><strong>{closure.emergency ? 'Đóng khẩn cấp' : 'Đang bảo trì'}</strong> từ {new Date(closure.startedAt).toLocaleString('vi-VN', { timeZone: 'Asia/Ho_Chi_Minh' })}</p>
        <p>{closure.reason}</p>
        <p><strong>{previous ? 'Dự kiến hoàn thành lúc ' + displayTime(previous) : 'Chưa có thời gian hoàn thành dự kiến'}</strong></p>
        {!!previous && remaining <= 30 && <p role="status" style={{color:'#8a391e'}}>
          {remaining > 0 ? 'Còn ' + remaining + ' phút đến giờ dự kiến.' : 'Đã đến hoặc quá giờ dự kiến.'} Phòng vẫn đóng cho đến khi bạn xác nhận mở lại.
        </p>}
        {timeField}
        <div className="indoor-row">
          {[30, 60].map(minutes => <button type="button" key={minutes}
            onClick={() => setEstimate(inputTime(Math.max(earliest, Date.parse(expectedEnd) || 0) + minutes * minute))}>
            +{minutes} phút
          </button>)}
          <button type="button" disabled={!estimate || invalid} onClick={extend}>
            {previous ? 'Xác nhận gia hạn' : 'Lưu giờ dự kiến'}
          </button>
        </div>
        <button type="button" className="map-primary" onClick={change}>Mở lại và thông báo cho khách</button>
      </> : <>
        <div className="indoor-row">
          <button type="button" aria-pressed={!emergency} onClick={() => setMode('routine')}>Bảo trì ngoài giờ</button>
          <button type="button" aria-pressed={emergency} onClick={() => setMode('emergency')}>Đóng khẩn cấp</button>
        </div>
        <p>{emergency ? 'Đóng phòng ngay cả trong giờ đón khách. Hãy hướng dẫn khách rời khu vực và kiểm tra thực tế trước khi thi công.'
          : status.openNow == null ? 'Chưa xác định được giờ hoạt động. Hãy cập nhật giờ đón khách trước khi bảo trì thường.'
          : status.openNow ? 'Bảo tàng đang đón khách. Chỉ bắt đầu bảo trì thường sau giờ đóng cửa.'
          : 'Phòng sẽ tiếp tục đóng qua giờ đón khách cho đến khi bạn xác nhận mở lại.'}</p>
        <label>Lý do đóng phòng<input maxLength={300} value={reason} placeholder="Nhập lý do để nhân viên theo dõi" onChange={e => setReason(e.target.value)} /></label>
        {timeField}
        <button type="button" className="map-primary" onClick={change}
          disabled={invalid || !reason.trim() || (!emergency && status.openNow !== false)}>
          {emergency ? 'Đóng phòng khẩn cấp' : 'Bắt đầu bảo trì'}
        </button>
      </>)}
    </fieldset>}
    <div role="status">{message}</div>
  </section>;
}

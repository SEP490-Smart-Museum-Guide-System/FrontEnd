import { ChevronDown, ExternalLink, Landmark, Map as MapIcon } from 'lucide-react';
import { mapLabel } from './mapLabel.js';
import StructureManager from './StructureManager';
import { uploadMedia } from '../../services/mediaApi';
import React, { useEffect, useRef, useState } from 'react';
import { useApp } from '../../context/AppContext';
import { confirmAppDialog } from '../common/appDialogs';
import { indoorApi } from '../../services/indoorMapApi';
import MapCanvas from './MapCanvas';
import RoomDensity from './RoomDensity';
import { validOutline, placementIssue } from './roomZones';
import { hasOverlappingEdge, markerTypes, nodeTypes, removeObject } from './indoorGraph';
import './indoorMaps.css';

const tools = { marker: 'Thêm điểm đánh dấu', node: 'Thêm điểm dẫn đường', connect: 'Nối điểm', stair: 'Thêm cầu thang', elevator: 'Thêm thang máy', pan: 'Kéo sơ đồ' };

export default function IndoorMapManager() {
  const { currentRole, registerNavigationGuard } = useApp();
  const useMapLayout = ['administrator', 'museumStaff'].includes(currentRole);
  const [museums, setMuseums] = useState([]);
  const [museumId, setMuseumId] = useState('');
  const [structure, setStructure] = useState(null);
  const [maps, setMaps] = useState([]);
  const [map, setMap] = useState(null);
  const [links, setLinks] = useState({ artifacts: [], galleries: [] });
  const [imageUrl, setImageUrl] = useState('');
  const [uploadProgress, setUploadProgress] = useState(null);
  const [busy, setBusy] = useState(true);
  const [message, setMessage] = useState('');
  const [error, setError] = useState('');
  const [dirty, setDirty] = useState(false);
  const [tool, setTool] = useState('');
  const [selected, setSelected] = useState(null);
  const [connectFrom, setConnectFrom] = useState(null);
  const [route, setRoute] = useState(null);
  const [from, setFrom] = useState('');
  const [to, setTo] = useState('');
  const [previewTarget, setPreviewTarget] = useState(null);
  const [accessible, setAccessible] = useState(false);
  const [floorId, setFloorId] = useState('');
  const [buildingId, setBuildingId] = useState('');
  const [buildingName, setBuildingName] = useState('');
  const [floorName, setFloorName] = useState('');
  const [level, setLevel] = useState('0');
  const [mode, setMode] = useState('new');
  const alive = useRef(true);
  const [outline, setOutline] = useState(null);
  const zones = map?.roomZones || [];
  const previewZones = outline && validOutline(outline.points)
    ? [...zones.filter(z => z.galleryId !== outline.galleryId), outline] : zones;
  const issues = (map?.markers || []).flatMap(pin => {
    const artifact = links.artifacts.find(a => a.id === pin.artifactId);
    const issue = placementIssue(pin, artifact, previewZones, map.floorId, links.galleries);
    return issue ? [{ ...issue, id: pin.id }] : [];
  });
  const unsaved = dirty || !!outline;

  useEffect(() => {
    alive.current = true;
    const controller = new AbortController();
    indoorApi('me/museums', { signal: controller.signal }).then(items => {
      setMuseums(items); if (items.length) setMuseumId(String(items[0].id));
    }).catch(e => { if (e.name !== 'AbortError') setError(e.message); }).finally(() => { if (!controller.signal.aborted) setBusy(false); });
    return () => { alive.current = false; controller.abort(); };
  }, []);

  useEffect(() => {
    if (!museumId) return;
    const controller = new AbortController();
    Promise.all([
      indoorApi(`museums/${museumId}/indoor-structure`, { signal: controller.signal }),
      indoorApi(`museums/${museumId}/indoor-maps`, { signal: controller.signal }),
    ]).then(([s, list]) => { setStructure(s); setMaps(list); }).catch(e => {
      if (e.name !== 'AbortError') setError(e.message);
    }).finally(() => { if (!controller.signal.aborted) setBusy(false); });
    return () => controller.abort();
  }, [museumId]);

  useEffect(() => {
    if (!map?.imageKey) return;
    const controller = new AbortController(); let url;
    indoorApi(`indoor-maps/${map.id}/image?key=${encodeURIComponent(map.imageKey)}`, { blob: true, signal: controller.signal }).then(blob => {
      if (controller.signal.aborted) return;
      url = URL.createObjectURL(blob); setImageUrl(url);
    }).catch(e => { if (e.name !== 'AbortError') setError(e.message); });
    return () => { controller.abort(); if (url) URL.revokeObjectURL(url); };
  }, [map?.id, map?.imageKey]);

  useEffect(() => {
    const guard = async () => !busy && (!unsaved || await confirmAppDialog('Bạn có thay đổi chưa lưu. Rời trang và bỏ các thay đổi này?', { title: 'Bỏ thay đổi chưa lưu?', destructive: true, confirmText: 'Rời trang' }));
    const unregister = registerNavigationGuard(guard);
    return () => { unregister(); };
  }, [unsaved, busy, registerNavigationGuard]);

  async function run(action) {
    if (busy) return;
    setBusy(true); setError(''); setMessage('');
    try { await action(); } catch (e) { if (alive.current) setError(e.message); }
    finally { if (alive.current) setBusy(false); }
  }
  async function discard() {
    if (unsaved && !await confirmAppDialog('Bỏ các thay đổi chưa lưu để tiếp tục?', { title: 'Bỏ thay đổi chưa lưu?', destructive: true, confirmText: 'Tiếp tục' })) return false;
    setOutline(null); return true;
  }
  async function refreshMaps() { setMaps(await indoorApi(`museums/${museumId}/indoor-maps`)); }
  async function open(id) {
    const [document, options] = await Promise.all([indoorApi(`indoor-maps/${id}/draft`), indoorApi(`indoor-maps/${id}/links`)]);
    setImageUrl(''); setMap(document); setLinks(options); setDirty(false); setSelected(null); setRoute(null); setConnectFrom(null); setTool(''); setFrom(''); setTo(''); setPreviewTarget(null);
  }
  function change(update) { setMap(prev => typeof update === 'function' ? update(prev) : update); setDirty(true); setRoute(null); }
  function update(kind, id, patch) { change(prev => ({ ...prev, [kind]: prev[kind].map(item => item.id === id ? { ...item, ...patch } : item) })); }
  async function save() {
    const result = await indoorApi(`indoor-maps/${map.id}/draft`, { method: 'PUT', body: { revision: map.revision, nameEn: map.nameEn, roomZones: zones, nodes: map.nodes.map(n => ({ ...n, connectorCode: n.connectorCode?.trim() || null })), markers: map.markers, edges: map.edges } });
    setMap(result); setDirty(false); return result;
  }
  function select(kind, id, connect = true) {
    if (connect && tool === 'connect' && kind === 'nodes') {
      if (!connectFrom) { setConnectFrom(id); setSelected({ kind, id }); setMessage('Chọn điểm dẫn đường thứ hai.'); }
      else if (id === connectFrom) setError('Không thể nối một điểm với chính nó.');
      else if (hasOverlappingEdge(map.edges, connectFrom, id)) setError('Hai điểm đã có đoạn nối.');
      else {
        const edge = { id: crypto.randomUUID(), fromNodeId: connectFrom, toNodeId: id, bidirectional: true, isAccessible: true };
        change(prev => ({ ...prev, edges: [...prev.edges, edge] })); setConnectFrom(null); setSelected({ kind: 'edges', id: edge.id }); setMessage('Đã nối hai điểm.');
      }
    } else setSelected({ kind, id });
  }
  function editRoom(galleryId) {
    const existing = zones.find(z => z.galleryId === galleryId);
    let next = 1;
    while (zones.some(z => z.roomNumber === next)) next++;
    setOutline({ galleryId, points: [], ...existing, roomNumber: existing?.roomNumber ?? next });
    setTool('zone'); setConnectFrom(null); setSelected(null); setError('');
  }
  async function deleteRoom(zone) {
    const name = links.galleries.find(g => g.id === zone.galleryId)?.name || '';
    if (!await confirmAppDialog(`Xóa đường bao phòng ${name} khỏi bản nháp?`, { title: 'Xóa đường bao', destructive: true, confirmText: 'Xóa' })) return;
    change(prev => ({ ...prev, roomZones: prev.roomZones.filter(z => z.galleryId !== zone.galleryId) }));
    setOutline(null); setTool(''); setError('');
  }
  function place(point) {
    if (tool === 'zone') {
      if (outline && outline.points.length < 128) setOutline(prev => ({ ...prev, points: [...prev.points, point] }));
      return;
    }
    const id = crypto.randomUUID();
    if (tool === 'node' || tool === 'stair' || tool === 'elevator') {
      const type = tool === 'node' ? 'corridor' : tool;
      change(prev => ({ ...prev, nodes: [...prev.nodes, { id, ...point, type, label: `${nodeTypes[type]} ${prev.nodes.length + 1}` }] }));
      setSelected({ kind: 'nodes', id });
    } else if (tool === 'marker') {
      change(prev => ({ ...prev, markers: [...prev.markers, { id, ...point, type: 'artifact', label: `Hiện vật ${prev.markers.length + 1}`, isActive: true, isDestination: true }] }));
      setSelected({ kind: 'markers', id });
    }
    setTool('');
  }
  async function remove() {
    if (!selected) return;
    const prompt = selected.kind === 'nodes' ? 'Xóa điểm này và các đoạn nối liên quan? Các điểm đánh dấu liên kết sẽ cần chọn lại điểm dẫn đường.' : 'Xóa đối tượng đang chọn?';
    if (!await confirmAppDialog(prompt, { title: 'Xác nhận xóa đối tượng', destructive: true, confirmText: 'Xóa đối tượng' })) return;
    change(prev => removeObject(prev, selected.kind, selected.id)); setSelected(null); setConnectFrom(null);
  }
  async function upload(file) {
    if (!file) return;
    if (!/\.(png|jpe?g|webp)$/i.test(file.name) || file.size > 10 * 1024 * 1024) throw new Error('Hãy chọn ảnh PNG/JPG/WebP không quá 10 MB.');
    if (dirty) throw new Error('Hãy lưu bản nháp trước khi thay ảnh.');
    const bitmap = await createImageBitmap(file);
    const differs = map.imageWidth > 0 && Math.abs(bitmap.width / bitmap.height - map.imageWidth / map.imageHeight) > 0.001;
    bitmap.close();
    if (differs && !await confirmAppDialog('Ảnh mới có tỷ lệ khác. Các điểm đã đặt có thể lệch vị trí. Bạn có muốn thay ảnh?', { title: 'Xác nhận thay ảnh sơ đồ', destructive: true, confirmText: 'Thay ảnh' })) return;
    const form = new FormData(); form.append('file', file); form.append('revision', map.revision); form.append('confirm', String(differs));
    let uploaded;
    setUploadProgress(0);
    try { uploaded = await uploadMedia(`indoor-maps/${map.id}/image`, form, setUploadProgress); }
    finally { setUploadProgress(null); }
    setImageUrl(''); setMap(uploaded); setRoute(null); setMessage('Đã lưu ảnh sơ đồ.');
  }
  async function downloadQr() {
    const checkpoint = item.type === 'entrance' || item.type === 'gallery';
    const blob = await indoorApi(checkpoint ? `museums/${map.museumId}/presence/checkpoints/${map.id}/${selected.id}/qr` : `indoor-maps/${map.id}/qr/${selected.id}`, { blob: true });
    const url = URL.createObjectURL(blob); const a = window.document.createElement('a'); a.href = url; a.download = checkpoint ? `qr-vi-tri-${selected.id}.png` : `qr-hien-vat-${item.artifactId}.png`; a.click(); setTimeout(() => URL.revokeObjectURL(url), 1000);
    setMessage(checkpoint ? 'Đã tải QR vị trí. Đặt mã tại đúng cổng/phòng tương ứng.' : 'Đã tải QR hiện vật.');
  }
  const item = selected && map?.[selected.kind].find(object => object.id === selected.id);
  const options = items => items.map(option => <option key={option.id} value={option.id}>{option.name || option.label}</option>);

  return <section className="indoor-page" onKeyDown={e => { if (e.key === 'Escape' && !outline) { setTool(''); setConnectFrom(null); } }}>
    {useMapLayout ? <header className="map-admin-heading">
      <div><small>NỘI DUNG & TRẢI NGHIỆM</small><h1>Bản đồ trong bảo tàng</h1>
        <p>Quản lý sơ đồ, điểm thông tin và đường đi trong phạm vi bảo tàng được phân công.</p></div>
      <a className="btn btn-secondary" href={map ? `/visitor-map?map=${map.id}&preview=draft` : '/visitor-map'} target="_blank" rel="noreferrer"><ExternalLink size={16} /> Xem thử phía khách</a>
    </header> : <><h1>Bản đồ trong bảo tàng</h1>
    <a href={map ? `/visitor-map?map=${map.id}&preview=draft` : '/visitor-map'} target="_blank" rel="noreferrer">Xem thử phía khách {map ? '(bản nháp đã lưu)' : '(bản đồ mẫu)'} ↗</a>
    <p>Quản lý sơ đồ, điểm thông tin và đường đi trong phạm vi bảo tàng được phân công.</p></>}
    {error && <div className="indoor-error" role="alert">{error}</div>}
    {message && <div className="indoor-message" role="status">{message}</div>}
    {busy && <p role="status">Đang xử lý…</p>}
    {uploadProgress !== null && <progress value={uploadProgress} max="100" aria-label="Tiến trình tải sơ đồ" />}
    {!busy && !museums.length && <p>Bạn chưa được phân công quản lý bảo tàng. Liên hệ quản trị viên để được cấp quyền.</p>}
    <fieldset disabled={busy}>
      <label className={useMapLayout ? 'map-museum-picker' : undefined}>{useMapLayout ? <>
        <Landmark size={14} aria-hidden="true" />
        <span>{museums.find(museum => String(museum.id) === String(museumId))?.name || 'Chọn bảo tàng'}</span>
        <ChevronDown size={12} aria-hidden="true" />
      </> : 'Bảo tàng'}<select aria-label="Bảo tàng" value={museumId} onChange={async e => { if (await discard()) { setDirty(false); setStructure(null); setMap(null); setMaps([]); setFloorId(''); setBuildingId(''); setMode('new'); setError(''); setBusy(!!e.target.value); setMuseumId(e.target.value); } }}><option value="">Chọn bảo tàng</option>{options(museums)}</select></label>

      {structure && !structure.floors.length && <p>Vào Cấu trúc bảo tàng để thêm tòa nhà và tầng trước khi tạo sơ đồ.</p>}
      {structure && currentRole === 'administrator' && <RoomDensity key={museumId} museumId={museumId} galleries={structure.galleries ?? []} />}
      {structure && <div className="indoor-box indoor-management">
        <h2>Quản lý sơ đồ bảo tàng</h2>
        <div className="indoor-row" role="tablist" aria-label="Quản lý sơ đồ bảo tàng">{[['existing', 'Sơ đồ hiện có'], ['new', 'Tạo sơ đồ mới']].map(([value, label]) => <button type="button" role="tab" id={`map-tab-${value}`} aria-controls="map-management-panel" aria-selected={mode === value} key={value} onClick={async () => { if (mode !== value && await discard()) setMode(value); }}>{label}</button>)}</div>
        <div role="tabpanel" id="map-management-panel" aria-labelledby={`map-tab-${mode}`}>
          {mode === 'existing' ? <>
            <label>Chọn sơ đồ cần chỉnh sửa<select value={map?.id ?? ''} onChange={e => {
              const id = e.currentTarget.value;
              run(async () => { if (await discard()) await open(id); });
            }}><option value="" disabled>Chọn sơ đồ</option>{maps.map(m => {
              const floor = structure.floors.find(f => f.id === m.floorId);
              const building = structure.buildings.find(b => b.id === floor?.buildingId);
              return <option key={m.id} value={m.id}>{mapLabel(m, floor, building)}</option>;
            })}</select></label>
          </> : <>
            <div className="indoor-row">
              <label>Chọn tòa nhà<select value={buildingId} onChange={e => { setBuildingId(e.target.value); setFloorId(''); }}><option value="">Chọn tòa nhà</option>{options(structure.buildings)}</select></label>
              <label>Chọn tầng<select value={floorId} disabled={!buildingId} onChange={e => setFloorId(e.target.value)}><option value="">Chọn tầng</option>{options(structure.floors.filter(f => String(f.buildingId) === buildingId))}</select></label>
            </div>
            {useMapLayout && !floorId && <div className="map-start-panel">
              <span><MapIcon size={22} /></span>
              <strong>Chọn tòa nhà và tầng để bắt đầu</strong>
              <small>Sơ đồ mới sẽ được tạo cho tầng bạn chọn.</small>
            </div>}
            {maps.some(m => String(m.floorId) === floorId) && <p role="status">Phạm vi này đã có sơ đồ. Chọn tab Sơ đồ hiện có để chỉnh sửa.</p>}
            <button type="button" disabled={!floorId || maps.some(m => String(m.floorId) === floorId)} onClick={async () => { if (await discard()) run(async () => {
              const floor = structure.floors.find(f => String(f.id) === floorId);
              const id = await indoorApi(`museums/${museumId}/indoor-maps`, { method: 'POST', body: { floorId: Number(floorId), name: `Sơ đồ ${floor.name || 'Tầng ' + floor.levelNo}`.slice(0, 200) } });
              await refreshMaps(); await open(id); setMode('existing');
            }); }}>Tạo sơ đồ mới</button>
          </>}
        </div>
      </div>}
      {map && <>
        <label>Tên sơ đồ tiếng Anh<input lang="en" maxLength={200} value={map.nameEn ?? ''} onChange={e => change({ ...map, nameEn: e.target.value })} /></label>
        <div className="indoor-row"><h2>{map.name}</h2><span>{map.publishedAt ? 'Có bản đã xuất bản' : 'Bản nháp'} · Phiên bản {map.revision}{dirty ? ' · Chưa lưu' : ''}</span></div>
        <div className="indoor-row indoor-box">
          <label>Ảnh sơ đồ (PNG/JPG/WebP, tối đa 10 MB)<input type="file" accept=".png,.jpg,.jpeg,.webp" disabled={unsaved || busy} onChange={e => { const file = e.target.files[0]; e.target.value = ''; run(() => upload(file)); }} /></label>
          <button type="button" disabled={!!outline} onClick={() => run(async () => { await save(); setMessage('Đã lưu bản nháp.'); })}>Lưu bản nháp</button>
          <button type="button" onClick={async () => { if (await discard()) run(() => open(map.id)); }}>Tải lại</button>
          <button type="button" disabled={unsaved || !map.imageKey || issues.some(i => i.blocked)} onClick={() => run(async () => {
            if (!await confirmAppDialog('Xuất bản cấu hình đã lưu để khách tham quan sử dụng?', { title: 'Xác nhận xuất bản sơ đồ', confirmText: 'Xuất bản' })) return;
            const result = await indoorApi(`indoor-maps/${map.id}/publish`, { method: 'POST', body: { revision: map.revision } }); setMap(result); await refreshMaps(); setMessage(`Đã xuất bản. ${result.warnings.join(' ')}`);
          })}>Xuất bản</button>
          <button type="button" disabled={dirty || !map.publishedAt} onClick={() => run(async () => {
            if (!await confirmAppDialog('Ngừng cung cấp sơ đồ đã xuất bản cho khách?', { title: 'Ngừng xuất bản sơ đồ?', destructive: true, confirmText: 'Ngừng xuất bản' })) return;
            setMap(await indoorApi(`indoor-maps/${map.id}/unpublish`, { method: 'POST', body: { revision: map.revision } })); await refreshMaps(); setMessage('Đã ngừng xuất bản.');
          })}>Ngừng xuất bản</button>
        </div>
        <p className="indoor-hint">Bản nháp không thay đổi bản đang phục vụ khách. Lưu trước khi xuất bản hoặc thử đường đi.</p>
        {!map.imageKey ? <p>Tải ảnh mặt bằng để bắt đầu đặt điểm.</p> : <>
          {map.markers.some(marker => marker.type === 'qr') && <p role="alert" className="indoor-error">Sơ đồ có điểm QR riêng từ phiên bản cũ. Hãy chọn từng điểm này, đổi loại sang hiện vật và liên kết hiện vật tương ứng, hoặc chọn loại điểm khác trước khi lưu/xuất bản.</p>}
          <div className="indoor-row" role="toolbar" aria-label="Công cụ chỉnh sửa sơ đồ">{Object.entries(tools).map(([key, label]) => <button key={key} type="button" disabled={!!outline} aria-pressed={tool === key} onClick={() => { setTool(tool === key ? '' : key); setConnectFrom(null); setMessage(tool !== key && key === 'connect' ? 'Nhấn lần lượt hai điểm để nối; giữ và kéo để di chuyển điểm. Nhấn Esc để thoát.' : ''); }}>{label}</button>)}<button type="button" disabled={!selected} onClick={remove}>Xóa đối tượng</button></div>
          <div className="indoor-box">
            <label>Khoanh vùng phòng
              <select value={outline?.galleryId || ''} disabled={!!outline} onChange={e => {
                const galleryId = Number(e.target.value);
                if (!galleryId) return;
                editRoom(galleryId);
              }}>
                <option value="">Chọn phòng để vẽ hoặc chỉnh đường bao</option>
                {links.galleries.map(g => <option key={g.id} value={g.id}>{g.name}{zones.some(z => z.galleryId === g.id) ? ' · Đã khoanh vùng' : ''}</option>)}
              </select>
            </label>
            {!outline && zones.length > 0 && <ul className="room-outline-list" aria-label="Phòng đã khoanh vùng">
              {zones.map(z => <li key={z.galleryId}>
                <strong>{z.roomNumber ?? '–'}</strong>
                <span>{links.galleries.find(g => g.id === z.galleryId)?.name || z.galleryName}</span>
                <button type="button" onClick={() => editRoom(z.galleryId)}>Chỉnh sửa</button>
                <button type="button" onClick={() => deleteRoom(z)}>Xóa vùng</button>
              </li>)}
            </ul>}
            {outline && <>
              <label>Số phòng<input type="number" min="1" max="9999" value={outline.roomNumber ?? ''}
                onChange={e => setOutline({ ...outline, roomNumber: e.target.value === '' ? null : Number(e.target.value) })} /></label>
              <p>Nhấp lần lượt các góc theo mép phòng, hoặc kéo góc để chỉnh. Đã chọn {outline.points.length} góc.</p>
              <div className="indoor-row">
                <button type="button" disabled={!outline.points.length} onClick={() => setOutline({ ...outline, points: outline.points.slice(0, -1) })}>Bỏ góc cuối</button>
                <button type="button" disabled={outline.points.length < 3} onClick={() => {
                  if (!Number.isInteger(outline.roomNumber) || outline.roomNumber < 1 || outline.roomNumber > 9999 ||
                      zones.some(z => z.galleryId !== outline.galleryId && z.roomNumber === outline.roomNumber)) {
                    setError('Chọn số phòng từ 1 đến 9999 chưa dùng trên sơ đồ này.'); return;
                  }
                  if (!validOutline(outline.points)) { setError('Đường bao có cạnh trùng hoặc tự cắt. Hãy chỉnh lại các góc.'); return; }
                  change({ ...map, roomZones: previewZones }); setOutline(null); setTool(''); setError('');
                }}>Hoàn tất đường bao</button>
                <button type="button" onClick={() => { setOutline(null); setTool(''); setError(''); }}>Hủy chỉnh vùng</button>
                {zones.some(z => z.galleryId === outline.galleryId) && <button type="button" onClick={() => deleteRoom(outline)}>Xóa đường bao</button>}
              </div>
            </>}
            {!links.galleries.length && <p>Hãy thêm phòng cho mặt bằng này trong Cấu trúc bảo tàng.</p>}
          </div>
          {issues.length > 0 && <div className="indoor-box" aria-live="polite">
            {issues.some(i => i.blocked) && <strong>Cần sửa vị trí hiện vật trước khi xuất bản.</strong>}
            <ul>{issues.map(i => <li key={i.id}><button type="button" onClick={() => select('markers', i.id)}>{i.text}</button></li>)}</ul>
          </div>}
          <div className="indoor-editor">
            <MapCanvas outline={outline} galleries={links.galleries} issues={issues} onVertexMove={(index, point) => setOutline(prev => ({ ...prev, points: prev.points.map((p, i) => i === index ? point : p) }))} key={map.id} document={map} imageUrl={imageUrl} tool={tool} selected={selected} onSelect={select} onPlace={place} onMove={update} route={route} disabled={busy} />
            <aside className="indoor-properties"><h3>Thuộc tính</h3>
              <label>Đối tượng<select value={selected ? `${selected.kind}:${selected.id}` : ''} onChange={e => { if (!e.target.value) setSelected(null); else { const [kind, id] = e.target.value.split(':'); select(kind, id); } }}><option value="">Chọn đối tượng</option>
                {['nodes', 'markers', 'edges'].map(kind => <optgroup key={kind} label={{ nodes: 'Điểm dẫn đường', markers: 'Điểm đánh dấu', edges: 'Đoạn đường' }[kind]}>{map[kind].map((o, i) => <option key={o.id} value={`${kind}:${o.id}`}>{o.label || `Đoạn đường ${i + 1}`}</option>)}</optgroup>)}
              </select></label>
              <p>{map.floorId ? `Tầng: ${structure?.floors.find(f => f.id === map.floorId)?.name || map.name}` : 'Mặt bằng chung của bảo tàng'}</p>
              {item && selected.kind !== 'edges' && <>
                <label>Tên tiếng Anh<input lang="en" maxLength={200} value={item.labelEn ?? ''} onChange={e => update(selected.kind, item.id, { labelEn: e.target.value })} /></label>
                <label>Tên<input maxLength={200} value={item.label} onChange={e => update(selected.kind, item.id, { label: e.target.value })} /></label>
                <label>Loại<select value={item.type} onChange={e => update(selected.kind, item.id, { type: e.target.value, ...(selected.kind === 'markers' ? { artifactId: null, galleryId: null } : { connectorCode: null }) })}>{item.type === 'qr' && <option value="qr">{selected.kind === 'nodes' ? 'Điểm dẫn đường cũ' : 'QR riêng cũ — hãy đổi loại'}</option>}{Object.entries(selected.kind === 'nodes' ? nodeTypes : markerTypes).map(([key, label]) => <option key={key} value={key}>{label}</option>)}</select></label>
                {map.floorId && selected.kind === 'nodes' && ['stair', 'elevator'].includes(item.type) && <>
                  <label>Mã kết nối giữa các tầng<input maxLength={64} value={item.connectorCode ?? ''} onChange={e => update('nodes', item.id, { connectorCode: e.target.value || null })} /></label>
                  <p>Nhập cùng mã cho các điểm thuộc cùng cầu thang hoặc thang máy trong tòa nhà. Lưu và xuất bản sơ đồ ở mỗi tầng.</p>
                </>}
                {['x', 'y'].map(axis => <label key={axis}>Tọa độ {axis.toUpperCase()} (0–1)<input type="number" min="0" max="1" step="0.001" value={Number(item[axis].toFixed(4))} onChange={e => { const n = Number(e.target.value); if (Number.isFinite(n) && n >= 0 && n <= 1) update(selected.kind, item.id, { [axis]: n }); }} /></label>)}
              </>}
              {item && selected.kind === 'markers' && <>
                {item.type === 'artifact' && <label>Hiện vật<select value={item.artifactId || ''} onChange={e => { const artifact = links.artifacts.find(a => a.id === Number(e.target.value)); update('markers', item.id, { artifactId: artifact?.id || null, ...(artifact ? { label: artifact.name } : {}) }); }}><option value="">Chọn hiện vật</option>{options(links.artifacts)}</select></label>}
                {item.type === 'gallery' && <label>Phòng trưng bày<select value={item.galleryId || ''} onChange={e => update('markers', item.id, { galleryId: Number(e.target.value) || null })}><option value="">Chọn phòng</option>{options(links.galleries)}</select></label>}
                <label>Điểm dẫn đường liên kết<select value={item.nodeId || ''} onChange={e => update('markers', item.id, { nodeId: e.target.value || null })}><option value="">Chưa liên kết</option>{options(map.nodes)}</select></label>
                <label className="indoor-check"><input type="checkbox" checked={item.isDestination} onChange={e => update('markers', item.id, { isDestination: e.target.checked })} />Là điểm đến có thể dẫn đường</label>
                <label className="indoor-check"><input type="checkbox" checked={item.isActive} onChange={e => update('markers', item.id, { isActive: e.target.checked })} />Đang hoạt động</label>
                {item.type === 'artifact' && <>
                  <p className="indoor-hint">Dùng mã QR có sẵn của hiện vật để xem thông tin và xác định vị trí trên sơ đồ. Chọn điểm dẫn đường liên kết để xác định vị trí xuất phát sau khi quét. Các loại điểm khác không có QR.</p>
                  <button type="button" disabled={dirty || !item.isActive || !item.artifactId} onClick={() => run(downloadQr)}>Tải QR hiện vật</button>
                </>}
                {['entrance', 'gallery'].includes(item.type) && <>
                  <p className="indoor-hint">QR xác nhận đã đến hoặc đang ở phòng này. Liên kết điểm dẫn đường, xuất bản sơ đồ rồi tải QR để đặt tại cổng/phòng. Cần in lại sau khi xuất bản phiên bản mới.</p>
                  <button type="button" disabled={dirty || !item.isActive || !item.nodeId || !map.publishedAt} onClick={() => run(downloadQr)}>Tải QR vị trí</button>
                </>}
              </>}
              {item && selected.kind === 'edges' && <>
                <p>Từ: {map.nodes.find(n => n.id === item.fromNodeId)?.label}<br />Đến: {map.nodes.find(n => n.id === item.toNodeId)?.label}</p>
                <button type="button" onClick={() => update('edges', item.id, { fromNodeId: item.toNodeId, toNodeId: item.fromNodeId })}>Đảo hướng</button>
                <label className="indoor-check"><input type="checkbox" checked={item.bidirectional} onChange={e => update('edges', item.id, { bidirectional: e.target.checked })} />Đi được hai chiều</label>
                <label className="indoor-check"><input type="checkbox" checked={item.isAccessible} onChange={e => update('edges', item.id, { isAccessible: e.target.checked })} />Phù hợp xe lăn</label>
              </>}
              <p className="indoor-hint">Có thể chỉnh tọa độ bằng ô số. Để thêm điểm bằng bàn phím, chọn công cụ rồi dùng nút dưới đây.</p>
              <button type="button" disabled={!tool || ['pan', 'connect'].includes(tool)} onClick={() => place({ x: 0.5, y: 0.5 })}>Thêm điểm ở giữa sơ đồ</button>
            </aside>
          </div>
          <form className="indoor-row indoor-box" onSubmit={e => { e.preventDefault(); run(async () => {
            setRoute(null);
            const result = await indoorApi(`indoor-maps/${map.id}/preview-route`, {
              method: 'POST', body: { revision: map.revision, fromNodeId: from, toNodeId: to,
                accessibleOnly: accessible, targetMapId: previewTarget?.id, targetRevision: previewTarget?.revision },
            });
            setRoute(result.segments ? { ...result.segments[0], segments: result.segments } : result);
            setMessage('Đã hiển thị tuyến đường.');
          }); }}>
            <label>Điểm bắt đầu<select required value={from} onChange={e => { setFrom(e.target.value); setRoute(null); }}><option value="">Chọn điểm</option>{options(map.nodes)}</select></label>
            {map.floorId && <label>Sơ đồ đích<select value={previewTarget?.id ?? ''} onChange={e => {
              const id = e.target.value;
              run(async () => {
                setTo(''); setRoute(null);
                setPreviewTarget(id ? await indoorApi(`indoor-maps/${id}/draft`) : null);
              });
            }}><option value="">Sơ đồ đang mở</option>{options(maps.filter(other => other.id !== map.id && other.floorId &&
              structure?.floors.find(f => f.id === other.floorId)?.buildingId === structure?.floors.find(f => f.id === map.floorId)?.buildingId))}</select></label>}
            <label>Điểm kết thúc<select required value={to} onChange={e => { setTo(e.target.value); setRoute(null); }}><option value="">Chọn điểm</option>{options((previewTarget ?? map).nodes)}</select></label>
            <label className="indoor-check"><input type="checkbox" checked={accessible} onChange={e => { setAccessible(e.target.checked); setRoute(null); }} />Chỉ đường phù hợp xe lăn</label>
            <button disabled={dirty || !from || !to}>Xem thử đường đi</button>
          </form>
          {route?.segments && <ol aria-label="Các đoạn đường theo tầng">
            {route.segments.map((segment, index) => <li key={index}>{segment.mapName}
              {segment.connectorLabel ? ` · Qua ${segment.connectorLabel}` : ' · Đến đích'}
            </li>)}
          </ol>}
        </>}
      </>}
    </fieldset>
  </section>;
}

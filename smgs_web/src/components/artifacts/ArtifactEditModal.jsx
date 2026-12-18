import React, { useEffect, useState, useRef } from 'react';
import { createPortal } from 'react-dom';
import { useApp } from '../../context/AppContext';
import { allPages, backend } from '../../services/backend';
import { uploadReferenceImageApi } from '../../services/visionApi';
import { uploadBatch } from '../../services/uploadBatch';
import { uploadMedia, validateMediaFile } from '../../services/mediaApi';
import { UploadCloud, X, AlertCircle } from 'lucide-react';

export default function ArtifactEditModal({ artifact, onClose, onSave }) {
  const { artifacts, currentMuseum, museums, currentRole, showToast, loadArtifacts } = useApp();
  const [form, setForm] = useState({
    id: artifact?.id, name: artifact?.name || '', code: artifact?.code || '',
    museumId: artifact?.museumId ?? currentMuseum?.id ?? '', galleryId: artifact?.galleryId ?? '',
    qrCode: artifact?.qrCode || '', accessLevel: artifact?.accessLevel || 'free', topicIds: [],
  });
  const [galleries, setGalleries] = useState([]);
  const [topics, setTopics] = useState(null);
  const [topicError, setTopicError] = useState('');
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);
  const [uploadStatus, setUploadStatus] = useState('');
  const [selectedFiles, setSelectedFiles] = useState([]);
  const [audio, setAudio] = useState(null);
  const [audioLanguage, setAudioLanguage] = useState('vi');
  const [filePreviews, setFilePreviews] = useState([]);
  const fileInputRef = useRef(null);
  const saveLock = useRef(false);
  const savedId = useRef(artifact?.id);

  useEffect(() => {
    const controller = new AbortController();
    setGalleries([]); setError('');
    if (form.museumId) backend(`museums/${form.museumId}/galleries`, { signal: controller.signal })
      .then(rows => { if (!controller.signal.aborted) setGalleries(rows); })
      .catch(e => { if (!controller.signal.aborted) setError(e.message); });
    return () => controller.abort();
  }, [form.museumId]);

  useEffect(() => {
    if (!form.museumId) return;
    const controller = new AbortController();
    Promise.all([
      allPages(`museums/${form.museumId}/topics?isActive=true`, { signal: controller.signal }),
      artifact?.id ? backend(`artifacts/${artifact.id}/topics`, { signal: controller.signal }).catch(() => []) : Promise.resolve([])
    ])
      .then(([rows, assigned]) => {
        if (controller.signal.aborted) return;
        const assignedIds = Array.isArray(assigned) ? assigned.map(t => t.id) : [];
        const mergedTopics = Array.isArray(rows) ? [...rows] : [];
        if (Array.isArray(assigned)) {
          assigned.forEach(t => {
            if (!mergedTopics.some(r => r.id === t.id)) mergedTopics.push(t);
          });
        }
        setTopics(mergedTopics);
        if (artifact?.id) {
          setForm(prev => ({ ...prev, topicIds: assignedIds }));
        }
      })
      .catch(e => { if (!controller.signal.aborted) setTopicError(e.message); });
    return () => controller.abort();
  }, [artifact?.id, form.museumId]);

  useEffect(() => {
    const previews = selectedFiles.map(file => ({
      file,
      url: URL.createObjectURL(file),
      name: file.name,
      size: (file.size / 1024).toFixed(1) + ' KB'
    }));
    setFilePreviews(previews);

    return () => {
      previews.forEach(p => URL.revokeObjectURL(p.url));
    };
  }, [selectedFiles]);

  const change = (key, value) => setForm(prev => ({ ...prev, [key]: value }));
  const close = () => { if (!busy) onClose(); };
  const normalizeArtifactName = value => String(value || '').trim().normalize('NFC').toLowerCase();
  const normalizedName = normalizeArtifactName(form.name);
  const currentArtifactId = form.id || '';
  const duplicateArtifact = normalizedName && form.museumId
    ? (artifacts || []).find(a =>
      String(a.museumId) === String(form.museumId)
      && String(a.id) !== String(currentArtifactId)
      && normalizeArtifactName(a.name) === normalizedName
    )
    : null;

  function addImages(newFiles) {
    if (!newFiles.length) return;

    const validFiles = [];
    let fileError = '';
    for (const f of newFiles) {
      try {
        validateMediaFile(f, false, 15);
        validFiles.push(f);
      } catch (err) {
        fileError = err.message;
      }
    }

    if (fileError) {
      setError(fileError);
    } else {
      setError('');
    }

    if (validFiles.length > 0) {
      setSelectedFiles(prev => [...prev, ...validFiles]);
    }
  }

  function handleRemoveFile(index) {
    setSelectedFiles(prev => prev.filter((_, i) => i !== index));
  }

  async function save(event) {
    event.preventDefault();
    if (saveLock.current) return;
    if (duplicateArtifact) {
      setError(`Tên hiện vật "${form.name.trim()}" đã tồn tại trong bảo tàng này${duplicateArtifact.code ? ` (Mã: ${duplicateArtifact.code})` : ''}. Vui lòng dùng tên khác hoặc chỉnh sửa hiện vật hiện có.`);
      return;
    }
    saveLock.current = true; setBusy(true); setError(''); setUploadStatus('');
    try {
      const result = await onSave({ ...form, id: savedId.current });
      if (!result?.success) { setError(result?.error || 'Chưa lưu được hiện vật.'); return; }
      const targetId = result.data?.id || savedId.current;
      if (!targetId) throw new Error('Máy chủ chưa trả mã hiện vật. Không thể tải ảnh.');
      if (!savedId.current) {
        setForm(previous => ({
          ...previous, id: targetId, code: result.data.code || '', qrCode: result.data.qrCode || '',
        }));
        savedId.current = targetId;
      } else if (Array.isArray(form.topicIds) && topics !== null) {
        await backend(`artifacts/${targetId}/topics`, {
          method: 'PUT',
          body: { topicIds: form.topicIds }
        });
      }
      const files = audio ? [...selectedFiles, audio] : selectedFiles;
      const batch = await uploadBatch(files, {
        upload: async (file, progress) => {
          const data = new FormData(); data.append('file', file);
          data.append('mediaType', file === audio ? 'audio' : 'image');
          if (file === audio) data.append('languageCode', audioLanguage);
          data.append('title', file.name.replace(/\.[^/.]+$/, ''));
          return uploadMedia(`artifacts/${targetId}/media`, data, progress);
        },
        onProgress: ({ file, index, total, progress }) => setUploadStatus(`Tệp ${index + 1}/${total}: ${file.name} · ${progress === 100 ? 'đang lưu…' : `${progress}%`}`),
      });
      setSelectedFiles(batch.failed.map(item => item.file).filter(file => file !== audio));
      if (audio && batch.saved.some(item => item.file === audio)) setAudio(null);
      const photos = batch.saved.filter(item => item.file !== audio);
      let indexed = 0;
      for (const { file } of photos.slice(0, 20)) {
        setUploadStatus(`Đang đồng bộ ảnh với Vision: ${file.name}`);
        try {
          await uploadReferenceImageApi({ artifactId: targetId, file });
          indexed++;
        } catch {
          break;
        }
      }
      if (indexed < Math.min(photos.length, 20)) {
        showToast('Ảnh đã lưu. Có thể thử đồng bộ lại trong mục Mã QR & Vision.', 'warning');
      }
      loadArtifacts();
      if (batch.failed.length) {
        const message = `Đã lưu hiện vật và tải thành công ${batch.saved.length}/${files.length} tệp. Bấm Lưu hiện vật để thử lại các tệp còn thiếu.`;
        setError(message + ' ' + batch.failed.map(item => `${item.file.name}: ${item.message}`).join(' '));
        showToast(message, 'warning');
      } else {
        showToast(`Đã lưu hiện vật${batch.saved.length ? ` và ${batch.saved.length} tệp đính kèm` : ''}.`);
        onClose();
      }
    } catch (err) {
      setError(err.message || 'Không thể lưu hiện vật.');
      showToast(err.message || 'Không thể lưu hiện vật.', 'error');
    } finally {
      saveLock.current = false; setBusy(false); setUploadStatus('');
    }
  }

  const creating = !artifact?.id;
  return createPortal(<div className="modal-overlay" onClick={close}>
    <div role="dialog" aria-modal="true" aria-labelledby="artifact-editor-title" className={creating ? 'modal-dialog admin-form-dialog artifact-create' : 'modal-dialog'} style={{ maxWidth: creating ? 720 : 640, width: '95vw', maxHeight: '92vh', display: 'flex', flexDirection: 'column' }} onClick={e => e.stopPropagation()}>
      <div className="modal-header">
        <h3 id="artifact-editor-title">{artifact?.id ? 'Chỉnh sửa hiện vật' : 'Thêm hiện vật'}</h3>
        <button type="button" disabled={busy} aria-label="Đóng" onClick={close}>{creating ? '×' : 'Đóng'}</button>
      </div>
      <form onSubmit={save} style={{ display: 'flex', flexDirection: 'column', overflow: 'hidden', flex: 1 }}>
        <div className="modal-body" style={{ display: 'grid', gap: 16, overflowY: 'auto', paddingRight: creating ? undefined : 6 }}>
          <label className="form-group">
            <span>Tên hiện vật {creating && <span aria-hidden="true">*</span>}</span>
            <input className="form-input" aria-label="Tên hiện vật" placeholder={creating ? 'Ví dụ: Khối tiền đồng thế kỷ 18' : undefined} required maxLength={200} value={form.name} onChange={e => change('name', e.target.value)} />
            {duplicateArtifact && (
              <small role="alert" style={{ color: '#b91c1c', display: 'flex', alignItems: 'center', gap: 6, marginTop: 4, fontSize: '0.82rem' }}>
                <AlertCircle style={{ width: 14, height: 14, flexShrink: 0 }} />
                Tên hiện vật &ldquo;{form.name.trim()}&rdquo; đã tồn tại trong bảo tàng này{duplicateArtifact.code ? ` (Mã: ${duplicateArtifact.code})` : ''}.
              </small>
            )}
          </label>
          {artifact?.id && (
            <label className="form-group">
              Mã hiện vật
              <input className="form-input" maxLength={100} value={form.code} onChange={e => change('code', e.target.value)} />
            </label>
          )}
          <div className={creating ? 'admin-form-pair' : undefined} style={creating ? undefined : { display: 'contents' }}>
          <label className="form-group">
            Bảo tàng
            <select className="form-select" required disabled={busy || !!form.id || currentRole !== 'administrator'} value={form.museumId} onChange={e => {
              setTopics(null);
              setTopicError('');
              setForm(prev => ({ ...prev, museumId: e.target.value, galleryId: '', topicIds: [] }));
            }}>
              <option value="">Chọn bảo tàng</option>
              {museums.map(m => <option key={m.id} value={m.id}>{m.name}</option>)}
            </select>
          </label>

          <label className="form-group">
            Phòng trưng bày
            <select className="form-select" disabled={!!error && galleries.length === 0} value={form.galleryId} onChange={e => change('galleryId', e.target.value)}>
              <option value="">Chưa phân phòng</option>
              {form.galleryId && !galleries.some(g => String(g.id) === String(form.galleryId)) && <option value={form.galleryId}>{artifact?.galleryName || `Phòng #${form.galleryId}`}</option>}
              {galleries.map(g => <option key={g.id} value={g.id}>{g.name}</option>)}
            </select>
          </label>

          </div>
          {error && <p role="alert" style={{ color: '#b91c1c', display: 'flex', alignItems: 'center', gap: 6, fontSize: '0.85rem' }}><AlertCircle style={{ width: 16, height: 16, flexShrink: 0 }} />{error}</p>}
          <fieldset className="form-group" disabled={busy}>
            <legend>Chủ đề (có thể chọn nhiều)</legend>
            {!form.museumId && <p>Chọn bảo tàng để xem danh sách chủ đề.</p>}
            {topicError && <p role="alert">Không thể tải chủ đề. {topicError}</p>}
            {form.museumId && !topics && !topicError && <p role="status">Đang tải chủ đề…</p>}
            {topics?.length === 0 && <p>Bảo tàng chưa có chủ đề đang hoạt động.</p>}
            {topics?.length > 0 && (
              <div className="artifact-topic-chips" style={{ display: 'flex', flexWrap: 'wrap', gap: 8, maxHeight: 160, overflowY: 'auto' }}>
                {topics.map(topic => (
                  <label key={topic.id} style={{ display: 'flex', alignItems: 'center', gap: 8, cursor: 'pointer' }}>
                    <input type="checkbox" checked={form.topicIds.includes(topic.id)} onChange={e => {
                      const checked = e.target.checked;
                      setForm(prev => ({
                        ...prev,
                        topicIds: checked ? [...prev.topicIds, topic.id] : prev.topicIds.filter(id => id !== topic.id),
                      }));
                    }} />
                    {topic.name}
                  </label>
                ))}
              </div>
            )}
          </fieldset>

          {/* Khu vực chọn hình ảnh hiện vật (Hỗ trợ tải nhiều ảnh) */}
          <div className="form-group">
            <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 6 }}>
              <span style={{ fontWeight: 600, fontSize: '0.9rem', color: 'var(--color-ink, #2c2520)' }}>
                Hình ảnh hiện vật (Có thể chọn nhiều ảnh)
              </span>
              {selectedFiles.length > 0 && (
                <span style={{ fontSize: '0.8rem', fontWeight: 600, color: '#92400e', background: '#fef3c7', padding: '2px 8px', borderRadius: 12 }}>
                  Đã chọn {selectedFiles.length} ảnh
                </span>
              )}
            </div>

            <div
              style={{
                border: '2px dashed var(--color-paper-border, #d1c7bd)',
                borderRadius: 10,
                padding: '16px 20px',
                textAlign: 'center',
                backgroundColor: '#fbf9f5',
                cursor: busy ? 'not-allowed' : 'pointer',
                transition: 'all 0.2s',
                marginBottom: selectedFiles.length > 0 ? 12 : 0
              }}
              className="artifact-dropzone" role="button" tabIndex={busy ? -1 : 0} aria-disabled={busy}
              onDragOver={e => e.preventDefault()}
              onDrop={e => { e.preventDefault(); if (!busy) addImages(e.dataTransfer.files); }}
              onKeyDown={e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); if (!busy) fileInputRef.current?.click(); } }}
              onClick={e => { if (!busy && e.target !== fileInputRef.current) fileInputRef.current?.click(); }}
            >
              <input
                ref={fileInputRef}
                type="file"
                multiple
                accept=".png,.jpg,.jpeg,.webp"
                style={{ display: 'none' }}
                disabled={busy}
                onChange={e => { addImages(e.target.files); e.target.value = ''; }}
              />
              <UploadCloud style={{ width: 26, height: 26, margin: '0 auto 6px', color: '#8c6d58', opacity: 0.85 }} />
              <p style={{ margin: 0, fontSize: '0.88rem', fontWeight: 500, color: 'var(--color-ink, #3d332a)' }}>
                Nhấn để chọn ảnh hoặc kéo thả nhiều ảnh vào đây
              </p>
              <p style={{ margin: '4px 0 0', fontSize: '0.78rem', color: '#7a7067' }}>
                Hỗ trợ định dạng PNG, JPG, JPEG, WebP • Tối đa 15 MB mỗi ảnh
              </p>
            </div>

            {filePreviews.length > 0 && (
              <div style={{
                display: 'grid',
                gridTemplateColumns: 'repeat(auto-fill, minmax(95px, 1fr))',
                gap: 10,
                maxHeight: 180,
                overflowY: 'auto',
                padding: '4px 2px'
              }}>
                {filePreviews.map((p, idx) => (
                  <div
                    key={p.url}
                    style={{
                      position: 'relative',
                      borderRadius: 8,
                      overflow: 'hidden',
                      border: '1px solid #e0d8cf',
                      background: '#fff',
                      boxShadow: '0 1px 3px rgba(0,0,0,0.06)'
                    }}
                  >
                    <img
                      src={p.url}
                      alt={p.name}
                      style={{ width: '100%', height: 70, objectFit: 'cover', display: 'block' }}
                    />
                    <div style={{ padding: '3px 4px', fontSize: '0.68rem', color: '#555', overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }} title={p.name}>
                      {p.name}
                    </div>
                    {!busy && (
                      <button
                        type="button"
                        onClick={(e) => { e.stopPropagation(); handleRemoveFile(idx); }}
                        style={{
                          position: 'absolute',
                          top: 3,
                          right: 3,
                          width: 18,
                          height: 18,
                          borderRadius: '50%',
                          background: 'rgba(0,0,0,0.65)',
                          color: '#fff',
                          border: 'none',
                          cursor: 'pointer',
                          display: 'flex',
                          alignItems: 'center',
                          justifyContent: 'center',
                          padding: 0
                        }}
                        title="Gỡ ảnh này"
                      >
                        <X style={{ width: 11, height: 11 }} />
                      </button>
                    )}
                  </div>
                ))}
              </div>
            )}
          </div>

          {creating && <fieldset className="form-group" disabled={busy}>
            <legend>Bản thu thuyết minh (tùy chọn)</legend>
            <label>Chọn tệp âm thanh
              <input type="file" className="form-input" accept=".mp3,.wav,.ogg,.m4a" onChange={event => {
                const file = event.target.files?.[0];
                event.target.value = '';
                if (!file) return;
                if (!file.size || file.size > 50 * 1024 * 1024 || !/\.(mp3|wav|ogg|m4a)$/i.test(file.name)) {
                  setError('Chọn tệp MP3, WAV, OGG hoặc M4A có dữ liệu, tối đa 50 MB.');
                  return;
                }
                setAudio(file);
                setError('');
              }} />
            </label>
            <small>MP3, WAV, OGG hoặc M4A · Tối đa 50 MB</small>
            {audio && <>
              <span>{audio.name} <button type="button" className="btn btn-secondary btn-sm" onClick={() => setAudio(null)}>Gỡ tệp</button></span>
              <label>Ngôn ngữ bản thu
                <select className="form-select" value={audioLanguage} onChange={e => setAudioLanguage(e.target.value)}>
                  <option value="vi">Tiếng Việt</option><option value="en">English</option>
                </select>
              </label>
            </>}
          </fieldset>}
          <p className="artifact-upload-note" style={{ margin: '4px 0 0', fontSize: '0.8rem', color: '#78716c', fontStyle: 'italic' }}>
            {creating && <AlertCircle size={15} />} Các tệp đã chọn sẽ được tải lên khi lưu hiện vật.
          </p>
        </div>

        <div className="modal-footer" style={{ borderTop: '1px solid var(--color-paper-border, #e7e5e4)', marginTop: 12, paddingTop: 12, display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
          <div style={{ fontSize: '0.82rem', color: '#78350f', fontWeight: 500 }}>
            {uploadStatus && <span>{uploadStatus}</span>}
          </div>
          <div style={{ display: 'flex', gap: 8 }}>
            <button className="btn btn-secondary" type="button" disabled={busy} onClick={close}>Hủy</button>
            <button className="btn btn-primary" disabled={busy || !form.museumId || !form.name.trim() || Boolean(duplicateArtifact)}>
              {busy ? (uploadStatus || 'Đang lưu…') : 'Lưu hiện vật'}
            </button>
          </div>
        </div>
      </form>
    </div>
  </div>, document.body);
}

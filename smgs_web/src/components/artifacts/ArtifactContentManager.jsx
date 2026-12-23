import React, { useEffect, useRef, useState } from 'react';
import { submitArtifactContentApi } from '../../services/contentSubmissionApi';
import { backend } from '../../services/backend';
import { Empty, LoadState, useData } from '../common/BusinessUI';
import { validateContentHistory } from '../../services/contentHistory';

const statusLabels = {
  published: 'Đang xuất bản',
  pending_review: 'Chờ duyệt',
  rejected: 'Đã từ chối',
  archived: 'Đã lưu trữ',
};

function ContentVersion({ content }) {
  return (
    <>
      <p style={{ whiteSpace: 'pre-wrap' }}>{content.description}</p>
      {content.narrationText && content.narrationText.trim() !== content.description?.trim() && (
        <>
          <strong>Kịch bản thuyết minh</strong>
          <p style={{ whiteSpace: 'pre-wrap' }}>{content.narrationText}</p>
        </>
      )}
    </>
  );
}

const languageNames = { vi: 'Tiếng Việt', en: 'Tiếng Anh' };

function VersionEditor({ artifactId, languageCode, version, onCancel, onSaved }) {
  const [title, setTitle] = useState(version?.title || '');
  const [description, setDescription] = useState(version?.description || '');
  const [narration, setNarration] = useState(version?.narrationText || '');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const attempt = useRef(null);

  async function save(event) {
    event.preventDefault();
    if (busy || !title.trim() || !description.trim()) return;
    const text = narration.trim();
    const body = { languageCode, title: title.trim(), description: description.trim(), narrationText: text || null,
      isAiGenerated: false, audioUrl: text === (version?.narrationText || '').trim() && (text || description.trim() === version?.description?.trim()) ? version?.audioUrl : null };
    const fingerprint = JSON.stringify(body);
    if (attempt.current?.fingerprint !== fingerprint) attempt.current = { fingerprint, id: crypto.randomUUID() };
    setBusy(true);
    setError('');
    try {
      const result = await submitArtifactContentApi(artifactId, { ...body, submissionId: attempt.current.id });
      onSaved(result.data);
    } catch (err) {
      setError(err.message || 'Không gửi được phiên bản mới.');
    } finally { setBusy(false); }
  }

  return <form className="artifact-version-editor" onSubmit={save}>
    <h5>Chỉnh sửa nội dung · {languageNames[languageCode] || languageCode}</h5>
    <label>Tiêu đề<input className="form-input" maxLength={300} required value={title} disabled={busy} onChange={e => setTitle(e.target.value)} /></label>
    <label>Nội dung mô tả<textarea className="form-input" rows={6} maxLength={100000} required value={description} disabled={busy} onChange={e => setDescription(e.target.value)} /></label>
    <label>Kịch bản thuyết minh<textarea className="form-input" rows={4} maxLength={100000} value={narration} disabled={busy} onChange={e => setNarration(e.target.value)} /></label>
    {error && <p role="alert">{error}</p>}
    <div className="business-actions"><button type="button" className="btn btn-secondary" disabled={busy} onClick={onCancel}>Hủy</button>
      <button className="btn btn-primary" disabled={busy || !title.trim() || !description.trim()}>{busy ? 'Đang gửi…' : 'Gửi phiên bản mới để duyệt'}</button></div>
  </form>;
}

export default function ArtifactContentManager({ artifactId, canEdit = false, onSelectVersion }) {
  const resource = useData(
    `artifact-content:${artifactId}`,
    async signal => validateContentHistory(await backend(`artifacts/${artifactId}/contents/versions`, { signal })),
    [],
  );
  const [language, setLanguage] = useState('');
  const [selectedId, setSelectedId] = useState(null);
  const [editing, setEditing] = useState(false);
  const [notice, setNotice] = useState('');
  const languages = [...new Set(resource.data.map(row => row.languageCode))].sort((a, b) => a === 'vi' ? -1 : b === 'vi' ? 1 : a.localeCompare(b));
  const code = language || languages[0] || 'vi';
  const versions = resource.data.filter(row => row.languageCode === code).sort((a, b) => b.versionNo - a.versionNo);
  const version = versions.find(row => row.id === selectedId) || versions.find(row => row.isCurrent) || versions[0] || null;

  useEffect(() => {
    onSelectVersion?.({ version, languageCode: code, loaded: !resource.busy });
  }, [onSelectVersion, version, code, resource.busy]);

  return <section className="card business-card artifact-version-history">
    <h4 className="card-title">Nội dung đã nhập</h4>
    {notice && <p role="status">{notice}</p>}
    <LoadState resource={resource}>
      <div className="artifact-version-controls">
        <label>Ngôn ngữ<select className="form-select" disabled={editing} value={code} onChange={e => { setLanguage(e.target.value); setSelectedId(null); }}>
          {(languages.length ? languages : ['vi', 'en']).map(lang => <option key={lang} value={lang}>{languageNames[lang] || lang}</option>)}
        </select></label>
        {version && <label>Phiên bản ({versions.length})<select className="form-select" disabled={editing} value={version.id} onChange={e => setSelectedId(Number(e.target.value))}>
          {versions.map(row => <option value={row.id} key={row.id}>Phiên bản {row.versionNo} · {statusLabels[row.status] || row.status || 'Chưa rõ trạng thái'}</option>)}
        </select></label>}
      </div>
      {editing ? <VersionEditor artifactId={artifactId} languageCode={code} version={version} onCancel={() => setEditing(false)}
        onSaved={saved => { setLanguage(code); setSelectedId(saved?.id); setEditing(false); setNotice('Đã gửi phiên bản mới để kiểm duyệt.'); resource.reload(); }} /> :
        <>
          {version ? <article><h5>{version.title}</h5><ContentVersion content={version} /></article> : <Empty>Hiện vật chưa có nội dung đã nhập.</Empty>}
          {canEdit && <button type="button" className="btn btn-secondary" onClick={() => { setEditing(true); setNotice(''); }}>Chỉnh sửa nội dung</button>}
        </>}
    </LoadState>
  </section>;
}
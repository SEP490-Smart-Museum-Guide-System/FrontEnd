import React, { useState } from 'react';
import ActionGroup from '../common/ActionGroup';
import { confirmAppDialog } from '../common/appDialogs';
import { useApp } from '../../context/AppContext';
import { backend, allPages } from '../../services/backend';
import { Field, Modal, PageTitle, LoadState, ErrorNotice, Empty, useData, useAction } from '../common/BusinessUI';
export default function TopicManager() {
  const { currentMuseum, artifacts, reload, currentRole, museums, setSelectedMuseumId } = useApp();
  const museumId = currentMuseum?.id;
  const topics = useData(`topics:${museumId}`, signal => museumId ? allPages(`museums/${museumId}/topics`, { signal }) : [], []);
  const [modal, setModal] = useState(null);
  const [artifactId, setArtifactId] = useState('');
  const [query, setQuery] = useState('');
  const selected = artifacts.some(a => a.museumId === museumId && String(a.id) === artifactId) ? artifactId : '';
  const assigned = useData(`tags:${selected}`, signal => selected ? backend(`artifacts/${selected}/topics`, { signal }) : [], []);
  const action = useAction('Đã cập nhật chủ đề hiện vật.');
  const refreshed = () => { topics.reload(); assigned.reload(); reload(); };
  const filteredTopics = topics.data.filter(t => !query.trim() || t.name.toLowerCase().includes(query.trim().toLowerCase()));

  return (
    <div>
      <PageTitle description={currentMuseum?.name ? `${currentMuseum.name} · Quản lý danh mục chủ đề và phân loại hiện vật.` : 'Quản lý danh mục chủ đề và phân loại hiện vật.'}>
        Chủ đề hiện vật
      </PageTitle>

      {currentRole === 'administrator' && (
        <div style={{ marginBottom: 16, maxWidth: 360 }}>
          <select className="form-select" aria-label="Bảo tàng đang quản lý" value={currentMuseum?.id || ''} onChange={e => setSelectedMuseumId(Number(e.target.value))}>
            <option value="" disabled>Chọn bảo tàng</option>
            {museums.map(m => <option key={m.id} value={m.id}>{m.name}</option>)}
          </select>
        </div>
      )}

      <section className="card business-card" style={{ padding: '20px 24px', marginBottom: 20 }}>
        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 12, flexWrap: 'wrap', marginBottom: 16 }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
            <h3 style={{ margin: 0, fontSize: 16, fontWeight: 700, color: '#2C1810' }}>Danh sách chủ đề</h3>
            <span style={{ fontSize: 12, fontWeight: 600, padding: '2px 10px', borderRadius: 999, background: '#F5EDE8', color: '#6F221F' }}>
              {topics.data.length} chủ đề
            </span>
          </div>
          <div style={{ display: 'flex', alignItems: 'center', gap: 8, flexWrap: 'wrap' }}>
            <input
              className="form-input"
              style={{ width: 220, padding: '7px 12px', fontSize: 13 }}
              placeholder="Tìm nhanh chủ đề..."
              value={query}
              onChange={e => setQuery(e.target.value)}
            />
            <button className="btn btn-secondary" onClick={topics.reload}>Tải lại</button>
            <button className="btn btn-primary" disabled={!museumId} onClick={() => setModal({})}>+ Thêm chủ đề</button>
          </div>
        </div>

        <ErrorNotice>{action.error}</ErrorNotice>

        <LoadState resource={topics}>
          {filteredTopics.length === 0 ? (
            <Empty>{query.trim() ? 'Không tìm thấy chủ đề phù hợp.' : 'Chưa có chủ đề nào.'}</Empty>
          ) : (
            <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fill, minmax(270px, 1fr))', gap: 14 }}>
              {filteredTopics.map(t => (
                <article
                  key={t.id}
                  style={{
                    background: '#FAF7F5',
                    border: '1px solid #EDE2DC',
                    borderRadius: 12,
                    padding: '16px 18px',
                    display: 'flex',
                    flexDirection: 'column',
                    justifyContent: 'space-between',
                    gap: 12,
                  }}
                >
                  <div>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8, marginBottom: 6 }}>
                      <h4 style={{ margin: 0, fontSize: 15, fontWeight: 700, color: '#2C1810' }}>{t.name}</h4>
                      <span
                        style={{
                          flexShrink: 0,
                          display: 'inline-flex',
                          alignItems: 'center',
                          gap: 5,
                          fontSize: 11.5,
                          fontWeight: 600,
                          padding: '2px 9px',
                          borderRadius: 999,
                          background: t.isActive ? '#ECFDF3' : '#F3F4F6',
                          color: t.isActive ? '#027A48' : '#4B5563',
                          border: `1px solid ${t.isActive ? '#ABEFC6' : '#E5E7EB'}`,
                        }}
                      >
                        <span style={{ width: 6, height: 6, borderRadius: '50%', background: t.isActive ? '#12B76A' : '#9CA3AF' }} />
                        {t.isActive ? 'Hoạt động' : 'Tạm ẩn'}
                      </span>
                    </div>
                    <p style={{ margin: 0, fontSize: 13, color: '#6B564D', lineHeight: 1.45 }}>
                      {t.description || 'Chưa có mô tả chi tiết.'}
                    </p>
                  </div>

                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', paddingTop: 10, borderTop: '1px solid #EDE2DC' }}>
                    <span style={{ fontSize: 12.5, fontWeight: 600, color: '#6F221F', background: '#FFFFFF', padding: '3px 10px', borderRadius: 999, border: '1px solid #E5D8D0' }}>
                      {t.artifactCount || 0} hiện vật
                    </span>
                    <div style={{ display: 'flex', gap: 6 }}>
                      <button type="button" className="btn btn-secondary btn-sm" onClick={() => setModal(t)}>
                        Chỉnh sửa
                      </button>
                      <button
                        type="button"
                        className="btn btn-secondary btn-sm"
                        style={{ color: 'var(--color-danger)' }}
                        disabled={action.busy}
                        onClick={async () => {
                          if (await confirmAppDialog(`Xóa chủ đề “${t.name}”?`, { title: 'Xác nhận xóa chủ đề', destructive: true, confirmText: 'Xóa chủ đề' })) {
                            action.run(() => backend(`topics/${t.id}`, { method: 'DELETE' }), refreshed);
                          }
                        }}
                      >
                        Xóa
                      </button>
                    </div>
                  </div>
                </article>
              ))}
            </div>
          )}
        </LoadState>
      </section>

      <section className="card business-card" style={{ padding: '20px 24px' }}>
        <div style={{ marginBottom: 14 }}>
          <h3 style={{ margin: 0, fontSize: 16, fontWeight: 700, color: '#2C1810' }}>Gán chủ đề cho hiện vật</h3>
          <p style={{ margin: '4px 0 0', fontSize: 13, color: '#7A6860' }}>
            Chọn một hiện vật bên dưới để xem hoặc cập nhật các chủ đề liên quan.
          </p>
        </div>
        <div style={{ maxWidth: 420, marginBottom: 16 }}>
          <select className="form-select" aria-label="Hiện vật để gán chủ đề" value={selected} onChange={e => setArtifactId(e.target.value)}>
            <option value="">-- Chọn hiện vật --</option>
            {artifacts.filter(a => a.museumId === museumId).map(a => <option key={a.id} value={a.id}>{a.name}</option>)}
          </select>
        </div>
        {selected && (
          <LoadState resource={assigned}>
            {assigned.data.length > 0 && (
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 8, marginBottom: 16 }}>
                {assigned.data.map(t => (
                  <span
                    key={t.id}
                    style={{
                      display: 'inline-flex',
                      alignItems: 'center',
                      gap: 8,
                      padding: '5px 12px',
                      borderRadius: 999,
                      background: '#F5EDE8',
                      color: '#6F221F',
                      fontSize: 13,
                      fontWeight: 600,
                    }}
                  >
                    {t.name}
                    <button
                      type="button"
                      disabled={action.busy}
                      onClick={() => action.run(() => backend(`artifacts/${selected}/topics/${t.id}`, { method: 'DELETE' }), refreshed)}
                      style={{ border: 'none', background: 'transparent', color: '#6F221F', cursor: 'pointer', fontWeight: 700, padding: 0, lineHeight: 1 }}
                      title="Gỡ chủ đề"
                    >
                      ×
                    </button>
                  </span>
                ))}
              </div>
            )}
            <TagForm key={`${selected}:${assigned.data.map(t => t.id).join(',')}`} artifactId={selected} assigned={assigned.data} topics={topics.data} onSaved={refreshed} />
          </LoadState>
        )}
      </section>

      {modal && <TopicForm key={modal.id || 'new'} topic={modal} museumId={museumId} onClose={() => setModal(null)} onSaved={() => { setModal(null); refreshed(); }} />}
    </div>
  );
}
function TopicForm({ topic, museumId, onClose, onSaved }) {
  const [name, setName] = useState(topic.name || '');
  const [description, setDescription] = useState(topic.description || '');
  const [isActive, setActive] = useState(topic.isActive ?? true);
  const [loadingDetail, setLoadingDetail] = useState(!!topic.id);
  const action = useAction('Đã cập nhật chủ đề hiện vật.');

  React.useEffect(() => {
    if (!topic.id) return;
    const controller = new AbortController();
    backend(`topics/${topic.id}`, { signal: controller.signal })
      .then(detail => {
        if (!controller.signal.aborted && detail) {
          setName(detail.name || '');
          setDescription(detail.description || '');
          setActive(detail.isActive ?? true);
        }
      })
      .catch(() => {})
      .finally(() => {
        if (!controller.signal.aborted) setLoadingDetail(false);
      });
    return () => controller.abort();
  }, [topic.id]);

  return (
    <Modal title={topic.id ? 'Sửa & Xem chi tiết chủ đề' : 'Thêm chủ đề'} busy={action.busy} onClose={onClose}>
      <form onSubmit={e => {
        e.preventDefault();
        action.run(
          () => backend(topic.id ? `topics/${topic.id}` : `museums/${museumId}/topics`, {
            method: topic.id ? 'PUT' : 'POST',
            body: { museumId, name: name.trim(), description: description.trim() || null, isActive }
          }),
          onSaved
        );
      }}>
        <ErrorNotice>{action.error}</ErrorNotice>
        {loadingDetail && <div style={{ fontSize: '0.8rem', color: 'var(--color-charcoal-500)', marginBottom: '8px' }}>Đang nạp chi tiết chủ đề từ máy chủ...</div>}
        <Field label="Tên chủ đề"><input className="form-input" required maxLength={200} value={name} onChange={e => setName(e.target.value)} /></Field>
        <Field label="Mô tả"><textarea className="form-input" maxLength={2000} value={description} onChange={e => setDescription(e.target.value)} /></Field>
        {topic.id && <label className="business-check"><input type="checkbox" checked={isActive} onChange={e => setActive(e.target.checked)} />Đang hoạt động</label>}
        <button className="btn btn-primary" disabled={action.busy || loadingDetail}>Lưu chủ đề</button>
      </form>
    </Modal>
  );
}
function TagForm({ artifactId, assigned, topics, onSaved }) {
  const [ids, setIds] = useState(assigned.map(t => t.id)), action = useAction('Đã cập nhật chủ đề hiện vật.');
  const rows = [...topics, ...assigned.filter(t => !topics.some(row => row.id === t.id))];
  return <form onSubmit={e => { e.preventDefault(); action.run(() => backend(`artifacts/${artifactId}/topics`, { method: 'PUT', body: { topicIds: ids } }), onSaved); }}><ErrorNotice>{action.error}</ErrorNotice>{rows.map(t => <label className="business-check" key={t.id}><input type="checkbox" checked={ids.includes(t.id)} onChange={e => setIds(p => e.target.checked ? [...p, t.id] : p.filter(id => id !== t.id))} />{t.name}</label>)}<button className="btn btn-primary" disabled={action.busy}>Lưu danh sách chủ đề</button></form>;
}

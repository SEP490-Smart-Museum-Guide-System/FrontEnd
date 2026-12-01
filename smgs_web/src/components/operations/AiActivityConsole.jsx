import React, { useEffect, useState } from 'react';
import { backend } from '../../services/backend';
import { notificationHub } from '../../services/notificationHub';
import { ErrorNotice, LoadState, useData } from '../common/BusinessUI';
import { useApp } from '../../context/AppContext';
import {
  CheckCircle2,
  Pause,
  Play,
  Plus,
  RefreshCw,
  ShieldAlert,
  Terminal
} from 'lucide-react';

const SERVICE_FILTERS = [
  ['', 'Tất cả AI'],
  ['Vision', 'Vision'],
  ['Chatbot', 'Chatbot'],
  ['TTS', 'TTS'],
  ['Tour', 'Tour'],
  ['StaffAi', 'Studio/Quiz'],
  ['Scan3D', '3D Scan']
];

const STATUS_FILTERS = [
  ['', 'Mọi trạng thái'],
  ['Success', 'Thành công'],
  ['Fallback', 'Cảnh báo / Fallback'],
  ['Error', 'Lỗi']
];

const INCIDENT_STATUS_LABELS = {
  Open: 'Đang mở',
  Investigating: 'Đang điều tra',
  Resolved: 'Đã giải quyết'
};

const SEVERITY_STYLES = {
  Critical: { bg: '#FEE2E2', color: '#991B1B', label: 'Nghiêm trọng' },
  High: { bg: '#FFEDD5', color: '#9A3412', label: 'Cao' },
  Medium: { bg: '#FEF3C7', color: '#92400E', label: 'Trung bình' },
  Low: { bg: '#E0F2FE', color: '#075985', label: 'Thấp' }
};

function formatEventDisplay(evt, artifacts) {
  const rawSummary = String(evt.summary || '');
  const idMatch = rawSummary.match(/hiện vật\s*#(\d+)/i);
  const resolvedId = evt.artifactId || (idMatch ? Number(idMatch[1]) : null);
  const matchedArtifact = resolvedId
    ? artifacts.find(a => String(a.id) === String(resolvedId))
    : null;
  const artifactName = (evt.artifactName || matchedArtifact?.name || '').trim();

  let summary = rawSummary.replace(
    /\(job\s+([0-9a-f]{8})-[0-9a-f-]{27}\)/gi,
    '(tác vụ #$1)'
  );

  if (artifactName) {
    if (/hiện vật\s*#\d+/i.test(summary)) {
      summary = summary.replace(
        /hiện vật\s*#(\d+)/i,
        `"${artifactName}" (#$1)`
      );
    }
  }

  const summaryMentionsArtifact =
    artifactName && summary.toLowerCase().includes(artifactName.toLowerCase());

  return {
    summary,
    extraArtifactName: artifactName && !summaryMentionsArtifact ? artifactName : ''
  };
}

export default function AiActivityConsole() {
  const { showToast, currentRole, artifacts } = useApp();
  const [serviceFilter, setServiceFilter] = useState('');
  const [statusFilter, setStatusFilter] = useState('');
  const [incidentFilter, setIncidentFilter] = useState('Open');
  const [paused, setPaused] = useState(false);
  const [liveEvents, setLiveEvents] = useState([]);
  const [incidentNotes, setIncidentNotes] = useState({});
  const [busyIncidentId, setBusyIncidentId] = useState(null);
  const [busyEventId, setBusyEventId] = useState(null);
  const [showCreateForm, setShowCreateForm] = useState(false);
  const [newIncident, setNewIncident] = useState({ category: 'AiChatbot', severity: 'Medium', title: '', description: '' });
  const [creatingIncident, setCreatingIncident] = useState(false);

  const eventsData = useData(
    `monitoring-events:${serviceFilter}:${statusFilter}`,
    signal => {
      const qs = new URLSearchParams({ page: '1', pageSize: '50' });
      if (serviceFilter) qs.set('service', serviceFilter);
      if (statusFilter) qs.set('status', statusFilter);
      return backend(`monitoring/ai-events?${qs.toString()}`, { signal });
    },
    { items: [], totalCount: 0 }
  );

  const incidentsData = useData(
    `monitoring-incidents:${incidentFilter}`,
    signal => {
      const qs = new URLSearchParams({ page: '1', pageSize: '30' });
      if (incidentFilter) qs.set('status', incidentFilter);
      return backend(`monitoring/incidents?${qs.toString()}`, { signal });
    },
    { items: [], totalCount: 0 }
  );

  useEffect(() => {
    setLiveEvents(eventsData.data?.items || []);
  }, [eventsData.data]);

  const hasEventsError = Boolean(eventsData.error);

  useEffect(() => {
    if (paused) return undefined;
    notificationHub.start().catch(() => {});
    const unsubscribe = notificationHub.onAiEvent((evt) => {
      if (!evt) return;
      if (serviceFilter && evt.service !== serviceFilter) return;
      if (statusFilter && evt.status !== statusFilter) return;
      setLiveEvents(prev => [evt, ...prev.filter(x => x.id !== evt.id)].slice(0, 80));
      if (evt.status === 'Error' || evt.status === 'Fallback') {
        incidentsData.reload();
      }
    });
    const timer = hasEventsError ? null : setInterval(() => {
      eventsData.reload();
    }, 8000);
    return () => {
      unsubscribe();
      if (timer) clearInterval(timer);
    };
  }, [paused, serviceFilter, statusFilter, hasEventsError]);

  const handleUpdateIncident = async (id, nextStatus) => {
    setBusyIncidentId(id);
    try {
      await backend(`monitoring/incidents/${id}/status`, {
        method: 'PATCH',
        body: {
          status: nextStatus,
          note: (incidentNotes[id] || '').trim() || `Chuyển sang ${INCIDENT_STATUS_LABELS[nextStatus] || nextStatus}`
        }
      });
      showToast('Đã cập nhật trạng thái sự cố.');
      setIncidentNotes(prev => ({ ...prev, [id]: '' }));
      incidentsData.reload();
    } catch (err) {
      showToast(err.message || 'Không thể cập nhật sự cố.', 'warning');
    } finally {
      setBusyIncidentId(null);
    }
  };

  const handleCreateIncident = async (e) => {
    e.preventDefault();
    if (newIncident.title.trim().length < 3 || newIncident.description.trim().length < 3) {
      showToast('Vui lòng nhập tiêu đề và mô tả sự cố tối thiểu 3 ký tự.', 'warning');
      return;
    }
    setCreatingIncident(true);
    try {
      await backend('monitoring/incidents', {
        method: 'POST',
        body: {
          category: newIncident.category,
          severity: newIncident.severity,
          title: newIncident.title.trim(),
          description: newIncident.description.trim()
        }
      });
      showToast('Đã ghi nhận hồ sơ sự cố mới.');
      setNewIncident({ category: 'AiChatbot', severity: 'Medium', title: '', description: '' });
      setShowCreateForm(false);
      setIncidentFilter('Open');
      incidentsData.reload();
    } catch (err) {
      showToast(err.message || 'Không thể tạo sự cố.', 'warning');
    } finally {
      setCreatingIncident(false);
    }
  };

  const handleEscalateFromEvent = async (evt) => {
    if (busyEventId === evt.id) return;
    setBusyEventId(evt.id);
    try {
      await backend('monitoring/incidents', {
        method: 'POST',
        body: {
          category: evt.service === 'Vision' ? 'AiVision' : evt.service === 'TTS' ? 'AiTts' : evt.service === 'Tour' ? 'AiTour' : evt.service === 'Scan3D' ? 'AiScan3D' : evt.service === 'StaffAi' ? 'AiStudio' : 'AiChatbot',
          severity: evt.status === 'Error' ? 'High' : 'Medium',
          museumId: evt.museumId || null,
          artifactId: evt.artifactId || null,
          aiEventId: evt.id,
          title: `[${evt.service}] ${evt.summary}`.slice(0, 280),
          description: evt.detail || evt.summary
        }
      });
      showToast('Đã tạo hồ sơ sự cố từ log AI.');
      incidentsData.reload();
    } catch (err) {
      showToast(err.message || 'Không thể mở sự cố.', 'warning');
    } finally {
      setBusyEventId(null);
    }
  };

  const incidents = incidentsData.data?.items || [];

  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: '20px', marginBottom: '24px' }}>
      {/* Live AI Activity Console (Terminal Stream) */}
      <section style={{
        background: '#181411',
        color: '#F5EFE6',
        borderRadius: '12px',
        border: '1px solid #3D3229',
        overflow: 'hidden',
        boxShadow: 'var(--shadow-md)'
      }}>
        <div style={{
          padding: '12px 16px',
          background: '#231D18',
          borderBottom: '1px solid #3D3229',
          display: 'flex',
          justifyContent: 'space-between',
          alignItems: 'center',
          flexWrap: 'wrap',
          gap: '10px'
        }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: '10px' }}>
            <Terminal size={18} color="#F59E0B" />
            <strong style={{ fontSize: '0.92rem', letterSpacing: '0.02em' }}>
              BẢNG THEO DÕI HOẠT ĐỘNG AI TRỰC TIẾP
            </strong>
            <span style={{
              fontSize: '0.72rem',
              padding: '2px 8px',
              borderRadius: '999px',
              background: paused ? '#4B5563' : '#14532D',
              color: paused ? '#E5E7EB' : '#86EFAC',
              fontWeight: 700
            }}>
              {paused ? 'Đã tạm dừng' : '● Luồng trực tiếp'}
            </span>
          </div>

          <div style={{ display: 'flex', gap: '8px', flexWrap: 'wrap', alignItems: 'center' }}>
            <select
              className="form-select"
              style={{ height: '36px', minHeight: '36px', padding: '0 28px 0 12px', fontSize: '0.78rem', lineHeight: '34px', background: '#181411', color: '#F5EFE6', borderColor: '#4B3E33', width: 'auto' }}
              value={serviceFilter}
              onChange={e => setServiceFilter(e.target.value)}
            >
              {SERVICE_FILTERS.map(([val, label]) => <option key={val || 'all'} value={val}>{label}</option>)}
            </select>
            <select
              className="form-select"
              style={{ height: '36px', minHeight: '36px', padding: '0 28px 0 12px', fontSize: '0.78rem', lineHeight: '34px', background: '#181411', color: '#F5EFE6', borderColor: '#4B3E33', width: 'auto' }}
              value={statusFilter}
              onChange={e => setStatusFilter(e.target.value)}
            >
              {STATUS_FILTERS.map(([val, label]) => <option key={val || 'all'} value={val}>{label}</option>)}
            </select>
            <button
              type="button"
              className="btn btn-sm"
              style={{ background: '#312821', color: '#F5EFE6', border: '1px solid #4B3E33' }}
              onClick={() => setPaused(p => !p)}
            >
              {paused ? <><Play size={13} /> Tiếp tục</> : <><Pause size={13} /> Tạm dừng</>}
            </button>
            <button
              type="button"
              className="btn btn-sm"
              style={{ background: '#312821', color: '#F5EFE6', border: '1px solid #4B3E33' }}
              onClick={eventsData.reload}
            >
              <RefreshCw size={13} /> Làm mới
            </button>
          </div>
        </div>

        {eventsData.error && (
          <div style={{ padding: '10px 16px', background: '#450A0A', color: '#FECACA', fontSize: '0.82rem', display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: '12px', flexWrap: 'wrap' }}>
            <span>Không tải được luồng sự kiện AI: {eventsData.error}</span>
            <button type="button" className="btn btn-secondary btn-sm" onClick={eventsData.reload}>
              Thử lại
            </button>
          </div>
        )}

        <div style={{
          fontFamily: 'ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace',
          fontSize: '0.79rem',
          lineHeight: 1.6,
          padding: '12px 16px',
          height: '300px',
          overflowY: 'auto'
        }}>
          {eventsData.busy && !liveEvents.length ? (
            <div style={{ color: '#A8A29E' }}>Đang kết nối luồng sự kiện AI từ máy chủ...</div>
          ) : liveEvents.length === 0 ? (
            <div style={{ color: '#A8A29E' }}>
              Chưa có sự kiện AI nào được ghi nhận. Khi Chatbot, Vision, TTS, Tour, Quiz hoặc 3D Scan chạy, nhật ký sẽ xuất hiện trực tiếp tại đây.
            </div>
          ) : (
            liveEvents.map(evt => {
              const tagColor = evt.status === 'Error' ? '#FCA5A5' : evt.status === 'Fallback' ? '#FCD34D' : '#86EFAC';
              const tagText = evt.status === 'Error' ? 'LỖI ' : evt.status === 'Fallback' ? 'CẢNH BÁO' : 'TỐT ';
              const timeStr = evt.createdAt ? new Date(evt.createdAt).toLocaleTimeString('vi-VN', { hour12: false }) : '--:--:--';
              const { summary, extraArtifactName } = formatEventDisplay(evt, artifacts || []);
              return (
                <div key={evt.id} style={{
                  display: 'flex',
                  alignItems: 'baseline',
                  justifyContent: 'space-between',
                  gap: '10px',
                  padding: '3px 0',
                  borderBottom: '1px dashed rgba(255,255,255,0.06)'
                }}>
                  <div style={{ wordBreak: 'break-word' }}>
                    <span style={{ color: '#A8A29E' }}>[{timeStr}]</span>{' '}
                    <span style={{ color: '#93C5FD', fontWeight: 700 }}>[{String(evt.service || '').padEnd(7, ' ')}]</span>{' '}
                    <span style={{ color: tagColor, fontWeight: 700 }}>[{tagText}]</span>{' '}
                    <span>{summary}</span>{' '}
                    <span style={{ color: '#A8A29E' }}>
                      ({evt.latencyMs}ms{extraArtifactName ? ` · ${extraArtifactName}` : ''}{evt.museumName ? ` · ${evt.museumName}` : ''})
                    </span>
                  </div>
                  {(evt.status === 'Error' || evt.status === 'Fallback') && (
                    <button
                      type="button"
                      disabled={busyEventId === evt.id}
                      onClick={() => handleEscalateFromEvent(evt)}
                      style={{
                        flexShrink: 0,
                        background: 'transparent',
                        border: '1px solid #78350F',
                        color: '#FCD34D',
                        borderRadius: '4px',
                        padding: '1px 7px',
                        fontSize: '0.7rem',
                        cursor: busyEventId === evt.id ? 'not-allowed' : 'pointer',
                        opacity: busyEventId === evt.id ? 0.6 : 1
                      }}
                    >
                      {busyEventId === evt.id ? 'Đang mở…' : '+ Mở sự cố'}
                    </button>
                  )}
                </div>
              );
            })
          )}
        </div>
      </section>

      {/* 3. Operational & AI Incident Queue (Open -> Investigating -> Resolved) */}
      <section className="card" style={{ padding: '0', overflow: 'hidden' }}>
        <div className="card-header" style={{ padding: '16px 20px', borderBottom: '1px solid var(--color-paper-border)', flexWrap: 'wrap', gap: '12px' }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: '8px' }}>
            <ShieldAlert size={18} color="var(--color-burgundy-700)" />
            <h2 className="card-title" style={{ margin: 0, fontSize: '1rem' }}>
              Hồ sơ Sự cố Vận hành & Chất lượng AI ({incidents.length})
            </h2>
          </div>

          <div style={{ display: 'flex', gap: '8px', flexWrap: 'wrap', alignItems: 'center' }}>
            {['Open', 'Investigating', 'Resolved', ''].map(st => (
              <button
                key={st || 'all'}
                type="button"
                className={`btn btn-sm ${incidentFilter === st ? 'btn-primary' : 'btn-secondary'}`}
                onClick={() => setIncidentFilter(st)}
              >
                {st ? INCIDENT_STATUS_LABELS[st] : 'Tất cả'}
              </button>
            ))}
            <button
              type="button"
              className="btn btn-secondary btn-sm"
              onClick={() => setShowCreateForm(s => !s)}
            >
              <Plus size={14} /> Ghi nhận sự cố
            </button>
          </div>
        </div>

        {showCreateForm && (
          <form onSubmit={handleCreateIncident} style={{ padding: '16px 20px', background: '#FAF7F2', borderBottom: '1px solid var(--color-paper-border)', display: 'flex', flexDirection: 'column', gap: '10px' }}>
            <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(180px, 1fr))', gap: '10px' }}>
              <select
                className="form-select"
                value={newIncident.category}
                onChange={e => setNewIncident(p => ({ ...p, category: e.target.value }))}
              >
                <option value="AiChatbot">AI Chatbot</option>
                <option value="AiVision">AI Vision</option>
                <option value="AiTts">AI TTS</option>
                <option value="AiTour">AI Tour</option>
                <option value="AiStudio">AI Studio / Quiz</option>
                <option value="AiScan3D">3D Scan</option>
                <option value="System">Hệ thống</option>
              </select>
              <select
                className="form-select"
                value={newIncident.severity}
                onChange={e => setNewIncident(p => ({ ...p, severity: e.target.value }))}
              >
                <option value="Low">Mức độ: Thấp</option>
                <option value="Medium">Mức độ: Trung bình</option>
                <option value="High">Mức độ: Cao</option>
                <option value="Critical">Mức độ: Nghiêm trọng</option>
              </select>
              <input
                className="form-input"
                placeholder="Tiêu đề sự cố..."
                value={newIncident.title}
                onChange={e => setNewIncident(p => ({ ...p, title: e.target.value }))}
              />
            </div>
            <textarea
              className="form-textarea"
              rows={2}
              placeholder="Mô tả chi tiết lỗi hoặc chất lượng AI cần xử lý..."
              value={newIncident.description}
              onChange={e => setNewIncident(p => ({ ...p, description: e.target.value }))}
            />
            <div style={{ display: 'flex', gap: '8px' }}>
              <button type="submit" className="btn btn-primary btn-sm" disabled={creatingIncident}>
                {creatingIncident ? 'Đang lưu...' : 'Tạo hồ sơ sự cố'}
              </button>
              <button type="button" className="btn btn-secondary btn-sm" onClick={() => setShowCreateForm(false)}>
                Hủy
              </button>
            </div>
          </form>
        )}

        <div style={{
          padding: '16px 20px',
          maxHeight: '400px',
          overflowY: 'auto'
        }}>
          {incidentsData.error && <ErrorNotice>{incidentsData.error}</ErrorNotice>}
          <LoadState resource={incidentsData}>
            {incidents.length === 0 ? (
              <div style={{ textAlign: 'center', padding: '28px', color: 'var(--color-charcoal-500)' }}>
                <CheckCircle2 size={28} color="var(--color-success)" style={{ marginBottom: '6px' }} />
                <p style={{ margin: 0 }}>Không có sự cố nào ở trạng thái này.</p>
              </div>
            ) : (
              incidents.map((inc, index) => {
                const sev = SEVERITY_STYLES[inc.severity] || SEVERITY_STYLES.Medium;
                const histories = inc.statusHistories || [];
                const canUpdate = currentRole === 'systemStaff' || currentRole === 'administrator';

                return (
                  <article className="card operations-case" key={inc.id} style={{ marginBottom: index === incidents.length - 1 ? 0 : '12px' }}>
                    <div className="operations-case-top">
                      <div style={{ display: 'flex', gap: '8px', alignItems: 'center', flexWrap: 'wrap' }}>
                        <span className="operations-tag">#{inc.id} · {inc.category}</span>
                        <span style={{ fontSize: '0.72rem', padding: '2px 8px', borderRadius: '999px', background: sev.bg, color: sev.color, fontWeight: 700 }}>
                          {sev.label}
                        </span>
                      </div>
                      <span className={`badge-status ${inc.status === 'Resolved' ? 'badge-approved' : 'badge-pending'}`}>
                        {INCIDENT_STATUS_LABELS[inc.status] || inc.status}
                      </span>
                    </div>

                    <h3 style={{ fontSize: '0.98rem', margin: '8px 0 4px' }}>{inc.title}</h3>
                    <p style={{ fontSize: '0.85rem', color: 'var(--color-charcoal-700)', margin: '0 0 8px' }}>{inc.description}</p>

                    <div className="operations-meta" style={{ display: 'flex', gap: '16px', flexWrap: 'wrap', fontSize: '0.78rem', color: 'var(--color-charcoal-500)' }}>
                      <span>Phạm vi: <strong>{inc.museumName || 'Hệ thống'}</strong></span>
                      {inc.artifactName && <span>Hiện vật: <strong>{inc.artifactName}</strong></span>}
                      <span>Tạo lúc: {new Date(inc.CreatedAt || inc.createdAt).toLocaleString('vi-VN')}</span>
                    </div>

                    {histories.length > 0 && (
                      <div style={{ marginTop: '10px', padding: '8px 12px', background: 'var(--color-paper-light)', borderRadius: '6px', fontSize: '0.78rem', maxHeight: '110px', overflowY: 'auto' }}>
                        <strong style={{ display: 'block', marginBottom: '4px' }}>Lịch sử xử lý ({histories.length}):</strong>
                        {histories.map(h => (
                          <div key={h.id} style={{ color: 'var(--color-charcoal-700)', padding: '2px 0' }}>
                            • {h.fromStatus ? `${INCIDENT_STATUS_LABELS[h.fromStatus] || h.fromStatus} → ` : ''}
                            <strong>{INCIDENT_STATUS_LABELS[h.toStatus] || h.toStatus}</strong>
                            {' '}({new Date(h.changedAt).toLocaleString('vi-VN')})
                            {h.note ? ` — ${h.note}` : ''}
                          </div>
                        ))}
                      </div>
                    )}

                    {canUpdate && (
                      <div style={{ marginTop: '12px', display: 'flex', gap: '8px', flexWrap: 'wrap', alignItems: 'center' }}>
                        <input
                          className="form-input"
                          style={{ flex: 1, minWidth: '220px', fontSize: '0.8rem' }}
                          placeholder="Ghi chú kiểm tra / khắc phục..."
                          value={incidentNotes[inc.id] || ''}
                          onChange={e => setIncidentNotes(prev => ({ ...prev, [inc.id]: e.target.value }))}
                        />
                        {inc.status === 'Open' && (
                          <button
                            type="button"
                            className="btn btn-secondary btn-sm"
                            disabled={busyIncidentId === inc.id}
                            onClick={() => handleUpdateIncident(inc.id, 'Investigating')}
                          >
                            Tiếp nhận điều tra
                          </button>
                        )}
                        {inc.status !== 'Resolved' ? (
                          <button
                            type="button"
                            className="btn btn-primary btn-sm"
                            disabled={busyIncidentId === inc.id}
                            onClick={() => handleUpdateIncident(inc.id, 'Resolved')}
                          >
                            Đánh dấu Đã giải quyết
                          </button>
                        ) : (
                          <button
                            type="button"
                            className="btn btn-secondary btn-sm"
                            disabled={busyIncidentId === inc.id}
                            onClick={() => handleUpdateIncident(inc.id, 'Investigating')}
                          >
                            Mở lại điều tra
                          </button>
                        )}
                      </div>
                    )}
                  </article>
                );
              })
            )}
          </LoadState>
        </div>
      </section>
    </div>
  );
}

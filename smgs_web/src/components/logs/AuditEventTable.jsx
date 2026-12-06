import { useState } from 'react';
import { backend } from '../../services/backend';
import { Empty, Field, LoadState, Modal, useData } from '../common/BusinessUI';

const categories = {
  accounts: 'Tài khoản và phân quyền',
  museums: 'Bảo tàng và không gian',
  artifacts: 'Hiện vật',
  curation: 'Kiểm duyệt nội dung',
  homepage: 'Trang chủ và danh mục',
  tours: 'Tour',
  commerce: 'Giao dịch',
  feedback: 'Phản hồi và khiếu nại',
  monitoring: 'Giám sát AI & Sự cố',
  security: 'Bảo mật',
};

const actions = {
  create: 'Tạo',
  update: 'Cập nhật',
  delete: 'Xóa hoặc vô hiệu hóa',
  status: 'Đổi trạng thái',
  assign: 'Đổi phân quyền hoặc phân công',
  submit: 'Gửi duyệt',
  approve: 'Phê duyệt',
  reject: 'Từ chối duyệt',
  publish: 'Xuất bản',
  unpublish: 'Gỡ xuất bản',
  regenerate: 'Tạo lại mã QR',
  cancel: 'Hủy',
  payment: 'Thanh toán',
  login: 'Đăng nhập',
};

const outcomes = {
  success: 'Thành công',
  failed: 'Thất bại',
  denied: 'Từ chối quyền',
};

const fieldLabels = {
  id: 'Mã bản ghi',
  code: 'Mã định danh',
  name: 'Tên',
  title: 'Tiêu đề',
  description: 'Mô tả',
  accessLevel: 'Mức truy cập',
  isActive: 'Trạng thái hiển thị',
  galleryId: 'Mã phòng trưng bày',
  museumId: 'Mã bảo tàng',
  status: 'Trạng thái',
  moderationStatus: 'Trạng thái kiểm duyệt',
  moderationNote: 'Ghi chú kiểm duyệt',
  resolutionNote: 'Ghi chú xử lý',
  reviewNote: 'Ghi chú thẩm định',
  roles: 'Vai trò',
  role: 'Vai trò',
  price: 'Giá',
  currency: 'Loại tiền',
  seats: 'Số người',
  validityHours: 'Thời hạn (giờ)',
  publicAt: 'Thời điểm công bố',
  estimatedMinutes: 'Thời lượng dự kiến (phút)',
  languageCode: 'Ngôn ngữ',
  approved: 'Quyết định duyệt',
  reason: 'Lý do',
  email: 'Email',
  fullName: 'Họ và tên',
};

const operationLabels = {
  'Artifacts.Create': 'Tạo hiện vật mới',
  'Artifacts.Update': 'Cập nhật thông tin hiện vật',
  'Artifacts.SetVisibility': 'Bật / ẩn hiển thị hiện vật',
  'Artifacts.Delete': 'Xóa hoặc vô hiệu hóa hiện vật',
  'Tours.Delete': 'Xóa hành trình tham quan',
  'Tours.Publish': 'Xuất bản hành trình tham quan',
  'Feedbacks.Moderate': 'Kiểm duyệt ẩn / hiện đánh giá',
  'Complaints.UpdateStatus': 'Cập nhật trạng thái khiếu nại',
  'Commerce.Refund': 'Xử lý hoàn tiền đơn hàng',
};

const dateTime = new Intl.DateTimeFormat('vi-VN', {
  timeZone: 'Asia/Ho_Chi_Minh',
  dateStyle: 'short',
  timeStyle: 'medium',
  hourCycle: 'h23',
});

function parseAuditJson(raw) {
  if (raw == null || raw === '') return null;
  if (typeof raw === 'object') return raw;
  try {
    return JSON.parse(String(raw));
  } catch {
    return String(raw);
  }
}

function formatAuditValue(key, val) {
  if (val === undefined) return '—';
  if (val === null || val === '') return '(Trống)';
  if (key === 'isActive') return val ? 'Đang bật / Hiển thị' : 'Đã ẩn / Vô hiệu hóa';
  if (key === 'accessLevel') return val === 'premium' ? 'Trả phí (Premium)' : val === 'free' ? 'Miễn phí' : String(val);
  if (key === 'moderationStatus') return val === 'Hidden' ? 'Đã ẩn vì vi phạm' : val === 'Visible' ? 'Đang hiển thị' : String(val);
  if (typeof val === 'boolean') return val ? 'Có' : 'Không';
  if (Array.isArray(val)) return val.join(', ');
  if (typeof val === 'object') return JSON.stringify(val);
  return String(val);
}

function buildDiffRows(beforeParsed, afterParsed) {
  const isBeforeObj = beforeParsed && typeof beforeParsed === 'object' && !Array.isArray(beforeParsed);
  const isAfterObj = afterParsed && typeof afterParsed === 'object' && !Array.isArray(afterParsed);
  if (!isBeforeObj && !isAfterObj) return [];
  const keys = Array.from(new Set([
    ...(isBeforeObj ? Object.keys(beforeParsed) : []),
    ...(isAfterObj ? Object.keys(afterParsed) : []),
  ]));
  const rows = keys.map(key => {
    const b = isBeforeObj && key in beforeParsed ? beforeParsed[key] : undefined;
    const a = isAfterObj && key in afterParsed ? afterParsed[key] : undefined;
    const changed = isBeforeObj && isAfterObj
      ? JSON.stringify(b) !== JSON.stringify(a)
      : true;
    return {
      key,
      label: fieldLabels[key] || key,
      beforeText: formatAuditValue(key, b),
      afterText: formatAuditValue(key, a),
      changed,
    };
  });
  return rows.sort((x, y) => Number(y.changed) - Number(x.changed));
}

function SelectFilter({ label, name, choices, value, onChange }) {
  return (
    <Field label={label}>
      <select className="form-select" name={name} value={value} onChange={e => onChange(e.target.value)}>
        <option value="">Tất cả</option>
        {Object.entries(choices).map(([val, text]) => (
          <option key={val} value={val}>{text}</option>
        ))}
      </select>
    </Field>
  );
}

function buildSearchParams({ category, action, from, to, actor, target, outcome }) {
  const query = new URLSearchParams();
  const entries = { category, action, from, to, actor, target, outcome };
  for (const [name, raw] of Object.entries(entries)) {
    const value = String(raw || '').trim();
    if (!value) continue;
    if (name === 'from' || name === 'to') {
      const day = new Date(`${value}T00:00:00+07:00`);
      if (Number.isNaN(day.getTime())) continue;
      if (name === 'to') day.setUTCDate(day.getUTCDate() + 1);
      query.set(name, day.toISOString());
    } else {
      query.set(name, value);
    }
  }
  return query.toString();
}

export default function AuditEventTable() {
  const [category, setCategory] = useState('');
  const [action, setAction] = useState('');
  const [fromDate, setFromDate] = useState('');
  const [toDate, setToDate] = useState('');
  const [actor, setActor] = useState('');
  const [target, setTarget] = useState('');
  const [outcome, setOutcome] = useState('');

  const [filters, setFilters] = useState('');
  const [page, setPage] = useState(1);
  const [dateError, setDateError] = useState('');
  const [selectedEvent, setSelectedEvent] = useState(null);

  const query = new URLSearchParams(filters);
  query.set('page', page);
  const resource = useData(query.toString(), signal => backend(`admin/audit-events?${query}`, { signal }));
  const data = resource.data;

  const handleFromChange = nextFrom => {
    setFromDate(nextFrom);
    if (nextFrom && toDate && nextFrom > toDate) {
      setToDate(nextFrom);
    }
    setDateError('');
  };

  const handleToChange = nextTo => {
    setToDate(nextTo);
    if (nextTo && fromDate && nextTo < fromDate) {
      setFromDate(nextTo);
    }
    setDateError('');
  };

  const handleReset = () => {
    setCategory('');
    setAction('');
    setFromDate('');
    setToDate('');
    setActor('');
    setTarget('');
    setOutcome('');
    setFilters('');
    setDateError('');
    setPage(1);
  };

  return (
    <section className="card business-card" style={{ padding: 20 }}>
      <h3 className="card-title" style={{ marginTop: 0 }}>Nhật ký hoạt động</h3>
      <form
        onSubmit={event => {
          event.preventDefault();
          if (fromDate && toDate && fromDate > toDate) {
            setDateError('Đến ngày phải lớn hơn hoặc bằng từ ngày.');
            return;
          }
          setDateError('');
          setFilters(buildSearchParams({ category, action, from: fromDate, to: toDate, actor, target, outcome }));
          setPage(1);
          resource.reload();
        }}
      >
        <div className="filter-form-grid">
          <SelectFilter label="Nhóm hoạt động" name="category" choices={categories} value={category} onChange={setCategory} />
          <SelectFilter label="Thao tác" name="action" choices={actions} value={action} onChange={setAction} />
          <Field label="Từ ngày">
            <input
              className="form-input"
              type="date"
              name="from"
              value={fromDate}
              max={toDate || undefined}
              onChange={e => handleFromChange(e.target.value)}
            />
          </Field>
          <Field label="Đến ngày">
            <input
              className="form-input"
              type="date"
              name="to"
              value={toDate}
              min={fromDate || undefined}
              onChange={e => handleToChange(e.target.value)}
            />
          </Field>
          <Field label="Người thực hiện">
            <input
              className="form-input"
              name="actor"
              maxLength={150}
              placeholder="Tên, email hoặc ID"
              value={actor}
              onChange={e => setActor(e.target.value)}
            />
          </Field>
          <Field label="Đối tượng">
            <input
              className="form-input"
              name="target"
              maxLength={150}
              placeholder="Mã hoặc ID"
              value={target}
              onChange={e => setTarget(e.target.value)}
            />
          </Field>
          <SelectFilter label="Kết quả" name="outcome" choices={outcomes} value={outcome} onChange={setOutcome} />
          <div className="filter-form-actions">
            <button className="btn btn-primary" type="submit">Lọc nhật ký</button>
            <button className="btn btn-secondary" type="button" onClick={handleReset}>Xóa bộ lọc</button>
          </div>
        </div>
        {dateError && <p role="alert" style={{ color: '#dc2626', margin: '0 0 12px', fontSize: '0.88rem' }}>{dateError}</p>}
      </form>

      <LoadState resource={resource}>
        {data?.items.length ? (
          <>
            <div className="table-container">
              <table className="data-table">
                <thead>
                  <tr>
                    <th>Ngày giờ (Việt Nam)</th>
                    <th>Người thực hiện</th>
                    <th>Nhóm và thao tác</th>
                    <th>Đối tượng</th>
                    <th>Kết quả</th>
                    <th>Chi tiết</th>
                  </tr>
                </thead>
                <tbody>
                  {data.items.map(event => (
                    <tr key={event.id}>
                      <td><time dateTime={event.occurredAt}>{dateTime.format(new Date(event.occurredAt))}</time></td>
                      <td>
                        <div>{event.actor || event.actorId || '—'}</div>
                        {event.roles && <small className="business-muted">{event.roles}</small>}
                      </td>
                      <td>
                        <div>{categories[event.category] ?? event.category}</div>
                        <small className="business-muted">{actions[event.action] ?? event.action}</small>
                      </td>
                      <td>{event.target || '—'}</td>
                      <td>
                        <span className={`badge-status ${event.outcome === 'success' ? 'badge-approved' : event.outcome === 'denied' ? 'badge-pending' : 'badge-rejected'}`}>
                          {outcomes[event.outcome] ?? event.outcome} ({event.statusCode})
                        </span>
                      </td>
                      <td>
                        <button
                          type="button"
                          className="btn btn-secondary btn-sm"
                          onClick={() => setSelectedEvent(event)}
                        >
                          Xem chi tiết
                        </button>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
            <div style={{ display: 'flex', gap: 12, alignItems: 'center', marginTop: 16, flexWrap: 'wrap' }}>
              <button className="btn btn-secondary btn-sm" type="button" disabled={page <= 1} onClick={() => setPage(page - 1)}>Trang trước</button>
              <span className="business-muted">Trang {page}/{data.totalPages} · {data.totalCount} bản ghi</span>
              <button className="btn btn-secondary btn-sm" type="button" disabled={page >= data.totalPages} onClick={() => setPage(page + 1)}>Trang sau</button>
            </div>
          </>
        ) : <Empty>Chưa có hoạt động phù hợp.</Empty>}
      </LoadState>

      {selectedEvent && (() => {
        const beforeParsed = parseAuditJson(selectedEvent.before);
        const afterParsed = parseAuditJson(selectedEvent.after);
        const diffRows = buildDiffRows(beforeParsed, afterParsed);
        const hasBoth = beforeParsed != null && afterParsed != null;

        return (
          <Modal title="Chi tiết nhật ký hoạt động" onClose={() => setSelectedEvent(null)}>
            <div style={{ display: 'flex', flexDirection: 'column', gap: '16px' }}>
              <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(210px, 1fr))', gap: '10px 16px', padding: '14px', background: 'var(--color-paper-light)', borderRadius: '10px', border: '1px solid var(--color-paper-border)', fontSize: '0.86rem' }}>
                <div><strong>Thời gian (VN):</strong> {dateTime.format(new Date(selectedEvent.occurredAt))}</div>
                <div><strong>Người thực hiện:</strong> {selectedEvent.actor || selectedEvent.actorId || '—'} {selectedEvent.roles ? `(${selectedEvent.roles})` : ''}</div>
                <div><strong>Nhóm / Thao tác:</strong> {categories[selectedEvent.category] ?? selectedEvent.category} · {actions[selectedEvent.action] ?? selectedEvent.action}</div>
                <div><strong>Đối tượng:</strong> {selectedEvent.target || '—'}</div>
                <div><strong>Kết quả:</strong> {outcomes[selectedEvent.outcome] ?? selectedEvent.outcome} ({selectedEvent.statusCode})</div>
                <div><strong>Nghiệp vụ:</strong> {operationLabels[selectedEvent.operation] || selectedEvent.operation} <small className="business-muted">({selectedEvent.operation})</small></div>
              </div>

              {diffRows.length > 0 ? (
                <div>
                  <strong style={{ display: 'block', marginBottom: '8px', fontSize: '0.9rem' }}>
                    {hasBoth ? 'So sánh dữ liệu Trước và Sau thay đổi' : afterParsed != null ? 'Dữ liệu sau thao tác' : 'Dữ liệu trước thao tác'}
                  </strong>
                  <div className="table-container">
                    <table className="data-table">
                      <thead>
                        <tr>
                          <th>Trường thông tin</th>
                          {beforeParsed != null && <th>Trước khi đổi</th>}
                          {afterParsed != null && <th>Sau khi đổi</th>}
                        </tr>
                      </thead>
                      <tbody>
                        {diffRows.map(row => (
                          <tr key={row.key} style={hasBoth && row.changed ? { background: '#FFFBEB' } : undefined}>
                            <td><strong>{row.label}</strong></td>
                            {beforeParsed != null && (
                              <td style={{ overflowWrap: 'anywhere', color: hasBoth && row.changed ? '#991B1B' : undefined }}>
                                {row.beforeText}
                              </td>
                            )}
                            {afterParsed != null && (
                              <td style={{ overflowWrap: 'anywhere', fontWeight: hasBoth && row.changed ? 700 : 400, color: hasBoth && row.changed ? '#166534' : undefined }}>
                                {row.afterText}
                              </td>
                            )}
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                </div>
              ) : (
                <div style={{ display: 'grid', gap: '8px', fontSize: '0.86rem' }}>
                  {beforeParsed != null && (
                    <div><strong>Trước:</strong> <code style={{ overflowWrap: 'anywhere' }}>{String(beforeParsed)}</code></div>
                  )}
                  {afterParsed != null && (
                    <div><strong>Sau:</strong> <code style={{ overflowWrap: 'anywhere' }}>{String(afterParsed)}</code></div>
                  )}
                  {beforeParsed == null && afterParsed == null && (
                    <p className="business-muted" style={{ margin: 0 }}>Sự kiện này không ghi kèm dữ liệu chi tiết Trước/Sau.</p>
                  )}
                </div>
              )}

              {(beforeParsed != null || afterParsed != null) && (
                <details style={{ fontSize: '0.8rem' }}>
                  <summary style={{ cursor: 'pointer', color: 'var(--color-charcoal-600)' }}>Xem dữ liệu gốc (đã giải mã tiếng Việt)</summary>
                  <div style={{ display: 'grid', gap: '8px', marginTop: '8px' }}>
                    {beforeParsed != null && (
                      <pre style={{ margin: 0, padding: '10px', background: '#FAF7F2', borderRadius: '6px', overflowX: 'auto', whiteSpace: 'pre-wrap' }}>
                        Trước: {typeof beforeParsed === 'object' ? JSON.stringify(beforeParsed, null, 2) : String(beforeParsed)}
                      </pre>
                    )}
                    {afterParsed != null && (
                      <pre style={{ margin: 0, padding: '10px', background: '#FAF7F2', borderRadius: '6px', overflowX: 'auto', whiteSpace: 'pre-wrap' }}>
                        Sau: {typeof afterParsed === 'object' ? JSON.stringify(afterParsed, null, 2) : String(afterParsed)}
                      </pre>
                    )}
                  </div>
                </details>
              )}

              <div style={{ display: 'flex', justifyContent: 'flex-end' }}>
                <button type="button" className="btn btn-secondary" onClick={() => setSelectedEvent(null)}>Đóng</button>
              </div>
            </div>
          </Modal>
        );
      })()}
    </section>
  );
}

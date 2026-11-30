import { useState } from 'react';
import { backend } from '../../services/backend';
import { Empty, Field, LoadState, useData } from '../common/BusinessUI';

const categories = {
  accounts: 'Tài khoản và phân quyền', museums: 'Bảo tàng và không gian', artifacts: 'Hiện vật',
  curation: 'Kiểm duyệt nội dung', homepage: 'Trang chủ và danh mục', tours: 'Tour',
  commerce: 'Giao dịch', feedback: 'Phản hồi và khiếu nại', monitoring: 'Giám sát AI & Sự cố',
  security: 'Bảo mật',
};
const actions = {
  create: 'Tạo', update: 'Cập nhật', delete: 'Xóa hoặc vô hiệu hóa', status: 'Đổi trạng thái', assign: 'Đổi phân quyền hoặc phân công',
  submit: 'Gửi duyệt', approve: 'Phê duyệt', reject: 'Từ chối duyệt', publish: 'Xuất bản', unpublish: 'Gỡ xuất bản',
  regenerate: 'Tạo lại mã QR', cancel: 'Hủy', payment: 'Thanh toán', login: 'Đăng nhập',
};
const outcomes = { success: 'Thành công', failed: 'Thất bại', denied: 'Từ chối quyền' };
const dateTime = new Intl.DateTimeFormat('vi-VN', {
  timeZone: 'Asia/Ho_Chi_Minh', dateStyle: 'short', timeStyle: 'medium', hourCycle: 'h23',
});

function SelectFilter({ label, name, choices }) {
  return <Field label={label}><select name={name}>
    <option value="">Tất cả</option>
    {Object.entries(choices).map(([value, text]) => <option key={value} value={value}>{text}</option>)}
  </select></Field>;
}

function searchParams(form) {
  const query = new URLSearchParams();
  for (const [name, input] of new FormData(form)) {
    const value = input.trim();
    if (!value) continue;
    if (name === 'from' || name === 'to') {
      const day = new Date(`${value}T00:00:00+07:00`);
      if (name === 'to') day.setUTCDate(day.getUTCDate() + 1);
      query.set(name, day.toISOString());
    } else {
      query.set(name, value);
    }
  }
  return query.toString();
}

export default function AuditEventTable() {
  const [filters, setFilters] = useState('');
  const [page, setPage] = useState(1);
  const [fromDate, setFromDate] = useState('');
  const [dateError, setDateError] = useState('');
  const query = new URLSearchParams(filters);
  query.set('page', page);
  const resource = useData(query.toString(), signal => backend(`admin/audit-events?${query}`, { signal }));
  const data = resource.data;

  return <section className="card business-card" style={{ padding: 16 }}>
    <h3 className="card-title">Nhật ký hoạt động</h3>
    <form onSubmit={event => {
      event.preventDefault();
      const formData = new FormData(event.currentTarget);
      const fromVal = (formData.get('from') || '').toString().trim();
      const toVal = (formData.get('to') || '').toString().trim();
      if (fromVal && toVal && fromVal > toVal) {
        setDateError('Đến ngày phải lớn hơn hoặc bằng từ ngày.');
        return;
      }
      setDateError('');
      setFilters(searchParams(event.currentTarget));
      setPage(1);
      resource.reload();
    }} onReset={() => { setFilters(''); setFromDate(''); setDateError(''); setPage(1); }}>
      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(165px, 1fr))', gap: 12, marginBlock: 12 }}>
        <SelectFilter label="Nhóm hoạt động" name="category" choices={categories} />
        <SelectFilter label="Thao tác" name="action" choices={actions} />
        <Field label="Từ ngày"><input type="date" name="from" value={fromDate} onChange={e => { setFromDate(e.target.value); setDateError(''); }} /></Field>
        <Field label="Đến ngày"><input type="date" name="to" min={fromDate || undefined} onChange={() => setDateError('')} /></Field>
        <Field label="Người thực hiện"><input name="actor" maxLength={150} placeholder="Tên, email hoặc ID" /></Field>
        <Field label="Đối tượng"><input name="target" maxLength={150} placeholder="Mã hoặc ID" /></Field>
        <SelectFilter label="Kết quả" name="outcome" choices={outcomes} />
      </div>
      {dateError && <p role="alert" style={{ color: '#dc2626', margin: '0 0 12px', fontSize: '0.88rem' }}>{dateError}</p>}
      <div style={{ display: 'flex', gap: 8, marginBottom: 16 }}>
        <button className="btn btn-primary" type="submit">Lọc nhật ký</button>
        <button className="btn btn-secondary" type="reset">Xóa bộ lọc</button>
      </div>
    </form>
    <LoadState resource={resource}>
      {data?.items.length ? <>
        <div className="table-container">
          <table className="data-table">
            <thead><tr>
              <th>Ngày giờ (Việt Nam)</th><th>Người thực hiện</th><th>Nhóm và thao tác</th>
              <th>Đối tượng</th><th>Kết quả</th><th>Chi tiết</th>
            </tr></thead>
            <tbody>{data.items.map(event => <tr key={event.id}>
              <td><time dateTime={event.occurredAt}>{dateTime.format(new Date(event.occurredAt))}</time></td>
              <td>{event.actor || event.actorId || '—'}{event.roles && <div>{event.roles}</div>}</td>
              <td>{categories[event.category] ?? event.category}<div>{actions[event.action] ?? event.action}</div></td>
              <td>{event.target || '—'}</td>
              <td>{outcomes[event.outcome] ?? event.outcome} ({event.statusCode})</td>
              <td><details><summary>Xem chi tiết</summary>
                <code>{event.operation}</code>
                {event.before && <p>Trước <code style={{ overflowWrap: 'anywhere' }}>{event.before}</code></p>}
                {event.after && <p>Sau <code style={{ overflowWrap: 'anywhere' }}>{event.after}</code></p>}
              </details></td>
            </tr>)}</tbody>
          </table>
        </div>
        <div style={{ display: 'flex', gap: 12, alignItems: 'center', marginTop: 16 }}>
          <button className="btn btn-secondary" type="button" disabled={page <= 1} onClick={() => setPage(page - 1)}>Trang trước</button>
          <span>Trang {page}/{data.totalPages} · {data.totalCount} bản ghi</span>
          <button className="btn btn-secondary" type="button" disabled={page >= data.totalPages} onClick={() => setPage(page + 1)}>Trang sau</button>
        </div>
      </> : <Empty>Chưa có hoạt động phù hợp.</Empty>}
    </LoadState>
  </section>;
}

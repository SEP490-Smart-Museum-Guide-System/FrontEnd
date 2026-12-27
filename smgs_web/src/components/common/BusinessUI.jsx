import React, { useEffect, useRef, useState } from 'react';
import { createPortal } from 'react-dom';
import { Calendar } from 'lucide-react';
import { useApp } from '../../context/AppContext';
import { isoToViDate, viDateToIso } from '../../utils/viDate';

export function DateInput({
  value = '',
  onChange,
  min,
  max,
  required = false,
  name,
  placeholder = 'dd/mm/yyyy',
  'aria-label': ariaLabel
}) {
  const [editingText, setEditingText] = useState(null);
  const pickerRef = useRef(null);
  const displayValue = editingText !== null ? editingText : isoToViDate(value);

  const openPicker = e => {
    e.preventDefault();
    e.stopPropagation();
    const picker = pickerRef.current;
    if (!picker) return;
    if (typeof picker.showPicker === 'function') {
      try {
        picker.showPicker();
        return;
      } catch {
        // Fallback when showPicker is blocked
      }
    }
    picker.focus();
    picker.click();
  };

  return (
    <div className="vi-date-wrap">
      <input
        type="text"
        inputMode="numeric"
        className="form-input vi-date-text"
        name={name}
        required={required}
        aria-label={ariaLabel}
        placeholder={placeholder}
        maxLength={10}
        pattern="\d{1,2}/\d{1,2}/\d{4}"
        title="Nhập ngày theo định dạng Ngày/Tháng/Năm (ví dụ: 06/12/2026)"
        value={displayValue}
        onChange={e => {
          const next = e.target.value;
          setEditingText(next);
          if (next.trim() === '') {
            if (!required) onChange?.('');
            return;
          }
          const parsed = viDateToIso(next);
          if (parsed) {
            onChange?.(parsed);
          }
        }}
        onBlur={() => {
          if (editingText === null) return;
          const trimmed = editingText.trim();
          if (trimmed === '') {
            if (!required) onChange?.('');
            setEditingText(null);
            return;
          }
          const parsed = viDateToIso(trimmed);
          if (parsed) {
            onChange?.(parsed);
          }
          setEditingText(null);
        }}
      />
      <button
        type="button"
        className="vi-date-calendar-btn"
        aria-label={`Chọn lịch ${ariaLabel || 'ngày'}`}
        onClick={openPicker}
      >
        <Calendar size={16} />
      </button>
      <input
        ref={pickerRef}
        type="date"
        tabIndex={-1}
        aria-hidden="true"
        className="vi-date-native-picker"
        value={value || ''}
        min={min || undefined}
        max={max || undefined}
        onChange={e => {
          const nextVal = e.target.value;
          if (required && !nextVal) return;
          setEditingText(null);
          onChange?.(nextVal);
        }}
      />
    </div>
  );
}

export function useData(key, loader, initial = null) {
  const loadRef = useRef(loader); loadRef.current = loader;
  const [revision, setRevision] = useState(0);
  const [state, setState] = useState({ key: null, busy: true, data: initial, error: '' });
  useEffect(() => {
    const controller = new AbortController();
    setState({ key, busy: true, data: initial, error: '' });
    Promise.resolve().then(() => loadRef.current(controller.signal)).then(data => {
      if (!controller.signal.aborted) setState({ key, data, busy: false, error: '' });
    }).catch(e => { if (!controller.signal.aborted) setState({ key, data: initial, busy: false, error: e.message }); });
    return () => controller.abort();
  }, [key, revision]);
  return { ...(state.key === key ? state : { data: initial, busy: true, error: '' }), reload: () => setRevision(n => n + 1) };
}
export function useAction(successMessage = 'Thao tác đã hoàn tất.') {
  const { showToast } = useApp();
  const lock = useRef(false), alive = useRef(true);
  const [busy, setBusy] = useState(false), [error, setError] = useState('');
  useEffect(() => { alive.current = true; return () => { alive.current = false; }; }, []);
  const run = async (request, after) => {
    if (lock.current) return false;
    lock.current = true; setBusy(true); setError('');
    try { const data = await request(); if (successMessage) showToast(successMessage); if (alive.current) await after?.(data); return true; }
    catch (e) { if (alive.current) setError(e.message); showToast(e.message || 'Không thể hoàn tất thao tác. Vui lòng thử lại.', 'error'); return false; }
    finally { lock.current = false; if (alive.current) setBusy(false); }
  };
  return { busy, error, run };
}
export function LoadState({ resource, children }) {
  if (resource.busy) return <p role="status">Đang tải dữ liệu…</p>;
  if (resource.error) return <div role="alert"><p>{resource.error}</p><button className="btn btn-secondary" onClick={resource.reload}>Thử lại</button></div>;
  return children;
}
export function Field({ label, children }) { return <label className="form-group"><span>{label}</span>{React.isValidElement(children) ? React.cloneElement(children, { 'aria-label': children.props['aria-label'] || label }) : children}</label>; }
export function Modal({ className = '', title, onClose, busy = false, children }) {
  return createPortal(<div className="modal-overlay" onClick={() => !busy && onClose()}><section className={`modal-dialog business-modal ${className}`} role="dialog" aria-modal="true" aria-label={title} onClick={e => e.stopPropagation()}>
    <div className="modal-header"><h3>{title}</h3><button type="button" disabled={busy} aria-label="Đóng" onClick={onClose}>{className.includes('admin-form-dialog') ? '×' : 'Đóng'}</button></div><div className="modal-body">{children}</div>
  </section></div>, document.body);
}
export function ErrorNotice({ children }) { return children ? <p role="alert" className="business-error">{children}</p> : null; }
export function Empty({ children = 'Chưa có dữ liệu.' }) { return <p className="business-empty">{children}</p>; }
export function PageTitle({ children, description }) { return <div className="business-heading"><h2>{children}</h2><p>{description}</p></div>; }
export const roleLabels = { Admin: 'Quản trị viên', 'Museum Staff': 'Nhân viên bảo tàng', Staff: 'Nhân viên hệ thống', Curator: 'Giám tuyển', Visitor: 'Khách tham quan' };
export const statusLabels = { draft: 'Bản nháp', approved: 'Đã duyệt', rejected: 'Từ chối', published: 'Đã xuất bản', pending: 'Chờ xử lý', paid: 'Đã thanh toán', cancelled: 'Đã hủy', succeeded: 'Thành công', failed: 'Thất bại', in_progress: 'Đang thực hiện', completed: 'Hoàn thành' };

import React, { useState } from 'react';
import { createPortal } from 'react-dom';
import { RotateCcw, AlertTriangle, Users, CheckCircle2, X } from 'lucide-react';

const PRESET_REASONS = [
  'Sai lệch thông tin chuyên môn',
  'Cập nhật lại lộ trình trạm dừng',
  'Có hiện vật ngừng trưng bày dài hạn',
  'Phát hiện lỗi biên tập nội dung'
];

export default function WithdrawVersionModal({
  tourTitle,
  versionNo,
  activeVisitorCount = 0,
  onClose,
  onConfirm
}) {
  const [reason, setReason] = useState('');
  const [stopActiveVisits, setStopActiveVisits] = useState(false);
  const [submitting, setSubmitting] = useState(false);
  const [touched, setTouched] = useState(false);

  const trimmedReason = reason.trim();
  const isInvalid = trimmedReason.length === 0;

  async function handleSubmit(e) {
    e?.preventDefault();
    setTouched(true);
    if (isInvalid || submitting) return;
    setSubmitting(true);
    try {
      await onConfirm(trimmedReason, activeVisitorCount > 0 ? stopActiveVisits : false);
    } finally {
      setSubmitting(false);
    }
  }

  if (typeof document === 'undefined') return null;

  return createPortal(
    <div
      className="modal-overlay"
      style={{ zIndex: 10050 }}
      onClick={() => !submitting && onClose()}
    >
      <div
        className="modal-dialog"
        style={{
          maxWidth: '560px',
          width: '94vw',
          borderRadius: '16px',
          overflow: 'hidden',
          background: '#FFFFFF',
          boxShadow: '0 24px 48px rgba(44, 24, 16, 0.24)'
        }}
        onClick={(e) => e.stopPropagation()}
      >
        {/* Header */}
        <div
          style={{
            padding: '20px 24px 16px',
            borderBottom: '1px solid #EFE7E1',
            display: 'flex',
            alignItems: 'flex-start',
            justifyContent: 'space-between',
            gap: '14px',
            background: '#FCF9F6'
          }}
        >
          <div style={{ display: 'flex', alignItems: 'flex-start', gap: '12px', minWidth: 0 }}>
            <div
              style={{
                width: '40px',
                height: '40px',
                borderRadius: '12px',
                background: '#FEF2F2',
                border: '1px solid #FECACA',
                color: '#B42318',
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'center',
                flexShrink: 0
              }}
            >
              <RotateCcw size={19} />
            </div>
            <div style={{ minWidth: 0 }}>
              <div
                style={{
                  fontSize: '0.68rem',
                  fontWeight: '700',
                  letterSpacing: '0.07em',
                  textTransform: 'uppercase',
                  color: '#B42318',
                  marginBottom: '2px'
                }}
              >
                Quản trị phiên bản · Giám tuyển
              </div>
              <h3
                className="font-serif"
                style={{
                  margin: 0,
                  fontSize: '1.15rem',
                  fontWeight: '700',
                  color: '#2C1810',
                  lineHeight: 1.3
                }}
              >
                Thu hồi phiên bản v{versionNo}
              </h3>
              {tourTitle && (
                <div style={{ marginTop: '6px' }}>
                  <span
                    style={{
                      display: 'inline-block',
                      fontSize: '0.78rem',
                      fontWeight: '700',
                      padding: '2px 10px',
                      borderRadius: '999px',
                      background: '#F5EDE8',
                      color: '#6F221F'
                    }}
                  >
                    {tourTitle}
                  </span>
                </div>
              )}
            </div>
          </div>

          <button
            type="button"
            aria-label="Đóng"
            disabled={submitting}
            onClick={onClose}
            style={{
              border: '1px solid #E7DDD5',
              background: '#FFFFFF',
              color: '#6B564D',
              width: '32px',
              height: '32px',
              borderRadius: '8px',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
              cursor: 'pointer',
              flexShrink: 0
            }}
          >
            <X size={16} />
          </button>
        </div>

        {/* Body */}
        <form onSubmit={handleSubmit}>
          <div
            style={{
              padding: '20px 24px',
              display: 'flex',
              flexDirection: 'column',
              gap: '16px',
              maxHeight: '72vh',
              overflowY: 'auto'
            }}
          >
            {/* Impact summary */}
            <div
              style={{
                padding: '13px 15px',
                borderRadius: '11px',
                background: '#FFFBEB',
                border: '1px solid #FDE68A',
                display: 'flex',
                alignItems: 'flex-start',
                gap: '10px',
                fontSize: '0.8rem',
                color: '#78350F',
                lineHeight: 1.5
              }}
            >
              <AlertTriangle size={17} color="#B45309" style={{ flexShrink: 0, marginTop: '2px' }} />
              <div>
                <strong style={{ color: '#92400E', display: 'block', marginBottom: '3px' }}>
                  Tác động khi thu hồi phiên bản v{versionNo}
                </strong>
                • Phiên bản <strong>v{versionNo}</strong> sẽ bị gỡ khỏi trạng thái công khai và chuyển sang <strong>Đã thu hồi</strong>.<br />
                • Tuyến sẽ tự động lùi bản công khai về phiên bản đã duyệt hợp lệ gần nhất (nếu có).
                {activeVisitorCount > 0 && (
                  <>
                    <br />• Nếu chọn dừng lượt đang đi, khách sẽ nhận pop-up thông báo kèm nút <strong>Chuyển sang bản mới nhất</strong> (nếu còn bản công khai khác).
                  </>
                )}
              </div>
            </div>

            {/* Active visitors handling */}
            {activeVisitorCount > 0 ? (
              <div
                style={{
                  padding: '14px 16px',
                  borderRadius: '12px',
                  background: '#FEF2F2',
                  border: '1px solid #FECACA',
                  display: 'flex',
                  flexDirection: 'column',
                  gap: '10px'
                }}
              >
                <div
                  style={{
                    display: 'flex',
                    alignItems: 'center',
                    gap: '8px',
                    fontSize: '0.82rem',
                    fontWeight: '700',
                    color: '#991B1B'
                  }}
                >
                  <Users size={15} />
                  <span>Đang có {activeVisitorCount} khách tham quan phiên bản v{versionNo}</span>
                </div>

                <label
                  style={{
                    display: 'flex',
                    alignItems: 'flex-start',
                    gap: '10px',
                    padding: '10px 12px',
                    borderRadius: '9px',
                    background: '#FFFFFF',
                    border: !stopActiveVisits ? '1.5px solid #6F221F' : '1px solid #E5D8D0',
                    cursor: 'pointer'
                  }}
                >
                  <input
                    type="radio"
                    name="stopActiveOption"
                    checked={!stopActiveVisits}
                    onChange={() => setStopActiveVisits(false)}
                    style={{ marginTop: '3px' }}
                  />
                  <div>
                    <div style={{ fontSize: '0.82rem', fontWeight: '700', color: '#2C1810' }}>
                      Cho khách đi nốt phiên bản hiện tại (Khuyến nghị)
                    </div>
                    <div style={{ fontSize: '0.75rem', color: '#6B564D', marginTop: '2px' }}>
                      Chỉ chặn khách mới bắt đầu v{versionNo}; khách đang tham quan vẫn hoàn thành lượt hiện tại bình thường.
                    </div>
                  </div>
                </label>

                <label
                  style={{
                    display: 'flex',
                    alignItems: 'flex-start',
                    gap: '10px',
                    padding: '10px 12px',
                    borderRadius: '9px',
                    background: '#FFFFFF',
                    border: stopActiveVisits ? '1.5px solid #B42318' : '1px solid #E5D8D0',
                    cursor: 'pointer'
                  }}
                >
                  <input
                    type="radio"
                    name="stopActiveOption"
                    checked={stopActiveVisits}
                    onChange={() => setStopActiveVisits(true)}
                    style={{ marginTop: '3px' }}
                  />
                  <div>
                    <div style={{ fontSize: '0.82rem', fontWeight: '700', color: '#B42318' }}>
                      Dừng ngay lượt đang đi & gợi ý chuyển sang bản mới nhất
                    </div>
                    <div style={{ fontSize: '0.75rem', color: '#7F1D1D', marginTop: '2px' }}>
                      Chỉ dùng khi nội dung sai sót nghiêm trọng; hệ thống sẽ kết thúc lượt đang đi, gửi thông báo ngay và gợi ý khách chuyển sang bản mới nhất (nếu có).
                    </div>
                  </div>
                </label>
              </div>
            ) : (
              <div
                style={{
                  padding: '10px 14px',
                  borderRadius: '10px',
                  background: '#F0FDF4',
                  border: '1px solid #BBF7D0',
                  display: 'flex',
                  alignItems: 'center',
                  gap: '8px',
                  fontSize: '0.8rem',
                  color: '#166534'
                }}
              >
                <CheckCircle2 size={16} style={{ flexShrink: 0 }} />
                <span>Hiện không có khách nào đang tham quan phiên bản v{versionNo}.</span>
              </div>
            )}

            {/* Reason Input */}
            <div>
              <label
                style={{
                  display: 'block',
                  fontSize: '0.82rem',
                  fontWeight: '700',
                  color: '#2C1810',
                  marginBottom: '8px'
                }}
              >
                Lý do thu hồi <span style={{ color: '#B42318' }}>*</span>
              </label>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: '6px', marginBottom: '10px' }}>
                {PRESET_REASONS.map((preset) => {
                  const active = reason === preset;
                  return (
                    <button
                      key={preset}
                      type="button"
                      onClick={() => {
                        setReason(preset);
                        setTouched(true);
                      }}
                      style={{
                        padding: '4px 10px',
                        borderRadius: '999px',
                        fontSize: '0.75rem',
                        fontWeight: active ? '700' : '500',
                        cursor: 'pointer',
                        border: active ? '1px solid #6F221F' : '1px solid #E5D8D0',
                        background: active ? '#6F221F' : '#FAF7F5',
                        color: active ? '#FFFFFF' : '#5C4A42'
                      }}
                    >
                      {preset}
                    </button>
                  );
                })}
              </div>
              <textarea
                className="form-input"
                rows={3}
                maxLength={1000}
                autoFocus
                value={reason}
                onChange={(e) => setReason(e.target.value)}
                onBlur={() => setTouched(true)}
                placeholder="Nhập lý do thu hồi cụ thể để lưu vào lịch sử phiên bản và gửi thông báo cho nhân viên…"
                style={{
                  width: '100%',
                  resize: 'vertical',
                  fontSize: '0.84rem',
                  borderColor: touched && isInvalid ? '#DC2626' : undefined
                }}
              />
              {touched && isInvalid && (
                <div style={{ fontSize: '0.75rem', color: '#DC2626', marginTop: '4px', fontWeight: '500' }}>
                  Vui lòng nhập hoặc chọn lý do thu hồi phiên bản.
                </div>
              )}
            </div>
          </div>

          {/* Footer */}
          <div
            style={{
              padding: '14px 24px',
              borderTop: '1px solid #EFE7E1',
              background: '#FCF9F6',
              display: 'flex',
              justifyContent: 'flex-end',
              alignItems: 'center',
              gap: '10px'
            }}
          >
            <button
              type="button"
              className="btn btn-secondary"
              disabled={submitting}
              onClick={onClose}
            >
              Hủy bỏ
            </button>
            <button
              type="submit"
              className="btn btn-primary"
              disabled={submitting || isInvalid}
              style={{
                background: '#B42318',
                borderColor: '#B42318',
                display: 'inline-flex',
                alignItems: 'center',
                gap: '6px'
              }}
            >
              <RotateCcw size={14} />
              {submitting ? 'Đang thu hồi…' : `Xác nhận thu hồi v${versionNo}`}
            </button>
          </div>
        </form>
      </div>
    </div>,
    document.body
  );
}

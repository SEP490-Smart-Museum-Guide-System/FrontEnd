import React, { useRef, useState } from 'react';
import {
  FileText,
  Upload,
  MapPin,
  Quote,
  X,
  Sparkles,
  CheckCircle2,
  Paperclip,
  BookOpen,
  Send,
  Loader2,
  Clock,
} from 'lucide-react';
import EvidenceViewer from '../common/EvidenceViewer';

const ALLOWED_EVIDENCE_RE = /\.(pdf|docx|txt|png|jpe?g|webp)$/i;

function validateEvidenceFile(file) {
  if (!file || file.size === 0) throw new Error('Vui lòng chọn tệp tài liệu không rỗng.');
  if (!ALLOWED_EVIDENCE_RE.test(file.name)) {
    throw new Error('Chỉ hỗ trợ tài liệu chứng minh định dạng PDF, DOCX, TXT hoặc ảnh PNG/JPG/WebP.');
  }
  const maxMb = /\.txt$/i.test(file.name) ? 5 : 20;
  if (file.size > maxMb * 1024 * 1024) {
    throw new Error(`Tệp tài liệu tối đa ${maxMb} MB.`);
  }
}

export default function EvidenceAttachmentPanel({
  value,
  savedDocuments = [],
  aiQuotes = [],
  existingTargets = [],
  disabled = false,
  required = false,
  supplementBusy = false,
  supplementError = '',
  supplementSuccess = '',
  onChange,
  onApplyTextToAiSource,
  onSubmitSupplemental,
}) {
  const fileInputRef = useRef(null);
  const [txtBuffer, setTxtBuffer] = useState('');
  const [collapsed, setCollapsed] = useState(false);
  const [userSelectedCodes, setUserSelectedCodes] = useState(null);

  const hasFile = Boolean(value.localFile || value.fileUrl);
  const hasDetails = Boolean(hasFile || value.location.trim() || value.excerpt.trim());
  const missingTargets = existingTargets.filter(t => !t.hasEvidence);
  const pendingEvidenceTargets = existingTargets.filter(t => t.pendingWithEvidence);
  const defaultCodes = (missingTargets.length > 0 ? missingTargets : existingTargets).map(t => t.code);
  const availableCodeSet = new Set(existingTargets.map(t => t.code));
  const selectedCodes = userSelectedCodes !== null
    ? userSelectedCodes.filter(code => availableCodeSet.has(code))
    : defaultCodes;
  const activeTargets = existingTargets.filter(t => selectedCodes.includes(t.code));

  function toggleTargetCode(code) {
    const current = new Set(selectedCodes);
    if (current.has(code)) current.delete(code);
    else current.add(code);
    setUserSelectedCodes(existingTargets.map(t => t.code).filter(c => current.has(c)));
  }

  async function handleFileSelect(event) {
    const file = event.target.files?.[0];
    event.target.value = '';
    if (!file) return;
    try {
      validateEvidenceFile(file);
      setTxtBuffer('');
      if (/\.txt$/i.test(file.name)) {
        try {
          const text = await file.text();
          setTxtBuffer(text.trim().slice(0, 6000));
        } catch {
          setTxtBuffer('');
        }
      }
      onChange({
        ...value,
        localFile: file,
        fileUrl: '',
        fileName: file.name,
        fileError: '',
      });
    } catch (err) {
      onChange({ ...value, fileError: err.message || 'Tệp tài liệu không hợp lệ.' });
    }
  }

  function selectExistingDocument(mediaId) {
    if (!mediaId) {
      onChange({ ...value, localFile: null, fileUrl: '', fileName: '', fileError: '' });
      return;
    }
    const doc = savedDocuments.find(d => String(d.id) === String(mediaId));
    if (!doc) return;
    setTxtBuffer('');
    onChange({
      ...value,
      localFile: null,
      fileUrl: doc.fileUrl,
      fileName: doc.fileName || doc.title || `Tài liệu #${doc.id}`,
      fileError: '',
    });
  }

  function clearFile() {
    setTxtBuffer('');
    onChange({ ...value, localFile: null, fileUrl: '', fileName: '', fileError: '' });
  }

  function applyAiQuotes() {
    const unique = [...new Set(aiQuotes.map(q => (q || '').trim()).filter(Boolean))];
    if (!unique.length) return;
    onChange({ ...value, excerpt: unique.join('\n\n').slice(0, 10000) });
  }

  const selectedSavedDocId = !value.localFile && value.fileUrl
    ? (savedDocuments.find(d => d.fileUrl === value.fileUrl || value.fileUrl.endsWith(`/media/${d.id}/file`))?.id || '')
    : '';

  return (
    <section className="card business-card studio-evidence-card" aria-label="Hồ sơ tài liệu chứng minh nguồn gốc">
      <div className="studio-evidence-head">
        <div className="studio-evidence-title-group">
          <div className="studio-evidence-title-row">
            <BookOpen size={18} color="var(--color-burgundy-900)" />
            <h2>Tài liệu chứng minh nguồn (Evidence)</h2>
            {hasDetails ? (
              <span className="studio-chip studio-chip-ok">
                <CheckCircle2 size={12} />
                {hasFile
                  ? `Đã gắn tệp${value.location.trim() ? ' · Có vị trí' : ''}`
                  : 'Đã ghi trích dẫn nguồn'}
              </span>
            ) : required ? (
              <span className="studio-chip studio-chip-danger">Bắt buộc với nội dung AI</span>
            ) : (
              <span className="studio-chip studio-chip-warn">Khuyến nghị đính kèm cho Giám tuyển đối chiếu</span>
            )}
          </div>
          <p className="studio-evidence-sub">
            {required
              ? 'Nội dung do AI tạo bắt buộc phải có ít nhất một bằng chứng nguồn gốc (tệp nguồn PDF/DOCX/TXT/ảnh, vị trí trong tài liệu hoặc đoạn trích gốc) trước khi gửi Giám tuyển phê duyệt. Áp dụng chung cho cả bản VI & EN.'
              : 'Đính kèm tài liệu gốc (hồ sơ khoa học, sách, PDF, DOCX, TXT hoặc ảnh chụp bảng tư liệu) và chỉ rõ vị trí đoạn trích để Giám tuyển kiểm chứng tính xác thực. Áp dụng chung cho cả bản VI & EN khi gửi duyệt.'}
          </p>
        </div>
        <button
          type="button"
          className="btn btn-secondary btn-sm"
          aria-expanded={!collapsed}
          onClick={() => setCollapsed(v => !v)}
        >
          {collapsed ? 'Mở khung tài liệu' : 'Thu gọn'}
        </button>
      </div>

      {!collapsed && (
        <div className="studio-evidence-body">
          <div className="studio-evidence-upload-row">
            <input
              ref={fileInputRef}
              type="file"
              accept=".pdf,.docx,.txt,.png,.jpg,.jpeg,.webp"
              hidden
              disabled={disabled}
              onChange={handleFileSelect}
            />
            <button
              type="button"
              className="btn btn-secondary btn-sm"
              disabled={disabled}
              onClick={() => fileInputRef.current?.click()}
            >
              <Upload size={15} /> {hasFile ? 'Đổi tệp tài liệu nguồn' : 'Tải lên tệp nguồn (PDF, DOCX, TXT, Ảnh)'}
            </button>

            {savedDocuments.length > 0 && (
              <label className="studio-evidence-saved-select">
                <span>Hoặc dùng tệp đã lưu:</span>
                <select
                  className="form-select"
                  disabled={disabled}
                  value={selectedSavedDocId}
                  onChange={e => selectExistingDocument(e.target.value)}
                >
                  <option value="">-- Chọn tài liệu hiện có ({savedDocuments.length}) --</option>
                  {savedDocuments.map(doc => (
                    <option key={doc.id} value={doc.id}>
                      {doc.fileName || doc.title || `Tài liệu #${doc.id}`}
                    </option>
                  ))}
                </select>
              </label>
            )}

            {hasFile && (
              <span className="studio-evidence-file-pill">
                <Paperclip size={13} />
                <span title={value.fileName}>{value.fileName}</span>
                <button
                  type="button"
                  className="studio-evidence-clear"
                  aria-label="Gỡ tệp tài liệu chứng minh"
                  disabled={disabled}
                  onClick={clearFile}
                >
                  <X size={13} />
                </button>
              </span>
            )}

            {txtBuffer && typeof onApplyTextToAiSource === 'function' && (
              <button
                type="button"
                className="btn btn-secondary btn-sm"
                disabled={disabled}
                onClick={() => onApplyTextToAiSource(txtBuffer)}
              >
                <Sparkles size={14} /> Nạp nội dung TXT vào tư liệu nguồn AI
              </button>
            )}
          </div>

          {value.fileError && <p role="alert" className="studio-manual-error">{value.fileError}</p>}

          <div className="studio-evidence-fields">
            <div className="studio-field">
              <div className="studio-field-head">
                <label className="form-label" htmlFor="evidence-location-input">
                  <MapPin size={13} style={{ verticalAlign: 'text-bottom', marginRight: 4 }} />
                  Vị trí đoạn thông tin trong tài liệu
                </label>
                <span className="studio-field-count">{value.location.length}/500</span>
              </div>
              <input
                id="evidence-location-input"
                className="form-input"
                maxLength={500}
                disabled={disabled}
                value={value.location}
                placeholder="VD: Trang 12, mục II.3, đoạn 2 – Hồ sơ di vật Bảo tàng Lịch sử…"
                onChange={e => onChange({ ...value, location: e.target.value })}
              />
            </div>

            <div className="studio-field">
              <div className="studio-field-head">
                <label className="form-label" htmlFor="evidence-excerpt-input">
                  <Quote size={13} style={{ verticalAlign: 'text-bottom', marginRight: 4 }} />
                  Đoạn trích gốc từ tài liệu nguồn
                </label>
                <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
                  {aiQuotes.length > 0 && (
                    <button
                      type="button"
                      className="studio-link-btn"
                      disabled={disabled}
                      onClick={applyAiQuotes}
                    >
                      <FileText size={12} style={{ verticalAlign: 'text-bottom', marginRight: 3 }} />
                      Lấy trích dẫn từ AI ({aiQuotes.length})
                    </button>
                  )}
                  <span className="studio-field-count">{value.excerpt.length}/10.000</span>
                </div>
              </div>
              <textarea
                id="evidence-excerpt-input"
                className="form-input"
                rows={3}
                maxLength={10000}
                disabled={disabled}
                value={value.excerpt}
                placeholder="Dán nguyên văn đoạn nội dung gốc nằm tại vị trí trên trong tài liệu để Giám tuyển đối chiếu trực tiếp…"
                onChange={e => onChange({ ...value, excerpt: e.target.value })}
              />
            </div>
          </div>

          {hasFile && (
            <EvidenceViewer
              fileUrl={value.fileUrl}
              localFile={value.localFile}
              fileName={value.fileName}
              location={value.location}
              excerpt={value.excerpt}
              defaultOpen={false}
              title="Xem trước tệp chứng minh sẽ gửi kèm cho Giám tuyển"
            />
          )}

          {existingTargets.length > 0 && typeof onSubmitSupplemental === 'function' && (
            <div className="studio-evidence-supplement" aria-label="Gửi duyệt bổ sung tài liệu chứng minh nguồn">
              <div className="studio-evidence-supplement-row">
                <div className="studio-evidence-supplement-info">
                  <div className="studio-evidence-supplement-title">
                    <span>
                      {missingTargets.length > 0
                        ? 'Gửi duyệt bổ sung nguồn (Evidence) cho nội dung hiện có'
                        : 'Cập nhật nguồn (Evidence) & gửi duyệt lại cho nội dung hiện có'}
                    </span>
                    {pendingEvidenceTargets.length > 0 && (
                      <span className="studio-chip studio-chip-ok">
                        <Clock size={11} />
                        Đang chờ duyệt bản có nguồn: {pendingEvidenceTargets.map(t => `${t.shortLabel} v${t.pendingWithEvidence.versionNo}`).join(', ')}
                      </span>
                    )}
                  </div>
                  <p className="studio-evidence-supplement-hint">
                    {hasDetails
                      ? 'Giữ nguyên toàn bộ nội dung thuyết minh và audio đã lưu, tạo phiên bản bổ sung tài liệu nguồn để Giám tuyển đối chiếu phê duyệt.'
                      : 'Tải lên tệp nguồn, nhập vị trí hoặc đoạn trích gốc ở trên để gửi duyệt bổ sung trực tiếp mà không cần soạn lại nội dung.'}
                  </p>
                  <div className="studio-evidence-targets" role="group" aria-label="Chọn phiên bản ngôn ngữ áp dụng bổ sung nguồn">
                    {existingTargets.map(target => {
                      const checked = selectedCodes.includes(target.code);
                      return (
                        <label
                          key={target.code}
                          className={`studio-evidence-target-chip ${checked ? 'is-selected' : ''}`}
                        >
                          <input
                            type="checkbox"
                            checked={checked}
                            disabled={disabled || supplementBusy}
                            onChange={() => toggleTargetCode(target.code)}
                          />
                          <span>{target.shortLabel} · v{target.version.versionNo}</span>
                          <span className={`studio-evidence-target-tag ${target.hasEvidence ? 'is-ok' : ''}`}>
                            {target.hasEvidence ? 'Đã có nguồn' : 'Chưa có nguồn'}
                          </span>
                        </label>
                      );
                    })}
                  </div>
                </div>

                <div className="studio-evidence-supplement-actions">
                  <button
                    type="button"
                    className="btn btn-primary btn-sm"
                    disabled={disabled || supplementBusy || !hasDetails || activeTargets.length === 0}
                    onClick={() => onSubmitSupplemental(activeTargets.map(t => t.code))}
                  >
                    {supplementBusy ? <Loader2 size={14} className="spin-animation" /> : <Send size={14} />}
                    {supplementBusy
                      ? 'Đang gửi duyệt bổ sung…'
                      : activeTargets.length > 0
                        ? `Gửi duyệt bổ sung nguồn (${activeTargets.map(t => `${t.shortLabel} v${t.version.versionNo}`).join(' + ')})`
                        : 'Gửi duyệt bổ sung nguồn'}
                  </button>
                </div>
              </div>

              {supplementError && <p role="alert" className="studio-manual-error" style={{ margin: 0 }}>{supplementError}</p>}
              {supplementSuccess && (
                <p role="status" className="studio-evidence-success">
                  <CheckCircle2 size={14} style={{ flexShrink: 0 }} />
                  <span>{supplementSuccess}</span>
                </p>
              )}
            </div>
          )}
        </div>
      )}
    </section>
  );
}

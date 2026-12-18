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
  standalone = false,
  disabled = false,
  required = false,
  defaultCollapsed = false,
  supplementBusy = false,
  supplementError = '',
  supplementSuccess = '',
  onChange,
  onApplyTextToAiSource,
  onSubmitSupplemental,
}) {
  const fileInputRef = useRef(null);
  const [txtBuffer, setTxtBuffer] = useState('');
  const [collapsed, setCollapsed] = useState(defaultCollapsed);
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
    <section className="card business-card studio-evidence-card" aria-label="Tài liệu nguồn gốc">
      <div className="studio-evidence-head">
        <div className="studio-evidence-title-group">
          <div className="studio-evidence-title-row">
            <BookOpen size={19} color="var(--color-burgundy-900)" />
            <h2>Tài liệu nguồn gốc</h2>
            {hasDetails ? (
              <span className="studio-chip studio-chip-ok">
                <CheckCircle2 size={13} />
                {hasFile
                  ? `Đã chọn tệp${value.location.trim() ? ' · Đã ghi số trang' : ''}`
                  : 'Đã nhập đoạn trích gốc'}
              </span>
            ) : required ? (
              <span className="studio-chip studio-chip-danger">Bắt buộc khi nhờ AI viết</span>
            ) : (
              <span className="studio-chip studio-chip-warn">Không bắt buộc (nên có)</span>
            )}
          </div>
          <p className="studio-evidence-sub">
            {required
              ? 'Vì dùng AI viết, bạn cần gửi kèm ít nhất 1 bằng chứng nguồn (chọn tệp sách/ảnh chụp bảng giới thiệu, ghi số trang hoặc dán đoạn văn gốc) để Giám tuyển đối chiếu.'
              : 'Chọn tệp tài liệu (PDF, Word, ảnh chụp bảng giới thiệu…) hoặc chép đoạn văn gốc để Giám tuyển dễ kiểm tra thông tin. Dùng chung cho cả tiếng Việt và tiếng Anh.'}
          </p>
        </div>
        {!standalone && (
          <button
            type="button"
            className="btn btn-secondary btn-sm"
            aria-expanded={!collapsed}
            onClick={() => setCollapsed(v => !v)}
          >
            {collapsed ? 'Mở đính kèm tài liệu' : 'Ẩn bớt'}
          </button>
        )}
      </div>

      {(!collapsed || standalone) && (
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
              <Upload size={15} /> {hasFile ? 'Chọn tệp khác' : 'Chọn tệp tài liệu (PDF, Word, ảnh chụp…)'}
            </button>

            {savedDocuments.length > 0 && (
              <label className="studio-evidence-saved-select">
                <span>Hoặc dùng tệp đã tải lên trước đó:</span>
                <select
                  className="form-select"
                  disabled={disabled}
                  value={selectedSavedDocId}
                  onChange={e => selectExistingDocument(e.target.value)}
                >
                  <option value="">-- Chọn tệp đã lưu ({savedDocuments.length}) --</option>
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
                  aria-label="Gỡ tệp tài liệu"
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
                <Sparkles size={14} /> Dùng nội dung tệp này cho AI viết
              </button>
            )}
          </div>

          {value.fileError && <p role="alert" className="studio-manual-error">{value.fileError}</p>}

          <div className="studio-evidence-fields">
            <div className="studio-field">
              <div className="studio-field-head">
                <label className="form-label" htmlFor="evidence-location-input">
                  <MapPin size={14} style={{ verticalAlign: 'text-bottom', marginRight: 4 }} />
                  Ghi rõ số trang / mục trong tài liệu (nếu có)
                </label>
                <span className="studio-field-count">{value.location.length}/500</span>
              </div>
              <input
                id="evidence-location-input"
                className="form-input"
                maxLength={500}
                disabled={disabled}
                value={value.location}
                placeholder="Ví dụ: Trang 12, mục 2 – Hồ sơ hiện vật bảo tàng…"
                onChange={e => onChange({ ...value, location: e.target.value })}
              />
            </div>

            <div className="studio-field">
              <div className="studio-field-head">
                <label className="form-label" htmlFor="evidence-excerpt-input">
                  <Quote size={14} style={{ verticalAlign: 'text-bottom', marginRight: 4 }} />
                  Chép đoạn văn gốc để Giám tuyển đối chiếu (nếu có)
                </label>
                <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
                  {aiQuotes.length > 0 && (
                    <button
                      type="button"
                      className="studio-link-btn"
                      disabled={disabled}
                      onClick={applyAiQuotes}
                    >
                      <FileText size={13} style={{ verticalAlign: 'text-bottom', marginRight: 3 }} />
                      Lấy đoạn trích AI tìm được ({aiQuotes.length})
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
                placeholder="Dán hoặc gõ lại đoạn thông tin gốc từ sách, bảng tên hiện vật…"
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
              title="Xem trước tệp tài liệu sẽ gửi kèm cho Giám tuyển"
            />
          )}

          {standalone && existingTargets.length === 0 && (
            <div className="studio-evidence-supplement">
              <p className="studio-evidence-supplement-hint" style={{ margin: 0 }}>
                Hiện vật này chưa có lời giới thiệu nào được lưu. Hãy quay lại <strong>Bước 2</strong> để tự viết hoặc nhờ AI viết lời giới thiệu trước, rồi đính kèm tài liệu này.
              </p>
            </div>
          )}

          {existingTargets.length > 0 && typeof onSubmitSupplemental === 'function' && (
            <div className="studio-evidence-supplement" aria-label="Gửi tài liệu nguồn cho nội dung đang có">
              <div className="studio-evidence-supplement-row">
                <div className="studio-evidence-supplement-info">
                  <div className="studio-evidence-supplement-title">
                    <span>
                      {missingTargets.length > 0
                        ? 'Chọn bản muốn gửi kèm tài liệu nguồn'
                        : 'Cập nhật tài liệu nguồn cho nội dung đang có'}
                    </span>
                    {pendingEvidenceTargets.length > 0 && (
                      <span className="studio-chip studio-chip-ok">
                        <Clock size={12} />
                        Đang chờ duyệt: {pendingEvidenceTargets.map(t => `${t.label} (Bản ${t.pendingWithEvidence.versionNo})`).join(', ')}
                      </span>
                    )}
                  </div>
                  <p className="studio-evidence-supplement-hint">
                    {hasDetails
                      ? 'Chữ và giọng đọc cũ được giữ nguyên 100%, chỉ gửi thêm tài liệu nguồn ở trên để Giám tuyển duyệt.'
                      : 'Hãy chọn tệp tài liệu, ghi số trang hoặc dán đoạn văn gốc ở trên rồi bấm nút gửi bên phải.'}
                  </p>
                  <div className="studio-evidence-targets" role="group" aria-label="Chọn ngôn ngữ cần gửi kèm tài liệu">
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
                          <span>{target.code === 'en' ? 'Tiếng Anh' : 'Tiếng Việt'} (Bản {target.version.versionNo})</span>
                          <span className={`studio-evidence-target-tag ${target.hasEvidence ? 'is-ok' : ''}`}>
                            {target.hasEvidence ? 'Đã có tài liệu' : 'Chưa có tài liệu'}
                          </span>
                        </label>
                      );
                    })}
                  </div>
                </div>

                <div className="studio-evidence-supplement-actions">
                  <button
                    type="button"
                    className="btn btn-primary"
                    disabled={disabled || supplementBusy || !hasDetails || activeTargets.length === 0}
                    onClick={() => onSubmitSupplemental(activeTargets.map(t => t.code))}
                  >
                    {supplementBusy ? <Loader2 size={16} className="spin-animation" /> : <Send size={16} />}
                    {supplementBusy
                      ? 'Đang gửi cho Giám tuyển…'
                      : activeTargets.length > 0
                        ? `Gửi tài liệu cho Giám tuyển (${activeTargets.map(t => (t.code === 'en' ? 'Tiếng Anh' : 'Tiếng Việt')).join(' + ')})`
                        : 'Gửi tài liệu cho Giám tuyển'}
                  </button>
                </div>
              </div>

              {supplementError && <p role="alert" className="studio-manual-error" style={{ margin: 0 }}>{supplementError}</p>}
              {supplementSuccess && (
                <p role="status" className="studio-evidence-success">
                  <CheckCircle2 size={15} style={{ flexShrink: 0 }} />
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

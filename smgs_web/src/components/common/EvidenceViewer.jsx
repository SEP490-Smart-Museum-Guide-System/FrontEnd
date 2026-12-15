import React, { useEffect, useMemo, useState } from 'react';
import {
  FileText,
  MapPin,
  Quote,
  Eye,
  EyeOff,
  ExternalLink,
  Download,
  AlertTriangle,
  CheckCircle2,
  FileImage,
  FileCode2,
} from 'lucide-react';
import { mediaApi } from '../../services/mediaApi';

function extractArtifactMediaPath(rawUrl) {
  if (!rawUrl) return null;
  try {
    const parsed = new URL(rawUrl, window.location.origin);
    const match = parsed.pathname.match(/^\/api\/artifacts\/(\d+)\/media\/(\d+)\/file$/);
    return match ? `artifacts/${match[1]}/media/${match[2]}/file` : null;
  } catch {
    return null;
  }
}

function detectFileKind(fileName = '', mimeType = '') {
  const lowerName = (fileName || '').toLowerCase();
  const lowerMime = (mimeType || '').toLowerCase();
  if (lowerMime.includes('pdf') || lowerName.endsWith('.pdf')) return 'pdf';
  if (lowerMime.startsWith('image/') || /\.(png|jpe?g|webp)$/.test(lowerName)) return 'image';
  if (lowerMime.startsWith('text/') || lowerName.endsWith('.txt')) return 'txt';
  if (lowerMime.includes('wordprocessingml') || lowerName.endsWith('.docx')) return 'docx';
  return 'other';
}

function splitWithHighlight(fullText, excerpt) {
  const needle = (excerpt || '').trim();
  if (!fullText || needle.length < 8) return { found: false, parts: [{ text: fullText, match: false }] };
  const lowerText = fullText.toLowerCase();
  const lowerNeedle = needle.toLowerCase();
  let index = lowerText.indexOf(lowerNeedle);
  let matchLength = needle.length;

  // Fallback: match the first meaningful sentence/phrase (at least 18 chars) when full excerpt has line-wrap differences.
  if (index === -1) {
    const firstLine = needle.split(/\r?\n/).map(s => s.trim()).find(s => s.length >= 18);
    if (firstLine) {
      index = lowerText.indexOf(firstLine.toLowerCase());
      matchLength = firstLine.length;
    }
  }
  if (index === -1) return { found: false, parts: [{ text: fullText, match: false }] };
  return {
    found: true,
    parts: [
      { text: fullText.slice(0, index), match: false },
      { text: fullText.slice(index, index + matchLength), match: true },
      { text: fullText.slice(index + matchLength), match: false },
    ].filter(p => p.text.length > 0),
  };
}

export default function EvidenceViewer({
  fileUrl = '',
  localFile = null,
  fileName = '',
  location = '',
  excerpt = '',
  defaultOpen = false,
  showMissingWarning = false,
  blockMissing = false,
  title = 'Tài liệu chứng minh nguồn gốc (Evidence)',
}) {
  const hasFile = Boolean(localFile || fileUrl);
  const hasAnyEvidence = Boolean(hasFile || location?.trim() || excerpt?.trim());
  const displayFileName = fileName || localFile?.name || (fileUrl ? 'Tài liệu nguồn đính kèm' : '');
  const apiPath = useMemo(() => extractArtifactMediaPath(fileUrl), [fileUrl]);

  const sourceKey = `${fileUrl || ''}:${localFile?.name || ''}:${localFile?.size || 0}:${defaultOpen ? '1' : '0'}`;
  const [toggleOverride, setToggleOverride] = useState({ key: sourceKey, open: null });
  const previewOpen = hasFile && (toggleOverride.key === sourceKey && toggleOverride.open !== null
    ? toggleOverride.open
    : Boolean(defaultOpen));
  const [blobUrl, setBlobUrl] = useState('');
  const [blobMime, setBlobMime] = useState(localFile?.type || '');
  const [textContent, setTextContent] = useState('');
  const [loading, setLoading] = useState(false);
  const [loadError, setLoadError] = useState('');

  const fileKind = detectFileKind(displayFileName, blobMime || localFile?.type);

  useEffect(() => {
    if (!hasFile || !previewOpen) return undefined;
    let revokedUrl = '';
    const controller = new AbortController();

    async function loadPreview() {
      setLoading(true);
      setLoadError('');
      setTextContent('');
      try {
        let blob;
        if (localFile) {
          blob = localFile;
        } else if (apiPath) {
          blob = await mediaApi(apiPath, { blob: true, signal: controller.signal });
        } else {
          setBlobUrl(fileUrl);
          setLoading(false);
          return;
        }
        if (controller.signal.aborted) return;
        const mime = blob.type || localFile?.type || '';
        setBlobMime(mime);
        const kind = detectFileKind(displayFileName, mime);
        if (kind === 'txt') {
          const txt = await blob.text();
          if (!controller.signal.aborted) setTextContent(txt);
        }
        revokedUrl = URL.createObjectURL(blob);
        if (!controller.signal.aborted) setBlobUrl(revokedUrl);
      } catch (err) {
        if (!controller.signal.aborted) {
          setLoadError(err?.message || 'Không tải được tệp tài liệu chứng minh.');
        }
      } finally {
        if (!controller.signal.aborted) setLoading(false);
      }
    }

    loadPreview();
    return () => {
      controller.abort();
      if (revokedUrl) URL.revokeObjectURL(revokedUrl);
    };
  }, [hasFile, previewOpen, localFile, apiPath, fileUrl, displayFileName]);

  async function openOrDownload(downloadOnly = false) {
    try {
      let url = blobUrl;
      let tempUrl = '';
      if (!url) {
        if (localFile) {
          tempUrl = URL.createObjectURL(localFile);
          url = tempUrl;
        } else if (apiPath) {
          const blob = await mediaApi(apiPath, { blob: true });
          tempUrl = URL.createObjectURL(blob);
          url = tempUrl;
        } else {
          url = fileUrl;
        }
      }
      if (downloadOnly) {
        const a = document.createElement('a');
        a.href = url;
        a.download = displayFileName || 'tai-lieu-chung-minh';
        document.body.appendChild(a);
        a.click();
        a.remove();
      } else {
        window.open(url, '_blank', 'noopener,noreferrer');
      }
      if (tempUrl) {
        setTimeout(() => URL.revokeObjectURL(tempUrl), 60000);
      }
    } catch (err) {
      setLoadError(err?.message || 'Không thể mở tệp tài liệu.');
    }
  }

  const highlightedTxt = useMemo(
    () => (fileKind === 'txt' && textContent ? splitWithHighlight(textContent, excerpt) : null),
    [fileKind, textContent, excerpt]
  );

  if (!hasAnyEvidence) {
    if (!showMissingWarning && !blockMissing) return null;
    return (
      <div className={`evidence-viewer is-missing${blockMissing ? ' is-blocking' : ''}`} role={blockMissing ? 'alert' : 'status'}>
        <AlertTriangle size={16} />
        <div>
          <strong>
            {blockMissing
              ? 'Nội dung AI thiếu tài liệu chứng minh nguồn gốc — Không thể phê duyệt'
              : 'Chưa đính kèm tài liệu chứng minh nguồn gốc (Evidence)'}
          </strong>
          <p>
            {blockMissing
              ? 'Nội dung do AI tạo bắt buộc phải có tệp tài liệu nguồn, vị trí đối chiếu hoặc đoạn trích gốc trước khi xuất bản. Giám tuyển vui lòng từ chối hồ sơ để nhân viên bổ sung nguồn chứng minh.'
              : 'Hồ sơ này chưa có tệp nguồn hoặc trích dẫn vị trí đối chiếu. Giám tuyển nên yêu cầu nhân viên bổ sung tài liệu gốc trước khi phê duyệt nếu cần xác minh niên đại/sự kiện.'}
          </p>
        </div>
      </div>
    );
  }

  const FileIcon = fileKind === 'image' ? FileImage : fileKind === 'txt' ? FileCode2 : FileText;

  return (
    <section className="evidence-viewer" aria-label={title}>
      <div className="evidence-viewer-head">
        <div className="evidence-viewer-title">
          <CheckCircle2 size={16} color="#15803d" />
          <strong>{title}</strong>
        </div>
        {hasFile && (
          <div className="evidence-viewer-actions">
            <button
              type="button"
              className="btn btn-secondary btn-sm"
              onClick={() => setToggleOverride({ key: sourceKey, open: !previewOpen })}
            >
              {previewOpen ? <EyeOff size={14} /> : <Eye size={14} />}
              {previewOpen ? 'Thu gọn tệp' : 'Xem trực tiếp'}
            </button>
            <button
              type="button"
              className="btn btn-secondary btn-sm"
              onClick={() => openOrDownload(false)}
              title="Mở tài liệu ở tab mới"
            >
              <ExternalLink size={14} /> Mở tab mới
            </button>
            <button
              type="button"
              className="btn btn-secondary btn-sm"
              onClick={() => openOrDownload(true)}
              title="Tải tệp tài liệu về máy"
            >
              <Download size={14} /> Tải tệp
            </button>
          </div>
        )}
      </div>

      <div className="evidence-meta-grid">
        {hasFile && (
          <div className="evidence-meta-pill">
            <FileIcon size={14} />
            <span className="evidence-meta-label">Tệp nguồn:</span>
            <strong>{displayFileName}</strong>
          </div>
        )}
        {location?.trim() && (
          <div className="evidence-meta-pill is-location">
            <MapPin size={14} />
            <span className="evidence-meta-label">Vị trí trong tệp:</span>
            <strong>{location.trim()}</strong>
          </div>
        )}
      </div>

      {excerpt?.trim() && (
        <div className="evidence-excerpt-box">
          <div className="evidence-excerpt-head">
            <Quote size={13} />
            <span>Đoạn trích gốc dùng để đối chiếu</span>
          </div>
          <blockquote>{excerpt.trim()}</blockquote>
        </div>
      )}

      {hasFile && previewOpen && (
        <div className="evidence-preview-stage">
          {loading ? (
            <p role="status" className="evidence-preview-status">Đang tải tài liệu để đối chiếu…</p>
          ) : loadError ? (
            <p role="alert" className="evidence-preview-error">{loadError}</p>
          ) : fileKind === 'pdf' && blobUrl ? (
            <iframe
              src={blobUrl}
              title={`Xem trước tài liệu ${displayFileName}`}
              className="evidence-pdf-frame"
            />
          ) : fileKind === 'image' && blobUrl ? (
            <div className="evidence-image-wrap">
              <img
                src={blobUrl}
                alt={`Ảnh tài liệu nguồn ${displayFileName}`}
                className="evidence-image"
                onClick={() => openOrDownload(false)}
              />
            </div>
          ) : fileKind === 'txt' && highlightedTxt ? (
            <div className="evidence-txt-wrap">
              {highlightedTxt.found && (
                <div className="evidence-txt-match-banner">
                  <CheckCircle2 size={13} /> Đã tìm thấy &amp; đánh dấu đoạn trích khớp trực tiếp trong tệp văn bản
                </div>
              )}
              <pre className="evidence-txt-body">
                {highlightedTxt.parts.map((part, idx) =>
                  part.match ? <mark key={idx} className="evidence-mark">{part.text}</mark> : <React.Fragment key={idx}>{part.text}</React.Fragment>
                )}
              </pre>
            </div>
          ) : (
            <div className="evidence-docx-fallback">
              <FileText size={26} color="var(--color-burgundy-800)" />
              <div>
                <strong>{displayFileName}</strong>
                <p>Trình duyệt không hỗ trợ xem trực tiếp định dạng này. Bấm “Tải tệp” hoặc “Mở tab mới” để mở bằng Word/trình đọc tài liệu.</p>
              </div>
              <button type="button" className="btn btn-primary btn-sm" onClick={() => openOrDownload(true)}>
                <Download size={14} /> Tải tài liệu gốc
              </button>
            </div>
          )}
        </div>
      )}
    </section>
  );
}

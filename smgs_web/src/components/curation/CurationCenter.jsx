import React, { useMemo, useState, useEffect, useRef } from 'react';
import { createPortal } from 'react-dom';
import { alertAppDialog, confirmAppDialog } from '../common/appDialogs';
import {
  Check,
  CheckSquare,
  Eye,
  MessageSquare,
  X,
  FileText,
  HelpCircle,
  Volume2,
  Sparkles,
  AlertCircle,
  ShieldCheck,
  Search,
  Paperclip,
  Compass,
  RotateCcw,
  ChevronDown,
  ChevronUp,
  Users
} from 'lucide-react';
import { useApp, resolveSubmitterName, formatCurationDate } from '../../context/AppContext';
import { backend } from '../../services/backend';
import { getCurationContentByIdApi } from '../../services/curationApi';
import { mediaApi } from '../../services/mediaApi';
import { findContentWarnings, inappropriateContentWarning } from '../../utils/contentModeration';
import EvidenceViewer from '../common/EvidenceViewer';
import WithdrawVersionModal from '../tours/WithdrawVersionModal';
import './curation.css';

const itemMeta = (item) => item.type === 'new_tour'
  ? `Tuyến tham quan · v${item.versionNo || 1} · ${(item.items || []).length} trạm · ${item.estimatedMinutes || 0} phút`
  : `Hiện vật: ${item.targetArtifactName || item.artifactName || 'Chưa xác định'}`;

const statusLabel = {
  pending_review: 'Chờ phê duyệt',
  published: 'Đang công khai',
  draft: 'Bản nháp',
  rejected: 'Bị từ chối',
  withdrawn: 'Đã thu hồi',
  archived: 'Phiên bản cũ',
};

const typeIcon = {
  audio_narration: Volume2,
  quiz: HelpCircle,
  artifact_update: FileText,
  new_tour: Compass,
};

const typeName = {
  audio_narration: 'Thuyết minh đa phương tiện',
  quiz: 'Bộ câu hỏi tương tác (Quiz)',
  artifact_update: 'Cập nhật thông tin hiện vật',
  new_tour: 'Phiên bản tuyến tham quan',
};

export default function CurationCenter() {
  const {
    curationQueue,
    artifacts,
    currentMuseum,
    users,
    currentUser,
    approveCurationItem,
    rejectCurationItem,
    withdrawTourVersion,
    deleteTour,
    pendingNotificationTarget,
    setPendingNotificationTarget
  } = useApp();

  const [filter, setFilter] = useState('pending_review');
  const [categoryFilter, setCategoryFilter] = useState('all'); // 'all' | 'tour' | 'artifact'
  const [approvedSubFilter, setApprovedSubFilter] = useState('all'); // 'all' | 'public' | 'paused' | 'scheduled' | 'archived'
  const [searchTerm, setSearchTerm] = useState('');
  const [expandedGroups, setExpandedGroups] = useState({});
  const [selected, setSelected] = useState(null);
  const [withdrawModalOpen, setWithdrawModalOpen] = useState(false);
  const [reviewAudioUrl, setReviewAudioUrl] = useState('');
  const [reviewAudioError, setReviewAudioError] = useState('');
  const [note, setNote] = useState('');
  const [decision, setDecision] = useState(''); // 'approve' | 'reject'
  const decisionLock = useRef(false);
  const openRequestSeq = useRef(0);
  const [submittingDecision, setSubmittingDecision] = useState(false);
  const [publishMode, setPublishMode] = useState('immediate'); // 'immediate' | 'scheduled'
  const [scheduledPublicAt, setScheduledPublicAt] = useState('');
  const [tourDiff, setTourDiff] = useState(null);
  const [loadingDiff, setLoadingDiff] = useState(false);
  const [tourVersionDetail, setTourVersionDetail] = useState(null);
  const [checklist, setChecklist] = useState({
    factualAccuracy: true,
    heritageTone: true,
    ageAppropriate: true
  });

  useEffect(() => {
    if (!selected?.audioUrl) {
      setReviewAudioUrl('');
      setReviewAudioError('');
      return;
    }

    let objectUrl;
    const controller = new AbortController();
    let url;
    try { url = new URL(selected.audioUrl, window.location.origin); }
    catch { setReviewAudioUrl(''); setReviewAudioError('Đường dẫn audio không hợp lệ.'); return; }
    const match = url.pathname.match(/^\/api\/artifacts\/(\d+)\/media\/(\d+)\/file$/);
    if (!match) {
      setReviewAudioError('');
      setReviewAudioUrl(selected.audioUrl);
      return () => controller.abort();
    }

    setReviewAudioUrl('');
    setReviewAudioError('');
    mediaApi(`artifacts/${match[1]}/media/${match[2]}/file`, { blob: true, signal: controller.signal })
      .then(blob => {
        if (!blob.type.startsWith('audio/')) throw new Error('Tệp audio không hợp lệ.');
        objectUrl = URL.createObjectURL(blob);
        setReviewAudioUrl(objectUrl);
      })
      .catch(() => {
        if (!controller.signal.aborted) {
          setReviewAudioUrl('');
          setReviewAudioError('Không tải được audio của bản nháp.');
        }
      });

    return () => {
      controller.abort();
      if (objectUrl) URL.revokeObjectURL(objectUrl);
    };
  }, [selected?.audioUrl]);

  const museumArtifacts = useMemo(
    () => artifacts.filter(art => 
      String(art.museumId) === String(currentMuseum?.id) || 
      art.museumId === currentMuseum?.id ||
      String(art.museumId) === String(currentMuseum?.backendId)
    ),
    [artifacts, currentMuseum]
  );

  const museumArtifactIds = useMemo(
    () => new Set(museumArtifacts.map(item => String(item.id))),
    [museumArtifacts]
  );

  const queue = useMemo(
    () => curationQueue.filter(item => {
      // Bản nháp chưa nộp thuộc phạm vi soạn thảo của Nhân viên, không đưa vào hàng đợi phê duyệt của Giám tuyển
      if (item.status === 'draft') return false;
      if (item.museumId && (currentMuseum?.id || currentMuseum?.backendId)) {
        return String(item.museumId) === String(currentMuseum?.id) || String(item.museumId) === String(currentMuseum?.backendId);
      }
      if (!item.targetArtifactId) return true;
      return museumArtifactIds.has(String(item.targetArtifactId));
    }),
    [curationQueue, currentMuseum, museumArtifactIds]
  );

  // Xác định phiên bản đang công khai mới nhất cho mỗi TourId để phân biệt "Đang công khai" vs "Đã thay thế"
  const liveVersionIdByTour = useMemo(() => {
    const nowMs = Date.now();
    const map = new Map();
    queue
      .filter(i => i.type === 'new_tour' && i.status === 'published')
      .forEach(i => {
        const pubMs = i.publicAt ? new Date(i.publicAt).getTime() : 0;
        if (pubMs > nowMs) return; // Hẹn giờ tương lai
        const prev = map.get(i.tourId);
        if (!prev || (i.versionNo || 0) > (prev.versionNo || 0)) {
          map.set(i.tourId, i);
        }
      });
    const idMap = new Map();
    map.forEach((v, k) => idMap.set(k, v.id));
    return idMap;
  }, [queue]);

  // Chuẩn hóa 5 trạng thái đồng nhất cho cả Nội dung hiện vật và Tuyến tham quan:
  // 'pending_review' | 'live' (đang công khai / hẹn giờ) | 'superseded' (phiên bản cũ) | 'withdrawn' (đã thu hồi) | 'rejected' (bị từ chối)
  const getNormalizedBucket = (item) => {
    if (item.status === 'pending_review') return 'pending_review';
    if (item.status === 'rejected') return 'rejected';
    if (item.status === 'withdrawn') return 'withdrawn';
    if (item.status === 'archived') return 'superseded';
    if (item.status === 'published') {
      if (item.type === 'new_tour') {
        const pubMs = item.publicAt ? new Date(item.publicAt).getTime() : 0;
        if (pubMs > Date.now()) return 'live';
        return liveVersionIdByTour.get(item.tourId) === item.id ? 'live' : 'superseded';
      }
      return 'live';
    }
    return 'superseded';
  };

  const categoryScopedQueue = useMemo(() => {
    if (categoryFilter === 'tour') return queue.filter(item => item.type === 'new_tour');
    if (categoryFilter === 'artifact') return queue.filter(item => item.type !== 'new_tour');
    return queue;
  }, [queue, categoryFilter]);

  const getApprovedTourSubState = (item) => {
    const pubMs = item.publicAt ? new Date(item.publicAt).getTime() : 0;
    if (pubMs > Date.now()) return 'scheduled';
    if (item.tourOperationalStatus === 'archived') return 'archived';
    if (item.tourOperationalStatus === 'paused' || (item.unavailableStopCount || 0) > 0) return 'paused';
    return 'public';
  };

  useEffect(() => {
    setApprovedSubFilter('all');
  }, [filter, categoryFilter]);

  const approvedTourSubCounts = useMemo(() => {
    const counts = { all: 0, public: 0, paused: 0, scheduled: 0, archived: 0 };
    if (filter !== 'live' || categoryFilter !== 'tour') return counts;
    categoryScopedQueue
      .filter(item => getNormalizedBucket(item) === 'live')
      .forEach(item => {
        counts.all += 1;
        const sub = getApprovedTourSubState(item);
        counts[sub] += 1;
      });
    return counts;
  }, [categoryScopedQueue, filter, categoryFilter, liveVersionIdByTour]);

  const filteredItems = useMemo(() => {
    return categoryScopedQueue.filter(item => {
      const matchStatus = filter === 'all' || getNormalizedBucket(item) === filter;
      const matchSub = !(filter === 'live' && categoryFilter === 'tour' && approvedSubFilter !== 'all')
        || getApprovedTourSubState(item) === approvedSubFilter;
      const artName = (item.targetArtifactName || item.artifactName || '').toLowerCase();
      const title = (item.title || '').toLowerCase();
      const submitter = (item.submittedBy || '').toLowerCase();
      const term = searchTerm.trim().toLowerCase();
      const matchSearch = term === '' || title.includes(term) || artName.includes(term) || submitter.includes(term);
      return matchStatus && matchSub && matchSearch;
    });
  }, [categoryScopedQueue, filter, categoryFilter, approvedSubFilter, searchTerm, liveVersionIdByTour]);

  // Gom nhóm các phiên bản thuộc cùng 1 tuyến tham quan hoặc cùng 1 hiện vật + ngôn ngữ để danh sách gọn gàng
  const groupedItems = useMemo(() => {
    const bucketRank = (item) => {
      const b = getNormalizedBucket(item);
      if (b === 'pending_review') return 0;
      if (b === 'live') return 1;
      if (b === 'rejected') return 2;
      if (b === 'withdrawn') return 3;
      return 4;
    };
    const compareVersions = (a, b) => {
      const rankDiff = bucketRank(a) - bucketRank(b);
      if (rankDiff !== 0) return rankDiff;
      if (a.type === 'new_tour' && b.type === 'new_tour') {
        const vDiff = (b.versionNo || 0) - (a.versionNo || 0);
        if (vDiff !== 0) return vDiff;
      }
      const timeA = a.submittedDate ? new Date(a.submittedDate).getTime() : 0;
      const timeB = b.submittedDate ? new Date(b.submittedDate).getTime() : 0;
      if (timeB !== timeA) return timeB - timeA;
      return Number(b.backendId || 0) - Number(a.backendId || 0);
    };

    const groupsMap = new Map();
    filteredItems.forEach((item) => {
      const key = item.type === 'new_tour'
        ? `tour:${item.tourId || item.id}`
        : `artifact:${item.targetArtifactId || item.id}:${(item.languageCode || 'vi').toLowerCase()}`;
      if (!groupsMap.has(key)) groupsMap.set(key, []);
      groupsMap.get(key).push(item);
    });

    return Array.from(groupsMap.entries()).map(([groupKey, items]) => {
      const sorted = [...items].sort(compareVersions);
      return {
        groupKey,
        primary: sorted[0],
        older: sorted.slice(1)
      };
    });
  }, [filteredItems, liveVersionIdByTour]);

  const collapsibleGroupKeys = useMemo(
    () => groupedItems.filter(g => g.older.length > 0).map(g => g.groupKey),
    [groupedItems]
  );
  const allCollapsibleExpanded = collapsibleGroupKeys.length > 0 && collapsibleGroupKeys.every(k => !!expandedGroups[k]);
  const hiddenOlderCount = useMemo(
    () => groupedItems.reduce((sum, g) => sum + g.older.length, 0),
    [groupedItems]
  );

  const toggleGroupExpand = (groupKey) => {
    setExpandedGroups(prev => ({ ...prev, [groupKey]: !prev[groupKey] }));
  };
  const toggleExpandAllGroups = () => {
    if (allCollapsibleExpanded) {
      setExpandedGroups({});
    } else {
      const next = {};
      collapsibleGroupKeys.forEach(k => { next[k] = true; });
      setExpandedGroups(next);
    }
  };

  const countByStatus = (bucket) => {
    if (bucket === 'all') return categoryScopedQueue.length;
    return categoryScopedQueue.filter(item => getNormalizedBucket(item) === bucket).length;
  };
  const totalTourItems = useMemo(() => queue.filter(item => item.type === 'new_tour').length, [queue]);
  const totalArtifactItems = useMemo(() => queue.filter(item => item.type !== 'new_tour').length, [queue]);

  const getRowStatusBadge = (item) => {
    if (item.type === 'new_tour') {
      if (item.status === 'published') {
        const pubMs = item.publicAt ? new Date(item.publicAt).getTime() : 0;
        if (pubMs > Date.now()) {
          return { text: 'Hẹn giờ công bố', bg: '#EFF6FF', color: '#1D4ED8', border: '#BFDBFE' };
        }
        if (liveVersionIdByTour.get(item.tourId) === item.id) {
          if (item.tourOperationalStatus === 'archived') {
            return { text: 'Đã duyệt · Lưu trữ', bg: '#F3F4F6', color: '#374151', border: '#D1D5DB' };
          }
          if (item.tourOperationalStatus === 'paused' || (item.unavailableStopCount || 0) > 0) {
            return { text: 'Đã duyệt · Tạm ngưng', bg: '#FFFBEB', color: '#92400E', border: '#FCD34D' };
          }
          return { text: 'Đang công khai', bg: '#ECFDF3', color: '#067647', border: '#ABEFC6' };
        }
        return { text: 'Phiên bản cũ', bg: '#F3F4F6', color: '#4B5563', border: '#E5E7EB' };
      }
      if (item.status === 'withdrawn') {
        return { text: 'Đã thu hồi', bg: '#FEF2F2', color: '#991B1B', border: '#FECACA' };
      }
      if (item.status === 'pending_review') {
        return { text: 'Chờ phê duyệt', bg: '#FFFBEB', color: '#B45309', border: '#FDE68A' };
      }
      if (item.status === 'rejected') {
        return { text: 'Bị từ chối', bg: '#FEF2F2', color: '#B91C1C', border: '#FCA5A5' };
      }
    }
    const styles = {
      pending_review: { text: 'Chờ phê duyệt', bg: '#FFFBEB', color: '#B45309', border: '#FDE68A' },
      published: { text: 'Đang công khai', bg: '#ECFDF3', color: '#067647', border: '#ABEFC6' },
      rejected: { text: 'Bị từ chối', bg: '#FEF2F2', color: '#B91C1C', border: '#FCA5A5' },
      archived: { text: 'Phiên bản cũ', bg: '#F3F4F6', color: '#4B5563', border: '#E5E7EB' },
      withdrawn: { text: 'Đã thu hồi', bg: '#FEF2F2', color: '#991B1B', border: '#FECACA' },
    };
    return styles[item.status] || { text: statusLabel[item.status] || item.status, bg: '#F3F4F6', color: '#4B5563', border: '#E5E7EB' };
  };

  // Tự động mở hồ sơ thẩm định khi điều hướng từ thông báo (Deep-Link)
  useEffect(() => {
    if (!pendingNotificationTarget || !queue.length) return;
    const { type, referenceType, referenceId } = pendingNotificationTarget;
    if (!referenceId) return;

    const isTourRef = referenceType === 'TourVersion' || type?.startsWith('TOUR_');
    const isContentRef = referenceType === 'ArtifactContent' || type?.startsWith('CONTENT_');
    if (!isTourRef && !isContentRef) return;

    const matched = queue.find((item) => {
      if (isTourRef) {
        return item.type === 'new_tour' && (String(item.backendId) === String(referenceId) || String(item.id) === `tour_version_${referenceId}`);
      }
      return item.type !== 'new_tour' && (String(item.backendId) === String(referenceId) || String(item.id) === String(referenceId));
    });

    if (matched) {
      if (filter !== 'all' && getNormalizedBucket(matched) !== filter) {
        setFilter('all');
      }
      openItem(matched);
      if (typeof setPendingNotificationTarget === 'function') {
        setPendingNotificationTarget(null);
      }
    }
  }, [pendingNotificationTarget, queue]);

  const openItem = async (item) => {
    if (decisionLock.current) return;
    const reqSeq = ++openRequestSeq.current;
    setSelected(item);
    setNote(item.feedback || '');
    setDecision('');
    setPublishMode('immediate');
    setScheduledPublicAt('');
    setTourDiff(null);
    setTourVersionDetail(null);
    setLoadingDiff(false);
    setChecklist({
      factualAccuracy: true,
      heritageTone: true,
      ageAppropriate: true
    });

    const backendId = typeof item.id === 'number' ? item.id : item.backendId;
    if (backendId && item.type === 'new_tour') {
      try {
        const detail = await backend(`tours/versions/${backendId}`);
        if (reqSeq !== openRequestSeq.current) return;
        if (detail) {
          setTourVersionDetail(detail);
        }
      } catch (_) {
        if (reqSeq !== openRequestSeq.current) return;
      }

      if (item.tourId && (item.versionNo || 1) > 1) {
        setLoadingDiff(true);
        try {
          const diff = await backend(`tours/${item.tourId}/versions/compare?toVersionId=${backendId}`);
          if (reqSeq !== openRequestSeq.current) return;
          if (diff) setTourDiff(diff);
        } catch (_) {
          if (reqSeq !== openRequestSeq.current) return;
          setTourDiff(null);
        } finally {
          if (reqSeq === openRequestSeq.current) {
            setLoadingDiff(false);
          }
        }
      }
      return;
    }

    if (backendId && item.type !== 'new_tour') {
      try {
        const res = await getCurationContentByIdApi(backendId);
        if (reqSeq !== openRequestSeq.current) return;
        if (res?.data) {
          setSelected(prev => (prev && prev.id === item.id) ? {
            ...prev,
            title: res.data.title || prev.title,
            proposedContent: res.data.description || prev.proposedContent,
            audioUrl: res.data.audioUrl ?? prev.audioUrl,
            evidenceFileUrl: res.data.evidenceFileUrl ?? prev.evidenceFileUrl,
            evidenceFileName: res.data.evidenceFileName ?? prev.evidenceFileName,
            evidenceLocation: res.data.evidenceLocation ?? prev.evidenceLocation,
            evidenceExcerpt: res.data.evidenceExcerpt ?? prev.evidenceExcerpt,
            isAiGenerated: res.data.isAiGenerated ?? prev.isAiGenerated,
            feedback: res.data.reviewNote || prev.feedback,
            status: res.data.status || prev.status,
            versionNo: res.data.versionNo ?? prev.versionNo
          } : prev);
        }
      } catch (_) {}
    }
  };

  const closeItem = (force = false) => {
    if (decisionLock.current && force !== true) return;
    openRequestSeq.current += 1;
    setSelected(null);
    setNote('');
    setDecision('');
    setPublishMode('immediate');
    setScheduledPublicAt('');
    setTourDiff(null);
    setTourVersionDetail(null);
    setLoadingDiff(false);
  };

  const submitDecision = async () => {
    if (!decision || !selected || decisionLock.current) return;
    if (decision === 'approve' && isAiMissingEvidence) {
      alertAppDialog(
        'Nội dung do AI tạo chưa có tài liệu chứng minh nguồn gốc (tệp nguồn, vị trí hoặc đoạn trích gốc). Vui lòng từ chối hồ sơ để Nhân viên bảo tàng bổ sung nguồn đối chiếu trước khi phê duyệt.',
        { title: 'Thiếu tài liệu chứng minh nguồn gốc' }
      );
      return;
    }
    if (decision === 'approve' && selectedContentWarnings.length) {
      alertAppDialog(inappropriateContentWarning, { title: 'Cần chỉnh sửa nội dung' });
      return;
    }
    if (decision !== 'approve' && !note.trim()) {
      alertAppDialog('Vui lòng nhập ghi chú chuyên môn cho Nhân viên bảo tàng khi từ chối.', { title: 'Cần ghi chú chuyên môn' });
      return;
    }
    if (decision === 'approve' && selected.type === 'new_tour' && publishMode === 'scheduled') {
      if (!scheduledPublicAt) {
        alertAppDialog('Vui lòng chọn ngày và giờ công bố cho phiên bản hành trình này.', { title: 'Thiếu thời điểm công bố' });
        return;
      }
      if (new Date(scheduledPublicAt).getTime() <= Date.now()) {
        alertAppDialog('Thời điểm hẹn giờ công bố phải nằm trong tương lai. Nếu muốn công bố ngay, vui lòng chọn chế độ "Xuất bản ngay sau khi duyệt".', { title: 'Thời điểm hẹn giờ không hợp lệ' });
        return;
      }
    }

    decisionLock.current = true;
    setSubmittingDecision(true);
    try {
      let result;
      if (decision === 'approve') {
        const targetPublicAt = (selected.type === 'new_tour' && publishMode === 'scheduled' && scheduledPublicAt)
          ? scheduledPublicAt
          : null;
        result = await approveCurationItem(
          selected.id,
          note || 'Đã thẩm định phê duyệt theo quy chuẩn lưu trữ và truyền thông di sản bảo tàng.',
          targetPublicAt
        );
      } else if (decision === 'reject') {
        result = await rejectCurationItem(selected.id, note);
      }
      if (result?.success) closeItem(true);
    } catch (error) {
      console.error('Không thể hoàn tất quyết định thẩm định', error);
      alertAppDialog('Không thể hoàn tất thẩm định lúc này. Vui lòng thử lại.', { title: 'Chưa lưu quyết định' });
    } finally {
      decisionLock.current = false;
      setSubmittingDecision(false);
    }
  };

  // Helper to parse Quiz JSON safely if applicable
  const parseQuizContent = (content) => {
    try {
      const parsed = JSON.parse(content);
      return Array.isArray(parsed) ? parsed : null;
    } catch {
      return null;
    }
  };

  const isQuiz = selected?.type === 'quiz';
  const parsedProposedQuiz = isQuiz ? parseQuizContent(selected.proposedContent) : null;
  const selectedContentWarnings = selected && selected.type !== 'audio_narration'
    ? findContentWarnings(selected.title, selected.proposedContent)
    : [];
  const isAiMissingEvidence = Boolean(
    selected
    && selected.type !== 'new_tour'
    && selected.isAiGenerated
    && !(selected.evidenceFileUrl || selected.evidenceLocation?.trim() || selected.evidenceExcerpt?.trim())
  );

  return (
    <div className="curation-center-page">
      {/* Hero Header */}
      <section className="role-dashboard-hero" style={{ marginBottom: '24px' }}>
        <div className="role-dashboard-eyebrow">
          BÀN LÀM VIỆC GIÁM TUYỂN · {currentMuseum?.shortName || currentMuseum?.name}
        </div>
        <h1>Thẩm định & Phê duyệt Nội dung</h1>
        <p>
          Thẩm tra độc lập thông tin hiện vật, bản dịch song ngữ, kịch bản thuyết minh và các phiên bản tuyến tham quan do Nhân viên bảo tàng đệ trình trước khi công bố cho Khách tham quan.
        </p>
      </section>

      {/* Toolbar: Phân loại hồ sơ + Tìm kiếm trên cùng 1 hàng */}
      <div style={{
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'space-between',
        gap: '12px',
        flexWrap: 'wrap',
        marginBottom: '16px'
      }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: '8px', flexWrap: 'wrap' }}>
          <span style={{ fontSize: '0.8rem', fontWeight: '700', color: '#6B564D', marginRight: '2px' }}>
            Phân loại hồ sơ:
          </span>
          {[
            ['all', 'Tất cả hồ sơ', queue.length],
            ['tour', 'Tuyến tham quan', totalTourItems],
            ['artifact', 'Nội dung hiện vật', totalArtifactItems],
          ].map(([key, label, count]) => {
            const active = categoryFilter === key;
            return (
              <button
                key={key}
                type="button"
                onClick={() => setCategoryFilter(key)}
                style={{
                  display: 'inline-flex',
                  alignItems: 'center',
                  gap: '7px',
                  borderRadius: '999px',
                  padding: '6px 14px',
                  fontSize: '0.8rem',
                  fontWeight: active ? '700' : '600',
                  cursor: 'pointer',
                  border: active ? '1px solid #6F221F' : '1px solid #E5D8D0',
                  background: active ? '#6F221F' : '#FFFFFF',
                  color: active ? '#FFFFFF' : '#5C4A42',
                  transition: 'all 0.15s'
                }}
              >
                <span>{label}</span>
                <span style={{
                  padding: '1px 7px',
                  borderRadius: '999px',
                  fontSize: '0.72rem',
                  fontWeight: '700',
                  background: active ? 'rgba(255,255,255,0.22)' : '#F5EDE8',
                  color: active ? '#FFFFFF' : '#6F221F'
                }}>
                  {count}
                </span>
              </button>
            );
          })}
        </div>

        {/* Search input */}
        <div style={{ position: 'relative', width: '280px', maxWidth: '100%' }}>
          <Search size={15} style={{ position: 'absolute', left: '11px', top: '11px', color: '#8C7A70' }} />
          <input
            type="text"
            className="form-input"
            style={{ paddingLeft: '34px', paddingTop: '7px', paddingBottom: '7px', minHeight: '38px', fontSize: '0.84rem', background: '#FFFFFF' }}
            placeholder="Tìm theo tên, tiêu đề, người nộp…"
            value={searchTerm}
            onChange={(e) => setSearchTerm(e.target.value)}
          />
        </div>
      </div>

      {/* Unified Clickable KPI Strip (6 ô rõ nghĩa, đồng nhất mọi tab; tổng 5 trạng thái = Tất cả 100%) */}
      {(() => {
        const kpiCards = [
          { key: 'all', label: 'Tất cả', dot: '#6F221F', color: '#2C1810' },
          { key: 'pending_review', label: 'Chờ phê duyệt', dot: '#D97706', color: '#B45309' },
          { key: 'live', label: 'Đã phê duyệt', dot: '#16A34A', color: '#166534' },
          { key: 'superseded', label: 'Phiên bản cũ', dot: '#64748B', color: '#475569' },
          { key: 'withdrawn', label: 'Đã thu hồi', dot: '#E11D48', color: '#9F1239' },
          { key: 'rejected', label: 'Bị từ chối', dot: '#DC2626', color: '#991B1B' },
        ];

        return (
          <div
            style={{
              background: '#FFFFFF',
              border: '1px solid #EAE0D8',
              borderRadius: '12px',
              marginBottom: '20px',
              display: 'grid',
              gridTemplateColumns: 'repeat(auto-fit, minmax(132px, 1fr))',
              overflow: 'hidden',
              boxShadow: '0 1px 2px rgba(44, 24, 16, 0.04)'
            }}
          >
            {kpiCards.map((card, idx) => {
              const isSelected = filter === card.key;
              const value = countByStatus(card.key);
              return (
                <button
                  key={card.key}
                  type="button"
                  onClick={() => setFilter(card.key)}
                  style={{
                    textAlign: 'left',
                    border: 'none',
                    borderRight: idx < kpiCards.length - 1 ? '1px solid #F1E9E2' : 'none',
                    borderBottom: isSelected ? '3px solid #6F221F' : '3px solid transparent',
                    padding: '13px 14px 10px',
                    background: isSelected ? '#FAF5F0' : '#FFFFFF',
                    cursor: 'pointer',
                    display: 'flex',
                    flexDirection: 'column',
                    justifyContent: 'space-between',
                    gap: '6px',
                    transition: 'background 0.15s'
                  }}
                >
                  <div style={{ display: 'flex', alignItems: 'center', gap: '6px' }}>
                    <span style={{ width: '6px', height: '6px', borderRadius: '50%', background: card.dot, flexShrink: 0 }} />
                    <span style={{ fontSize: '0.68rem', fontWeight: '700', color: isSelected ? '#6F221F' : '#6B564D', textTransform: 'uppercase', letterSpacing: '0.02em', lineHeight: 1.3 }}>
                      {card.label}
                    </span>
                  </div>
                  <div style={{ display: 'flex', alignItems: 'baseline', gap: '5px' }}>
                    <span style={{ fontSize: '1.38rem', fontWeight: '800', color: card.color, lineHeight: 1.1 }}>
                      {value}
                    </span>
                    <span style={{ fontSize: '0.73rem', fontWeight: '500', color: '#7A6860' }}>
                      phiên bản
                    </span>
                  </div>
                </button>
              );
            })}
          </div>
        );
      })()}

      {/* Main Queue List Card */}
      <section className="card" style={{ padding: '0', overflow: 'hidden' }}>
        <div className="card-header" style={{ padding: '16px 20px', borderBottom: '1px solid var(--color-paper-border)', display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: '12px', flexWrap: 'wrap' }}>
          <div>
            <h2 className="card-title" style={{ fontSize: '1.05rem', margin: 0 }}>
              {{
                pending_review: 'Chờ phê duyệt',
                live: 'Đã phê duyệt',
                superseded: 'Phiên bản cũ',
                withdrawn: 'Đã thu hồi',
                rejected: 'Bị từ chối',
                all: 'Tất cả hồ sơ đã đệ trình'
              }[filter] || 'Danh sách phiên bản'}
              {hiddenOlderCount > 0
                ? ` · ${groupedItems.length} ${categoryFilter === 'tour' ? 'tuyến' : 'mục'} (${filteredItems.length} phiên bản)`
                : ` (${filteredItems.length} phiên bản)`}
            </h2>
            <span style={{ color: 'var(--color-charcoal-500)', fontSize: '.78rem', display: 'block', marginTop: '3px', lineHeight: 1.45 }}>
              {{
                pending_review: 'Các phiên bản do Nhân viên bảo tàng đệ trình, đang chờ Giám tuyển kiểm tra và phê duyệt trước khi hiển thị cho khách tham quan.',
                live: categoryFilter === 'tour'
                  ? 'Phiên bản hiện hành mới nhất đã được phê duyệt của mỗi tuyến (các tuyến đang tạm ngưng hoặc có trạm bảo trì được gắn nhãn Tạm ngưng và tạm ẩn với khách mới trên ứng dụng di động).'
                  : categoryFilter === 'artifact'
                    ? 'Các bản nội dung, bản dịch song ngữ và thuyết minh hiện vật hiện hành đã được phê duyệt và đang hiển thị cho khách tham quan trên ứng dụng di động.'
                    : 'Các phiên bản hiện hành mới nhất đã được Giám tuyển phê duyệt (tuyến có trạm bảo trì hoặc đang tạm ngưng được gắn nhãn Tạm ngưng và tạm ẩn với khách mới).',
                superseded: 'Các phiên bản đã từng được phê duyệt nhưng hiện đã có phiên bản mới hơn thay thế; hệ thống giữ lại để đối chiếu lịch sử và cho khách đang đi dở hoàn tất hành trình.',
                withdrawn: 'Các phiên bản đã duyệt nhưng bị Giám tuyển chủ động thu hồi do phát hiện sai sót; không còn cấp cho khách mới và chặn mở lại từ lộ trình đã lưu.',
                rejected: 'Các phiên bản chưa đạt yêu cầu thẩm định đã bị từ chối kèm lý do để Nhân viên bảo tàng chỉnh sửa và đệ trình phiên bản mới.',
                all: 'Toàn bộ các phiên bản đã đệ trình (gom gọn theo từng tuyến và hiện vật để dễ theo dõi). Để tạm ngưng, lưu trữ hoặc xóa cả tuyến, chọn mục Quản lý tuyến tham quan.'
              }[filter] || 'Danh sách các phiên bản thuộc phạm vi thẩm định của bảo tàng phụ trách.'}
            </span>
          </div>
          {(collapsibleGroupKeys.length > 0 || (filter === 'live' && categoryFilter === 'tour' && approvedTourSubCounts.all > 0)) && (
            <div style={{ display: 'flex', alignItems: 'center', gap: '8px', flexWrap: 'wrap' }}>
              {filter === 'live' && categoryFilter === 'tour' && approvedTourSubCounts.all > 0 && (
                <div style={{ display: 'inline-flex', alignItems: 'center', gap: '5px', flexWrap: 'wrap', padding: '3px', borderRadius: '999px', background: '#FAF6F2', border: '1px solid #EAE0D8' }}>
                  {[
                    { key: 'all', label: 'Tất cả', count: approvedTourSubCounts.all, show: true },
                    { key: 'public', label: 'Đang công khai', count: approvedTourSubCounts.public, show: true },
                    { key: 'paused', label: 'Tạm ngưng', count: approvedTourSubCounts.paused, show: true },
                    { key: 'scheduled', label: 'Hẹn giờ', count: approvedTourSubCounts.scheduled, show: approvedTourSubCounts.scheduled > 0 },
                    { key: 'archived', label: 'Đã lưu trữ', count: approvedTourSubCounts.archived, show: approvedTourSubCounts.archived > 0 },
                  ].filter(opt => opt.show).map(opt => {
                    const active = approvedSubFilter === opt.key;
                    return (
                      <button
                        key={opt.key}
                        type="button"
                        onClick={() => setApprovedSubFilter(opt.key)}
                        style={{
                          border: 'none',
                          borderRadius: '999px',
                          padding: '4px 10px',
                          fontSize: '0.73rem',
                          fontWeight: active ? '700' : '600',
                          cursor: 'pointer',
                          background: active ? '#6F221F' : 'transparent',
                          color: active ? '#FFFFFF' : '#5C4A42',
                          transition: 'all 0.15s',
                          whiteSpace: 'nowrap'
                        }}
                      >
                        {opt.label} ({opt.count})
                      </button>
                    );
                  })}
                </div>
              )}
              {collapsibleGroupKeys.length > 0 && (
                <button
                  type="button"
                  className="btn btn-secondary btn-sm"
                  onClick={toggleExpandAllGroups}
                  style={{ fontSize: '0.75rem', padding: '4px 10px', display: 'inline-flex', alignItems: 'center', gap: '5px' }}
                >
                  {allCollapsibleExpanded ? <ChevronUp size={13} /> : <ChevronDown size={13} />}
                  {allCollapsibleExpanded ? 'Thu gọn phiên bản cũ' : `Mở rộng tất cả (+${hiddenOlderCount} bản cũ)`}
                </button>
              )}
            </div>
          )}
        </div>

        <div className="role-dashboard-list">
          {groupedItems.length > 0 ? (
            groupedItems.map(({ groupKey, primary: item, older }) => {
              const isExpanded = !!expandedGroups[groupKey];
              const renderRowContent = (rowItem, isSubRow = false) => {
                const Icon = typeIcon[rowItem.type] || FileText;
                const submitterDisplay = resolveSubmitterName(rowItem.submittedBy, rowItem.isAiGenerated, users, currentUser);
                const dateDisplay = formatCurationDate(rowItem.submittedDate);
                const badge = getRowStatusBadge(rowItem);
                const isPending = rowItem.status === 'pending_review';
                const isTour = rowItem.type === 'new_tour';
                const activeVisitors = rowItem.activeVisitorCount || 0;
                return (
                  <article
                    className="role-dashboard-row"
                    key={rowItem.id}
                    style={{
                      padding: isSubRow ? '11px 20px 11px 56px' : '15px 20px',
                      background: isSubRow ? '#FCF9F6' : undefined,
                      borderTop: isSubRow ? '1px dashed #EAE0D8' : undefined,
                      transition: 'background var(--transition-fast)',
                      cursor: 'pointer'
                    }}
                    onClick={() => openItem(rowItem)}
                  >
                    <div style={{ display: 'flex', gap: '14px', alignItems: 'flex-start', minWidth: 0, flex: 1 }}>
                      {isSubRow ? (
                        <div style={{
                          width: '28px',
                          height: '28px',
                          borderRadius: '8px',
                          background: '#FFFFFF',
                          border: '1px solid #E5D8D0',
                          display: 'flex',
                          alignItems: 'center',
                          justifyContent: 'center',
                          color: '#7A6860',
                          flexShrink: 0,
                          fontSize: '0.7rem',
                          fontWeight: '700'
                        }}>
                          {isTour ? `v${rowItem.versionNo || 1}` : <Icon size={14} />}
                        </div>
                      ) : (
                        <div style={{
                          width: '38px',
                          height: '38px',
                          borderRadius: '10px',
                          background: '#FAF5EE',
                          border: '1px solid #EAE0D8',
                          display: 'flex',
                          alignItems: 'center',
                          justifyContent: 'center',
                          color: '#6F221F',
                          flexShrink: 0
                        }}>
                          <Icon size={18} />
                        </div>
                      )}
                      <div style={{ minWidth: 0, flex: 1 }}>
                        <div style={{ display: 'flex', alignItems: 'center', gap: '7px', flexWrap: 'wrap' }}>
                          <strong style={{ fontSize: isSubRow ? '0.86rem' : '0.93rem', color: isSubRow ? '#4A3831' : '#2C1810' }}>
                            {rowItem.title}
                          </strong>
                          {isTour && !isSubRow && (
                            <span style={{
                              fontSize: '0.7rem',
                              fontWeight: '700',
                              padding: '1px 8px',
                              borderRadius: '999px',
                              background: '#F5EDE8',
                              color: '#6F221F',
                              border: '1px solid #E5D4CC'
                            }}>
                              v{rowItem.versionNo || 1}
                            </span>
                          )}
                          {rowItem.languageCode && (
                            <span style={{
                              fontSize: '0.68rem',
                              fontWeight: '700',
                              padding: '1px 6px',
                              borderRadius: '4px',
                              background: rowItem.languageCode?.toLowerCase() === 'en' ? '#EFF6FF' : '#F1F5F9',
                              color: rowItem.languageCode?.toLowerCase() === 'en' ? '#1D4ED8' : '#475569',
                              border: `1px solid ${rowItem.languageCode?.toLowerCase() === 'en' ? '#BFDBFE' : '#CBD5E1'}`
                            }}>
                              {rowItem.languageCode?.toUpperCase()}
                            </span>
                          )}
                          {!isTour && (rowItem.evidenceFileUrl || rowItem.evidenceLocation || rowItem.evidenceExcerpt) && (
                            <span style={{
                              display: 'inline-flex',
                              alignItems: 'center',
                              gap: '4px',
                              fontSize: '0.68rem',
                              fontWeight: '700',
                              padding: '1px 7px',
                              borderRadius: '999px',
                              background: '#ECFDF5',
                              color: '#166534',
                              border: '1px solid #BBF7D0'
                            }}>
                              <Paperclip size={11} /> Có tài liệu nguồn
                            </span>
                          )}
                          {isTour && (rowItem.unavailableStopCount || 0) > 0 && (
                            <span style={{
                              fontSize: '0.68rem',
                              fontWeight: '700',
                              padding: '1px 7px',
                              borderRadius: '999px',
                              background: '#FFFBEB',
                              color: '#92400E',
                              border: '1px solid #FCD34D'
                            }}>
                              ⚠ {rowItem.unavailableStopCount} trạm bảo trì
                            </span>
                          )}
                        </div>

                        <div style={{ color: '#6B564D', fontSize: '0.77rem', display: 'flex', alignItems: 'center', gap: '7px', flexWrap: 'wrap', marginTop: '4px' }}>
                          {isTour ? (
                            <>
                              <span style={{ fontWeight: '600', color: '#5C4A42' }}>
                                {(rowItem.items || []).length} trạm dừng · {rowItem.estimatedMinutes || 0} phút
                              </span>
                              <span style={{
                                display: 'inline-flex',
                                alignItems: 'center',
                                gap: '4px',
                                padding: '1px 8px',
                                borderRadius: '999px',
                                background: activeVisitors > 0 ? '#ECFDF3' : '#F8FAFC',
                                color: activeVisitors > 0 ? '#15803D' : '#64748B',
                                border: `1px solid ${activeVisitors > 0 ? '#BBF7D0' : '#E2E8F0'}`,
                                fontWeight: '700',
                                fontSize: '0.7rem'
                              }}>
                                <Users size={11} />
                                {activeVisitors} khách đang đi
                              </span>
                              {(rowItem.completedVisitCount || 0) > 0 && (
                                <span>· {rowItem.completedVisitCount} lượt hoàn thành</span>
                              )}
                            </>
                          ) : (
                            <span style={{ fontWeight: '600', color: '#6F221F' }}>{itemMeta(rowItem)}</span>
                          )}
                          <span>· Người nộp: {submitterDisplay} · {dateDisplay}</span>
                        </div>

                        {isTour ? (
                          rowItem.status === 'withdrawn' && rowItem.withdrawReason ? (
                            <p style={{ margin: '5px 0 0', color: '#991B1B', fontSize: '0.79rem', lineHeight: 1.4 }}>
                              <strong>Lý do thu hồi:</strong> {rowItem.withdrawReason}
                            </p>
                          ) : rowItem.status === 'rejected' && rowItem.feedback ? (
                            <p style={{ margin: '5px 0 0', color: '#991B1B', fontSize: '0.79rem', lineHeight: 1.4 }}>
                              <strong>Lý do từ chối:</strong> {rowItem.feedback}
                            </p>
                          ) : !isSubRow && rowItem.proposedContent ? (
                            <p style={{
                              margin: '5px 0 0',
                              color: '#5C4A42',
                              fontSize: '0.8rem',
                              lineHeight: 1.45,
                              display: '-webkit-box',
                              WebkitLineClamp: 1,
                              WebkitBoxOrient: 'vertical',
                              overflow: 'hidden'
                            }}>
                              {rowItem.proposedContent}
                            </p>
                          ) : null
                        ) : !isSubRow ? (
                          <p style={{
                            margin: '5px 0 0',
                            color: '#5C4A42',
                            fontSize: '0.8rem',
                            lineHeight: 1.45,
                            display: '-webkit-box',
                            WebkitLineClamp: 2,
                            WebkitBoxOrient: 'vertical',
                            overflow: 'hidden'
                          }}>
                            {rowItem.changesSummary}
                          </p>
                        ) : null}

                        {!isSubRow && older.length > 0 && (() => {
                          const olderActiveRows = isTour
                            ? older.filter(o => (o.activeVisitorCount || 0) > 0)
                            : [];
                          const olderActiveTotal = olderActiveRows.reduce((sum, o) => sum + (o.activeVisitorCount || 0), 0);
                          const describeCollapsedRow = (o) => {
                            const txt = getRowStatusBadge(o).text;
                            const vNo = o.versionNo || 1;
                            if (o.status === 'withdrawn') return `v${vNo} đã thu hồi (${o.activeVisitorCount})`;
                            if (txt === 'Đang công khai') return `v${vNo} đang công khai (${o.activeVisitorCount})`;
                            if (txt === 'Đã duyệt · Tạm ngưng' || txt === 'Tạm ngưng') return `v${vNo} tạm ngưng (${o.activeVisitorCount})`;
                            if (txt === 'Đã duyệt · Lưu trữ' || txt === 'Đã lưu trữ') return `v${vNo} lưu trữ (${o.activeVisitorCount})`;
                            return `v${vNo} bản cũ (${o.activeVisitorCount})`;
                          };
                          const hasNonLiveCollapsed = olderActiveRows.some(o => getRowStatusBadge(o).text !== 'Đang công khai');
                          const olderActiveTag = olderActiveRows.length === 1
                            ? (() => {
                                const only = olderActiveRows[0];
                                const txt = getRowStatusBadge(only).text;
                                const roleText = only.status === 'withdrawn'
                                  ? 'bản đã thu hồi'
                                  : (txt === 'Đang công khai'
                                    ? 'bản đang công khai'
                                    : ((txt === 'Đã duyệt · Tạm ngưng' || txt === 'Tạm ngưng')
                                      ? 'bản tạm ngưng'
                                      : ((txt === 'Đã duyệt · Lưu trữ' || txt === 'Đã lưu trữ') ? 'bản lưu trữ' : 'bản cũ')));
                                return `Có ${olderActiveTotal} khách đang đi ${roleText} v${only.versionNo || 1}`;
                              })()
                            : olderActiveRows.length <= 3
                              ? `Có ${olderActiveTotal} khách đang đi: ${olderActiveRows.map(describeCollapsedRow).join(', ')}`
                              : `Có ${olderActiveTotal} khách đang đi trên ${olderActiveRows.length} phiên bản khác`;
                          return (
                            <div style={{ marginTop: '7px', display: 'flex', alignItems: 'center', gap: '8px', flexWrap: 'wrap' }}>
                              <button
                                type="button"
                                onClick={(e) => {
                                  e.stopPropagation();
                                  toggleGroupExpand(groupKey);
                                }}
                                style={{
                                  display: 'inline-flex',
                                  alignItems: 'center',
                                  gap: '5px',
                                  padding: '3px 10px',
                                  borderRadius: '999px',
                                  border: '1px solid #E5D4CC',
                                  background: isExpanded ? '#F5EDE8' : '#FAF7F4',
                                  color: '#6F221F',
                                  fontSize: '0.73rem',
                                  fontWeight: '700',
                                  cursor: 'pointer'
                                }}
                              >
                                {isExpanded ? <ChevronUp size={13} /> : <ChevronDown size={13} />}
                                {isExpanded
                                  ? `Thu gọn ${older.length} phiên bản trước`
                                  : `Xem thêm ${older.length} phiên bản trước`}
                              </button>
                              {olderActiveTotal > 0 && (
                                <button
                                  type="button"
                                  onClick={(e) => {
                                    e.stopPropagation();
                                    if (!isExpanded) toggleGroupExpand(groupKey);
                                  }}
                                  style={{
                                    display: 'inline-flex',
                                    alignItems: 'center',
                                    gap: '5px',
                                    padding: '3px 10px',
                                    borderRadius: '999px',
                                    border: `1px solid ${hasNonLiveCollapsed ? '#FCD34D' : '#86EFAC'}`,
                                    background: hasNonLiveCollapsed ? '#FFFBEB' : '#ECFDF3',
                                    color: hasNonLiveCollapsed ? '#92400E' : '#15803D',
                                    fontSize: '0.72rem',
                                    fontWeight: '700',
                                    cursor: 'pointer'
                                  }}
                                >
                                  <Users size={11} />
                                  {olderActiveTag}
                                </button>
                              )}
                            </div>
                          );
                        })()}
                      </div>
                    </div>

                    <div style={{ display: 'flex', alignItems: 'center', gap: '10px', flexShrink: 0 }}>
                      <span style={{
                        fontSize: '0.73rem',
                        fontWeight: '700',
                        padding: '4px 10px',
                        borderRadius: '999px',
                        whiteSpace: 'nowrap',
                        background: badge.bg,
                        color: badge.color,
                        border: `1px solid ${badge.border}`
                      }}>
                        {badge.text}
                      </span>
                      <button
                        type="button"
                        className={`btn btn-sm ${isPending ? 'btn-primary' : 'btn-secondary'}`}
                        onClick={(e) => {
                          e.stopPropagation();
                          openItem(rowItem);
                        }}
                        style={{ display: 'inline-flex', alignItems: 'center', gap: '6px', whiteSpace: 'nowrap' }}
                      >
                        <Eye size={14} /> {isPending ? 'Thẩm định' : 'Xem chi tiết'}
                      </button>
                    </div>
                  </article>
                );
              };

              return (
                <React.Fragment key={groupKey}>
                  {renderRowContent(item, false)}
                  {isExpanded && older.map(subItem => renderRowContent(subItem, true))}
                </React.Fragment>
              );
            })
          ) : (
            <div style={{ padding: '40px 20px', textAlign: 'center', color: 'var(--color-charcoal-500)', fontSize: '0.88rem' }}>
              {searchTerm.trim()
                ? `Không tìm thấy phiên bản nào khớp với từ khóa "${searchTerm.trim()}".`
                : filter === 'live' && categoryFilter === 'tour' && approvedSubFilter !== 'all'
                  ? ({
                      public: 'Hiện không có tuyến đã phê duyệt nào đang công khai.',
                      paused: 'Hiện không có tuyến đã phê duyệt nào đang tạm ngưng.',
                      scheduled: 'Hiện không có phiên bản nào đang hẹn giờ công bố.',
                      archived: 'Hiện không có tuyến đã phê duyệt nào đang ở trạng thái lưu trữ.'
                    }[approvedSubFilter] || 'Chưa có dữ liệu trong mục này.')
                  : ({
                      pending_review: 'Hiện không có phiên bản nào đang chờ phê duyệt.',
                      live: 'Chưa có phiên bản nào đã được phê duyệt.',
                      superseded: 'Chưa có phiên bản cũ nào đã được thay thế.',
                      withdrawn: 'Chưa có phiên bản nào bị thu hồi.',
                      rejected: 'Hiện không có phiên bản nào bị từ chối.',
                      all: 'Chưa có hồ sơ nào được đệ trình cho bảo tàng này.'
                    }[filter] || 'Chưa có dữ liệu trong mục này.')}
            </div>
          )}
        </div>
      </section>

      {/* CURATOR INSPECTION MODAL (WEB-C03: DIFF VIEW) */}
      {selected && typeof document !== 'undefined' && createPortal(
        <div className="modal-overlay" onClick={closeItem}>
          <section
            className="modal-dialog"
            style={{ maxWidth: '1100px', width: '95vw', maxHeight: 'calc(100vh - 40px)', display: 'flex', flexDirection: 'column', minHeight: 0 }}
            onClick={(e) => e.stopPropagation()}
          >
            {/* Modal Header */}
            <div className="modal-header" style={{ borderBottom: '1px solid var(--color-paper-border)', padding: '14px 20px' }}>
              <div>
                <div style={{ display: 'flex', alignItems: 'center', gap: '8px', marginBottom: '2px' }}>
                  <span style={{
                    fontSize: '0.72rem',
                    textTransform: 'uppercase',
                    letterSpacing: '0.08em',
                    fontWeight: '700',
                    color: 'var(--color-burgundy-700)'
                  }}>
                    {typeName[selected.type] || 'HỒ SƠ THẨM ĐỊNH'}
                  </span>
                  <span style={{ color: 'var(--color-charcoal-300)' }}>·</span>
                  <span style={{ fontSize: '0.8rem', color: 'var(--color-charcoal-500)' }}>
                    {selected.type === 'new_tour'
                      ? `Phiên bản v${selected.versionNo || 1}`
                      : `Mã hồ sơ #${selected.backendId || selected.id}`}
                  </span>
                  {selected.languageCode && (
                    <>
                      <span style={{ color: 'var(--color-charcoal-300)' }}>·</span>
                      <span style={{
                        fontSize: '0.72rem',
                        fontWeight: '700',
                        padding: '1px 7px',
                        borderRadius: '4px',
                        background: selected.languageCode?.toLowerCase() === 'en' ? '#EFF6FF' : '#F1F5F9',
                        color: selected.languageCode?.toLowerCase() === 'en' ? '#1D4ED8' : '#475569',
                        border: `1px solid ${selected.languageCode?.toLowerCase() === 'en' ? '#BFDBFE' : '#CBD5E1'}`
                      }}>
                        Ngôn ngữ: {selected.languageCode?.toUpperCase()} {selected.languageCode?.toLowerCase() === 'en' ? '(Tiếng Anh)' : '(Tiếng Việt)'}
                      </span>
                    </>
                  )}
                </div>
                <h2 className="modal-title font-serif" style={{ fontSize: '1.25rem', color: 'var(--color-charcoal-900)' }}>
                  {selected.title}
                </h2>
                <p style={{ color: 'var(--color-charcoal-500)', fontSize: '.8rem', marginTop: '2px' }}>
                  <strong>{itemMeta(selected)}</strong> · Đệ trình bởi: {resolveSubmitterName(selected.submittedBy, selected.isAiGenerated, users, currentUser)} ({formatCurationDate(selected.submittedDate)})
                </p>
              </div>

              <div style={{ display: 'flex', alignItems: 'center', gap: '10px' }}>
                <button type="button" className="dialog-icon-close btn btn-secondary btn-sm" aria-label="Đóng" onClick={closeItem}>
                  <X size={16} />
                </button>
              </div>
            </div>

            {/* Modal Body */}
            <div className="modal-body" style={{ flex: 1, minHeight: 0, overflowY: 'auto', padding: '16px 20px', display: 'flex', flexDirection: 'column', gap: '14px' }}>
              {/* Summary of Changes */}
              <div style={{
                padding: '10px 14px',
                borderLeft: '4px solid var(--color-gold-500)',
                background: 'var(--color-paper-card)',
                borderRadius: '0 8px 8px 0',
                border: '1px solid var(--color-paper-border)',
                borderLeftWidth: '4px'
              }}>
                <div style={{ display: 'flex', alignItems: 'center', gap: '8px', marginBottom: '2px' }}>
                  <AlertCircle size={14} color="var(--color-gold-600)" />
                  <strong style={{ fontSize: '0.825rem', color: 'var(--color-charcoal-900)' }}>
                    Phạm vi & Mục đích thay đổi:
                  </strong>
                </div>
                <p style={{ margin: 0, fontSize: '.825rem', color: 'var(--color-charcoal-700)', lineHeight: 1.45 }}>
                  {selected.changesSummary}
                </p>
              </div>

              {/* CURATOR QUALITY GATE (Checklist tiêu chuẩn) */}
              {selected.status === 'pending_review' && (
                <div style={{
                  background: 'var(--admin-bg, #FFFDF9)',
                  border: '1px dashed var(--color-gold-400)',
                  borderRadius: '8px',
                  padding: '10px 14px'
                }}>
                  <div style={{ display: 'flex', alignItems: 'center', gap: '8px', marginBottom: '6px' }}>
                    <ShieldCheck size={15} color="var(--color-burgundy-700)" />
                    <strong style={{ fontSize: '0.8rem', color: 'var(--color-burgundy-900)' }}>
                      TIÊU CHUẨN THẨM ĐỊNH GIÁM TUYỂN (Kiểm tra trước khi phê duyệt):
                    </strong>
                  </div>
                  <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(220px, 1fr))', gap: '10px' }}>
                    <label style={{ display: 'flex', alignItems: 'center', gap: '8px', fontSize: '0.8rem', cursor: 'pointer' }}>
                      <input
                        type="checkbox"
                        checked={checklist.factualAccuracy}
                        onChange={(e) => setChecklist(prev => ({ ...prev, factualAccuracy: e.target.checked }))}
                      />
                      <span>Đúng niên đại & dữ liệu khảo cổ</span>
                    </label>
                    <label style={{ display: 'flex', alignItems: 'center', gap: '8px', fontSize: '0.8rem', cursor: 'pointer' }}>
                      <input
                        type="checkbox"
                        checked={checklist.heritageTone}
                        onChange={(e) => setChecklist(prev => ({ ...prev, heritageTone: e.target.checked }))}
                      />
                      <span>Văn phong chuẩn mực bảo tàng</span>
                    </label>
                    <label style={{ display: 'flex', alignItems: 'center', gap: '8px', fontSize: '0.8rem', cursor: 'pointer' }}>
                      <input
                        type="checkbox"
                        checked={checklist.ageAppropriate}
                        onChange={(e) => setChecklist(prev => ({ ...prev, ageAppropriate: e.target.checked }))}
                      />
                      <span>Phù hợp độ tuổi đối tượng</span>
                    </label>
                  </div>
                </div>
              )}

              {/* VIEW: SIDE-BY-SIDE DIFF VIEW OR TOUR STOP INSPECTION */}
              {selected.type === 'new_tour' ? (
                <div style={{ display: 'flex', flexDirection: 'column', gap: '14px' }}>
                  {(tourVersionDetail?.unavailableStopCount || selected.unavailableStopCount || 0) > 0 && (
                    <div style={{ padding: '10px 14px', borderRadius: '8px', background: '#FFFBEB', border: '1px solid #FDE68A', fontSize: '0.82rem', color: '#92400E' }}>
                      <strong>⚠ Cảnh báo hiện vật bảo trì:</strong> Phiên bản này đang có {tourVersionDetail?.unavailableStopCount || selected.unavailableStopCount} hiện vật tạm bảo trì / ngừng trưng bày.
                    </div>
                  )}
                  {selected.withdrawReason && (
                    <div style={{ padding: '10px 14px', borderRadius: '8px', background: '#FEF2F2', border: '1px solid #FECACA', fontSize: '0.82rem', color: '#991B1B' }}>
                      <strong>Phiên bản đã thu hồi:</strong> {selected.withdrawReason}
                    </div>
                  )}
                  <div style={{ background: 'var(--admin-bg, #FAF7F2)', padding: '14px 18px', borderRadius: '8px', border: '1px solid var(--color-paper-border)' }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '8px', flexWrap: 'wrap', gap: '8px' }}>
                      <strong style={{ color: 'var(--color-burgundy-900)', fontSize: '0.95rem' }}>
                        Thông tin Lộ trình Tham quan (Phiên bản v{selected.versionNo})
                      </strong>
                      <div style={{ display: 'flex', alignItems: 'center', gap: '8px', flexWrap: 'wrap' }}>
                        {(() => {
                          const activeVisitors = tourVersionDetail?.activeVisitorCount ?? selected.activeVisitorCount ?? 0;
                          const completedVisits = tourVersionDetail?.completedVisitCount ?? selected.completedVisitCount ?? 0;
                          return (
                            <span style={{
                              fontSize: '0.72rem',
                              padding: '2px 8px',
                              borderRadius: '12px',
                              background: activeVisitors > 0 ? '#FEF3C7' : '#F0FDF4',
                              color: activeVisitors > 0 ? '#B45309' : '#15803D',
                              fontWeight: '700',
                              border: `1px solid ${activeVisitors > 0 ? '#FDE68A' : '#BBF7D0'}`
                            }}>
                              {activeVisitors > 0
                                ? `🟢 ${activeVisitors} khách đang đi`
                                : `⚪ 0 khách đang đi (${completedVisits} lượt hoàn thành)`}
                            </span>
                          );
                        })()}
                        {tourVersionDetail?.publicAt && (
                          <span style={{ fontSize: '0.72rem', padding: '2px 8px', borderRadius: '12px', background: '#EFF6FF', color: '#1D4ED8', fontWeight: '600', border: '1px solid #BFDBFE' }}>
                            Công bố: {formatCurationDate(tourVersionDetail.publicAt)}
                          </span>
                        )}
                        <span className="badge-status badge-active" style={{ fontSize: '0.72rem' }}>
                          {selected.estimatedMinutes} phút
                        </span>
                      </div>
                    </div>

                    <div style={{ display: 'grid', gridTemplateColumns: (tourVersionDetail?.titleEn || tourVersionDetail?.descriptionEn) ? 'repeat(auto-fit, minmax(260px, 1fr))' : '1fr', gap: '12px', marginTop: '10px' }}>
                      <div style={{ background: '#FFFFFF', border: '1px solid var(--color-paper-border)', borderRadius: '8px', padding: '12px 14px' }}>
                        <div style={{ display: 'flex', alignItems: 'center', gap: '6px', marginBottom: '6px' }}>
                          <span style={{ fontSize: '0.68rem', fontWeight: '800', padding: '1px 6px', borderRadius: '4px', background: 'var(--color-burgundy-700)', color: '#FFF' }}>
                            VI
                          </span>
                          <span style={{ fontSize: '0.74rem', fontWeight: '700', color: 'var(--color-charcoal-600)' }}>
                            Nội dung Tiếng Việt
                          </span>
                        </div>
                        <div style={{ fontWeight: '700', fontSize: '0.9rem', color: 'var(--color-charcoal-900)', marginBottom: '4px' }}>
                          {tourVersionDetail?.title || selected.title}
                        </div>
                        <p style={{ margin: 0, fontSize: '0.84rem', color: 'var(--color-charcoal-700)', lineHeight: '1.5' }}>
                          {selected.proposedContent || 'Hành trình chưa có mô tả chi tiết.'}
                        </p>
                      </div>

                      {(tourVersionDetail?.titleEn || tourVersionDetail?.descriptionEn) && (
                        <section lang="en" style={{ background: '#FFFFFF', border: '1px solid var(--color-paper-border)', borderRadius: '8px', padding: '12px 14px' }}>
                          <div style={{ display: 'flex', alignItems: 'center', gap: '6px', marginBottom: '6px' }}>
                            <span style={{ fontSize: '0.68rem', fontWeight: '800', padding: '1px 6px', borderRadius: '4px', background: '#1E3A8A', color: '#FFF' }}>
                              EN
                            </span>
                            <span style={{ fontSize: '0.74rem', fontWeight: '700', color: 'var(--color-charcoal-600)' }}>
                              English Translation
                            </span>
                          </div>
                          {tourVersionDetail?.titleEn && (
                            <div style={{ fontWeight: '700', fontSize: '0.9rem', color: 'var(--color-charcoal-900)', marginBottom: '4px' }}>
                              {tourVersionDetail.titleEn}
                            </div>
                          )}
                          <p style={{ margin: 0, fontSize: '0.84rem', color: 'var(--color-charcoal-700)', lineHeight: '1.5' }}>
                            {tourVersionDetail?.descriptionEn || 'No English description provided.'}
                          </p>
                        </section>
                      )}
                    </div>
                  </div>

                  {/* KHUNG SO SÁNH SỰ KHÁC BIỆT GIỮA 2 PHIÊN BẢN (VERSION DIFF) */}
                  {loadingDiff ? (
                    <div style={{ padding: '12px', background: 'var(--admin-bg, #FFFDF8)', borderRadius: '8px', border: '1px solid var(--color-gold-300)', fontSize: '0.8rem', color: 'var(--color-charcoal-600)' }}>
                      Đang phân tích so sánh thay đổi so với phiên bản trước…
                    </div>
                  ) : tourDiff && (
                    <div style={{ background: '#FFFDF8', padding: '14px 16px', borderRadius: '8px', border: '1.5px solid var(--color-gold-400)' }}>
                      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '8px', flexWrap: 'wrap', gap: '8px' }}>
                        <strong style={{ fontSize: '0.85rem', color: 'var(--color-burgundy-900)', display: 'flex', alignItems: 'center', gap: '6px' }}>
                          <Sparkles size={15} color="var(--color-gold-600)" />
                          Đối chiếu Thay đổi Phiên bản (v{tourDiff.fromVersionNo} → v{tourDiff.toVersionNo})
                        </strong>
                        <span style={{
                          fontSize: '0.74rem',
                          fontWeight: '700',
                          padding: '2px 8px',
                          borderRadius: '12px',
                          background: tourDiff.estimatedMinutesDelta > 0 ? '#FEF3C7' : tourDiff.estimatedMinutesDelta < 0 ? '#DBEAFE' : '#F1F5F9',
                          color: tourDiff.estimatedMinutesDelta > 0 ? '#B45309' : tourDiff.estimatedMinutesDelta < 0 ? '#1D4ED8' : '#475569'
                        }}>
                          Thời lượng: {tourDiff.fromEstimatedMinutes}p → {tourDiff.toEstimatedMinutes}p ({tourDiff.estimatedMinutesDelta >= 0 ? `+${tourDiff.estimatedMinutesDelta}` : tourDiff.estimatedMinutesDelta} phút)
                        </span>
                      </div>

                      <p style={{ margin: '0 0 10px', fontSize: '0.8rem', color: 'var(--color-charcoal-700)' }}>
                        {tourDiff.summary}
                      </p>

                      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(220px, 1fr))', gap: '10px' }}>
                        {tourDiff.titleChanged && (
                          <div style={{ padding: '8px 10px', background: '#FFF', borderRadius: '6px', border: '1px solid var(--color-paper-border)', fontSize: '0.78rem' }}>
                            <strong style={{ color: 'var(--color-burgundy-800)', display: 'block', marginBottom: '2px' }}>Đổi tên hành trình:</strong>
                            <div style={{ color: 'var(--color-charcoal-500)', textDecoration: 'line-through' }}>{tourDiff.fromTitle}</div>
                            <div style={{ color: 'var(--color-charcoal-900)', fontWeight: '600' }}>{tourDiff.toTitle}</div>
                          </div>
                        )}
                        {(tourDiff.addedStops || []).length > 0 && (
                          <div style={{ padding: '8px 10px', background: '#F0FDF4', borderRadius: '6px', border: '1px solid #BBF7D0', fontSize: '0.78rem' }}>
                            <strong style={{ color: '#166534', display: 'block', marginBottom: '4px' }}>
                              + Thêm {tourDiff.addedStops.length} trạm dừng mới:
                            </strong>
                            {tourDiff.addedStops.map(s => (
                              <div key={s.artifactId} style={{ color: '#14532D', fontWeight: '600' }}>
                                • Trạm {s.orderNo}: {s.artifactName}
                              </div>
                            ))}
                          </div>
                        )}
                        {(tourDiff.removedStops || []).length > 0 && (
                          <div style={{ padding: '8px 10px', background: '#FEF2F2', borderRadius: '6px', border: '1px solid #FECACA', fontSize: '0.78rem' }}>
                            <strong style={{ color: '#991B1B', display: 'block', marginBottom: '4px' }}>
                              - Lược bỏ {tourDiff.removedStops.length} trạm dừng:
                            </strong>
                            {tourDiff.removedStops.map(s => (
                              <div key={s.artifactId} style={{ color: '#7F1D1D', fontWeight: '600' }}>
                                • {s.artifactName}
                              </div>
                            ))}
                          </div>
                        )}
                        {(tourDiff.reorderedStops || []).length > 0 && (
                          <div style={{ padding: '8px 10px', background: '#FFFBEB', borderRadius: '6px', border: '1px solid #FDE68A', fontSize: '0.78rem' }}>
                            <strong style={{ color: '#92400E', display: 'block', marginBottom: '4px' }}>
                              ⇄ Đổi thứ tự {tourDiff.reorderedStops.length} trạm:
                            </strong>
                            {tourDiff.reorderedStops.map(s => (
                              <div key={s.artifactId} style={{ color: '#78350F', fontWeight: '600' }}>
                                • {s.artifactName}: Trạm {s.fromOrderNo} → Trạm {s.toOrderNo}
                              </div>
                            ))}
                          </div>
                        )}
                      </div>
                    </div>
                  )}

                  {(() => {
                    const reviewStops = tourVersionDetail?.stops || selected.items || [];
                    const maintenanceStops = reviewStops.filter(st => {
                      const art = museumArtifacts.find(a => a.id === st.artifactId);
                      return st.isAvailable === false || art?.isActive === false;
                    });
                    return (
                      <div>
                        {maintenanceStops.length > 0 && selected.status === 'pending_review' && (
                          <div style={{
                            marginBottom: '10px',
                            padding: '10px 12px',
                            borderRadius: '8px',
                            background: '#FFFBEB',
                            border: '1px solid #FCD34D',
                            fontSize: '0.79rem',
                            color: '#92400E',
                            lineHeight: 1.45
                          }}>
                            <strong>⚠ Có {maintenanceStops.length} trạm hiện vật đang tạm bảo trì:</strong> Hệ thống sẽ chặn phê duyệt phiên bản chứa hiện vật bảo trì. Hãy từ chối để Nhân viên thay thế trạm dừng hoặc chờ hiện vật mở trưng bày lại.
                          </div>
                        )}
                        <strong style={{ display: 'block', marginBottom: '8px', fontSize: '0.825rem', color: 'var(--color-charcoal-900)' }}>
                          Danh sách trạm dừng hiện vật theo thứ tự ({reviewStops.length} trạm):
                        </strong>
                        <div style={{ display: 'flex', flexDirection: 'column', gap: '8px', maxHeight: '240px', overflowY: 'auto' }}>
                          {reviewStops.length === 0 ? (
                            <div style={{ padding: '12px', background: '#FFF', borderRadius: '6px', border: '1px dashed var(--color-paper-border)', fontSize: '0.825rem', color: 'var(--color-charcoal-500)', textAlign: 'center' }}>
                              Lộ trình này chưa gắn trạm dừng hiện vật nào.
                            </div>
                          ) : (
                            reviewStops.map((stop, idx) => {
                              const art = museumArtifacts.find(a => a.id === stop.artifactId);
                              const stopTopics = stop.topicNames?.length
                                ? stop.topicNames
                                : (art?.topics?.map(t => typeof t === 'string' ? t : t?.name).filter(Boolean) || []);
                              const isNewlyAdded = (tourDiff?.addedStops || []).some(a => a.artifactId === stop.artifactId);
                              const isStopMaintenance = stop.isAvailable === false || art?.isActive === false;
                              return (
                                <div
                                  key={stop.artifactId || idx}
                                  style={{
                                    display: 'flex',
                                    alignItems: 'center',
                                    justifyContent: 'space-between',
                                    gap: '12px',
                                    padding: '10px 14px',
                                    background: isStopMaintenance ? '#FFFBEB' : (isNewlyAdded ? '#F0FDF4' : '#FFFFFF'),
                                    border: isStopMaintenance
                                      ? '1px solid #FCD34D'
                                      : (isNewlyAdded ? '1px solid #86EFAC' : '1px solid var(--color-paper-border)'),
                                    borderRadius: '6px'
                                  }}
                                >
                                  <div style={{ display: 'flex', alignItems: 'center', gap: '12px', minWidth: 0, flex: 1 }}>
                                    <div style={{
                                      width: '26px',
                                      height: '26px',
                                      borderRadius: '50%',
                                      background: isStopMaintenance ? '#D97706' : (isNewlyAdded ? '#16A34A' : 'var(--color-burgundy-700)'),
                                      color: '#FFFFFF',
                                      display: 'flex',
                                      alignItems: 'center',
                                      justifyContent: 'center',
                                      fontSize: '0.75rem',
                                      fontWeight: '700',
                                      flexShrink: 0
                                    }}>
                                      {stop.orderNo || idx + 1}
                                    </div>
                                    <div style={{ flex: 1, minWidth: 0 }}>
                                      <div style={{ display: 'flex', alignItems: 'center', gap: '8px', flexWrap: 'wrap' }}>
                                        <span style={{ fontWeight: '600', fontSize: '0.85rem', color: 'var(--color-charcoal-900)' }}>
                                          {stop.artifactName || (art ? art.name : `Hiện vật #${stop.artifactId}`)}
                                        </span>
                                        {isNewlyAdded && (
                                          <span style={{ fontSize: '0.68rem', fontWeight: '700', padding: '1px 6px', borderRadius: '8px', background: '#DCFCE7', color: '#15803D' }}>
                                            + MỚI
                                          </span>
                                        )}
                                        {isStopMaintenance && (
                                          <span
                                            title={stop.unavailableReason || 'Tạm bảo trì / ngừng trưng bày'}
                                            style={{ fontSize: '0.68rem', fontWeight: '700', padding: '1px 7px', borderRadius: '8px', background: '#FEF3C7', color: '#92400E', border: '1px solid #FCD34D' }}
                                          >
                                            ⚠ Tạm bảo trì
                                          </span>
                                        )}
                                      </div>
                                      <div style={{ fontSize: '0.75rem', color: 'var(--color-charcoal-500)' }}>
                                        Mã: {stop.artifactCode || art?.code || `#${stop.artifactId}`} {(stop.galleryName || art?.galleryName) ? `• Phòng: ${stop.galleryName || art?.galleryName}` : ''}
                                      </div>
                                    </div>
                                  </div>
                                  {stopTopics.length > 0 && (
                                    <div style={{ display: 'flex', gap: '4px', flexWrap: 'wrap', justifyContent: 'flex-end' }}>
                                      {stopTopics.map(tName => (
                                        <span
                                          key={tName}
                                          style={{
                                            fontSize: '0.68rem',
                                            fontWeight: '600',
                                            padding: '2px 8px',
                                            borderRadius: '10px',
                                            background: '#F1ECE1',
                                            color: 'var(--color-burgundy-800)',
                                            border: '1px solid var(--color-paper-border)'
                                          }}
                                        >
                                          {tName}
                                        </span>
                                      ))}
                                    </div>
                                  )}
                                </div>
                              );
                            })
                          )}
                        </div>
                      </div>
                    );
                  })()}

                  {/* TÙY CHỌN THỜI ĐIỂM CÔNG BỐ (PUBLIC_AT) CHO GIÁM TUYỂN */}
                  {selected.status === 'pending_review' && (
                    <div style={{ padding: '12px 14px', background: '#FAF7F2', borderRadius: '8px', border: '1px solid var(--color-paper-border)' }}>
                      <strong style={{ display: 'block', fontSize: '0.8125rem', color: 'var(--color-burgundy-900)', marginBottom: '8px' }}>
                        Thời điểm công bố phiên bản lộ trình:
                      </strong>
                      <div style={{ display: 'flex', alignItems: 'center', gap: '18px', flexWrap: 'wrap' }}>
                        <label style={{ display: 'inline-flex', alignItems: 'center', gap: '6px', fontSize: '0.82rem', cursor: 'pointer', fontWeight: publishMode === 'immediate' ? '600' : 'normal' }}>
                          <input
                            type="radio"
                            name="tourPublishMode"
                            checked={publishMode === 'immediate'}
                            onChange={() => setPublishMode('immediate')}
                          />
                          <span>Xuất bản ngay sau khi duyệt</span>
                        </label>
                        <label style={{ display: 'inline-flex', alignItems: 'center', gap: '6px', fontSize: '0.82rem', cursor: 'pointer', fontWeight: publishMode === 'scheduled' ? '600' : 'normal' }}>
                          <input
                            type="radio"
                            name="tourPublishMode"
                            checked={publishMode === 'scheduled'}
                            onChange={() => setPublishMode('scheduled')}
                          />
                          <span>Hẹn giờ công bố trong tương lai</span>
                        </label>
                        {publishMode === 'scheduled' && (
                          <input
                            type="datetime-local"
                            className="form-input"
                            style={{ width: 'auto', minHeight: '38px', fontSize: '0.82rem', padding: '6px 12px' }}
                            value={scheduledPublicAt}
                            onChange={(e) => setScheduledPublicAt(e.target.value)}
                          />
                        )}
                      </div>
                    </div>
                  )}
                </div>
              ) : (
                <div style={{ display: 'grid', gap: '16px' }}>
                  <EvidenceViewer
                    fileUrl={selected.evidenceFileUrl || ''}
                    fileName={selected.evidenceFileName || ''}
                    location={selected.evidenceLocation || ''}
                    excerpt={selected.evidenceExcerpt || ''}
                    defaultOpen={Boolean(selected.evidenceFileUrl)}
                    showMissingWarning
                    blockMissing={isAiMissingEvidence && selected.status === 'pending_review'}
                    title="Tài liệu chứng minh nguồn gốc & đối chiếu (Evidence)"
                  />
                  <div style={{
                    display: 'grid',
                    gridTemplateColumns: 'repeat(auto-fit, minmax(340px, 1fr))',
                    gap: '16px'
                  }}>
                    {/* Left Column: Current Published Version OR Submission Summary */}
                    <article style={{
                      border: '1px solid var(--color-paper-border)',
                      borderRadius: '10px',
                      padding: '16px',
                      background: 'var(--color-paper-card)'
                    }}>
                      <div style={{
                        display: 'flex',
                        alignItems: 'center',
                        justifyContent: 'space-between',
                        paddingBottom: '10px',
                        marginBottom: '12px',
                        borderBottom: '1px solid var(--color-paper-border)'
                      }}>
                        <div style={{ display: 'flex', alignItems: 'center', gap: '6px' }}>
                          <span style={{
                            width: '8px',
                            height: '8px',
                            borderRadius: '50%',
                            background: selected.currentVersion ? 'var(--color-charcoal-400)' : 'var(--color-gold-500)'
                          }} />
                          <strong style={{ fontSize: '0.875rem', color: 'var(--color-charcoal-800)' }}>
                            {selected.currentVersion ? 'BẢN HIỆN TẠI (Đang xuất bản)' : 'THÔNG TIN HỒ SƠ ĐỆ TRÌNH'}
                          </strong>
                        </div>
                        <span style={{ fontSize: '0.72rem', color: 'var(--color-charcoal-500)' }}>
                          {selected.currentVersion ? 'v1.0 Live' : 'Xuất bản lần đầu'}
                        </span>
                      </div>

                      {selected.currentVersion ? (
                        <div style={{
                          fontSize: '0.85rem',
                          lineHeight: 1.6,
                          color: 'var(--color-charcoal-700)',
                          whiteSpace: 'pre-line',
                          background: '#FFF',
                          padding: '12px 14px',
                          borderRadius: '6px',
                          border: '1px solid var(--color-paper-border)',
                          minHeight: '130px',
                          maxHeight: '240px',
                          overflowY: 'auto'
                        }}>
                          {selected.currentVersion}
                        </div>
                      ) : (
                        <div style={{
                          display: 'flex',
                          flexDirection: 'column',
                          gap: '10px',
                          background: '#FFF',
                          padding: '14px',
                          borderRadius: '8px',
                          border: '1px solid var(--color-paper-border)',
                          fontSize: '0.84rem'
                        }}>
                          <div>
                            <div style={{ fontSize: '0.72rem', color: 'var(--color-charcoal-500)', marginBottom: '2px' }}>Hiện vật</div>
                            <div style={{ fontWeight: 600, color: 'var(--color-charcoal-800)' }}>{selected.artifactName || selected.title || '—'}</div>
                          </div>
                          <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: '10px' }}>
                            <div>
                              <div style={{ fontSize: '0.72rem', color: 'var(--color-charcoal-500)', marginBottom: '2px' }}>Mã hồ sơ</div>
                              <div style={{ fontWeight: 600, color: 'var(--color-charcoal-800)' }}>#{selected.id}</div>
                            </div>
                            <div>
                              <div style={{ fontSize: '0.72rem', color: 'var(--color-charcoal-500)', marginBottom: '2px' }}>Ngôn ngữ</div>
                              <div style={{ fontWeight: 600, color: 'var(--color-charcoal-800)' }}>{selected.languageCode === 'en' ? 'EN (Tiếng Anh)' : 'VI (Tiếng Việt)'}</div>
                            </div>
                          </div>
                          <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: '10px' }}>
                            <div>
                              <div style={{ fontSize: '0.72rem', color: 'var(--color-charcoal-500)', marginBottom: '2px' }}>Người đệ trình</div>
                              <div style={{ fontWeight: 600, color: 'var(--color-charcoal-800)' }}>{selected.submittedByName || selected.submittedBy || 'Nhân viên Bảo tàng'}</div>
                            </div>
                            <div>
                              <div style={{ fontSize: '0.72rem', color: 'var(--color-charcoal-500)', marginBottom: '2px' }}>Thời gian</div>
                              <div style={{ fontWeight: 600, color: 'var(--color-charcoal-800)' }}>{formatCurationDate(selected.submittedAt || selected.submittedDate) || '—'}</div>
                            </div>
                          </div>
                          <div style={{ paddingTop: '8px', borderTop: '1px dashed var(--color-paper-border)', fontSize: '0.78rem', color: 'var(--color-charcoal-500)' }}>
                            Hồ sơ này chưa có bản xuất bản trước đó. Nếu phê duyệt, nội dung bên phải sẽ được phát hành trực tiếp.
                          </div>
                        </div>
                      )}
                    </article>

                    {/* Right Column: Proposed Revision */}
                    <article style={{
                      border: '1.5px solid var(--color-gold-400)',
                      borderRadius: '10px',
                      padding: '16px',
                      background: '#FFFDF8',
                      boxShadow: 'var(--shadow-gold)'
                    }}>
                      <div style={{
                        display: 'flex',
                        alignItems: 'center',
                        justifyContent: 'space-between',
                        paddingBottom: '10px',
                        marginBottom: '12px',
                        borderBottom: '1px solid var(--color-gold-200)'
                      }}>
                        <div style={{ display: 'flex', alignItems: 'center', gap: '6px' }}>
                          <span style={{
                            width: '8px',
                            height: '8px',
                            borderRadius: '50%',
                            background: 'var(--color-success)'
                          }} />
                          <strong style={{ fontSize: '0.875rem', color: 'var(--color-burgundy-900)' }}>
                            {selected.currentVersion ? 'NỘI DUNG ĐỆ TRÌNH (Bản đề xuất sửa đổi)' : 'NỘI DUNG ĐỆ TRÌNH (Xuất bản lần đầu)'}
                          </strong>
                        </div>
                        <span style={{
                          fontSize: '0.72rem',
                          padding: '2px 8px',
                          borderRadius: '10px',
                          background: 'var(--color-gold-100)',
                          color: 'var(--color-gold-700)',
                          fontWeight: '700'
                        }}>
                          MỚI ĐỆ TRÌNH
                        </span>
                      </div>
                    {selectedContentWarnings.length > 0 && (
                      <div role="alert" style={{ marginBottom: 12, padding: '10px 12px', borderRadius: 8, border: '1px solid #F0B44D', background: '#FFF8E8', color: '#7A3E00', fontSize: '.84rem' }}>
                        <strong>Chưa thể phê duyệt: phát hiện nội dung cần chỉnh sửa.</strong>
                        <ul style={{ margin: '6px 0 0', paddingLeft: 20 }}>
                          {selectedContentWarnings.map(warning => <li key={warning}>{warning}</li>)}
                        </ul>
                        <div style={{ marginTop: 6 }}>{inappropriateContentWarning}</div>
                      </div>
                    )}

                      {/* Display as Quiz cards if JSON */}
                      {isQuiz && parsedProposedQuiz ? (
                        <div style={{ display: 'grid', gap: '10px', maxHeight: '240px', overflowY: 'auto', paddingRight: '4px' }}>
                          {parsedProposedQuiz.map((q, idx) => (
                            <div
                              key={idx}
                              style={{
                                background: '#FFF',
                                padding: '10px 12px',
                                borderRadius: '8px',
                                border: '1px solid var(--color-gold-300)'
                              }}
                            >
                              <strong style={{ fontSize: '0.825rem', color: 'var(--color-charcoal-900)' }}>
                                Câu {idx + 1}: {q.question}
                              </strong>
                              <div style={{ marginTop: '6px', display: 'grid', gap: '4px' }}>
                                {q.options.map((opt, oIdx) => (
                                  <div
                                    key={oIdx}
                                    style={{
                                      fontSize: '0.78rem',
                                      padding: '4px 8px',
                                      borderRadius: '4px',
                                      background: oIdx === q.correctIndex ? 'var(--color-success-bg)' : '#F9F9F9',
                                      color: oIdx === q.correctIndex ? 'var(--color-success)' : 'var(--color-charcoal-700)',
                                      fontWeight: oIdx === q.correctIndex ? '600' : 'normal',
                                      display: 'flex',
                                      alignItems: 'center',
                                      gap: '6px'
                                    }}
                                  >
                                    <span>{String.fromCharCode(65 + oIdx)}. {opt}</span>
                                    {oIdx === q.correctIndex && <Check size={13} />}
                                  </div>
                                ))}
                              </div>
                              {q.explanation && (
                                <p style={{ margin: '6px 0 0', fontSize: '0.72rem', color: 'var(--color-charcoal-600)', fontStyle: 'italic' }}>
                                  Giải thích: {q.explanation}
                                </p>
                              )}
                            </div>
                          ))}
                        </div>
                      ) : (
                        <div style={{
                          fontSize: '0.85rem',
                          lineHeight: 1.6,
                          color: 'var(--color-charcoal-900)',
                          whiteSpace: 'pre-line',
                          background: '#FFF',
                          padding: '12px 14px',
                          borderRadius: '6px',
                          border: '1px solid var(--color-gold-200)',
                          minHeight: '130px',
                          maxHeight: '240px',
                          overflowY: 'auto'
                        }}>
                          {selected.proposedContent}
                        </div>
                      )}
                      {selected.audioUrl && (
                        <div style={{ marginTop: 12, padding: '10px 12px', background: '#FFF', border: '1px solid var(--color-gold-200)', borderRadius: 8 }}>
                          <strong style={{ display: 'block', marginBottom: 8, fontSize: '.85rem' }}>Bản đọc đính kèm</strong>
                          {reviewAudioUrl ? <audio aria-label="Nghe audio bản nháp" controls preload="metadata" src={reviewAudioUrl} style={{ width: '100%' }} /> : <p role={reviewAudioError ? 'alert' : 'status'} style={{ margin: 0, fontSize: '.8rem' }}>{reviewAudioError || 'Đang tải bản đọc…'}</p>}
                        </div>
                      )}
                    </article>
                  </div>
                </div>
              )}


              {/* Feedback Note Input */}
              {selected.status === 'pending_review' && (
                <div style={{ marginTop: '4px' }}>
                  <label className="form-label" style={{ fontWeight: '600', fontSize: '0.8125rem', color: 'var(--color-charcoal-800)', marginBottom: '4px' }}>
                    Ghi chú Chuyên môn của Giám tuyển (Bắt buộc khi từ chối):
                  </label>
                  <textarea
                    className="form-textarea"
                    rows={2}
                    value={note}
                    disabled={submittingDecision}
                    onChange={(e) => setNote(e.target.value)}
                    style={{ minHeight: '56px', maxHeight: '90px', fontSize: '0.85rem' }}
                    placeholder="Nhập nhận xét về niên đại, tính xác thực, nguồn tài liệu hoặc văn phong cần Nhân viên bảo tàng điều chỉnh..."
                  />
                </div>
              )}

              {/* Previous Feedback History */}
              {selected.status !== 'pending_review' && selected.feedback && (
                <div style={{
                  padding: '12px 16px',
                  background: 'var(--color-paper-accent)',
                  borderRadius: '8px',
                  border: '1px solid var(--color-paper-border)',
                  display: 'flex',
                  gap: '10px',
                  alignItems: 'flex-start'
                }}>
                  <MessageSquare size={16} color="var(--color-burgundy-700)" style={{ marginTop: '2px', flexShrink: 0 }} />
                  <div>
                    <strong style={{ fontSize: '0.825rem', color: 'var(--color-charcoal-900)' }}>
                      Ý kiến Giám tuyển đã ghi nhận:
                    </strong>
                    <p style={{ margin: '4px 0 0', fontSize: '0.825rem', color: 'var(--color-charcoal-700)' }}>
                      {selected.feedback}
                    </p>
                  </div>
                </div>
              )}
            </div>

            {/* Modal Footer & Actions */}
            <div className="modal-footer" style={{
              padding: '12px 20px',
              borderTop: '1px solid var(--color-paper-border)',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'space-between',
              background: 'var(--color-paper-card)',
              flexShrink: 0
            }}>
              <div style={{ display: 'flex', alignItems: 'center', gap: '10px' }}>
                <button type="button" className="btn btn-secondary" disabled={submittingDecision} onClick={closeItem}>
                  Đóng
                </button>
                {selected.type === 'new_tour' && selected.rawStatus === 'approved' && selected.tourOperationalStatus !== 'archived' && (
                  <button
                    type="button"
                    className="btn btn-secondary btn-sm"
                    style={{ color: '#B42318', borderColor: '#FCA5A5', display: 'inline-flex', alignItems: 'center', gap: '6px' }}
                    disabled={submittingDecision}
                    onClick={() => setWithdrawModalOpen(true)}
                  >
                    <RotateCcw size={14} /> Thu hồi phiên bản v{selected.versionNo}
                  </button>
                )}
              </div>

              {selected.status === 'pending_review' && (
                <div style={{ display: 'flex', gap: '10px', flexWrap: 'wrap' }}>
                  <button
                    type="button"
                    className="btn btn-secondary btn-sm"
                    style={{ color: 'var(--color-danger)', borderColor: 'var(--color-danger)' }}
                    disabled={submittingDecision}
                    onClick={() => setDecision('reject')}
                  >
                    <X size={14} /> Từ chối hồ sơ
                  </button>

                  <button
                    type="button"
                    className="btn btn-primary btn-sm"
                    style={{ background: 'var(--color-success)', borderColor: 'var(--color-success)' }}
                    disabled={submittingDecision || selectedContentWarnings.length > 0 || isAiMissingEvidence}
                    title={isAiMissingEvidence ? 'Nội dung AI cần có tài liệu chứng minh nguồn gốc trước khi phê duyệt' : undefined}
                    onClick={() => setDecision('approve')}
                  >
                    <Check size={14} /> {selected.type === 'new_tour' && publishMode === 'scheduled' ? 'Phê duyệt & Hẹn giờ công bố' : 'Phê duyệt & Xuất bản ngay'}
                  </button>
                </div>
              )}
            </div>

            {/* 2-Step Confirmation Banner */}
            {decision && (
              <div style={{
                padding: '14px 24px',
                background: decision === 'approve' ? 'var(--color-success-bg)' : 'var(--color-danger-bg)',
                borderTop: '1px solid var(--color-paper-border)',
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'space-between',
                flexWrap: 'wrap',
                gap: '12px'
              }}>
                <div style={{ fontSize: '0.85rem', color: 'var(--color-charcoal-900)' }}>
                  Xác nhận hành động: <strong>
                    {decision === 'approve'
                      ? (selected.type === 'new_tour' && publishMode === 'scheduled' && scheduledPublicAt
                          ? `PHÊ DUYỆT & HẸN GIỜ CÔNG BỐ (${formatCurationDate(scheduledPublicAt)})`
                          : 'PHÊ DUYỆT & XUẤT BẢN NGAY CHO KHÁCH THAM QUAN')
                      : 'TỪ CHỐI HỒ SƠ ĐỆ TRÌNH NÀY'}
                  </strong>
                </div>

                <div style={{ display: 'flex', gap: '8px' }}>
                  <button
                    type="button"
                    className="btn btn-secondary btn-sm"
                    disabled={submittingDecision}
                    onClick={() => setDecision('')}
                  >
                    Hủy
                  </button>
                  <button
                    type="button"
                    className="btn btn-primary btn-sm"
                    style={{
                      background: decision === 'approve' ? 'var(--color-success)' : 'var(--color-danger)',
                      borderColor: 'transparent'
                    }}
                    disabled={submittingDecision || (decision === 'approve' && (selectedContentWarnings.length > 0 || isAiMissingEvidence))}
                    onClick={submitDecision}
                  >
                    <CheckSquare size={14} /> {submittingDecision ? 'Đang xử lý…' : 'Xác nhận thi hành'}
                  </button>
                </div>
              </div>
            )}
          </section>
        </div>,
        document.body
      )}
      {withdrawModalOpen && selected && (
        <WithdrawVersionModal
          tourTitle={selected.title || selected.targetArtifactName}
          versionNo={selected.versionNo}
          activeVisitorCount={tourVersionDetail?.activeVisitorCount ?? selected.activeVisitorCount ?? 0}
          onClose={() => setWithdrawModalOpen(false)}
          onConfirm={async (reason, stopActiveVisits) => {
            const res = await withdrawTourVersion(selected.backendId, reason, stopActiveVisits);
            if (res?.success) {
              setWithdrawModalOpen(false);
              closeItem();
            }
          }}
        />
      )}
    </div>
  );
}

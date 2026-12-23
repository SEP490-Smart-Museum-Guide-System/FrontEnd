import { getAuthToken } from './auth.js';
import { apiErrorMessage, networkError } from './apiErrors.js';

const base = (import.meta.env?.VITE_API_BASE_URL ?? '/api').replace(/\/+$/, '');

export async function backend(path, { method = 'GET', body, signal, timeoutMs = 15000 } = {}) {
  const token = getAuthToken();
  const lang = (localStorage.getItem('smgs.language') === 'en') ? 'en' : 'vi';
  let response;
  try { response = await fetch(`${base}/${path}`, {
    method, signal: signal ? AbortSignal.any([signal, AbortSignal.timeout(timeoutMs)]) : AbortSignal.timeout(timeoutMs),
    headers: { Accept: 'application/json', 'Accept-Language': lang, ...(body ? { 'Content-Type': 'application/json' } : {}),
      ...(token ? { Authorization: `Bearer ${token}` } : {}) },
    ...(body ? { body: JSON.stringify(body) } : {}),
  }); } catch (cause) { throw networkError(cause, signal); }
  const result = await response.json().catch(() => null);
  if (!response.ok || result?.isSuccess === false) {
    const errorMsg = apiErrorMessage(result, response.status);
    if (response.status === 401 && token && typeof window !== 'undefined') {
      window.dispatchEvent(new CustomEvent('smgs:unauthorized', { detail: { message: errorMsg } }));
    }
    const error = new Error(errorMsg);
    error.status = response.status;
    error.code = result?.code;
    error.outcomeUnknown = method !== 'GET' && response.status >= 500;
    const retryAfter = Number(response.headers.get('Retry-After'));
    if (Number.isFinite(retryAfter) && retryAfter > 0) error.retryAfterSeconds = retryAfter;
    throw error;
  }
  if (!result || !Object.hasOwn(result, 'data')) {
    const error = new Error('Phản hồi máy chủ không hợp lệ.');
    error.outcomeUnknown = method !== 'GET';
    throw error;
  }
  return result.data;
}

// Both paginated envelopes and array endpoints are used by the BE.
// Empty data is authoritative; never replace it with demo records.
export async function allPages(path, options = {}) {
  const rows = [];
  const pagedArray = options.pagedArray ?? /^(tours(?:\/manage)?|question-bank\/questions|commerce\/(?:orders\/me|passes\/me|museums\/[^/]+\/orders)|quiz-attempts\/me|recognitions\/me|gamification\/me\/transactions)$/.test(path.split('?')[0]);
  for (let page = 1; ; page++) {
    const data = await backend(`${path}${path.includes('?') ? '&' : '?'}page=${page}&pageSize=50`, options);
    const items = Array.isArray(data) ? data : data?.items;
    if (!Array.isArray(items)) throw new Error('Danh sách trả về không hợp lệ.');
    rows.push(...items);
    if (Array.isArray(data) ? (!pagedArray || items.length < 50) : (page >= data.totalPages || rows.length >= data.totalCount || items.length === 0)) return rows;
    if (page >= 1000) throw new Error('Danh sách quá lớn. Vui lòng lọc dữ liệu.');
  }
}

export const apiRoles = { administrator: 'Admin', museumStaff: 'Museum Staff', curator: 'Curator', systemStaff: 'Staff', visitor: 'Visitor' };
export function museumView(m) {
  return { ...m, backendId: m.id, shortName: m.name, code: String(m.id), address: m.address ?? '',
    image: m.coverImageUrl || '', description: m.description || '', openingHours: m.openingHours || '',
    status: m.isActive ? 'active' : 'inactive', googleMapsVisible: m.isActive, buildings: [] };
}
export function artifactView(a) {
  const imageMedia = a.media?.filter(m => m.mediaType === 'image') || [];
  const imageUrls = imageMedia.map(m => m.fileUrl).filter(Boolean);
  const primaryImage = imageUrls[0] || a.image || '';
  const allImages = imageUrls.length > 0 ? imageUrls : (primaryImage ? [primaryImage] : []);
  const audioMedia = a.media?.filter(m => m.mediaType === 'audio') || [];
  const preferredAudio = audioMedia.find(m => !m.languageCode || m.languageCode.toLowerCase() === 'vi') || audioMedia[0];
  return { ...a, backendId: a.id, code: a.code || '', qrCode: a.qrCode || '', category: a.topics?.map(t => t.name).filter(Boolean).join(', ') || '',
    era: '', period: '', dating: '', material: '', theme: '', dimensions: '', galleryName: a.galleryName || '', floorName: a.floorName || '', indoorMapName: a.indoorMapName || '',
    image: primaryImage,
    images: allImages,
    imageCount: allImages.length,
    status: a.isActive ? 'active' : 'inactive', has3DModel: !!a.model3D,
    modelUrl: a.model3D?.modelUrl || '', referenceImages: [], audioDuration: '',
    audioUrl: preferredAudio?.fileUrl || '',
    shortDesc: '', fullDesc: '', quizzes: [], multilingual: {}, approvedAiContent: [] };
}
export function tourView(t) {
  const nowMs = Date.now();
  const sortedVersions = (t.versions || []).slice().sort((a, b) => (b.versionNo || 0) - (a.versionNo || 0));
  const liveApproved = sortedVersions.find(v => v.status === 'approved' && (!v.publicAt || new Date(v.publicAt).getTime() <= nowMs));
  const scheduledApproved = sortedVersions.find(v => v.status === 'approved' && v.publicAt && new Date(v.publicAt).getTime() > nowMs);
  const activeVersion =
    sortedVersions.find(v => v.status === 'draft') ||
    sortedVersions.find(v => v.status === 'submitted') ||
    liveApproved ||
    scheduledApproved ||
    sortedVersions[0] ||
    null;
  const sourceItems = (activeVersion?.items?.length ? activeVersion.items : (t.items || []));
  const ids = sourceItems.slice().sort((a, b) => a.orderNo - b.orderNo).map(i => i.artifactId);
  const estMinutes = activeVersion?.estimatedMinutes ?? t.estimatedMinutes;
  return {
    ...t,
    code: String(t.id),
    title: activeVersion?.title || t.title,
    description: activeVersion?.description ?? t.description,
    estimatedMinutes: estMinutes,
    duration: `${estMinutes} phút`,
    artifacts: ids,
    stopsCount: ids.length,
    latestVersionNo: activeVersion?.versionNo || 1,
    latestVersionStatus: activeVersion?.status || t.status,
    theme: '',
    rating: null,
    reviewsCount: null
  };
}

export function getLiveApprovedVersion(versions = [], nowMs = Date.now()) {
  return (Array.isArray(versions) ? versions : [])
    .filter(v => {
      if (v?.status !== 'approved') return false;
      if (!v.publicAt) return true;
      const ms = new Date(v.publicAt).getTime();
      return Number.isFinite(ms) && ms <= nowMs;
    })
    .sort((a, b) => (b.versionNo || 0) - (a.versionNo || 0))[0] || null;
}

export function summarizeTourActiveVersions(versions = [], liveVersionId = null, options = {}) {
  const liveLabel = options.liveLabel || 'công khai';
  const liveRoleLabel = options.liveRoleLabel || (
    liveLabel === 'tạm ngưng'
      ? 'tạm ngưng'
      : (liveLabel === 'lưu trữ' ? 'đã lưu trữ' : 'đang công khai')
  );

  const activeVersions = (Array.isArray(versions) ? versions : [])
    .filter(v => (v?.activeVisitorCount || 0) > 0)
    .slice()
    .sort((a, b) => (b.versionNo || 0) - (a.versionNo || 0));

  const liveActiveVersion = liveVersionId != null
    ? (activeVersions.find(v => v.id === liveVersionId) || null)
    : null;
  const liveActiveCount = liveActiveVersion?.activeVisitorCount || 0;
  const nonLiveActiveVersions = activeVersions.filter(v => v.id !== liveVersionId);
  const nonLiveActiveCount = nonLiveActiveVersions.reduce((sum, v) => sum + (v.activeVisitorCount || 0), 0);
  const withdrawnActiveCount = nonLiveActiveVersions
    .filter(v => v.status === 'withdrawn')
    .reduce((sum, v) => sum + (v.activeVisitorCount || 0), 0);
  const supersededActiveCount = nonLiveActiveCount - withdrawnActiveCount;
  const totalActiveCount = activeVersions.reduce((sum, v) => sum + (v.activeVisitorCount || 0), 0);
  const hasNonLiveActive = nonLiveActiveCount > 0;

  let cardNotice = '';
  const cardBadges = [];
  if (hasNonLiveActive) {
    const allWithdrawn = withdrawnActiveCount === nonLiveActiveCount;
    const allSuperseded = withdrawnActiveCount === 0;
    const nonLiveLabel = allWithdrawn
      ? 'bản đã thu hồi'
      : (allSuperseded ? 'bản cũ' : 'bản cũ/thu hồi');
    const formatNonLiveEntry = (v) => {
      if (allWithdrawn || allSuperseded) return `v${v.versionNo} (${v.activeVisitorCount})`;
      return `v${v.versionNo} ${v.status === 'withdrawn' ? 'thu hồi' : 'bản cũ'} (${v.activeVisitorCount})`;
    };

    if (liveActiveVersion && liveActiveCount > 0) {
      const liveTone = liveLabel === 'tạm ngưng'
        ? 'paused'
        : (liveLabel === 'lưu trữ' ? 'archived' : 'live');
      const liveText = liveLabel === 'công khai'
        ? `v${liveActiveVersion.versionNo} · ${liveActiveCount} khách`
        : `v${liveActiveVersion.versionNo} ${liveLabel} · ${liveActiveCount}`;
      cardBadges.push({
        key: `live-${liveActiveVersion.id}`,
        versionId: liveActiveVersion.id,
        text: liveText,
        title: `v${liveActiveVersion.versionNo} (${liveRoleLabel}): ${liveActiveCount} khách`,
        tone: liveTone
      });
    }

    if (nonLiveActiveVersions.length <= 2) {
      nonLiveActiveVersions.forEach(v => {
        const isWithdrawn = v.status === 'withdrawn';
        const roleLabel = isWithdrawn ? 'đã thu hồi' : 'bản cũ';
        cardBadges.push({
          key: `ver-${v.id}`,
          versionId: v.id,
          text: `v${v.versionNo} · ${v.activeVisitorCount} khách`,
          title: `v${v.versionNo} (${roleLabel}): ${v.activeVisitorCount} khách`,
          tone: isWithdrawn ? 'withdrawn' : 'old'
        });
      });
    } else {
      cardBadges.push({
        key: 'non-live-summary',
        versionId: nonLiveActiveVersions[0]?.id ?? null,
        text: `${nonLiveActiveVersions.length} ${nonLiveLabel} · ${nonLiveActiveCount} khách`,
        title: nonLiveActiveVersions
          .map(v => `v${v.versionNo} (${v.status === 'withdrawn' ? 'đã thu hồi' : 'bản cũ'}): ${v.activeVisitorCount} khách`)
          .join('\n'),
        tone: allWithdrawn ? 'withdrawn' : 'old'
      });
    }

    if (liveActiveVersion && liveActiveCount > 0) {
      if (nonLiveActiveVersions.length === 1) {
        const oldVer = nonLiveActiveVersions[0];
        const singleTag = oldVer.status === 'withdrawn' ? 'bản đã thu hồi' : 'bản cũ';
        cardNotice = `Trong đó: v${liveActiveVersion.versionNo} (${liveLabel}): ${liveActiveCount} · ${singleTag} v${oldVer.versionNo}: ${oldVer.activeVisitorCount}`;
      } else if (nonLiveActiveVersions.length === 2) {
        const oldList = nonLiveActiveVersions.map(formatNonLiveEntry).join(', ');
        cardNotice = (allWithdrawn || allSuperseded)
          ? `Trong đó: v${liveActiveVersion.versionNo} (${liveLabel}): ${liveActiveCount} · ${nonLiveLabel}: ${oldList}`
          : `Trong đó: v${liveActiveVersion.versionNo} (${liveLabel}): ${liveActiveCount} · ${oldList}`;
      } else {
        cardNotice = `Trong đó: v${liveActiveVersion.versionNo} (${liveLabel}): ${liveActiveCount} · ${nonLiveActiveVersions.length} ${nonLiveLabel} (${nonLiveActiveCount} khách)`;
      }
    } else if (nonLiveActiveVersions.length === 1) {
      const oldVer = nonLiveActiveVersions[0];
      const singleTag = oldVer.status === 'withdrawn' ? 'bản đã thu hồi' : 'bản cũ';
      cardNotice = `Trong đó: ${singleTag} v${oldVer.versionNo} (${nonLiveActiveCount} khách)`;
    } else if (nonLiveActiveVersions.length <= 3) {
      const oldList = nonLiveActiveVersions.map(formatNonLiveEntry).join(', ');
      cardNotice = (allWithdrawn || allSuperseded)
        ? `Trong đó: ${nonLiveLabel} ${oldList}`
        : `Trong đó: ${oldList}`;
    } else {
      cardNotice = `Trong đó: ${nonLiveActiveCount} khách ở ${nonLiveActiveVersions.length} ${nonLiveLabel}`;
    }
  }

  const tooltip = activeVersions.length > 0
    ? activeVersions
        .map(v => {
          const role = v.id === liveVersionId
            ? liveRoleLabel
            : (v.status === 'withdrawn' ? 'đã thu hồi' : 'bản cũ');
          return `v${v.versionNo} (${role}): ${v.activeVisitorCount} khách`;
        })
        .join('\n')
    : undefined;

  return {
    activeVersions,
    liveActiveVersion,
    liveActiveCount,
    nonLiveActiveVersions,
    nonLiveActiveCount,
    supersededActiveCount,
    withdrawnActiveCount,
    totalActiveCount,
    hasNonLiveActive,
    cardBadges,
    cardNotice,
    tooltip
  };
}
export function accountView(a) {
  return { ...a, name: a.fullName, phone: a.phoneNumber || '',
    role: Object.keys(apiRoles).find(key => apiRoles[key] === a.roles?.[0]) || '',
    museumId: a.assignments?.[0]?.museumId ?? null,
    museumName: a.assignments?.map(x => x.museumName).join(', ') || 'Chưa phân công',
    assignedGalleries: a.assignments?.map(x => x.galleryName).filter(Boolean) || [],
    permissions: [], lastLogin: 'Chưa có dữ liệu', status: a.isActive ? 'active' : 'inactive' };
}
export function reviewView(r, museums) {
  const isGuid = typeof r.visitorId === 'string' && /^[0-9a-f-]{36}$/i.test(r.visitorId);
  const visitorName = r.visitorName || (isGuid ? 'Khách tham quan' : r.visitorId) || 'Khách tham quan';
  return { ...r, museumName: museums.find(m => m.id === r.museumId)?.name || `Bảo tàng #${r.museumId}`,
    visitorName, rating: r.overallRating, comment: r.comment || '',
    timestamp: r.createdAt, date: r.createdAt, targetName: `Lượt tham quan #${r.visitId}`, targetType: 'museum',
    officialReply: r.staffResponse?.content || '', replyDate: r.staffResponse?.createdAt || '',
    status: r.staffResponse ? 'replied' : 'pending_reply', hidden: r.moderationStatus === 'Hidden' };
}
export function complaintView(c) {
  const isGuid = typeof c.visitorId === 'string' && /^[0-9a-f-]{36}$/i.test(c.visitorId);
  const visitorDisplay = c.visitorName || (isGuid ? 'Khách tham quan' : c.visitorId) || 'Khách tham quan';
  const rawBody = String(c.body || '');
  const orderTagMatch = rawBody.match(/\[Mã đơn(?: hàng)?:\s*#?([0-9a-f]{8}(?:-[0-9a-f-]+)?)\]/i);
  const isRefund = /\[Loại:\s*Hoàn tiền\]/i.test(rawBody) || Boolean(orderTagMatch);
  const isTechnical = /\[Loại:\s*Lỗi kỹ thuật(?:\s*\/\s*AI)?\]/i.test(rawBody);
  const type = isRefund ? 'refund' : isTechnical ? 'operations' : 'complaint';
  const cleanBody = rawBody
    .replace(/^\[Loại:[^\]]*\]\s*/gim, '')
    .trim();
  const museumId = c.museumId ?? null;
  const museumName = c.museumName || (museumId ? `Bảo tàng #${museumId}` : '');
  return {
    ...c,
    type,
    orderRef: orderTagMatch ? orderTagMatch[1].toLowerCase() : '',
    title: c.subject,
    description: cleanBody,
    detail: cleanBody,
    visitor: visitorDisplay,
    visitorName: visitorDisplay,
    museumId,
    museumName,
    museum: museumName,
    priority: '',
    note: c.resolutionNote || '',
    status: ({ Open: 'new', New: 'new', InProgress: 'in_progress', Resolved: 'resolved', Closed: 'closed' })[c.status] || 'new'
  };
}

export const artifactReviewLabels = {
  draft: 'Chưa được kiểm duyệt',
  pending_review: 'Đợi kiểm duyệt',
  published: 'Đã kiểm duyệt',
  rejected: 'Đã bị từ chối',
};

export function latestArtifactReviews(versions) {
  const latest = new Map();
  for (const version of versions) {
    if (!['pending_review', 'published', 'rejected'].includes(version.status)) continue;
    const id = version.targetArtifactId;
    const previous = latest.get(id);
    const created = Date.parse(version.createdAt);
    const previousCreated = Date.parse(previous?.createdAt);
    if (!previous || created > previousCreated || (created === previousCreated && version.id > previous.id)) {
      latest.set(id, version);
    }
  }
  return latest;
}

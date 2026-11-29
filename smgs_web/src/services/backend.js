import { getAuthToken } from './auth.js';

const base = (import.meta.env?.VITE_API_BASE_URL ?? '/api').replace(/\/+$/, '');

function defaultStatusMessage(status) {
  if (status === 400) return 'Dữ liệu gửi lên không hợp lệ. Vui lòng kiểm tra lại thông tin.';
  if (status === 401) return 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.';
  if (status === 403) return 'Bạn không có quyền thực hiện thao tác này.';
  if (status === 404) return 'Không tìm thấy dữ liệu yêu cầu hoặc dữ liệu đã bị xóa.';
  if (status === 409) return 'Dữ liệu đã thay đổi hoặc đang xung đột trạng thái. Vui lòng tải lại trang.';
  if (status === 429) return 'Hệ thống đang bận xử lý nhiều yêu cầu. Vui lòng thử lại sau ít phút.';
  if (status >= 500) return 'Hệ thống đang gặp sự cố. Vui lòng thử lại sau.';
  return 'Không thể tải hoặc lưu dữ liệu. Vui lòng thử lại.';
}

function sanitizeServerMessage(raw, status) {
  if (!raw || typeof raw !== 'string') return defaultStatusMessage(status);
  const text = raw.trim();
  if (!text) return defaultStatusMessage(status);
  if (/^(one or more validation errors occurred|bad request|unauthorized|forbidden|not found|conflict|internal server error)/i.test(text)) {
    return defaultStatusMessage(status);
  }
  return text.replace(/\s*\(\d{3}\)\.?$/, '');
}

export async function backend(path, { method = 'GET', body, signal, timeoutMs = 15000 } = {}) {
  const token = getAuthToken();
  const lang = (localStorage.getItem('smgs.language') === 'en') ? 'en' : 'vi';
  let response;
  try {
    response = await fetch(`${base}/${path}`, {
      method, signal: signal ? AbortSignal.any([signal, AbortSignal.timeout(timeoutMs)]) : AbortSignal.timeout(timeoutMs),
      headers: { Accept: 'application/json', 'Accept-Language': lang, ...(body ? { 'Content-Type': 'application/json' } : {}),
        ...(token ? { Authorization: `Bearer ${token}` } : {}) },
      ...(body ? { body: JSON.stringify(body) } : {}),
    });
  } catch (err) {
    if (err?.name === 'TimeoutError' || err?.name === 'AbortError') {
      const timeoutError = new Error('Yêu cầu mất quá nhiều thời gian để xử lý. Vui lòng thử lại.');
      timeoutError.isTimeout = true;
      throw timeoutError;
    }
    throw new Error('Không thể kết nối máy chủ. Vui lòng kiểm tra kết nối mạng và thử lại.');
  }
  const result = await response.json().catch(() => null);
  if (!response.ok || result?.isSuccess === false) {
    const rawMsg =
      result?.message ||
      (result?.errors ? Object.values(result.errors).flat().join(', ') : null) ||
      result?.title ||
      null;
    const errorMsg = sanitizeServerMessage(rawMsg, response.status);
    const error = new Error(errorMsg);
    error.status = response.status;
    const retryAfter = Number(response.headers.get('Retry-After'));
    if (Number.isFinite(retryAfter) && retryAfter > 0) error.retryAfterSeconds = retryAfter;
    throw error;
  }
  if (!result || !Object.hasOwn(result, 'data')) throw new Error('Phản hồi máy chủ không hợp lệ.');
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
  return { ...a, backendId: a.id, code: a.code || '', qrCode: a.qrCode || '', category: a.topics?.map(t => t.name).filter(Boolean).join(', ') || '',
    era: '', period: '', dating: '', material: '', theme: '', dimensions: '', galleryName: a.galleryName || '',
    image: primaryImage,
    images: allImages,
    imageCount: allImages.length,
    status: a.isActive ? 'active' : 'inactive', has3DModel: !!a.model3D,
    modelUrl: a.model3D?.modelUrl || '', referenceImages: [], audioDuration: '',
    audioUrl: a.media?.find(m => m.mediaType === 'audio')?.fileUrl || '',
    shortDesc: '', fullDesc: '', quizzes: [], multilingual: {}, approvedAiContent: [] };
}
export function tourView(t) {
  const sortedVersions = (t.versions || []).slice().sort((a, b) => (b.versionNo || 0) - (a.versionNo || 0));
  const activeVersion =
    sortedVersions.find(v => v.status === 'draft') ||
    sortedVersions.find(v => v.status === 'submitted') ||
    sortedVersions.find(v => v.status === 'approved') ||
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
  return { ...c, type: 'complaint', title: c.subject, description: c.body, detail: c.body, visitor: visitorDisplay,
    visitorName: visitorDisplay, museum: '', priority: '', note: c.resolutionNote || '',
    status: ({ Open: 'new', New: 'new', InProgress: 'in_progress', Resolved: 'resolved', Closed: 'resolved' })[c.status] || 'new' };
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

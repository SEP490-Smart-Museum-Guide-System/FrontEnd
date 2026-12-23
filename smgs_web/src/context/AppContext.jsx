import React, { createContext, useContext, useState, useEffect, useCallback, useRef } from 'react';
import { clearWebSession, readWebSession, requestLogin, saveWebSession, getUserLanguageApi, updateUserLanguageApi } from '../services/auth';
import { backend, allPages, latestArtifactReviews, apiRoles, museumView, artifactView, tourView, accountView, reviewView, complaintView } from '../services/backend';
import { createMuseumApi, updateMuseumApi, deleteMuseumApi, reactivateMuseumApi } from '../services/museumApi';
import { createArtifactApi, updateArtifactApi, downloadArtifactQrImageApi, regenerateArtifactQrApi } from '../services/artifactApi';
import { approveCurationContentApi, rejectCurationContentApi } from '../services/curationApi';
import { submitArtifactContentApi } from '../services/contentSubmissionApi';

export const KNOWN_STAFF_ACCOUNTS = {
  '50c0fccd-a4e3-4e27-b372-985970f78a9f': 'Nhân viên Bảo tàng',
  'f7a575c8-3243-4199-98d9-d9ccbc8e002d': 'Quản trị viên Hệ thống',
  '1acc4faa-d36b-49fe-b82a-9f1bce275cf2': 'Chuyên gia Duyệt nội dung',
  'cf344f82-2d6c-4a25-bf16-092fb80f2f7f': 'Nhân viên Hỗ trợ',
};

export function resolveSubmitterName(createdBy, isAiGenerated = false, users = [], currentUser = null) {
  if (!createdBy) return isAiGenerated ? 'Trợ lý Di sản AI' : 'Nhân viên Bảo tàng';
  const raw = String(createdBy).trim();
  const lower = raw.toLowerCase();
  if (KNOWN_STAFF_ACCOUNTS[lower]) return KNOWN_STAFF_ACCOUNTS[lower];
  if (currentUser) {
    if (String(currentUser.id).toLowerCase() === lower || String(currentUser.email).toLowerCase() === lower) {
      return currentUser.name || 'Nhân viên Bảo tàng';
    }
  }
  const matchedUser = Array.isArray(users) ? users.find(u => String(u.id).toLowerCase() === lower || String(u.email).toLowerCase() === lower) : null;
  if (matchedUser?.name || matchedUser?.fullName) {
    return matchedUser.name || matchedUser.fullName;
  }
  const isGuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(raw);
  if (isGuid) {
    return isAiGenerated ? 'Trợ lý Di sản AI' : 'Nhân viên Bảo tàng';
  }
  return raw;
}

export function formatCurationDate(dateStr) {
  if (!dateStr) return 'Vừa xong';
  try {
    const d = new Date(dateStr);
    if (isNaN(d.getTime())) return String(dateStr);
    const day = String(d.getDate()).padStart(2, '0');
    const month = String(d.getMonth() + 1).padStart(2, '0');
    const year = d.getFullYear();
    const hours = String(d.getHours()).padStart(2, '0');
    const minutes = String(d.getMinutes()).padStart(2, '0');
    return `${hours}:${minutes} ${day}/${month}/${year}`;
  } catch {
    return String(dateStr);
  }
}

const AppContext = createContext();
export function AppProvider({ children }) {
  const [session, setSession] = useState(readWebSession);
  useEffect(() => {
    if (!session) return;
    const timer = setTimeout(() => { clearWebSession(); setSession(null); }, Math.max(0, session.expiresAt - Date.now()));
    const handleUnauthorized = () => {
      clearWebSession();
      setSession(null);
    };
    window.addEventListener('smgs:unauthorized', handleUnauthorized);
    getUserLanguageApi().then(remoteLang => {
      if (remoteLang === 'vi' || remoteLang === 'en') {
        localStorage.setItem('smgs.language', remoteLang);
      }
    }).catch(() => {});
    return () => {
      clearTimeout(timer);
      window.removeEventListener('smgs:unauthorized', handleUnauthorized);
    };
  }, [session]);
  const login = async (email, password) => {
    try {
      const data = await requestLogin(email, password);
      const sess = saveWebSession(data);
      setSession(sess);
      try {
        const remoteLang = await getUserLanguageApi();
        if (remoteLang === 'vi' || remoteLang === 'en') {
          localStorage.setItem('smgs.language', remoteLang);
        }
      } catch (_) {}
      return { success: true };
    }
    catch (e) { return { success: false, error: e.message }; }
  };
  const logout = () => { clearWebSession(); setSession(null); };
  // Never carry cached business records across accounts.
  return <DataProvider key={session?.accessToken || 'anonymous'} session={session} login={login} endSession={logout}>{children}</DataProvider>;
}
function DataProvider({ children, session, login, endSession }) {
  const currentUser = session?.user ?? null;
  const currentRole = currentUser?.role ?? null;
  const isAuthenticated = !!session;
  const [selectedMuseumId, setSelectedMuseumId] = useState(null);
  const [activeTab, setActiveTabState] = useState('overview');
  const [pendingNotificationTarget, setPendingNotificationTarget] = useState(null);
  const guard = useRef(null);
  const registerNavigationGuard = useCallback(fn => { guard.current = fn; return () => { if (guard.current === fn) guard.current = null; }; }, []);
  const setActiveTab = async tab => { if (!guard.current || await guard.current()) setActiveTabState(tab); };
  const logout = async () => { if (!guard.current || await guard.current()) endSession(); };
  const [appLanguage, setAppLanguageState] = useState(() => (localStorage.getItem('smgs.language') === 'en' ? 'en' : 'vi'));
  const changeLanguage = async (newLang) => {
    const code = newLang === 'en' ? 'en' : 'vi';
    localStorage.setItem('smgs.language', code);
    setAppLanguageState(code);
    if (session?.accessToken) {
      await updateUserLanguageApi(code).catch(() => {});
    }
  };
  const [museums, setMuseums] = useState([]), [cities, setCities] = useState([]);
  const [artifacts, setArtifacts] = useState([]), [tours, setTours] = useState([]);
  const [curationQueue, setCurationQueue] = useState([]), [users, setUsers] = useState([]);
  const [passPackages, setPassPackages] = useState([]), [transactions, setTransactions] = useState([]);
  const [reviews, setReviews] = useState([]), [systemCases, setSystemCases] = useState([]);
  const [dataErrors, setDataErrors] = useState({}), [loading, setLoading] = useState({});
  const [toasts, setToasts] = useState([]), [refresh, setRefresh] = useState(0);
  const reload = useCallback(() => setRefresh(n => n + 1), []);
  const toastTimers = useRef(new Map());
  useEffect(() => () => { toastTimers.current.forEach(clearTimeout); toastTimers.current.clear(); }, []);
  const dismissToast = useCallback(id => {
    clearTimeout(toastTimers.current.get(id)); toastTimers.current.delete(id);
    setToasts(prev => prev.filter(t => t.id !== id));
  }, []);
  const showToast = useCallback((message, type = 'success') => {
    const id = crypto.randomUUID();
    setToasts(prev => [...prev.filter(t => t.message !== message), { id, message, type }].slice(-4));
    toastTimers.current.set(id, setTimeout(() => dismissToast(id), type === 'success' ? 6000 : 10000));
  }, [dismissToast]);
  const unavailable = message => { showToast(message, 'warning'); return { success: false, error: message }; };
  // Only BE may create persisted audit entries.
  const logAction = () => {};
  const currentMuseum = museums.find(m => String(m.id) === String(selectedMuseumId)) ?? null;
  useEffect(() => {
    if (!session) return;
    const controller = new AbortController(), options = { signal: controller.signal };
    async function load(key, request, setter) {
      setLoading(p => ({ ...p, [key]: true })); setDataErrors(p => ({ ...p, [key]: null }));
      try { const rows = await request(); if (!controller.signal.aborted) setter(rows); }
      catch (e) { if (!controller.signal.aborted) { setter([]); setDataErrors(p => ({ ...p, [key]: e.message })); } }
      finally { if (!controller.signal.aborted) setLoading(p => ({ ...p, [key]: false })); }
    }
    load('museums', async () => {
      let rows = (await allPages('museums', options)).map(museumView);
      if (currentRole === 'museumStaff') {
        const assigned = await backend('me/museums', options);
        rows = rows.filter(m => assigned.some(a => a.id === m.id));
      } else if (currentRole === 'curator') {
        try {
          const assigned = await backend('me/museums', options);
          rows = rows.filter(m => assigned.some(a => a.id === m.id));
        } catch (e) {
          if (e?.status !== 403) throw e;
        }
      }
      return rows;
    }, rows => {
      setMuseums(rows); setSelectedMuseumId(prev => rows.some(m => String(m.id) === String(prev)) ? prev : rows[0]?.id ?? null);
    });
    load('cities', () => backend('museums/cities', options), setCities);
    load('artifacts', async () => (await allPages('artifacts', options)).map(artifactView), setArtifacts);
    if (currentRole === 'administrator') load('users', async () => (await allPages('admin/accounts', options)).map(accountView), setUsers);
    if (['administrator', 'systemStaff'].includes(currentRole)) load('systemCases', async () => (await allPages('complaints', options)).map(complaintView), setSystemCases);
    return () => controller.abort();
  }, [session, currentRole, refresh]);
  useEffect(() => {
    if (!session) return;
    const controller = new AbortController(), options = { signal: controller.signal };
    setTours([]); setCurationQueue([]); setReviews([]); setTransactions([]); setPassPackages([]);
    setLoading(p => ({ ...p, tours: false, curationQueue: false, reviews: false, transactions: false, passPackages: false }));
    const museumIds = currentRole === 'administrator' ? museums.filter(m => m.isActive).map(m => m.id) : currentMuseum ? [currentMuseum.id] : [];
    async function load(key, request, setter) {
      setter([]); setLoading(p => ({ ...p, [key]: true })); setDataErrors(p => ({ ...p, [key]: null }));
      try { const rows = await request(); if (!controller.signal.aborted) setter(rows); }
      catch (e) { if (!controller.signal.aborted) setDataErrors(p => ({ ...p, [key]: e.message })); }
      finally { if (!controller.signal.aborted) setLoading(p => ({ ...p, [key]: false })); }
    }
    if (['administrator', 'museumStaff', 'curator'].includes(currentRole) && museumIds.length) {
      const managedTours = Promise.all(museumIds.map(async id => {
        try {
          return await allPages(`tours/manage?museumId=${id}`, options);
        } catch (error) {
          if (currentRole === 'curator' && error.status === 403) {
            try { return await allPages(`tours?museumId=${id}`, options); } catch { return []; }
          }
          throw error;
        }
      })).then(groups => groups.flat());
      load('tours', async () => (await managedTours).map(tourView), setTours);
      load('curationQueue', async () => {
        const contents = currentRole === 'curator'
          ? (await Promise.all(['pending_review', 'published', 'rejected', 'archived'].map(status => allPages(`artifact-contents?museumId=${currentMuseum.id}&status=${status}`, options)))).flat()
          : (await Promise.all(artifacts.filter(a => currentRole === 'administrator' || museumIds.includes(a.museumId)).map(a => backend(`artifacts/${a.id}/contents/versions`, options)))).flat();
        
        const mappedContents = contents.map(c => ({ ...c, backendId: c.id, targetArtifactId: c.artifactId,
          museumId: artifacts.find(a => a.id === c.artifactId)?.museumId,
          targetArtifactName: artifacts.find(a => a.id === c.artifactId)?.name || `Hiện vật #${c.artifactId}`,
          languageCode: c.languageCode || 'vi',
          proposedContent: c.description || '', changesSummary: c.description || '', submittedDate: c.createdAt,
          feedback: c.reviewNote || '', submittedBy: resolveSubmitterName(c.createdBy, c.isAiGenerated, users, currentUser), type: c.isAiGenerated ? 'audio_narration' : 'artifact_update', priority: 'normal' }));

        // Curation items for Tour Versions (WF-02)
        const tourData = await managedTours;
        const tourItems = [];
        tourData.forEach(t => {
          const versions = (t.versions && t.versions.length > 0)
            ? t.versions
            : [{
                id: t.id,
                versionNo: 1,
                title: t.title,
                description: t.description,
                estimatedMinutes: t.estimatedMinutes,
                status: t.status === 'published' ? 'approved' : (t.status || 'draft'),
                items: t.items || [],
                createdAt: t.createdAt,
                createdBy: t.createdBy
              }];
          versions.forEach(v => {
            tourItems.push({
              id: `tour_version_${v.id}`,
              backendId: v.id,
              tourId: t.id,
              museumId: t.museumId,
              type: 'new_tour',
              title: v.title || t.title || `Hành trình #${t.id}`,
              status: v.status === 'submitted' ? 'pending_review' : (v.status === 'approved' ? 'published' : (v.status === 'rejected' ? 'rejected' : (v.status === 'withdrawn' ? 'withdrawn' : 'draft'))),
              rawStatus: v.status,
              withdrawReason: v.withdrawReason || '',
              unavailableStopCount: v.unavailableStopCount || 0,
              targetArtifactId: null,
              targetArtifactName: `${(v.items || []).length} trạm dừng (${v.estimatedMinutes || t.estimatedMinutes || 60} phút)`,
              proposedContent: v.description || t.description || '',
              changesSummary: `Hành trình tham quan: ${v.title || t.title} (v${v.versionNo || 1}) - Thời lượng: ${v.estimatedMinutes || t.estimatedMinutes || 60} phút.`,
              submittedDate: v.submittedAt || v.createdAt,
              feedback: v.reviewNote || '',
              submittedBy: resolveSubmitterName(v.submittedBy || v.createdBy, false, users, currentUser),
              priority: 'high',
              items: v.items || [],
              estimatedMinutes: v.estimatedMinutes || t.estimatedMinutes || 60,
              versionNo: v.versionNo || 1,
              publicAt: v.publicAt || null,
              tourOperationalStatus: t.operationalStatus || 'active',
              activeVisitorCount: v.activeVisitorCount ?? 0,
              completedVisitCount: v.completedVisitCount ?? 0,
              tourActiveVisitorCount: t.activeVisitorCount ?? v.activeVisitorCount ?? 0,
            });
          });
        });

        return [...mappedContents, ...tourItems];
      }, setCurationQueue);
    }
    if (['administrator', 'systemStaff'].includes(currentRole)) load('reviews', async () => (await allPages('feedbacks', options)).map(r => reviewView(r, museums)), setReviews);
    else if (currentRole === 'museumStaff' && currentMuseum) load('reviews', async () => (await allPages(`feedbacks/museum/${currentMuseum.id}`, options)).map(r => reviewView(r, museums)), setReviews);
    if (['administrator', 'museumStaff'].includes(currentRole) && museumIds.length) {
      load('transactions', async () => (await Promise.all(museumIds.map(id => allPages(`commerce/museums/${id}/orders`, options))))
        .flat()
        .sort((a, b) => (Date.parse(b.createdAt || '') || 0) - (Date.parse(a.createdAt || '') || 0))
        .map(o => ({
          ...o, userName: o.buyerName, userEmail: o.buyerDetails?.email || '', packageName: o.productName,
          museumCode: String(o.museumId), timestamp: o.createdAt, paymentMethod: 'Chưa có dữ liệu', status: o.status === 'paid' ? 'completed' : o.status,
        })), setTransactions);
      load('passPackages', async () => (await Promise.all(museumIds.map(id => backend(`commerce/museums/${id}/products/manage`, options)))).flat().map(p => ({
        ...p, durationDays: p.validityHours ? p.validityHours / 24 : null, features: [], activePassesCount: null,
      })), setPassPackages);
    }
    return () => controller.abort();
  }, [session, currentRole, currentMuseum, museums, artifacts, refresh]);
  async function mutate(request, message, { notify = true, notifyError = true } = {}) {
    try { const data = await request(); reload(); if (notify) showToast(message); return { success: true, data }; }
    catch (e) { if (notifyError) showToast(e.message, 'warning'); return { success: false, error: e.message, status: e.status, outcomeUnknown: e.outcomeUnknown }; }
  }
  function requireId(id) {
    if (!Number.isInteger(Number(id)) || Number(id) <= 0) throw new Error('Hãy chọn bản ghi đã lưu trên máy chủ. Dữ liệu AI/3D mẫu không thể dùng cho nghiệp vụ.');
    return Number(id);
  }
  const createMuseum = (form, file) => mutate(async () => (await createMuseumApi(form, file)).data, 'Đã tạo bảo tàng.');
  const updateMuseum = (id, form, file) => mutate(() => updateMuseumApi(requireId(id), form, file), 'Đã cập nhật bảo tàng.');
  const deleteMuseum = id => mutate(() => deleteMuseumApi(requireId(id)), 'Đã vô hiệu hóa bảo tàng.');
  const reactivateMuseum = id => mutate(() => reactivateMuseumApi(requireId(id)), 'Đã kích hoạt lại bảo tàng.');
  const artifactPayload = a => ({ museumId: requireId(a.museumId || currentMuseum?.id), galleryId: a.galleryId ? requireId(a.galleryId) : null, name: a.name, code: a.code || null, qrCode: a.qrCode || null, accessLevel: a.accessLevel || 'free' });
  const addArtifact = (a, options) => mutate(async () => (await createArtifactApi({ ...artifactPayload(a), topicIds: a.topicIds })).data, 'Đã thêm hiện vật.', options);
  const updateArtifact = (a, options) => mutate(() => updateArtifactApi(requireId(a.id), artifactPayload(a)), 'Đã lưu thông tin cơ bản. Nội dung thuyết minh và media được lưu riêng.', options);
  const setArtifactVisibility = (id, isVisible, reason = null, expectedReturnAt = null) => mutate(
    () => backend(`artifacts/${requireId(id)}/visibility`, {
      method: 'PATCH',
      body: {
        isVisible,
        ...(reason ? { reason } : {}),
        ...(expectedReturnAt ? { expectedReturnAt } : {}),
      }
    }),
    isVisible ? 'Đã mở lại trưng bày hiện vật.' : 'Đã chuyển hiện vật sang trạng thái tạm bảo trì.'
  );
  const deleteArtifact = id => mutate(() => backend(`artifacts/${requireId(id)}`, { method: 'DELETE' }), 'Đã xóa hiện vật.');
  const downloadArtifactQr = (id, name) => mutate(() => downloadArtifactQrImageApi(requireId(id), name), 'Đã tải mã QR.');
  const regenerateArtifactQr = id => mutate(() => regenerateArtifactQrApi(requireId(id)), 'Đã tạo lại mã QR.');
  const submitToCuration = (item, options) => mutate(() => submitArtifactContentApi(requireId(item.targetArtifactId), {
    languageCode: item.languageCode || 'vi',
    title: item.title,
    description: item.proposedContent || item.content || '',
    ...(item.narrationText ? { narrationText: item.narrationText } : {}),
    ...(item.audioUrl ? { audioUrl: item.audioUrl } : {}),
    ...(item.evidenceFileUrl ? { evidenceFileUrl: item.evidenceFileUrl } : {}),
    ...(item.evidenceFileName ? { evidenceFileName: item.evidenceFileName } : {}),
    ...(item.evidenceLocation ? { evidenceLocation: item.evidenceLocation } : {}),
    ...(item.evidenceExcerpt ? { evidenceExcerpt: item.evidenceExcerpt } : {}),
    submissionId: item.submissionId,
    isAiGenerated: item.isAiGenerated ?? true,
  }), 'Đã gửi bản thảo lên máy chủ.', options);
  const approveCurationItem = (id, note, publicAt = null) => {
    const item = curationQueue.find(x => x.id === id || x.backendId === id);
    if (item && item.type === 'new_tour') {
      const resolvedPublicAt = publicAt ? new Date(publicAt).toISOString() : new Date().toISOString();
      const isFuture = publicAt && new Date(publicAt).getTime() > Date.now() + 30000;
      return mutate(() => backend(`tours/versions/${item.backendId}/approve`, {
        method: 'POST',
        body: { note: note || 'Đã thẩm định phê duyệt hành trình tham quan.', publicAt: resolvedPublicAt }
      }), isFuture ? 'Đã phê duyệt và lên lịch công bố hành trình tham quan.' : 'Đã phê duyệt và xuất bản hành trình tham quan.');
    }
    return mutate(() => approveCurationContentApi(requireId(id), note), 'Đã xuất bản nội dung.');
  };
  const rejectCurationItem = (id, note) => {
    const item = curationQueue.find(x => x.id === id || x.backendId === id);
    if (item && item.type === 'new_tour') {
      return mutate(() => backend(`tours/versions/${item.backendId}/reject`, {
        method: 'POST',
        body: { note: note || 'Không đạt tiêu chuẩn giám tuyển.' }
      }), 'Đã từ chối hành trình tham quan.');
    }
    return mutate(() => rejectCurationContentApi(requireId(id), note), 'Đã từ chối nội dung.');
  };
  const submitTourVersion = versionId => mutate(() => backend(`tours/versions/${requireId(versionId)}/submit`, { method: 'POST' }), 'Đã gửi phiên bản hành trình lên Giám tuyển.');
  const createTourVersionDraft = (tourId, copyFromVersionId = null, content = null) =>
    mutate(() => backend(`tours/${requireId(tourId)}/versions`, {
      method: 'POST',
      body: { copyFromVersionId, content: content ? tourPayload(content) : null }
    }), 'Đã tạo bản nháp phiên bản mới.');
  const updateTourVersionDraft = (versionId, tourData) =>
    mutate(() => backend(`tours/versions/${requireId(versionId)}`, {
      method: 'PUT',
      body: tourPayload(tourData)
    }), 'Đã lưu bản nháp phiên bản hành trình.');
  const tourPayload = t => ({ title: t.title, titleEn: t.titleEn, descriptionEn: t.descriptionEn, description: t.description || '', estimatedMinutes: parseInt(t.duration, 10), artifactIds: t.artifacts.map(requireId) });
  const addTour = t => mutate(() => backend(`tours?museumId=${requireId(t.museumId)}`, { method: 'POST', body: tourPayload(t) }), 'Đã tạo bản nháp hành trình.');
  const updateTour = t => mutate(() => backend(`tours/${requireId(t.id)}`, { method: 'PUT', body: { revision: t.revision, tour: tourPayload(t) } }), 'Đã lưu bản nháp hành trình.');
  const publishTour = t => mutate(() => backend(`tours/${requireId(t.id)}/publish`, { method: 'POST', body: { revision: t.revision } }), 'Đã xuất bản hành trình.');
  const deleteTour = id => mutate(() => backend(`tours/${requireId(id)}`, { method: 'DELETE' }), 'Đã xóa hành trình tham quan.');
  const deleteTourVersionDraft = versionId => mutate(() => backend(`tours/versions/${requireId(versionId)}`, { method: 'DELETE' }), 'Đã xóa bản nháp phiên bản hành trình.');
  const withdrawTourVersion = (versionId, reason, stopActiveVisits = true) =>
    mutate(() => backend(`tours/versions/${requireId(versionId)}/withdraw`, {
      method: 'POST',
      body: { reason, stopActiveVisits }
    }), 'Đã thu hồi phiên bản hành trình.');
  const updateTourOperationalStatus = (tourId, operationalStatus, reason = null, stopActiveVisits = false) =>
    mutate(() => backend(`tours/${requireId(tourId)}/operational-status`, {
      method: 'PUT',
      body: { operationalStatus, reason, stopActiveVisits }
    }), operationalStatus === 'archived'
      ? 'Đã chuyển tuyến sang trạng thái Lưu trữ.'
      : operationalStatus === 'paused'
        ? 'Đã tạm ngưng nhận khách mới cho tuyến.'
        : 'Đã mở lại hoạt động cho tuyến tham quan.');
  const replyToReview = (id, text) => mutate(() => backend(`feedbacks/${id}/response`, { method: 'PUT', body: { content: text } }), 'Đã gửi phản hồi.');
  const moderateReview = (id, hidden, moderationNote = null) => mutate(() => backend(`feedbacks/${id}/moderation`, {
    method: 'PATCH',
    body: {
      moderationStatus: hidden ? 'Hidden' : 'Visible',
      moderationNote: moderationNote && String(moderationNote).trim() ? String(moderationNote).trim() : null
    }
  }), 'Đã cập nhật kiểm duyệt phản hồi.');
  const updateSystemCase = (id, status, note = '') => mutate(async () => {
    if (currentRole !== 'systemStaff') throw new Error('Chỉ Nhân viên hệ thống được xử lý khiếu nại.');
    const existing = systemCases.find(c => c.id === id);
    const mappedStatus = ({ in_progress: 'InProgress', resolved: 'Resolved', closed: 'Closed' })[status] || 'InProgress';
    if (!existing?.assignedTo && mappedStatus === 'InProgress' && !String(note || '').trim()) {
      return backend(`complaints/${id}/assign`, { method: 'POST' });
    }
    return backend(`complaints/${id}/status`, { method: 'PATCH', body: { status: mappedStatus, resolutionNote: note } });
  }, 'Đã cập nhật khiếu nại.');
  const addUser = u => mutate(() => backend('admin/accounts', { method: 'POST', body: { email: u.email, fullName: u.name, phoneNumber: u.phone || null, password: u.password, roles: [apiRoles[u.role]] } }), 'Đã tạo tài khoản.');
  const toggleUserStatus = id => mutate(() => backend(`admin/accounts/${id}/status`, { method: 'PATCH', body: { isActive: users.find(u => u.id === id)?.status !== 'active' } }), 'Đã cập nhật tài khoản.');
  const refundTransaction = (orderId, payload) => mutate(
    () => backend(`commerce/orders/${orderId}/refund`, { method: 'POST', body: payload }),
    'Đã xử lý yêu cầu hoàn tiền.'
  );
  const toggleMuseumGoogleMapsVisibility = () => unavailable('Máy chủ chưa có trường hiển thị bản đồ độc lập. Danh sách công khai hiện theo trạng thái hoạt động của bảo tàng.');
  const artifactReviews = latestArtifactReviews(curationQueue);
  const artifactReviewStatus = id => loading.curationQueue || dataErrors.curationQueue
    ? null
    : artifactReviews.get(id)?.status ?? 'draft';
  return <AppContext.Provider value={{ currentUser, currentRole, isAuthenticated, login, logout, selectedMuseumId, setSelectedMuseumId, currentMuseum, activeTab, setActiveTab, registerNavigationGuard,
    pendingNotificationTarget, setPendingNotificationTarget,
    appLanguage, changeLanguage,
    museums, setMuseums, cities, artifacts, artifactReviewStatus, tours, curationQueue, users, passPackages, transactions, reviews, systemCases, exhibitions: [], auditLogs: [], dataErrors, loading, reload,
    isLoadingMuseums: !!loading.museums, isLoadingArtifacts: !!loading.artifacts, isLoadingCuration: !!loading.curationQueue,
    loadCities: reload, loadMuseums: reload, loadArtifacts: reload, loadCurationQueue: reload,
    createMuseum, updateMuseum, deleteMuseum, reactivateMuseum, addArtifact, updateArtifact, setArtifactVisibility, deleteArtifact, downloadArtifactQr, regenerateArtifactQr, submitToCuration, approveCurationItem, rejectCurationItem,
    submitTourVersion, createTourVersionDraft, updateTourVersionDraft, addTour, updateTour, publishTour, deleteTour, deleteTourVersionDraft, withdrawTourVersion, updateTourOperationalStatus, replyToReview, moderateReview, updateSystemCase, addUser, toggleUserStatus, refundTransaction, toggleMuseumGoogleMapsVisibility, logAction, toasts, showToast, dismissToast }}>{children}</AppContext.Provider>;
}
export function useApp() { const context = useContext(AppContext); if (!context) throw new Error('useApp must be used within AppProvider'); return context; }

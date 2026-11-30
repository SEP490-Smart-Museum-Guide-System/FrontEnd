const sessionKey = 'smgs_web_session';
const staffRoles = { Admin: 'administrator', 'Museum Staff': 'museumStaff', Staff: 'systemStaff', Curator: 'curator' };
const apiBaseUrl = (import.meta.env?.VITE_API_BASE_URL ?? '/api').replace(/\/+$/, '');

export function parseStaffSession(data) {
  const rawRole = Array.isArray(data?.roles) && data.roles.length === 1 ? data.roles[0] : null;
  if (rawRole === 'Visitor') {
    throw new Error('Tài khoản Visitor vui lòng sử dụng ứng dụng Khách tham quan.');
  }
  const role = typeof rawRole === 'string' && Object.hasOwn(staffRoles, rawRole) ? staffRoles[rawRole] : null;
  const expiresAt = Date.parse(data?.accessTokenExpiration);
  if (!role || typeof data?.accessToken !== 'string' || !data.accessToken ||
      typeof data.email !== 'string' || !data.email || typeof data.fullName !== 'string' ||
      !data.fullName.trim() || !Number.isFinite(expiresAt) || expiresAt <= Date.now()) {
    throw new Error('Phiên đăng nhập không hợp lệ hoặc đã hết hạn. Vui lòng đăng nhập lại.');
  }
  return { accessToken: data.accessToken, expiresAt,
    // Auth response does not provide a museum assignment. Never invent one.
    user: { id: data.email, name: data.fullName, email: data.email, role, status: 'active', museumId: null } };
}

export function getAuthToken(storage = globalThis.localStorage) {
  const directToken = storage.getItem('smgs_web_jwt_token');
  if (directToken) return directToken;
  try {
    const raw = storage.getItem(sessionKey);
    if (raw) {
      const parsed = JSON.parse(raw);
      if (parsed?.accessToken) return parsed.accessToken;
    }
  } catch (_) {}
  return null;
}

export function clearWebSession(storage = globalThis.localStorage) {
  for (const key of [sessionKey, 'smgs_web_authenticated', 'smgs_web_user_email', 'smgs_web_role', 'smgs_web_jwt_token']) {
    storage.removeItem(key);
  }
}

export function readWebSession(storage = globalThis.localStorage) {
  try { return parseStaffSession(JSON.parse(storage.getItem(sessionKey))); }
  catch { clearWebSession(storage); return null; }
}

export function saveWebSession(data, storage = globalThis.localStorage) {
  const session = parseStaffSession(data);
  clearWebSession(storage);
  storage.setItem(sessionKey, JSON.stringify(data));
  if (data?.accessToken) {
    storage.setItem('smgs_web_jwt_token', data.accessToken);
    storage.setItem('smgs_web_authenticated', 'true');
    storage.setItem('smgs_web_user_email', data.email);
    storage.setItem('smgs_web_role', session.user.role);
  }
  return session;
}

export async function requestLogin(email, password) {
  let response;
  try {
    response = await fetch(`${apiBaseUrl}/auth/login`, {
      method: 'POST', headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
      body: JSON.stringify({ email: email.trim(), password }), signal: AbortSignal.timeout(10000),
    });
  } catch {
    throw new Error('Không kết nối được máy chủ hoặc yêu cầu quá hạn. Vui lòng kiểm tra mạng và thử lại.');
  }
  let body;
  try { body = JSON.parse(await response.text()); } catch { /* A proxy may return HTML. */ }
  if (!response.ok) {
    throw new Error(typeof body?.message === 'string' ? body.message : `Không thể đăng nhập (${response.status}).`);
  }
  parseStaffSession(body?.data);
  return body.data;
}

export async function requestAccountEmail(action, payload, token = null) {
  let response;
  try {
    response = await fetch(`${apiBaseUrl}/auth/${action}`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Accept: 'application/json',
        ...(token ? { Authorization: `Bearer ${token}` } : {}),
      },
      body: JSON.stringify(payload),
      signal: AbortSignal.timeout(12000),
    });
  } catch {
    throw new Error('Không kết nối được máy chủ. Vui lòng thử lại.');
  }
  const body = await response.json().catch(() => null);
  if (!response.ok) throw new Error(body?.message || 'Không gửi được yêu cầu. Vui lòng thử lại.');
  return body?.message;
}

export async function getUserLanguageApi() {
  const token = getAuthToken();
  if (!token) return null;
  try {
    const res = await fetch(`${apiBaseUrl}/me/language`, {
      headers: { Accept: 'application/json', Authorization: `Bearer ${token}` },
      signal: AbortSignal.timeout(5000),
    });
    const body = await res.json().catch(() => null);
    if (res.ok && body?.data?.languageCode) {
      return body.data.languageCode === 'en' ? 'en' : 'vi';
    }
  } catch (_) {}
  return null;
}

export async function updateUserLanguageApi(languageCode) {
  const token = getAuthToken();
  if (!token) return false;
  const normalized = languageCode === 'en' ? 'en' : 'vi';
  try {
    const res = await fetch(`${apiBaseUrl}/me/language`, {
      method: 'PUT',
      headers: {
        'Content-Type': 'application/json',
        Accept: 'application/json',
        Authorization: `Bearer ${token}`,
      },
      body: JSON.stringify({ languageCode: normalized }),
      signal: AbortSignal.timeout(5000),
    });
    return res.ok;
  } catch (_) {
    return false;
  }
}

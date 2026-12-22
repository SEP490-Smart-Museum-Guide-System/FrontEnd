/**
 * Pure view-model helpers for Staff "Đệ trình & phản hồi Giám tuyển" (SubmissionStatus).
 * Groups artifact content versions by artifact with Vietnamese & English side-by-side,
 * separates older historical versions from the current/latest version of each language,
 * and sorts actionable items (pending review / rejected) to the top by newest timestamp.
 */

export const SUBMISSION_STATUS_META = {
  pending_review: {
    key: 'pending_review',
    label: 'Chờ Giám tuyển duyệt',
    shortLabel: 'Chờ duyệt',
    tone: 'pending',
    priority: 0,
  },
  rejected: {
    key: 'rejected',
    label: 'Cần sửa / Bị từ chối',
    shortLabel: 'Cần sửa',
    tone: 'rejected',
    priority: 1,
  },
  draft: {
    key: 'draft',
    label: 'Bản nháp chưa gửi',
    shortLabel: 'Bản nháp',
    tone: 'draft',
    priority: 2,
  },
  published: {
    key: 'published',
    label: 'Đã xuất bản',
    shortLabel: 'Đã xuất bản',
    tone: 'published',
    priority: 3,
  },
  scheduled: {
    key: 'scheduled',
    label: 'Hẹn giờ công bố',
    shortLabel: 'Hẹn giờ',
    tone: 'scheduled',
    priority: 3,
  },
  withdrawn: {
    key: 'withdrawn',
    label: 'Đã thu hồi',
    shortLabel: 'Đã thu hồi',
    tone: 'archived',
    priority: 4,
  },
  archived: {
    key: 'archived',
    label: 'Phiên bản cũ',
    shortLabel: 'Bản cũ',
    tone: 'archived',
    priority: 5,
  },
};

export function normalizeLanguageCode(code) {
  const value = String(code || 'vi').trim().toLowerCase();
  if (value.startsWith('en')) return 'en';
  return 'vi';
}

export function languageDisplay(code) {
  const normalized = normalizeLanguageCode(code);
  return normalized === 'en'
    ? { code: 'en', label: 'Tiếng Anh', short: 'EN' }
    : { code: 'vi', label: 'Tiếng Việt', short: 'VI' };
}

export function itemTimestampMs(item) {
  const raw = item?.submittedDate || item?.createdAt || item?.reviewedAt || '';
  const ms = Date.parse(raw);
  return Number.isFinite(ms) ? ms : 0;
}

export function itemBodyText(item) {
  return String(item?.narrationText || item?.description || item?.proposedContent || '').trim();
}

export function itemHasEvidence(item) {
  return Boolean(
    item
    && (String(item.evidenceFileUrl || '').trim()
      || String(item.evidenceLocation || '').trim()
      || String(item.evidenceExcerpt || '').trim())
  );
}

export function resolveSubmissionStatusKey(item, nowMs = Date.now()) {
  if (!item) return 'archived';
  if (item.status === 'pending_review') return 'pending_review';
  if (item.status === 'rejected') return 'rejected';
  if (item.status === 'withdrawn') return 'withdrawn';
  if (item.status === 'archived') return 'archived';
  if (item.status === 'draft') {
    // Artifact draft with curator feedback is an edit request; untouched tour draft is just a draft.
    return item.type !== 'new_tour' && String(item.feedback || item.reviewNote || '').trim()
      ? 'rejected'
      : 'draft';
  }
  if (item.status === 'published') {
    if (item.type === 'new_tour' && item.publicAt) {
      const pubMs = Date.parse(item.publicAt);
      if (Number.isFinite(pubMs) && pubMs > nowMs) return 'scheduled';
    }
    return 'published';
  }
  return 'archived';
}

export function getSubmissionStatusMeta(item, nowMs = Date.now()) {
  const key = resolveSubmissionStatusKey(item, nowMs);
  return SUBMISSION_STATUS_META[key] || SUBMISSION_STATUS_META.archived;
}

/**
 * Compare two versions of the same artifact+language or tour.
 * Pending/rejected items rise above published/archived; within same priority, newest timestamp and higher version win.
 */
export function compareVersionsNewestFirst(a, b, nowMs = Date.now()) {
  const pA = getSubmissionStatusMeta(a, nowMs).priority;
  const pB = getSubmissionStatusMeta(b, nowMs).priority;
  if (pA !== pB) return pA - pB;

  const tA = itemTimestampMs(a);
  const tB = itemTimestampMs(b);
  if (tB !== tA) return tB - tA;

  const vA = Number(a?.versionNo || 0);
  const vB = Number(b?.versionNo || 0);
  if (vB !== vA) return vB - vA;

  return Number(b?.backendId || 0) - Number(a?.backendId || 0);
}

/**
 * Compare purely chronologically (newest first), used when displaying version history or flat timeline.
 */
export function compareChronological(a, b) {
  const tA = itemTimestampMs(a);
  const tB = itemTimestampMs(b);
  if (tB !== tA) return tB - tA;
  const vA = Number(a?.versionNo || 0);
  const vB = Number(b?.versionNo || 0);
  if (vB !== vA) return vB - vA;
  return Number(b?.backendId || 0) - Number(a?.backendId || 0);
}

export function matchesStatusFilter(item, statusFilter, nowMs = Date.now()) {
  if (!statusFilter || statusFilter === 'all') return true;
  const key = resolveSubmissionStatusKey(item, nowMs);
  if (statusFilter === 'pending_review') return key === 'pending_review';
  if (statusFilter === 'needs_action') return key === 'rejected';
  if (statusFilter === 'published') return key === 'published' || key === 'scheduled';
  if (statusFilter === 'history') return key === 'archived' || key === 'withdrawn' || key === 'draft';
  return key === statusFilter;
}

export function summarizeSubmissionCounts(items, nowMs = Date.now()) {
  const counts = {
    all: items.length,
    pending_review: 0,
    needs_action: 0,
    published: 0,
    history: 0,
    artifacts: 0,
    tours: 0,
  };
  for (const item of items) {
    if (item.type === 'new_tour') counts.tours += 1;
    else counts.artifacts += 1;
    const key = resolveSubmissionStatusKey(item, nowMs);
    if (key === 'pending_review') counts.pending_review += 1;
    else if (key === 'rejected') counts.needs_action += 1;
    else if (key === 'published' || key === 'scheduled') counts.published += 1;
    else counts.history += 1;
  }
  return counts;
}

export function filterSubmissions(items, {
  statusFilter = 'all',
  categoryFilter = 'all',
  languageFilter = 'all',
  searchTerm = '',
  nowMs = Date.now(),
} = {}) {
  const query = String(searchTerm || '').trim().toLowerCase();
  return items.filter(item => {
    const isTour = item.type === 'new_tour';
    if (categoryFilter === 'artifact' && isTour) return false;
    if (categoryFilter === 'tour' && !isTour) return false;
    if (languageFilter !== 'all' && !isTour) {
      if (normalizeLanguageCode(item.languageCode) !== languageFilter) return false;
    }
    if (!matchesStatusFilter(item, statusFilter, nowMs)) return false;
    if (query) {
      const haystack = [
        item.title,
        item.targetArtifactName,
        item.feedback,
        item.reviewNote,
        item.withdrawReason,
        itemBodyText(item),
      ].join(' ').toLowerCase();
      if (!haystack.includes(query)) return false;
    }
    return true;
  });
}

/**
 * Group filtered submission items into clean Artifact cards (with VI & EN primary slots + older history)
 * and Tour cards (with primary version + older history).
 *
 * Groups are ordered so items needing attention (pending_review -> rejected -> published -> history)
 * and newest submissions always appear first.
 */
export function buildSubmissionGroups(items, artifacts = [], nowMs = Date.now()) {
  const artifactById = new Map(artifacts.map(a => [String(a.id), a]));
  const map = new Map();

  for (const item of items) {
    const isTour = item.type === 'new_tour';
    const key = isTour
      ? `tour:${item.tourId || item.id}`
      : `artifact:${item.targetArtifactId || item.artifactId || item.id}`;
    if (!map.has(key)) {
      const art = isTour ? null : artifactById.get(String(item.targetArtifactId || item.artifactId || ''));
      map.set(key, {
        groupKey: key,
        kind: isTour ? 'tour' : 'artifact',
        artifact: art || null,
        artifactId: isTour ? null : (item.targetArtifactId || item.artifactId || null),
        tourId: isTour ? (item.tourId || null) : null,
        name: isTour
          ? (item.title || `Tuyến tham quan #${item.tourId || item.backendId}`)
          : (art?.name || item.targetArtifactName || item.title || `Hiện vật #${item.targetArtifactId || ''}`),
        code: art?.code || '',
        image: art?.image || art?.imageUrl || '',
        items: [],
      });
    }
    map.get(key).items.push(item);
  }

  const groups = Array.from(map.values()).map(group => {
    if (group.kind === 'tour') {
      const sorted = [...group.items].sort((a, b) => compareVersionsNewestFirst(a, b, nowMs));
      const primary = sorted[0];
      const older = sorted.slice(1).sort(compareChronological);
      const bestPriority = Math.min(...sorted.map(i => getSubmissionStatusMeta(i, nowMs).priority));
      const latestMs = Math.max(...sorted.map(itemTimestampMs));
      const pendingCount = sorted.filter(i => resolveSubmissionStatusKey(i, nowMs) === 'pending_review').length;
      const rejectedCount = sorted.filter(i => resolveSubmissionStatusKey(i, nowMs) === 'rejected').length;
      return {
        ...group,
        name: primary?.title || group.name,
        primaryItems: primary ? [primary] : [],
        olderItems: older,
        bestPriority,
        latestMs,
        pendingCount,
        rejectedCount,
      };
    }

    // Artifact group: split by language ('vi' first, then 'en').
    // For each language, pick the most relevant version (pending/rejected first, else newest published/latest)
    // as the primary card slot; tuck older versions neatly into `olderItems` so published v1 never wedges between pending VI & EN.
    const byLang = { vi: [], en: [] };
    for (const item of group.items) {
      const lang = normalizeLanguageCode(item.languageCode);
      byLang[lang].push(item);
    }

    const primaryItems = [];
    const olderItems = [];
    for (const lang of ['vi', 'en']) {
      if (!byLang[lang].length) continue;
      const sorted = [...byLang[lang]].sort((a, b) => compareVersionsNewestFirst(a, b, nowMs));
      primaryItems.push(sorted[0]);
      olderItems.push(...sorted.slice(1));
    }
    olderItems.sort(compareChronological);

    const all = group.items;
    const bestPriority = Math.min(...primaryItems.map(i => getSubmissionStatusMeta(i, nowMs).priority));
    const latestMs = Math.max(...all.map(itemTimestampMs));
    const pendingCount = all.filter(i => resolveSubmissionStatusKey(i, nowMs) === 'pending_review').length;
    const rejectedCount = all.filter(i => resolveSubmissionStatusKey(i, nowMs) === 'rejected').length;

    return {
      ...group,
      primaryItems,
      olderItems,
      bestPriority,
      latestMs,
      pendingCount,
      rejectedCount,
    };
  });

  return groups.sort((a, b) => {
    if (a.bestPriority !== b.bestPriority) return a.bestPriority - b.bestPriority;
    if (b.latestMs !== a.latestMs) return b.latestMs - a.latestMs;
    return a.name.localeCompare(b.name, 'vi');
  });
}

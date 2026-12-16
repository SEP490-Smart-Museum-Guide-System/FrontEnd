import React, { useState } from 'react';
import { artifactReviewLabels, backend } from '../../services/backend';
import { ErrorNotice, useData } from '../common/BusinessUI';
import { useApp, formatCurationDate } from '../../context/AppContext';
import {
  FileText, ArrowRight, Building2, CheckSquare, ClipboardCheck, CreditCard,
  Layers, MessageSquare, QrCode, ShieldCheck, Sparkles, Users
} from 'lucide-react';

const formatNumber = value => new Intl.NumberFormat('vi-VN').format(value ?? 0);

function formatViDateTime(value) {
  if (!value) return '';
  const dt = new Date(value);
  if (Number.isNaN(dt.getTime())) return String(value);
  return dt.toLocaleString('vi-VN', {
    timeZone: 'Asia/Ho_Chi_Minh',
    hour: '2-digit',
    minute: '2-digit',
    day: '2-digit',
    month: '2-digit',
    year: 'numeric'
  });
}

function describeOrderBadge(item) {
  const st = String(item.status || '').toLowerCase();
  const amountText = `${formatNumber(item.amount)} ${item.currency || 'VND'}`.trim();
  const refunded = Number(item.refundedAmount || 0);
  const wasPaid = Boolean(item.paidAt) || st === 'completed' || st === 'paid';
  if (st === 'completed' || st === 'paid') {
    return {
      badge: refunded > 0 ? `${amountText} · Hoàn một phần` : `${amountText} · Đã thanh toán`,
      status: 'approved'
    };
  }
  if (st === 'cancelled' || st === 'refunded') {
    return wasPaid || refunded > 0
      ? { badge: `${amountText} · Đã hoàn / hủy`, status: 'refunded' }
      : { badge: `${amountText} · Đã hủy`, status: 'inactive' };
  }
  return { badge: `${amountText} · Chờ thanh toán`, status: 'pending' };
}

export default function RoleDashboard({ onNavigate }) {
  const {
    currentRole, currentMuseum, artifacts, artifactReviewStatus, museums, tours,
    curationQueue, transactions, users, reviews, systemCases
  } = useApp();

  const museumQueue = curationQueue.filter(item => String(item.museumId ?? artifacts.find(artifact => artifact.id === item.targetArtifactId)?.museumId) === String(currentMuseum?.id));
  const museumArtifacts = artifacts.filter(item => item.museumId === currentMuseum?.id);
  const museumTours = tours.filter(item => item.museumId === currentMuseum?.id);
  const museumReviews = reviews.filter(item => !item.hidden && (item.museumId != null && currentMuseum?.id != null ? Number(item.museumId) === Number(currentMuseum.id) : item.museumName === currentMuseum?.name));
  const [period] = useState(() => {
    const end = new Date();
    const start = new Date(end.getTime() - 364 * 86400000);
    return { from: start.toISOString(), to: end.toISOString() };
  });
  const revenueIds = currentRole === 'administrator' ? museums.map(m => m.id) : currentRole === 'museumStaff' && currentMuseum ? [currentMuseum.id] : [];
  const revenueData = useData(`dashboard-revenue:${currentRole}:${revenueIds.join(',')}`, async signal => (await Promise.all(revenueIds.map(id => backend(`commerce/museums/${id}/revenue?from=${encodeURIComponent(period.from)}&to=${encodeURIComponent(period.to)}`, { signal })))).flat(), []);
  const currencyTotals = new Map();
  for (const row of revenueData.data) currencyTotals.set(row.currency, (currencyTotals.get(row.currency) || 0) + (row.netRevenue ?? row.revenue ?? 0));
  const fallbackRevenueText = revenueData.busy ? '…' : revenueData.error ? 'Chưa tải được' : !currencyTotals.size ? '0 VND' : [...currencyTotals].map(([currency, value]) => `${formatNumber(value)} ${currency}`).join(' · ');
  const openCases = systemCases.filter(item => item.status !== 'resolved' && item.status !== 'closed');

  // Connect to the Backend 25/11 Dashboard APIs
  const dashboardEndpoint = currentRole === 'administrator'
    ? 'dashboard/admin'
    : currentRole === 'systemStaff'
    ? 'dashboard/staff'
    : currentMuseum?.id
    ? `dashboard/museums/${currentMuseum.id}`
    : null;

  const dashboardState = useData(
    `dashboard-v2:${currentRole}:${currentMuseum?.id || 'all'}`,
    async signal => {
      if (!dashboardEndpoint) return null;
      return await backend(dashboardEndpoint, { signal });
    },
    null
  );
  const d = dashboardState.data;
  const museumNameById = new Map(museums.map(m => [String(m.id), m.name]));
  const sortedTransactions = [...transactions].sort(
    (a, b) => (Date.parse(b.timestamp || b.createdAt || '') || 0) - (Date.parse(a.timestamp || a.createdAt || '') || 0)
  );
  const adminMuseumRevenues = (() => {
    const apiRows = Array.isArray(d?.commerce?.topMuseumsByRevenue) ? d.commerce.topMuseumsByRevenue : [];
    const seenIds = new Set(apiRows.map(r => String(r.museumId)));
    const combined = apiRows.map(r => ({
      key: `${r.museumId}:${r.currency || 'VND'}`,
      museumName: r.museumName || museumNameById.get(String(r.museumId)) || `Bảo tàng #${r.museumId}`,
      currency: r.currency || 'VND',
      grossRevenue: r.grossRevenue ?? 0,
      refundedAmount: r.refundedAmount ?? 0,
      netRevenue: r.netRevenue ?? 0
    }));
    for (const m of museums) {
      if (!seenIds.has(String(m.id))) {
        combined.push({
          key: `${m.id}:VND`,
          museumName: m.name,
          currency: 'VND',
          grossRevenue: 0,
          refundedAmount: 0,
          netRevenue: 0
        });
      }
    }
    return combined.sort((a, b) => b.netRevenue - a.netRevenue);
  })();

  const museumStaffRevNote = (() => {
    const list = d?.commerce?.revenueByCurrency;
    if (Array.isArray(list) && list.length === 1 && (list[0].grossRevenue > 0 || list[0].refundedAmount > 0)) {
      return `Tổng thu ${formatNumber(list[0].grossRevenue)} · Hoàn trả ${formatNumber(list[0].refundedAmount)}`;
    }
    return '';
  })();

  const config = currentRole === 'administrator' ? {
    eyebrow: 'Quản trị toàn hệ thống',
    title: 'Tổng quan hệ thống',
    description: 'Tổng hợp số liệu tài khoản, bảo tàng, hiện vật và doanh thu thực thu toàn hệ thống.',
    primary: ['Quản lý người dùng', 'users'],
    secondary: ['Xem giao dịch', 'transactions'],
    metrics: [
      [Users, formatNumber(d?.overview?.totalUsers ?? users.length), 'Tài khoản', '', 'burgundy'],
      [Building2, formatNumber(d?.overview?.totalMuseums ?? museums.length), 'Bảo tàng', '', 'gold'],
      [Layers, formatNumber(d?.overview?.totalArtifacts ?? artifacts.length), 'Hiện vật', '', 'blue'],
      [CreditCard, d?.commerce ? (d.commerce.revenueByCurrency?.length ? d.commerce.revenueByCurrency.map(r => `${formatNumber(r.netRevenue)} ${r.currency}`).join(' · ') : '0 VND') : fallbackRevenueText, 'Tổng doanh thu thực thu', '', 'green']
    ],
    listTitle: 'Đơn hàng mới nhất',
    listAction: ['Xem tất cả đơn hàng', 'transactions'],
    rows: sortedTransactions.slice(0, 5).map(item => {
      const { badge, status } = describeOrderBadge(item);
      const museumLabel = museumNameById.get(String(item.museumId ?? item.museumCode ?? '')) || '';
      const timeLabel = formatViDateTime(item.timestamp || item.createdAt);
      return {
        title: item.packageName,
        subtitle: [item.userName || 'Khách tham quan', museumLabel, timeLabel].filter(Boolean).join(' · '),
        badge,
        status
      };
    }),
    asideTitle: 'Doanh thu theo bảo tàng',
    asideText: 'Đối soát doanh thu thực thu của từng bảo tàng trong hệ thống.',
    asideAction: ['Mở báo cáo doanh thu', 'transactions']
  } : currentRole === 'systemStaff' ? {
    eyebrow: 'Vận hành toàn hệ thống',
    title: 'Hỗ trợ khách, giữ hệ thống thông suốt',
    description: 'Theo dõi khiếu nại, đối soát thanh toán, kiểm duyệt phản hồi và chất lượng câu trả lời AI toàn hệ thống.',
    primary: ['Xử lý yêu cầu', 'support'],
    secondary: ['Đối soát giao dịch', 'transactions'],
    metrics: [
      [ClipboardCheck, formatNumber(d?.complaints?.totalComplaints ?? openCases.length), 'Khiếu nại hệ thống', d?.complaints ? `${d.complaints.newComplaints} mới · ${d.complaints.inProgressComplaints} đang xử lý` : 'Cần theo dõi', 'burgundy'],
      [CreditCard, d?.paymentReconciliation ? `${formatNumber(d.paymentReconciliation.paidOrdersCount)} đơn` : fallbackRevenueText, 'Đối soát thanh toán', d?.paymentReconciliation ? `${d.paymentReconciliation.failedPaymentAttemptsCount} giao dịch lỗi` : 'Theo dõi đối soát', 'gold'],
      [Layers, d?.aiAndRecognitionQuality ? `${d.aiAndRecognitionQuality.chatbotSupportRatePercent}%` : '—', 'Chất lượng giải đáp AI', d?.aiAndRecognitionQuality ? `${d.aiAndRecognitionQuality.unsupportedChatbotAnswers} câu chưa có nguồn` : 'Tỷ lệ giải đáp', 'blue'],
      [MessageSquare, formatNumber(d?.feedbackModeration?.totalFeedbacks ?? reviews.filter(item => !item.hidden).length), 'Feedback kiểm duyệt', d?.feedbackModeration ? `${d.feedbackModeration.hiddenFeedbacks} bị ẩn vi phạm` : 'Cần giám sát', 'green']
    ],
    listTitle: d?.complaints?.recentPendingComplaints?.length ? 'Khiếu nại mới cần giải quyết' : 'Việc cần xử lý',
    listAction: ['Mở trung tâm hỗ trợ', 'support'],
    rows: d?.complaints?.recentPendingComplaints?.length ? d.complaints.recentPendingComplaints.map(item => {
      const st = String(item.status || '').toLowerCase();
      const caseMatch = openCases.find(c => c.id === item.id);
      return {
        title: item.subject,
        subtitle: `${caseMatch?.museumName ? `${caseMatch.museumName} · ` : ''}Khách: ${item.visitorId?.slice(0, 8)}... · ${item.createdAt ? new Date(item.createdAt).toLocaleDateString('vi-VN', { timeZone: 'Asia/Ho_Chi_Minh' }) : ''}`,
        badge: (st === 'new' || st === 'open') ? 'Mới' : st === 'inprogress' ? 'Đang xử lý' : 'Đã xử lý',
        status: 'pending'
      };
    }) : openCases.slice(0, 5).map(item => ({
      title: item.title,
      subtitle: `${item.museum ? `${item.museum} · ` : ''}${item.createdAt}`,
      badge: item.status === 'new' ? 'Mới' : 'Đang xử lý', status: 'pending'
    })),
    asideTitle: 'Chất lượng vận hành & AI',
    asideText: d?.aiAndRecognitionQuality ? `Tỷ lệ nhận diện thị giác đạt ${d.aiAndRecognitionQuality.recognitionSuccessRatePercent}%. Đã xử lý ${d.complaints?.resolvedComplaints || 0}/${d.complaints?.totalComplaints || 0} khiếu nại của khách.` : 'Theo dõi lỗi ứng dụng, chất lượng câu trả lời AI và phản hồi không phù hợp.',
    asideAction: ['Xem lỗi & AI', 'operations']
  } : currentRole === 'curator' ? {
    eyebrow: `Giám tuyển · ${currentMuseum?.name || 'Bảo tàng'}`,
    title: 'Kiểm định nội dung di sản',
    description: 'Thẩm định thông tin hiện vật, bản dịch, thuyết minh và quiz AI trước khi công bố cho Khách tham quan.',
    primary: ['Mở hàng đợi thẩm định', 'curation_queue'],
    secondary: ['Tra cứu hiện vật', 'artifacts'],
    metrics: [
      [ClipboardCheck, formatNumber(d?.curationPipeline?.pendingArtifactContentsCount ?? museumQueue.filter(item => item.status === 'pending_review').length), 'Nội dung chờ duyệt', `${d?.curationPipeline?.publishedArtifactContentsCount || 0} đã duyệt`, 'burgundy'],
      [MessageSquare, formatNumber(d?.curationPipeline?.submittedTourVersionsCount ?? museumQueue.filter(item => item.type === 'new_tour' && item.status === 'pending_review').length), 'Tour chờ thẩm định', `${d?.curationPipeline?.approvedTourVersionsCount || 0} tour đã xuất bản`, 'gold'],
      [CheckSquare, formatNumber(d?.curationPipeline?.publishedQuizzesCount ?? 0), 'Quiz đã xuất bản', `${d?.curationPipeline?.draftQuestionsCount || 0} câu hỏi nháp`, 'green'],
      [Layers, formatNumber(d?.catalog?.totalArtifacts ?? museumArtifacts.length), 'Hiện vật bảo tàng', `${d?.catalog?.artifactsWith3DModel || 0} hiện vật có 3D`, 'blue']
    ],
    listTitle: 'Nội dung ưu tiên',
    listAction: ['Mở hàng đợi', 'curation_queue'],
    rows: museumQueue.slice(0, 5).map(item => ({
      title: item.title,
      subtitle: `${item.type === 'new_tour' ? `Tuyến tham quan · v${item.versionNo} · ${item.items?.length || 0} trạm` : item.targetArtifactName} · ${formatCurationDate(item.submittedDate)}`,
      badge: item.status === 'pending_review' ? 'Chờ thẩm định' : item.status === 'published' ? 'Đã xuất bản' : item.status === 'draft' ? 'Chờ hiệu đính' : 'Từ chối',
      status: item.status
    })),
    asideTitle: 'Nguyên tắc thẩm định',
    asideText: d?.feedback ? `Bảo tàng ghi nhận ${d.feedback.totalFeedbacks} đánh giá với điểm trung bình ${d.feedback.averageOverallRating}/5★. Chỉ phê duyệt nội dung có nguồn đáng tin cậy.` : 'Chỉ phê duyệt nội dung có nguồn đáng tin cậy, thuật ngữ đúng và phù hợp với nhóm khách tham quan.',
    asideAction: ['Mở hàng đợi thẩm định', 'curation_queue']
  } : {
    eyebrow: currentMuseum?.name || 'Bảo tàng',
    title: 'Bàn làm việc bảo tàng',
    description: 'Quản lý nội dung, bản đồ, tour, kiểm duyệt AI và doanh thu của bảo tàng được phân công.',
    primary: ['Quản lý hiện vật', 'artifacts'],
    secondary: ['Xưởng nội dung AI', 'ai_studio'],
    metrics: [
      [Layers, formatNumber(d?.catalog?.totalArtifacts ?? museumArtifacts.length), 'Hiện vật', `${d?.catalog?.premiumArtifacts || 0} hiện vật cao cấp`, 'burgundy'],
      [QrCode, formatNumber(d?.visitsAndEngagement?.totalRecognitions ?? 0), 'Lượt nhận diện', (() => {
        const ve = d?.visitsAndEngagement;
        if (!ve) return '0 lượt hành trình';
        const guidedTotal = ve.guidedVisits ?? ve.totalVisits ?? 0;
        const hasGuidedDone = ve.curatedCompletedVisits !== undefined || ve.personalizedCompletedVisits !== undefined;
        const guidedDone = hasGuidedDone ? (ve.curatedCompletedVisits || 0) + (ve.personalizedCompletedVisits || 0) : (ve.completedVisits || 0);
        return `${guidedTotal} lượt hành trình · ${guidedDone} hoàn thành`;
      })(), 'green'],
      [Sparkles, formatNumber(d?.visitsAndEngagement?.totalChatbotQuestions ?? 0), 'Câu hỏi AI tại chỗ', `${d?.visitsAndEngagement?.supportedChatbotAnswers || 0} trả lời tốt`, 'gold'],
      [CreditCard, d?.commerce ? (d.commerce.revenueByCurrency?.length ? d.commerce.revenueByCurrency.map(r => `${formatNumber(r.netRevenue)} ${r.currency}`).join(' · ') : '0 VND') : fallbackRevenueText, 'Doanh thu thực thu', museumStaffRevNote, 'blue']
    ],
    listTitle: d?.visitsAndEngagement?.topScannedArtifacts?.length ? 'Top hiện vật quét nhiều nhất' : 'Hiện vật đang quản lý',
    listAction: ['Xem kho hiện vật', 'artifacts'],
    rows: d?.visitsAndEngagement?.topScannedArtifacts?.length ? d.visitsAndEngagement.topScannedArtifacts.slice(0, 5).map(item => ({
      title: item.artifactName,
      subtitle: `Mã hiện vật #${item.artifactId}`,
      badge: `${formatNumber(item.visitCount ?? item.visits)} lượt quét`,
      status: 'approved'
    })) : museumArtifacts.slice(0, 5).map(item => {
      const status = artifactReviewStatus(item.id);
      return {
        title: item.name,
        subtitle: `${item.galleryName} · ${item.code}`,
        badge: artifactReviewLabels[status] ?? 'Chưa tải được trạng thái',
        status: status ?? 'draft'
      };
    }),
    asideTitle: 'Tiếp tục công việc',
    asideText: (() => {
      if (!d) return `${museumTours.length} tour và ${museumReviews.length} phản hồi tại bảo tàng. Theo dõi phản hồi của Giám tuyển cho các nội dung đã đệ trình.`;
      const ve = d.visitsAndEngagement || {};
      const hasBreakdown = ve.curatedCompletedVisits !== undefined || ve.personalizedCompletedVisits !== undefined;
      const curated = ve.curatedCompletedVisits || 0;
      const personalized = ve.personalizedCompletedVisits || 0;
      const total = ve.guidedVisits ?? ve.totalVisits ?? 0;
      const completed = hasBreakdown ? curated + personalized : (ve.completedVisits || 0);
      const ratePct = total > 0 ? Number(((completed / total) * 100).toFixed(1)) : 0;
      const breakdownParts = [];
      if (hasBreakdown && completed > 0) {
        if (curated > 0) breakdownParts.push(`${curated} tuyến có sẵn`);
        if (personalized > 0) breakdownParts.push(`${personalized} lộ trình AI`);
      }
      const detail = total > 0
        ? ` (${completed}/${total} lượt hành trình${breakdownParts.length ? ` — ${breakdownParts.join(', ')}` : ''})`
        : '';
      return `Bảo tàng có ${d.catalog?.publishedIndoorMapsCount || 0} sơ đồ tầng đã xuất bản. Tỷ lệ khách hoàn tất hành trình đạt ${ratePct}%${detail}.`;
    })(),
    asideAction: ['Xem trạng thái đệ trình', 'submission_status']
  };

  return (
    <div className={`role-dashboard role-dashboard--${currentRole}`}>
      {dashboardState.error && (
        <div style={{ marginBottom: '12px', display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: '12px', flexWrap: 'wrap' }}>
          <ErrorNotice>{`Không tải được số liệu tổng quan từ máy chủ: ${dashboardState.error}`}</ErrorNotice>
          <button type="button" className="btn btn-secondary btn-sm" onClick={dashboardState.reload}>Thử lại</button>
        </div>
      )}
      <section className="role-dashboard-hero">
        <div className="role-dashboard-eyebrow">{config.eyebrow}</div>
        <h1>{config.title}</h1>
        <p>{config.description}</p>
        <div className="role-dashboard-actions">
          <button type="button" className="btn btn-gold" onClick={() => onNavigate(config.primary[1])}>
            {config.primary[0]} <ArrowRight size={16} />
          </button>
          <button type="button" className="btn btn-secondary" onClick={() => onNavigate(config.secondary[1])}>
            {config.secondary[0]}
          </button>
        </div>
      </section>

      <div className="stat-grid">
        {config.metrics.map(([Icon, value, label, note, tone]) => (
          <div className={`stat-card stat-card-${tone}`} key={label}>
            <div className="stat-icon-wrapper"><Icon size={24} /></div>
            <div><div className="stat-value">{value}</div><div className="stat-label">{label}</div>{note ? <small>{note}</small> : null}</div>
          </div>
        ))}
      </div>

      <div className="role-dashboard-grid">
        <section className="card">
          <div className="card-header">
            <h2 className="card-title">{config.listTitle}</h2>
            <button type="button" className="btn btn-secondary btn-sm" onClick={() => onNavigate(config.listAction[1])}>
              {config.listAction[0]}
            </button>
          </div>
          <div className="role-dashboard-list">
            {config.rows.length ? config.rows.map((row, index) => (
              <div className="role-dashboard-row" key={`${row.title}-${index}`}>
                <div><strong>{row.title}</strong><small>{row.subtitle}</small></div>
                <span className={`badge-status badge-${row.status}`}>{row.badge}</span>
              </div>
            )) : currentRole === 'administrator' ? <div className="admin-empty"><FileText size={24} /><strong>Chưa có đơn hàng</strong><small>Đơn hàng mới sẽ xuất hiện tại đây.</small></div> : <div className="role-dashboard-row">Chưa có nội dung trong mục này.</div>}
          </div>
        </section>
        <aside className="card role-dashboard-aside">
          <ShieldCheck size={24} color="var(--color-burgundy-700)" />
          <h2 className="card-title">{config.asideTitle}</h2>
          {currentRole === 'administrator' ? (
            adminMuseumRevenues.length ? (
              <div className="role-dashboard-list" style={{ gap: '8px' }}>
                {adminMuseumRevenues.map(item => (
                  <div className="role-dashboard-row" key={item.key} style={{ padding: '12px 14px' }}>
                    <div style={{ minWidth: 0 }}>
                      <strong>{item.museumName}</strong>
                      <small>
                        {item.grossRevenue > 0 || item.refundedAmount > 0
                          ? `Tổng thu: ${formatNumber(item.grossRevenue)} · Đã hoàn: ${formatNumber(item.refundedAmount)} ${item.currency}`
                          : 'Chưa phát sinh giao dịch'}
                      </small>
                    </div>
                    <strong style={{ color: 'var(--color-burgundy-700, #6b2d2f)', whiteSpace: 'nowrap', fontSize: '0.95rem' }}>
                      {formatNumber(item.netRevenue)} {item.currency}
                    </strong>
                  </div>
                ))}
              </div>
            ) : <p>{config.asideText}</p>
          ) : <p>{config.asideText}</p>}
          <button type="button" className="btn btn-secondary" onClick={() => onNavigate(config.asideAction[1])}>
            {config.asideAction[0]} <ArrowRight size={16} />
          </button>
        </aside>
      </div>
    </div>
  );
}

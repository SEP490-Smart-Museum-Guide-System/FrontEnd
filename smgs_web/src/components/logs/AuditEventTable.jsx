import { useMemo, useState } from 'react';
import { useApp } from '../../context/AppContext';
import { backend } from '../../services/backend';
import { DateInput, Empty, Field, LoadState, Modal, useData } from '../common/BusinessUI';

const categories = {
  accounts: 'Tài khoản và phân quyền',
  museums: 'Bảo tàng và không gian',
  artifacts: 'Hiện vật',
  curation: 'Kiểm duyệt nội dung',
  homepage: 'Trang chủ và danh mục',
  tours: 'Tuyến tham quan',
  commerce: 'Giao dịch',
  feedback: 'Phản hồi và khiếu nại',
  monitoring: 'Giám sát AI & Sự cố',
  security: 'Bảo mật',
};

const actions = {
  create: 'Tạo mới',
  update: 'Cập nhật',
  delete: 'Xóa hoặc vô hiệu hóa',
  status: 'Đổi trạng thái',
  assign: 'Đổi phân quyền hoặc phân công',
  submit: 'Gửi duyệt',
  approve: 'Phê duyệt',
  reject: 'Từ chối duyệt',
  publish: 'Xuất bản',
  unpublish: 'Gỡ xuất bản',
  regenerate: 'Tạo lại mã QR',
  cancel: 'Hủy',
  payment: 'Thanh toán',
  login: 'Đăng nhập',
};

const outcomes = {
  success: 'Thành công',
  failed: 'Thất bại',
  denied: 'Từ chối quyền',
};

const roleLabels = {
  Admin: 'Quản trị viên',
  administrator: 'Quản trị viên',
  Curator: 'Giám tuyển',
  curator: 'Giám tuyển',
  'Museum Staff': 'Nhân viên bảo tàng',
  museumStaff: 'Nhân viên bảo tàng',
  Staff: 'Nhân viên vận hành',
  systemStaff: 'Nhân viên vận hành',
  Visitor: 'Khách tham quan',
  visitor: 'Khách tham quan',
};

const targetKeyLabels = {
  id: 'ID bản ghi',
  artifactId: 'ID hiện vật',
  museumId: 'ID bảo tàng',
  buildingId: 'ID tòa nhà',
  floorId: 'ID tầng',
  galleryId: 'ID phòng trưng bày',
  versionId: 'ID phiên bản',
  tourId: 'ID tuyến tham quan',
  assignmentId: 'ID phân công',
  orderId: 'Mã đơn hàng',
  attemptId: 'Mã giao dịch thanh toán',
  mediaId: 'ID tệp phương tiện',
  topicId: 'ID chủ đề',
  jobId: 'Mã tiến trình quét 3D',
};

const fieldLabels = {
  id: 'Mã bản ghi',
  code: 'Mã định danh',
  name: 'Tên',
  nameEn: 'Tên tiếng Anh',
  title: 'Tiêu đề',
  titleEn: 'Tiêu đề tiếng Anh',
  description: 'Mô tả',
  descriptionEn: 'Mô tả tiếng Anh',
  accessLevel: 'Mức truy cập',
  isActive: 'Trạng thái hiển thị',
  isCurrent: 'Phiên bản đang áp dụng',
  versionNo: 'Số phiên bản',
  revision: 'Lần chỉnh sửa',
  artifactId: 'Mã hiện vật',
  galleryId: 'Mã phòng trưng bày',
  floorId: 'Mã tầng',
  buildingId: 'Mã tòa nhà',
  museumId: 'Mã bảo tàng',
  cityCode: 'Mã tỉnh / thành phố',
  status: 'Trạng thái',
  operationalStatus: 'Trạng thái vận hành',
  moderationStatus: 'Trạng thái kiểm duyệt',
  moderationNote: 'Ghi chú kiểm duyệt',
  resolutionNote: 'Ghi chú xử lý',
  reviewNote: 'Ghi chú thẩm định',
  withdrawReason: 'Lý do thu hồi',
  roles: 'Vai trò',
  role: 'Vai trò',
  price: 'Giá',
  amount: 'Số tiền',
  refundedAmount: 'Số tiền đã hoàn',
  currency: 'Loại tiền',
  seats: 'Số lượng khách',
  validityHours: 'Thời hạn hiệu lực (giờ)',
  publicAt: 'Thời điểm công bố',
  estimatedMinutes: 'Thời lượng dự kiến (phút)',
  languageCode: 'Ngôn ngữ',
  approved: 'Quyết định duyệt',
  reason: 'Lý do',
  email: 'Email',
  fullName: 'Họ và tên',
  phoneNumber: 'Số điện thoại',
};

const operationActionOverrides = {
  'Tour.WithdrawVersion': 'Thu hồi phiên bản',
  'Tour.CloneVersionToDraft': 'Tạo bản nháp mới',
  'Tour.UpdateOperationalStatus': 'Đổi trạng thái vận hành',
  'Tour.DeleteVersionDraft': 'Xóa bản nháp',
  'Artifacts.SetVisibility': 'Bật / ẩn hiển thị',
  'ArtifactAssets.UploadMedia': 'Tải tệp phương tiện',
  'ArtifactAssets.DeleteMedia': 'Xóa tệp phương tiện',
  'ArtifactAssets.UploadModel3D': 'Cập nhật mô hình 3D',
  'ArtifactAssets.DeleteModel3D': 'Xóa mô hình 3D',
  'QuestionBank.Review': 'Thẩm định câu hỏi',
  'Feedbacks.Moderate': 'Kiểm duyệt đánh giá',
  'Feedbacks.Respond': 'Phản hồi đánh giá',
};

const operationLabels = {
  'Auth.Login': 'Đăng nhập hệ thống',
  'Accounts.Create': 'Tạo tài khoản mới',
  'Accounts.Update': 'Cập nhật thông tin tài khoản',
  'Accounts.SetStatus': 'Bật / khóa trạng thái tài khoản',
  'Accounts.AssignRoles': 'Cập nhật vai trò tài khoản',
  'Accounts.AssignScope': 'Phân công quản lý bảo tàng',
  'Accounts.RevokeScope': 'Thu hồi phân công bảo tàng',
  'Accounts.RevokeUserScope': 'Thu hồi phân công nhân sự',
  'Museums.Create': 'Tạo bảo tàng mới',
  'Museums.Update': 'Cập nhật thông tin bảo tàng',
  'Museums.Delete': 'Vô hiệu hóa bảo tàng',
  'Museums.Reactivate': 'Kích hoạt lại bảo tàng',
  'MuseumForms.Create': 'Tạo hồ sơ bảo tàng kèm ảnh',
  'MuseumForms.Update': 'Cập nhật hồ sơ bảo tàng kèm ảnh',
  'MuseumImages.Upload': 'Cập nhật ảnh đại diện bảo tàng',
  'MuseumImages.Delete': 'Gỡ ảnh đại diện bảo tàng',
  'MuseumTranslations.Upsert': 'Cập nhật bản dịch thông tin bảo tàng',
  'MuseumTranslations.Delete': 'Xóa bản dịch thông tin bảo tàng',
  'MuseumCategories.Create': 'Tạo danh mục bảo tàng',
  'MuseumCategories.Update': 'Cập nhật danh mục bảo tàng',
  'MuseumCategories.Delete': 'Xóa danh mục bảo tàng',
  'VisitorHome.Save': 'Cập nhật cấu hình trang chủ khách tham quan',
  'VisitorHome.Post': 'Cập nhật cấu hình trang chủ khách tham quan',
  'IndoorMaps.Layout': 'Cập nhật kiểu cấu trúc mặt bằng bảo tàng',
  'IndoorMaps.Building': 'Thêm tòa nhà trong bảo tàng',
  'IndoorMaps.UpdateBuilding': 'Cập nhật thông tin tòa nhà',
  'IndoorMaps.DeleteBuilding': 'Xóa tòa nhà',
  'IndoorMaps.Floor': 'Thêm tầng trưng bày',
  'IndoorMaps.UpdateFloor': 'Cập nhật thông tin tầng trưng bày',
  'IndoorMaps.DeleteFloor': 'Xóa tầng trưng bày',
  'IndoorMaps.AddGallery': 'Thêm phòng trưng bày',
  'IndoorMaps.UpdateGallery': 'Cập nhật phòng trưng bày',
  'IndoorMaps.DeleteGallery': 'Xóa phòng trưng bày',
  'IndoorMaps.Assign': 'Phân công nhân sự phụ trách không gian',
  'IndoorMaps.Create': 'Tạo sơ đồ tầng trong bảo tàng',
  'IndoorMaps.Save': 'Lưu bản nháp sơ đồ tầng',
  'IndoorMaps.Upload': 'Tải ảnh mặt bằng sơ đồ tầng',
  'IndoorMaps.Publish': 'Xuất bản sơ đồ tầng',
  'IndoorMaps.Unpublish': 'Gỡ xuất bản sơ đồ tầng',
  'Artifacts.Create': 'Tạo hiện vật mới',
  'Artifacts.Update': 'Cập nhật thông tin hiện vật',
  'Artifacts.SetVisibility': 'Bật / ẩn hiển thị hiện vật',
  'Artifacts.Delete': 'Xóa hoặc vô hiệu hóa hiện vật',
  'Artifacts.RegenerateQr': 'Tạo lại mã QR hiện vật',
  'Artifacts.RegenerateQrCode': 'Tạo lại mã QR hiện vật',
  'ArtifactAssets.UploadMedia': 'Tải ảnh hoặc âm thanh cho hiện vật',
  'ArtifactAssets.DeleteMedia': 'Xóa ảnh hoặc âm thanh của hiện vật',
  'ArtifactAssets.UploadModel3D': 'Tải lên hoặc cập nhật mô hình 3D hiện vật',
  'ArtifactAssets.UpdateModel3DSettings': 'Cập nhật cấu hình hiển thị mô hình 3D',
  'ArtifactAssets.SetSketchfabModel': 'Liên kết mô hình 3D cho hiện vật',
  'ArtifactAssets.DeleteModel3D': 'Gỡ mô hình 3D khỏi hiện vật',
  'ArtifactTranslations.Upsert': 'Cập nhật bản dịch hiện vật',
  'ArtifactTranslations.Delete': 'Xóa bản dịch hiện vật',
  'ArtifactScan.Start': 'Khởi tạo tiến trình dựng mô hình 3D từ ảnh',
  'ArtifactScan.Cancel': 'Hủy tiến trình dựng mô hình 3D',
  'Topics.Create': 'Tạo chủ đề hiện vật',
  'Topics.Update': 'Cập nhật chủ đề hiện vật',
  'Topics.Delete': 'Xóa chủ đề hiện vật',
  'Topics.AssignArtifactTopics': 'Gán chủ đề cho hiện vật',
  'ArtifactContentSubmissions.Submit': 'Gửi duyệt nội dung thuyết minh AI',
  'ArtifactContentSubmissions.SubmitManual': 'Gửi duyệt nội dung thuyết minh biên soạn',
  'ArtifactContents.Approve': 'Phê duyệt nội dung thuyết minh hiện vật',
  'ArtifactContents.Reject': 'Từ chối nội dung thuyết minh hiện vật',
  'QuestionBank.Create': 'Thêm câu hỏi vào ngân hàng câu hỏi',
  'QuestionBank.Update': 'Cập nhật câu hỏi trắc nghiệm',
  'QuestionBank.Review': 'Thẩm định câu hỏi trắc nghiệm',
  'QuestionBank.CreateQuiz': 'Tạo bộ câu hỏi trắc nghiệm (Quiz)',
  'QuestionBank.Publish': 'Xuất bản bộ câu hỏi trắc nghiệm',
  'Tour.Create': 'Tạo tuyến tham quan mới',
  'Tour.Update': 'Cập nhật danh sách trạm tuyến tham quan',
  'Tour.Publish': 'Xuất bản tuyến tham quan',
  'Tour.Delete': 'Xóa tuyến tham quan',
  'Tour.CreateVersionDraft': 'Tạo phiên bản nháp tuyến tham quan',
  'Tour.CloneVersionToDraft': 'Nhân bản phiên bản tuyến sang bản nháp',
  'Tour.UpdateVersionDraft': 'Cập nhật bản nháp tuyến tham quan',
  'Tour.DeleteVersionDraft': 'Xóa bản nháp tuyến tham quan',
  'Tour.SubmitVersion': 'Gửi duyệt phiên bản tuyến tham quan',
  'Tour.ApproveVersion': 'Phê duyệt phiên bản tuyến tham quan',
  'Tour.RejectVersion': 'Từ chối phiên bản tuyến tham quan',
  'Tour.WithdrawVersion': 'Thu hồi phiên bản tuyến tham quan đã duyệt',
  'Tour.UpdateOperationalStatus': 'Cập nhật trạng thái vận hành tuyến tham quan',
  'Tours.Delete': 'Xóa tuyến tham quan',
  'Tours.Publish': 'Xuất bản tuyến tham quan',
  'Commerce.CreateOrder': 'Khởi tạo đơn mua dịch vụ',
  'Commerce.PayOrder': 'Thanh toán đơn mua dịch vụ',
  'Commerce.ConfirmPayment': 'Xác nhận thanh toán đơn hàng',
  'Commerce.CancelOrder': 'Hủy hoặc hoàn tiền đơn hàng',
  'Commerce.Refund': 'Xử lý hoàn tiền đơn hàng',
  'Vouchers.Create': 'Tạo mã ưu đãi (Voucher)',
  'Vouchers.Update': 'Cập nhật mã ưu đãi (Voucher)',
  'Feedbacks.Create': 'Gửi đánh giá chuyến tham quan',
  'Feedbacks.Respond': 'Trả lời đánh giá của khách tham quan',
  'Feedbacks.Moderate': 'Kiểm duyệt hiển thị đánh giá khách tham quan',
  'Complaints.Create': 'Gửi yêu cầu hỗ trợ / khiếu nại',
  'Complaints.UpdateStatus': 'Cập nhật trạng thái xử lý khiếu nại',
  'Monitoring.ReportScanEvent': 'Ghi nhận nhật ký quét dựng mô hình 3D',
  'Monitoring.CreateIncident': 'Tạo phiếu theo dõi sự cố vận hành / AI',
  'Monitoring.UpdateIncidentStatus': 'Cập nhật trạng thái xử lý sự cố vận hành',
};

function formatViAuditTime(value) {
  if (!value) return '—';
  const dt = new Date(value);
  if (Number.isNaN(dt.getTime())) return String(value);
  const parts = new Intl.DateTimeFormat('vi-VN', {
    timeZone: 'Asia/Ho_Chi_Minh',
    day: '2-digit',
    month: '2-digit',
    year: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit',
    hourCycle: 'h23',
  }).formatToParts(dt);
  const pick = type => parts.find(p => p.type === type)?.value || '';
  return `${pick('hour')}:${pick('minute')}:${pick('second')} ${pick('day')}/${pick('month')}/${pick('year')}`;
}

function translateRoles(rawRoles) {
  if (!rawRoles) return '';
  return String(rawRoles)
    .split(',')
    .map(r => r.trim())
    .filter(Boolean)
    .map(r => roleLabels[r] || r)
    .join(', ');
}

function formatActorSecondaryRole(actorText, rawRoles) {
  const viRole = translateRoles(rawRoles);
  if (!viRole) return '';
  const actorLower = String(actorText || '').trim().toLowerCase();
  if (actorLower.startsWith(viRole.toLowerCase())) return '';
  return viRole;
}

function describeActionLabel(event) {
  if (event?.operation && operationActionOverrides[event.operation]) {
    return operationActionOverrides[event.operation];
  }
  return actions[event?.action] ?? event?.action ?? 'Thao tác hệ thống';
}

function describeOperationLabel(event) {
  if (!event?.operation) return describeActionLabel(event);
  if (operationLabels[event.operation]) return operationLabels[event.operation];
  const cat = categories[event.category] || 'Hệ thống';
  const act = describeActionLabel(event);
  return `${act} (${cat.toLowerCase()})`;
}

function describeStatusReason(event) {
  const code = Number(event?.statusCode || 0);
  const outcomeText = outcomes[event?.outcome] ?? 'Đã ghi nhận';
  if (code >= 200 && code < 300) return `${outcomeText} (Mã ${code} — Thao tác được hệ thống xử lý hoàn tất)`;
  if (code === 400) return `${outcomeText} (Mã 400 — Dữ liệu gửi lên chưa hợp lệ hoặc thiếu thông tin bắt buộc)`;
  if (code === 401) {
    return event?.category === 'security'
      ? `${outcomeText} (Mã 401 — Sai email hoặc mật khẩu đăng nhập)`
      : `${outcomeText} (Mã 401 — Phiên đăng nhập hết hạn hoặc chưa xác thực)`;
  }
  if (code === 403) return `${outcomeText} (Mã 403 — Tài khoản không được cấp quyền cho thao tác hoặc bảo tàng này)`;
  if (code === 404) return `${outcomeText} (Mã 404 — Không tìm thấy dữ liệu đối tượng cần thao tác)`;
  if (code === 409) return `${outcomeText} (Mã 409 — Xung đột trạng thái hiện tại, ví dụ dữ liệu đang sử dụng hoặc chưa đủ điều kiện)`;
  if (code === 422) return `${outcomeText} (Mã 422 — Dữ liệu không thỏa quy tắc kiểm tra nghiệp vụ)`;
  if (code === 429) return `${outcomeText} (Mã 429 — Thao tác gửi quá nhanh, vượt giới hạn tần suất cho phép)`;
  if (code >= 500) return `${outcomeText} (Mã ${code} — Lỗi xử lý từ dịch vụ máy chủ hoặc kết nối trung gian)`;
  return code ? `${outcomeText} (Mã ${code})` : outcomeText;
}

function parseTargetTokens(rawTarget) {
  const map = {};
  const extras = [];
  if (!rawTarget) return { map, extras };
  for (const part of String(rawTarget).split('·').map(s => s.trim()).filter(Boolean)) {
    const eq = part.indexOf('=');
    if (eq > 0 && eq < part.length - 1) {
      map[part.slice(0, eq).trim()] = part.slice(eq + 1).trim();
    } else {
      extras.push(part);
    }
  }
  return { map, extras };
}

function formatTechnicalIdForModal(rawTarget) {
  if (!rawTarget || !String(rawTarget).trim()) return 'Không áp dụng';
  const { map, extras } = parseTargetTokens(rawTarget);
  const parts = [];
  for (const [k, v] of Object.entries(map)) {
    const label = targetKeyLabels[k] || k;
    parts.push(`${label}: ${/^\d+$/.test(v) ? `#${v}` : v}`);
  }
  for (const item of extras) {
    if (/^\d+$/.test(item)) parts.push(`ID bản ghi: #${item}`);
    else if (/^[0-9a-f-]{36}$/i.test(item)) parts.push(`Mã định danh: ${item}`);
    else parts.push(`Mã hiệu: ${item}`);
  }
  return parts.join(' · ') || 'Không áp dụng';
}

function parseAuditJson(raw) {
  if (raw == null || raw === '') return null;
  if (typeof raw === 'object') return raw;
  try {
    return JSON.parse(String(raw));
  } catch {
    return String(raw);
  }
}

function extractSnapshotName(beforeRaw, afterRaw) {
  for (const raw of [afterRaw, beforeRaw]) {
    const parsed = parseAuditJson(raw);
    if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) {
      for (const key of ['name', 'title', 'fullName', 'productName', 'subject', 'email']) {
        if (typeof parsed[key] === 'string' && parsed[key].trim()) {
          return parsed[key].trim();
        }
      }
    }
  }
  return '';
}

const statusValueLabels = {
  active: 'Đang hoạt động',
  inactive: 'Tạm ngưng',
  paused: 'Tạm ngưng',
  archived: 'Đã lưu trữ',
  draft: 'Bản nháp',
  pending: 'Chờ xử lý',
  pending_review: 'Chờ phê duyệt',
  submitted: 'Đã gửi duyệt',
  approved: 'Đã phê duyệt',
  published: 'Đã xuất bản',
  rejected: 'Bị từ chối',
  withdrawn: 'Đã thu hồi',
  paid: 'Đã thanh toán',
  completed: 'Hoàn tất',
  cancelled: 'Đã hủy / hoàn tiền',
  New: 'Mới tiếp nhận',
  Open: 'Đang mở',
  InProgress: 'Đang xử lý',
  Resolved: 'Đã giải quyết',
  Closed: 'Đã đóng',
};

function formatAuditValue(key, val) {
  if (val === undefined) return '—';
  if (val === null || val === '') return '(Trống)';
  if (key === 'isActive') return val ? 'Đang bật / Hiển thị' : 'Đã ẩn / Vô hiệu hóa';
  if (key === 'isCurrent') return val ? 'Đang là bản hiện hành' : 'Phiên bản trước';
  if (key === 'accessLevel') return val === 'premium' ? 'Gói thuyết minh trả phí' : val === 'free' ? 'Miễn phí' : String(val);
  if (key === 'moderationStatus') return val === 'Hidden' ? 'Đã ẩn vì vi phạm' : val === 'Visible' ? 'Đang hiển thị' : String(val);
  if (key === 'languageCode') return val === 'en' ? 'Tiếng Anh' : val === 'vi' ? 'Tiếng Việt' : String(val);
  if (key === 'roles' || key === 'role') {
    const text = Array.isArray(val) ? val.join(', ') : String(val);
    return translateRoles(text);
  }
  if ((key === 'status' || key === 'operationalStatus') && statusValueLabels[val]) {
    return statusValueLabels[val];
  }
  if (typeof val === 'boolean') return val ? 'Có' : 'Không';
  if (Array.isArray(val)) return val.join(', ');
  if (typeof val === 'object') return JSON.stringify(val);
  return String(val);
}

function buildDiffRows(beforeParsed, afterParsed) {
  const isBeforeObj = beforeParsed && typeof beforeParsed === 'object' && !Array.isArray(beforeParsed);
  const isAfterObj = afterParsed && typeof afterParsed === 'object' && !Array.isArray(afterParsed);
  if (!isBeforeObj && !isAfterObj) return [];
  const keys = Array.from(new Set([
    ...(isBeforeObj ? Object.keys(beforeParsed) : []),
    ...(isAfterObj ? Object.keys(afterParsed) : []),
  ]));
  const rows = keys.map(key => {
    const b = isBeforeObj && key in beforeParsed ? beforeParsed[key] : undefined;
    const a = isAfterObj && key in afterParsed ? afterParsed[key] : undefined;
    const changed = isBeforeObj && isAfterObj
      ? JSON.stringify(b) !== JSON.stringify(a)
      : true;
    return {
      key,
      label: fieldLabels[key] || key,
      beforeText: formatAuditValue(key, b),
      afterText: formatAuditValue(key, a),
      changed,
    };
  });
  return rows.sort((x, y) => Number(y.changed) - Number(x.changed));
}

function SelectFilter({ label, name, choices, value, onChange }) {
  return (
    <Field label={label}>
      <select className="form-select" name={name} value={value} onChange={e => onChange(e.target.value)}>
        <option value="">Tất cả</option>
        {Object.entries(choices).map(([val, text]) => (
          <option key={val} value={val}>{text}</option>
        ))}
      </select>
    </Field>
  );
}

function buildSearchParams({ category, action, from, to, actor, target, outcome }) {
  const query = new URLSearchParams();
  const entries = { category, action, from, to, actor, target, outcome };
  for (const [name, raw] of Object.entries(entries)) {
    const value = String(raw || '').trim();
    if (!value) continue;
    if (name === 'from' || name === 'to') {
      const day = new Date(`${value}T00:00:00+07:00`);
      if (Number.isNaN(day.getTime())) continue;
      if (name === 'to') day.setUTCDate(day.getUTCDate() + 1);
      query.set(name, day.toISOString());
    } else {
      query.set(name, value);
    }
  }
  return query.toString();
}

export default function AuditEventTable() {
  const {
    museums = [],
    artifacts = [],
    tours = [],
    curationQueue = [],
    users = [],
    transactions = [],
    systemCases = [],
    reviews = [],
  } = useApp();

  const [category, setCategory] = useState('');
  const [action, setAction] = useState('');
  const [fromDate, setFromDate] = useState('');
  const [toDate, setToDate] = useState('');
  const [actor, setActor] = useState('');
  const [target, setTarget] = useState('');
  const [outcome, setOutcome] = useState('');

  const [filters, setFilters] = useState('');
  const [page, setPage] = useState(1);
  const [dateError, setDateError] = useState('');
  const [selectedEvent, setSelectedEvent] = useState(null);

  const lookups = useMemo(() => {
    const museumById = new Map(museums.map(m => [String(m.id), m.name]));
    const artifactById = new Map(artifacts.map(a => [String(a.id), a.name]));
    const artifactByCode = new Map(artifacts.filter(a => a.code).map(a => [String(a.code).toUpperCase(), a.name]));
    const tourById = new Map();
    const tourVersionById = new Map();
    for (const t of tours) {
      tourById.set(String(t.id), t.title);
      for (const v of t.versions || []) {
        tourVersionById.set(String(v.id), `${v.title || t.title} (Phiên bản v${v.versionNo || 1})`);
      }
    }
    const contentVersionById = new Map();
    for (const item of curationQueue) {
      if (item.type === 'new_tour' && item.backendId != null) {
        if (!tourVersionById.has(String(item.backendId))) {
          tourVersionById.set(String(item.backendId), `${item.title} (Phiên bản v${item.versionNo || 1})`);
        }
      } else if (item.backendId != null) {
        const lang = item.languageCode === 'en' ? 'Tiếng Anh' : 'Tiếng Việt';
        contentVersionById.set(
          String(item.backendId),
          `${item.targetArtifactName || 'Hiện vật'}${item.versionNo ? ` · ${lang} (v${item.versionNo})` : ` · ${lang}`}`
        );
      }
    }
    const userById = new Map(
      users.map(u => [
        String(u.id).toLowerCase(),
        u.name && u.email ? `${u.name} (${u.email})` : (u.name || u.email || 'Tài khoản người dùng'),
      ])
    );
    const orderById = new Map(
      transactions.map(o => [
        String(o.backendId || o.id).toLowerCase(),
        [o.packageName, o.userName].filter(Boolean).join(' · ') || 'Đơn giao dịch dịch vụ',
      ])
    );
    const caseById = new Map(systemCases.map(c => [String(c.id), c.title || c.subject || 'Yêu cầu hỗ trợ']));
    const reviewById = new Map(
      reviews.map(r => [String(r.id), r.museumName ? `Đánh giá tham quan · ${r.museumName}` : 'Đánh giá của khách tham quan'])
    );
    return {
      museumById,
      artifactById,
      artifactByCode,
      tourById,
      tourVersionById,
      contentVersionById,
      userById,
      orderById,
      caseById,
      reviewById,
    };
  }, [museums, artifacts, tours, curationQueue, users, transactions, systemCases, reviews]);

  const resolveTargetName = event => {
    if (event?.targetDisplayName && String(event.targetDisplayName).trim()) {
      return String(event.targetDisplayName).trim();
    }
    if (event?.category === 'security') return 'Phiên đăng nhập hệ thống';
    const op = String(event?.operation || '');
    const ctrl = op.split('.')[0];
    if (ctrl === 'VisitorHome') return 'Trang chủ khách tham quan';

    const { map, extras } = parseTargetTokens(event?.target);

    for (const extra of extras) {
      const byCode = lookups.artifactByCode.get(extra.toUpperCase());
      if (byCode) return byCode;
    }

    if (map.versionId) {
      if (ctrl === 'ArtifactContents' || ctrl === 'ArtifactContentSubmissions') {
        if (lookups.contentVersionById.has(map.versionId)) return lookups.contentVersionById.get(map.versionId);
      }
      if (lookups.tourVersionById.has(map.versionId)) return lookups.tourVersionById.get(map.versionId);
      if (lookups.contentVersionById.has(map.versionId)) return lookups.contentVersionById.get(map.versionId);
    }
    if (map.orderId && lookups.orderById.has(map.orderId.toLowerCase())) {
      return lookups.orderById.get(map.orderId.toLowerCase());
    }
    if (map.tourId && lookups.tourById.has(map.tourId)) {
      return lookups.tourById.get(map.tourId);
    }
    if (map.artifactId && lookups.artifactById.has(map.artifactId)) {
      return lookups.artifactById.get(map.artifactId);
    }

    const primaryId = map.id || extras[0] || '';
    if (primaryId) {
      const lowerId = primaryId.toLowerCase();
      if (lookups.userById.has(lowerId)) return lookups.userById.get(lowerId);
      if (lookups.orderById.has(lowerId)) return lookups.orderById.get(lowerId);

      if (['Artifacts', 'ArtifactAssets', 'ArtifactTranslations', 'ArtifactScan'].includes(ctrl) && lookups.artifactById.has(primaryId)) {
        return lookups.artifactById.get(primaryId);
      }
      if (['ArtifactContents', 'ArtifactContentSubmissions'].includes(ctrl) && lookups.contentVersionById.has(primaryId)) {
        return lookups.contentVersionById.get(primaryId);
      }
      if (ctrl === 'Tour' && lookups.tourById.has(primaryId)) {
        return lookups.tourById.get(primaryId);
      }
      if (['Museums', 'MuseumForms', 'MuseumImages', 'MuseumTranslations', 'IndoorMaps'].includes(ctrl) && lookups.museumById.has(primaryId)) {
        return lookups.museumById.get(primaryId);
      }
      if (ctrl === 'Complaints' && lookups.caseById.has(primaryId)) {
        return lookups.caseById.get(primaryId);
      }
      if (ctrl === 'Feedbacks' && lookups.reviewById.has(primaryId)) {
        return lookups.reviewById.get(primaryId);
      }
    }

    if (map.museumId && lookups.museumById.has(map.museumId)) {
      return lookups.museumById.get(map.museumId);
    }

    const snapName = extractSnapshotName(event?.before, event?.after);
    if (snapName) return snapName;

    const nonNumericCode = extras.find(item => !/^\d+$/.test(item) && !/^[0-9a-f-]{36}$/i.test(item));
    if (nonNumericCode) return `Hiện vật (${nonNumericCode})`;

    const fallbackByCtrl = {
      Tour: map.versionId ? 'Phiên bản tuyến tham quan' : 'Tuyến tham quan',
      Artifacts: 'Hiện vật bảo tàng',
      ArtifactAssets: 'Tệp đa phương tiện hiện vật',
      ArtifactTranslations: 'Bản dịch hiện vật',
      ArtifactScan: 'Mô hình 3D hiện vật',
      ArtifactContents: 'Nội dung thuyết minh hiện vật',
      ArtifactContentSubmissions: 'Nội dung thuyết minh hiện vật',
      QuestionBank: 'Câu hỏi & bộ trắc nghiệm',
      Topics: 'Chủ đề hiện vật',
      Accounts: 'Tài khoản người dùng',
      Museums: 'Thông tin bảo tàng',
      MuseumForms: 'Thông tin bảo tàng',
      MuseumImages: 'Ảnh đại diện bảo tàng',
      MuseumTranslations: 'Bản dịch bảo tàng',
      IndoorMaps: 'Không gian & bản đồ bảo tàng',
      MuseumCategories: 'Danh mục bảo tàng',
      Commerce: 'Đơn giao dịch dịch vụ',
      Vouchers: 'Mã ưu đãi (Voucher)',
      Complaints: 'Yêu cầu hỗ trợ / khiếu nại',
      Feedbacks: 'Đánh giá của khách tham quan',
      Monitoring: 'Sự kiện vận hành & AI',
    };
    return fallbackByCtrl[ctrl] || categories[event?.category] || 'Bản ghi hệ thống';
  };

  const resolveFilterTarget = rawInput => {
    const trimmed = String(rawInput || '').trim();
    if (!trimmed) return '';
    const lower = trimmed.toLowerCase();
    // Nếu quản trị viên gõ tên hiện vật / tuyến / bảo tàng / người dùng và Backend chưa cập nhật, ánh xạ sang ID tương ứng nếu khớp duy nhất
    const matchedArtifact = artifacts.filter(a => a.name?.toLowerCase().includes(lower) || a.code?.toLowerCase() === lower);
    if (matchedArtifact.length === 1 && !/^\d+$/.test(trimmed)) return String(matchedArtifact[0].id);
    const matchedTour = tours.filter(t => t.title?.toLowerCase().includes(lower));
    if (matchedTour.length === 1 && !/^\d+$/.test(trimmed)) return String(matchedTour[0].id);
    const matchedMuseum = museums.filter(m => m.name?.toLowerCase().includes(lower));
    if (matchedMuseum.length === 1 && !/^\d+$/.test(trimmed)) return String(matchedMuseum[0].id);
    return trimmed;
  };

  const query = new URLSearchParams(filters);
  query.set('page', page);
  const resource = useData(query.toString(), signal => backend(`admin/audit-events?${query}`, { signal }));
  const data = resource.data;

  const handleFromChange = nextFrom => {
    setFromDate(nextFrom);
    if (nextFrom && toDate && nextFrom > toDate) {
      setToDate(nextFrom);
    }
    setDateError('');
  };

  const handleToChange = nextTo => {
    setToDate(nextTo);
    if (nextTo && fromDate && nextTo < fromDate) {
      setFromDate(nextTo);
    }
    setDateError('');
  };

  const handleReset = () => {
    setCategory('');
    setAction('');
    setFromDate('');
    setToDate('');
    setActor('');
    setTarget('');
    setOutcome('');
    setFilters('');
    setDateError('');
    setPage(1);
  };

  return (
    <section className="card business-card" style={{ padding: 20 }}>
      <h3 className="card-title" style={{ marginTop: 0 }}>Nhật ký hệ thống</h3>
      <form
        onSubmit={event => {
          event.preventDefault();
          if (fromDate && toDate && fromDate > toDate) {
            setDateError('Đến ngày phải lớn hơn hoặc bằng từ ngày.');
            return;
          }
          setDateError('');
          setFilters(buildSearchParams({
            category,
            action,
            from: fromDate,
            to: toDate,
            actor,
            target: resolveFilterTarget(target),
            outcome,
          }));
          setPage(1);
          resource.reload();
        }}
      >
        <div className="filter-form-grid">
          <SelectFilter label="Nhóm hoạt động" name="category" choices={categories} value={category} onChange={setCategory} />
          <SelectFilter label="Thao tác" name="action" choices={actions} value={action} onChange={setAction} />
          <Field label="Từ ngày">
            <DateInput
              name="from"
              value={fromDate}
              max={toDate || undefined}
              onChange={handleFromChange}
            />
          </Field>
          <Field label="Đến ngày">
            <DateInput
              name="to"
              value={toDate}
              min={fromDate || undefined}
              onChange={handleToChange}
            />
          </Field>
          <Field label="Người thực hiện">
            <input
              className="form-input"
              name="actor"
              maxLength={150}
              placeholder="Tên, email hoặc ID"
              value={actor}
              onChange={e => setActor(e.target.value)}
            />
          </Field>
          <Field label="Đối tượng">
            <input
              className="form-input"
              name="target"
              maxLength={150}
              placeholder="Tên, mã hoặc ID"
              value={target}
              onChange={e => setTarget(e.target.value)}
            />
          </Field>
          <SelectFilter label="Kết quả" name="outcome" choices={outcomes} value={outcome} onChange={setOutcome} />
          <div className="filter-form-actions">
            <button className="btn btn-primary" type="submit">Lọc nhật ký</button>
            <button className="btn btn-secondary" type="button" onClick={handleReset}>Xóa bộ lọc</button>
          </div>
        </div>
        {dateError && <p role="alert" style={{ color: '#dc2626', margin: '0 0 12px', fontSize: '0.88rem' }}>{dateError}</p>}
      </form>

      <LoadState resource={resource}>
        {data?.items.length ? (
          <>
            <div className="table-container">
              <table className="data-table">
                <thead>
                  <tr>
                    <th>Ngày giờ (Việt Nam)</th>
                    <th>Người thực hiện</th>
                    <th>Nhóm và thao tác</th>
                    <th>Đối tượng</th>
                    <th>Kết quả</th>
                    <th>Chi tiết</th>
                  </tr>
                </thead>
                <tbody>
                  {data.items.map(event => {
                    const actorName = event.actor || 'Hệ thống';
                    const roleSubtitle = formatActorSecondaryRole(actorName, event.roles);
                    return (
                      <tr key={event.id}>
                        <td><time dateTime={event.occurredAt}>{formatViAuditTime(event.occurredAt)}</time></td>
                        <td>
                          <div>{actorName}</div>
                          {roleSubtitle && <small className="business-muted">{roleSubtitle}</small>}
                        </td>
                        <td>
                          <div>{categories[event.category] ?? event.category}</div>
                          <small className="business-muted">{describeActionLabel(event)}</small>
                        </td>
                        <td>{resolveTargetName(event)}</td>
                        <td>
                          <span
                            className={`badge-status ${event.outcome === 'success' ? 'badge-approved' : event.outcome === 'denied' ? 'badge-pending' : 'badge-rejected'}`}
                            style={{ textTransform: 'none' }}
                          >
                            {outcomes[event.outcome] ?? event.outcome}
                          </span>
                        </td>
                        <td>
                          <button
                            type="button"
                            className="btn btn-secondary btn-sm"
                            onClick={() => setSelectedEvent(event)}
                          >
                            Xem chi tiết
                          </button>
                        </td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
            <div style={{ display: 'flex', gap: 12, alignItems: 'center', marginTop: 16, flexWrap: 'wrap' }}>
              <button className="btn btn-secondary btn-sm" type="button" disabled={page <= 1} onClick={() => setPage(page - 1)}>Trang trước</button>
              <span className="business-muted">Trang {page}/{data.totalPages} · {data.totalCount} bản ghi</span>
              <button className="btn btn-secondary btn-sm" type="button" disabled={page >= data.totalPages} onClick={() => setPage(page + 1)}>Trang sau</button>
            </div>
          </>
        ) : <Empty>Chưa có hoạt động phù hợp.</Empty>}
      </LoadState>

      {selectedEvent && (() => {
        const beforeParsed = parseAuditJson(selectedEvent.before);
        const afterParsed = parseAuditJson(selectedEvent.after);
        const diffRows = buildDiffRows(beforeParsed, afterParsed);
        const hasBoth = beforeParsed != null && afterParsed != null;
        const viRoles = translateRoles(selectedEvent.roles);
        const targetName = resolveTargetName(selectedEvent);
        const technicalIdText = formatTechnicalIdForModal(selectedEvent.target);

        return (
          <Modal title="Chi tiết nhật ký hệ thống" onClose={() => setSelectedEvent(null)}>
            <div style={{ display: 'flex', flexDirection: 'column', gap: '16px' }}>
              <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(220px, 1fr))', gap: '10px 16px', padding: '14px', background: 'var(--color-paper-light)', borderRadius: '10px', border: '1px solid var(--color-paper-border)', fontSize: '0.86rem' }}>
                <div><strong>Thời gian (VN):</strong> {formatViAuditTime(selectedEvent.occurredAt)}</div>
                <div><strong>Người thực hiện:</strong> {selectedEvent.actor || 'Hệ thống'}{viRoles ? ` (${viRoles})` : ''}</div>
                <div><strong>Nhóm / Thao tác:</strong> {categories[selectedEvent.category] ?? selectedEvent.category} · {describeActionLabel(selectedEvent)}</div>
                <div><strong>Nghiệp vụ:</strong> {describeOperationLabel(selectedEvent)}</div>
                <div><strong>Đối tượng:</strong> {targetName}</div>
                <div style={{ overflowWrap: 'anywhere' }}><strong>Mã định danh (ID):</strong> {technicalIdText}</div>
                {selectedEvent.actorId && (
                  <div style={{ overflowWrap: 'anywhere' }}><strong>ID người thực hiện:</strong> {selectedEvent.actorId}</div>
                )}
                <div style={{ gridColumn: '1 / -1' }}><strong>Kết quả:</strong> {describeStatusReason(selectedEvent)}</div>
              </div>

              {diffRows.length > 0 ? (
                <div>
                  <strong style={{ display: 'block', marginBottom: '8px', fontSize: '0.9rem' }}>
                    {hasBoth ? 'So sánh dữ liệu Trước và Sau thay đổi' : afterParsed != null ? 'Dữ liệu sau thao tác' : 'Dữ liệu trước thao tác'}
                  </strong>
                  <div className="table-container">
                    <table className="data-table">
                      <thead>
                        <tr>
                          <th>Trường thông tin</th>
                          {beforeParsed != null && <th>Trước khi đổi</th>}
                          {afterParsed != null && <th>Sau khi đổi</th>}
                        </tr>
                      </thead>
                      <tbody>
                        {diffRows.map(row => (
                          <tr key={row.key} style={hasBoth && row.changed ? { background: '#FFFBEB' } : undefined}>
                            <td><strong>{row.label}</strong></td>
                            {beforeParsed != null && (
                              <td style={{ overflowWrap: 'anywhere', color: hasBoth && row.changed ? '#991B1B' : undefined }}>
                                {row.beforeText}
                              </td>
                            )}
                            {afterParsed != null && (
                              <td style={{ overflowWrap: 'anywhere', fontWeight: hasBoth && row.changed ? 700 : 400, color: hasBoth && row.changed ? '#166534' : undefined }}>
                                {row.afterText}
                              </td>
                            )}
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                </div>
              ) : (
                <div style={{ display: 'grid', gap: '8px', fontSize: '0.86rem' }}>
                  {beforeParsed != null && (
                    <div><strong>Trước:</strong> <span style={{ overflowWrap: 'anywhere' }}>{String(beforeParsed)}</span></div>
                  )}
                  {afterParsed != null && (
                    <div><strong>Sau:</strong> <span style={{ overflowWrap: 'anywhere' }}>{String(afterParsed)}</span></div>
                  )}
                  {beforeParsed == null && afterParsed == null && (
                    <p className="business-muted" style={{ margin: 0 }}>
                      {selectedEvent.outcome === 'success'
                        ? 'Thao tác này không làm thay đổi trường dữ liệu lưu chụp Trước/Sau.'
                        : 'Thao tác không được áp dụng vào dữ liệu do bị từ chối hoặc chưa hợp lệ (xem giải thích ở mục Kết quả phía trên).'}
                    </p>
                  )}
                </div>
              )}

              <div style={{ display: 'flex', justifyContent: 'flex-end' }}>
                <button type="button" className="btn btn-secondary" onClick={() => setSelectedEvent(null)}>Đóng</button>
              </div>
            </div>
          </Modal>
        );
      })()}
    </section>
  );
}

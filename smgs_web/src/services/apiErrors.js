const messages = {
  CONTENT_CONFLICT: 'Nội dung vừa được thay đổi. Vui lòng tải lại và thử lại.',
  CONTENT_TIMEOUT: 'Yêu cầu xử lý quá lâu. Vui lòng thử lại.',
  CONTENT_UNAVAILABLE: 'Không thể xử lý nội dung lúc này. Vui lòng thử lại sau.',
};

export function apiErrorMessage(result, status) {
  if (messages[result?.code]) return messages[result.code];
  const message = result?.message;
  // Preserve useful Vietnamese business messages, never arbitrary ProblemDetails or exceptions.
  if (typeof message === 'string' && message.length <= 500 && /[À-ỹĐđ]/u.test(message)
      && !/(?:\b(?:400|401|403|404|409|422|429|500|502|503|504)\b|exception|stack\s*trace|sql|axios|request failed|internal server|undefined|\bnull\b|\[object|https?:|[<>]|\bat\s+\w+\.)/i.test(message)) return message;
  return ({
    400: 'Thông tin chưa hợp lệ. Vui lòng kiểm tra nội dung đã nhập.',
    401: 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
    403: 'Bạn không có quyền thực hiện thao tác này.',
    404: 'Không tìm thấy dữ liệu hoặc dữ liệu đã bị xóa.',
    409: 'Dữ liệu vừa thay đổi hoặc đang được sử dụng. Vui lòng tải lại và kiểm tra.',
    413: 'Tệp vượt quá dung lượng cho phép. Vui lòng chọn tệp khác.',
    415: 'Định dạng tệp không được hỗ trợ.',
    422: 'Nội dung chưa đủ điều kiện xử lý. Vui lòng kiểm tra lại.',
    429: 'Bạn thao tác quá nhanh. Vui lòng chờ một chút rồi thử lại.',
    504: 'Yêu cầu xử lý quá lâu. Vui lòng thử lại.',
  })[status] || 'Hệ thống đang gặp sự cố. Vui lòng thử lại sau.';
}

export function networkError(cause, signal) {
  // User cancellation stays recognizable to effects that deliberately abort requests.
  if (signal?.aborted) return cause;
  const error = new Error(cause?.name === 'TimeoutError'
    ? 'Yêu cầu xử lý quá lâu. Vui lòng thử lại.'
    : 'Không thể kết nối mạng. Vui lòng kiểm tra Internet và thử lại.');
  error.code = cause?.name === 'TimeoutError' ? 'TIMEOUT' : 'NETWORK';
  error.outcomeUnknown = true;
  return error;
}

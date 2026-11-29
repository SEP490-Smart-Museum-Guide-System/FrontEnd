String apiErrorMessage(dynamic body, int status) {
  const codes = {
    'CONTENT_CONFLICT': 'Nội dung vừa được thay đổi. Vui lòng tải lại và thử lại.',
    'CONTENT_TIMEOUT': 'Yêu cầu xử lý quá lâu. Vui lòng thử lại.',
    'CONTENT_UNAVAILABLE': 'Không thể xử lý nội dung lúc này. Vui lòng thử lại sau.',
  };
  final code = body is Map ? body['code'] : null;
  if (codes.containsKey(code)) return codes[code]!;
  final message = body is Map ? body['message'] : null;
  if (message is String && message.length <= 500 &&
      RegExp(r'[À-ỹĐđ]').hasMatch(message) &&
      !RegExp(r'\b(400|401|403|404|409|422|429|500|502|503|504)\b|exception|stack\s*trace|sql|axios|request failed|internal server|undefined|\bnull\b|\[object|https?:|[<>]', caseSensitive: false).hasMatch(message)) {
    return message;
  }
  return const {
    400: 'Thông tin chưa hợp lệ. Vui lòng kiểm tra nội dung đã nhập.',
    401: 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
    403: 'Bạn không có quyền thực hiện thao tác này.',
    404: 'Không tìm thấy dữ liệu hoặc dữ liệu đã bị xóa.',
    409: 'Dữ liệu vừa thay đổi hoặc đang được sử dụng. Vui lòng tải lại và kiểm tra.',
    413: 'Tệp vượt quá dung lượng cho phép. Vui lòng chọn tệp khác.',
    415: 'Định dạng tệp không được hỗ trợ.',
    429: 'Dịch vụ đang bận. Vui lòng thử lại sau.',
    504: 'Yêu cầu xử lý quá lâu. Vui lòng thử lại.',
  }[status] ?? 'Hệ thống đang gặp sự cố. Vui lòng thử lại sau.';
}

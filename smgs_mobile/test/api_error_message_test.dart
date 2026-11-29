import 'package:flutter_test/flutter_test.dart';
import 'package:smgs_mobile/services/api_error_message.dart';

void main() {
  test('technical errors and HTTP codes stay out of displayed messages', () {
    for (final status in [400, 401, 403, 404, 409, 500, 503]) {
      for (final message in ['SQL exception', 'Lỗi SQL exception 500', 'Internal Server Error', {'secret': 'raw'}]) {
        final shown = apiErrorMessage({'message': message}, status);
        expect(RegExp(r'SQL|exception|\b[45]\d\d\b|Internal Server|object Object').hasMatch(shown), isFalse);
      }
    }
    expect(apiErrorMessage({'message': 'Vui lòng nhập lý do từ chối.'}, 400), 'Vui lòng nhập lý do từ chối.');
    expect(apiErrorMessage({'code': 'CONTENT_CONFLICT'}, 409), contains('Nội dung vừa'));
  });
}

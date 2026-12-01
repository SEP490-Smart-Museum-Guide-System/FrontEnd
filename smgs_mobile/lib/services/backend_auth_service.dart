import 'visitor_experience_api.dart';
import 'dart:async';
import '../data/visit_store.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../core/network/api_config.dart';
import '../models/auth_session.dart';
import '../models/experience.dart';
import 'app_services.dart';
import 'backend_api.dart';
import 'notification_controller.dart';
import 'token_manager.dart';

class BackendAuthService extends AuthService {
  static bool _isSupportedMobileRole(String role) =>
      role == 'Visitor' || role == 'Museum Staff';

  BackendAuthService() {
    final saved = TokenManager.session;
    if (saved != null && _isSupportedMobileRole(saved.role)) {
      _user = saved.user;
      _scheduleExpiry(saved);
      if (saved.role == 'Visitor') {
        NotificationController.instance.init();
      }
    }
  }
  VisitorUser? _user;
  Timer? _expiryTimer;
  @override
  VisitorUser? get user => _user;

  @override
  Future<void> login(String email, String password) {
    if (email.trim().isEmpty || password.isEmpty) {
      throw Exception('Vui lòng nhập đầy đủ email và mật khẩu.');
    }
    return _authenticate(ApiConfig.loginUrl, {
      'email': email.trim(),
      'password': password,
    });
  }

  @override
  Future<void> register(String name, String email, String password) {
    if (name.trim().isEmpty || email.trim().isEmpty || password.length < 6) {
      throw Exception(
        'Vui lòng nhập họ tên, email và mật khẩu tối thiểu 6 ký tự.',
      );
    }
    return _authenticate(ApiConfig.registerUrl, {
      'fullName': name.trim(),
      'email': email.trim(),
      'password': password,
    }, createSession: false);
  }

  Future<void> _authenticate(
    String url,
    Map<String, String> payload, {
    bool createSession = true,
  }) async {
    http.Response response;
    try {
      response = await http
          .post(
            Uri.parse(url),
            headers: {
              'Content-Type': 'application/json; charset=UTF-8',
              'Accept': 'application/json',
            },
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 10));
    } on TimeoutException {
      throw Exception('Máy chủ phản hồi quá chậm. Vui lòng thử lại.');
    } on http.ClientException {
      throw Exception(
        'Không kết nối được máy chủ. Vui lòng kiểm tra mạng và địa chỉ API.',
      );
    }
    Map<String, dynamic>? body;
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, dynamic>) body = decoded;
    } on FormatException {
      /* A proxy may return HTML on failure. */
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        body?['message'] is String
            ? body!['message']
            : 'Không thể xác thực (${response.statusCode}). Vui lòng thử lại.',
      );
    }
    if (body?['data'] is! Map<String, dynamic>) {
      throw const FormatException('Phản hồi xác thực từ máy chủ không hợp lệ.');
    }
    final data = body!['data'] as Map<String, dynamic>;
    if (!createSession) {
      if (data['email'] is! String || data['fullName'] is! String) {
        throw const FormatException('Phản hồi đăng ký từ máy chủ không hợp lệ.');
      }
      return;
    }
    final session = AuthSession.fromJson(data);
    if (!_isSupportedMobileRole(session.role)) {
      throw Exception(
        'Tài khoản quản trị và kiểm duyệt vui lòng đăng nhập cổng nghiệp vụ web.',
      );
    }
    await TokenManager.saveSession(session);
    VisitorSession.clear();
    _user = session.user;
    _scheduleExpiry(session);
    if (session.role == 'Visitor') {
      NotificationController.instance.init();
    }
    notifyListeners();
  }

  void _scheduleExpiry(AuthSession session) {
    _expiryTimer?.cancel();
    _expiryTimer = Timer(
      session.expiresAt.difference(DateTime.now().toUtc()),
      logout,
    );
  }

  @override
  Future<void> recover(String email) async {
    await BackendApi.request(
      'auth/forgot-password',
      method: 'POST',
      body: {'email': email.trim()},
    );
  }

  @override
  Future<void> logout() async {
    _expiryTimer?.cancel();
    _user = null;
    VisitStore.instance.reset();
    VisitorSession.clear();
    NotificationController.instance.resetOnLogout();
    AppServices.catalog = BackendCatalogService();
    final clearing = TokenManager.clearSession();
    notifyListeners();
    await clearing;
  }

  @override
  void dispose() {
    _expiryTimer?.cancel();
    super.dispose();
  }
}

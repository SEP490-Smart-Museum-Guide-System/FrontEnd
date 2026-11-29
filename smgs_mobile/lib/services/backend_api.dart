import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import '../core/network/api_config.dart';
import 'token_manager.dart';
import 'discovery_api_service.dart';
import 'app_preferences.dart';

class BackendApi {
  static String formatErrorMessage(Object error) {
    if (error is TimeoutException) {
      return 'Yêu cầu mất quá nhiều thời gian để xử lý. Vui lòng thử lại.';
    }
    if (error is SocketException || error is http.ClientException) {
      return 'Không thể kết nối mạng. Vui lòng kiểm tra kết nối Internet và thử lại.';
    }
    if (error is BackendResponseException) {
      return error.serverMessage ?? error.message;
    }
    if (error is FormatException) {
      return error.message.isNotEmpty
          ? error.message
          : 'Dữ liệu phản hồi không hợp lệ.';
    }
    var msg = error.toString().trim();
    msg = msg.replaceFirst(RegExp(r'^(Exception|FormatException|StateError|ArgumentError):\s*'), '');
    if (msg.contains('TimeoutException')) {
      return 'Yêu cầu mất quá nhiều thời gian để xử lý. Vui lòng thử lại.';
    }
    if (msg.contains('SocketException') ||
        msg.contains('ClientException') ||
        msg.contains('Failed host lookup') ||
        msg.contains('Connection refused')) {
      return 'Không thể kết nối mạng. Vui lòng kiểm tra kết nối Internet và thử lại.';
    }
    return msg.replaceFirst(RegExp(r'\s*\(\d{3}\)\.?$'), '');
  }

  static Future<dynamic> request(
    String path, {
    String method = 'GET',
    Object? body,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/$path');
    final isEn = AppPreferences.instance.language == 'en';
    final headers = {
      ...TokenManager.authHeaders,
      'Content-Type': 'application/json',
      'Accept-Language': isEn ? 'en' : 'vi',
    };
    final http.Response response;
    try {
      response = await (switch (method) {
        'POST' => http.post(uri, headers: headers, body: jsonEncode(body)),
        'PUT' => http.put(uri, headers: headers, body: jsonEncode(body)),
        'PATCH' => http.patch(uri, headers: headers, body: jsonEncode(body)),
        'DELETE' => http.delete(uri, headers: headers),
        'GET' => http.get(uri, headers: headers),
        _ => throw ArgumentError('Phương thức HTTP không hợp lệ.'),
      }).timeout(timeout);
    } on TimeoutException {
      throw Exception('Yêu cầu mất quá nhiều thời gian để xử lý. Vui lòng thử lại.');
    } on SocketException {
      throw Exception('Không thể kết nối mạng. Vui lòng kiểm tra kết nối Internet và thử lại.');
    } on http.ClientException {
      throw Exception('Không thể kết nối mạng. Vui lòng kiểm tra kết nối Internet và thử lại.');
    }
    if (response.statusCode == 204) return null;
    return DiscoveryApiService.decodeResponse(response)['data'];
  }

  static Future<List<Map<String, dynamic>>> list(String path) async {
    final rows = <Map<String, dynamic>>[];
    final pagedArray = RegExp(
      r'^(tours|recognitions/me|quiz-attempts/me|gamification/me/transactions|commerce/(orders/me|passes/me|museums/[^/]+/orders))$',
    ).hasMatch(path.split('?').first);
    for (var page = 1; page <= 1000; page++) {
      final data = await request(
        '$path${path.contains('?') ? '&' : '?'}page=$page&pageSize=50',
      );
      final items = (data is List ? data : data['items']) as List;
      rows.addAll(items.cast<Map<String, dynamic>>());
      if (data is List
          ? (!pagedArray || items.length < 50)
          : (items.isEmpty ||
                page >= (data['totalPages'] as int) ||
                rows.length >= (data['totalCount'] as int))) {
        return rows;
      }
    }
    throw const FormatException('Danh sách quá lớn. Hãy lọc dữ liệu.');
  }
}

import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../core/network/api_config.dart';
import '../models/artifact.dart';
import '../models/city.dart';
import '../models/museum.dart';
import '../models/outdoor_route.dart';
import 'token_manager.dart';

class MuseumDiscoveryPage {
  const MuseumDiscoveryPage(
    this.items,
    this.page,
    this.totalPages,
    this.totalCount,
  );
  final List<Museum> items;
  final int page, totalPages, totalCount;
}

class MuseumHighlightArtifact {
  const MuseumHighlightArtifact(this.name, this.imageUrl);

  final String name;
  final String imageUrl;
}

class MuseumHighlights {
  const MuseumHighlights(
    this.qrArtifactCount,
    this.topArtifacts, {
    this.publicOnly = false,
  });

  final bool publicOnly;
  final int qrArtifactCount;
  final List<MuseumHighlightArtifact> topArtifacts;

  factory MuseumHighlights.fromJson(Map<String, dynamic> json) {
    return MuseumHighlights(
      json['qrArtifactCount'] as int,
      (json['topArtifacts'] as List).cast<Map<String, dynamic>>().map((item) {
        return MuseumHighlightArtifact(
          item['name'] as String,
          ApiConfig.mediaUrl(item['imageUrl'] as String?),
        );
      }).toList(),
    );
  }
}

class BackendResponseException implements Exception {
  const BackendResponseException(this.statusCode, this.message, this.serverMessage);

  final int statusCode;
  final String message;
  final String? serverMessage;

  @override
  String toString() => serverMessage ?? message;
}

String apiErrorMessage(Object error, String fallback) {
  if (error is TimeoutException) {
    return 'Yêu cầu mất quá nhiều thời gian. Vui lòng thử lại.';
  }
  if (error is http.ClientException) {
    return 'Không thể kết nối mạng. Vui lòng kiểm tra kết nối và thử lại.';
  }
  if (error is BackendResponseException) return error.message;
  return fallback;
}

class DiscoveryApiService {
  static String defaultStatusMessage(int statusCode) {
    return switch (statusCode) {
      400 => 'Dữ liệu gửi lên không hợp lệ. Vui lòng kiểm tra lại thông tin.',
      401 => 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
      403 => 'Bạn không có quyền thực hiện thao tác này.',
      404 => 'Không tìm thấy dữ liệu yêu cầu hoặc dữ liệu đã bị xóa.',
      409 => 'Dữ liệu đã thay đổi hoặc đang xung đột trạng thái. Vui lòng tải lại.',
      429 => 'Dịch vụ đang bận. Vui lòng thử lại sau.',
      >= 500 => 'Hệ thống đang gặp sự cố. Vui lòng thử lại sau.',
      _ => 'Không thể tải hoặc xử lý dữ liệu. Vui lòng thử lại.',
    };
  }

  static String sanitizeServerMessage(Object? raw, int statusCode) {
    final text = raw?.toString().trim() ?? '';
    if (text.isEmpty) return defaultStatusMessage(statusCode);
    if (RegExp(
      r'^(one or more validation errors occurred|bad request|unauthorized|forbidden|not found|conflict|internal server error)',
      caseSensitive: false,
    ).hasMatch(text)) {
      return defaultStatusMessage(statusCode);
    }
    return text.replaceFirst(RegExp(r'\s*\(\d{3}\)\.?$'), '');
  }

  static Map<String, dynamic> decodeResponse(http.Response response) {
    Map<String, dynamic>? body;
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, dynamic>) body = decoded;
    } on FormatException {
      /* A proxy may return HTML rather than JSON. */
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
<<<<<<< Updated upstream
      final message = body?['message'];
      final safeMessage = switch (response.statusCode) {
        401 => 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
        403 => 'Bạn không có quyền thực hiện thao tác này.',
        413 => 'Tệp vượt quá dung lượng cho phép. Vui lòng chọn tệp khác.',
        415 => 'Định dạng tệp không được hỗ trợ.',
        429 => 'Dịch vụ đang bận. Vui lòng thử lại sau.',
        504 => 'Yêu cầu mất quá nhiều thời gian. Vui lòng thử lại.',
        >= 500 => 'Dịch vụ đang tạm gián đoạn. Vui lòng thử lại sau.',
        _ =>
          message is String &&
                  message.trim().isNotEmpty &&
                  body?['statusCode'] == response.statusCode
              ? message
              : 'Không thể xử lý yêu cầu. Vui lòng kiểm tra dữ liệu và thử lại.',
      };
      throw BackendResponseException(
        response.statusCode,
        safeMessage,
        response.statusCode != 401 && message is String ? message : null,
=======
      throw Exception(
        sanitizeServerMessage(body?['message'], response.statusCode),
>>>>>>> Stashed changes
      );
    }
    if (body == null || body['data'] == null) {
      throw const FormatException('Phản hồi máy chủ không hợp lệ.');
    }
    return body;
  }

  static Future<List<CityItem>> fetchCities() async {
    final response = await http
        .get(Uri.parse(ApiConfig.citiesUrl), headers: TokenManager.authHeaders)
        .timeout(const Duration(seconds: 10));
    final items = decodeResponse(response)['data'] as List;
    return items
        .map((e) => CityItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  static Future<List<MuseumCategory>> fetchMuseumCategories() async {
    final response = await http
        .get(Uri.parse('${ApiConfig.baseUrl}/museum-categories'))
        .timeout(const Duration(seconds: 10));
    return (decodeResponse(response)['data'] as List)
        .cast<Map<String, dynamic>>()
        .map(museumCategoryFromJson)
        .toList();
  }

  static Future<MuseumDiscoveryPage> fetchMuseumPage({
    int? categoryId,
    String? keyword,
    String? cityCode,
    double? latitude,
    double? longitude,
    String? sortBy,
    int page = 1,
    int pageSize = 20,
  }) async {
    final uri = Uri.parse(ApiConfig.museumsUrl).replace(
      queryParameters: {
        'page': '$page',
        'pageSize': '$pageSize',
        if (keyword != null && keyword.trim().isNotEmpty)
          'keyword': keyword.trim(),
        if (cityCode != null && cityCode.isNotEmpty) 'cityCode': cityCode,
        if (latitude != null && longitude != null) ...{
          'latitude': '$latitude',
          'longitude': '$longitude',
        },
        if (categoryId != null) 'categoryId': categoryId.toString(),
        'sortBy': ?sortBy,
      },
    );
    final response = await http
        .get(uri, headers: TokenManager.authHeaders)
        .timeout(const Duration(seconds: 10));
    final data = decodeResponse(response)['data'] as Map<String, dynamic>;
    return MuseumDiscoveryPage(
      (data['items'] as List)
          .map((e) => Museum.fromBackendJson(e as Map<String, dynamic>))
          .toList(),
      data['page'] as int,
      data['totalPages'] as int,
      data['totalCount'] as int,
    );
  }

  // Existing list callers keep their List<Museum> contract.
  static Future<List<Museum>> fetchMuseums({
    String? keyword,
    String? cityCode,
    double? latitude,
    double? longitude,
    String? sortBy,
    int page = 1,
    int pageSize = 20,
  }) async => (await fetchMuseumPage(
    keyword: keyword,
    cityCode: cityCode,
    latitude: latitude,
    longitude: longitude,
    sortBy: sortBy,
    page: page,
    pageSize: pageSize,
  )).items;

  static Future<Museum> fetchMuseumDetail(String id) async {
    final response = await http
        .get(
          Uri.parse(ApiConfig.museumDetailUrl(id)),
          headers: TokenManager.authHeaders,
        )
        .timeout(const Duration(seconds: 10));
    return Museum.fromBackendJson(
      decodeResponse(response)['data'] as Map<String, dynamic>,
    );
  }

  static Future<MuseumHighlights> fetchMuseumHighlights(String museumId) async {
    final uri = Uri.parse('${ApiConfig.museumDetailUrl(museumId)}/discovery');
    final headers = TokenManager.authHeaders;
    final response = await http
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 10));
    if (response.statusCode >= 500 && headers.containsKey('Authorization')) {
      final publicResponse = await http
          .get(uri)
          .timeout(const Duration(seconds: 10));
      final public = MuseumHighlights.fromJson(
        decodeResponse(publicResponse)['data'] as Map<String, dynamic>,
      );
      return MuseumHighlights(
        public.qrArtifactCount,
        public.topArtifacts,
        publicOnly: true,
      );
    }
    return MuseumHighlights.fromJson(
      decodeResponse(response)['data'] as Map<String, dynamic>,
    );
  }

  static Future<OutdoorRoutePreview> fetchOutdoorRoute({
    String? museumId,
    Map<String, double>? destination,
    required double originLat,
    required double originLng,
  }) async {
    final id = int.tryParse(museumId ?? '');
    if (destination == null && (id == null || id <= 0)) {
      throw const FormatException('Mã bảo tàng không hợp lệ.');
    }
    final response = await http
        .post(
          Uri.parse(ApiConfig.outdoorRoutesUrl),
          headers: {
            ...TokenManager.authHeaders,
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'museumId': ?id,
            'destination': ?destination,
            'origin': {'latitude': originLat, 'longitude': originLng},
            'travelMode': 'DRIVE',
          }),
        )
        .timeout(const Duration(seconds: 15));
    return OutdoorRoutePreview.fromJson(
      decodeResponse(response)['data'] as Map<String, dynamic>,
    );
  }

  static Future<List<Artifact>> fetchArtifacts({
    int? museumId,
    String? keyword,
    int page = 1,
    int pageSize = 50,
  }) async {
    final query = <String, String>{
      'page': '$page',
      'pageSize': '$pageSize',
      if (museumId != null) 'museumId': '$museumId',
      if (keyword != null && keyword.trim().isNotEmpty)
        'keyword': keyword.trim(),
    };
    final uri = Uri.parse(
      ApiConfig.artifactsUrl,
    ).replace(queryParameters: query);
    final response = await http
        .get(uri, headers: TokenManager.authHeaders)
        .timeout(const Duration(seconds: 10));
    final data = decodeResponse(response)['data'] as Map<String, dynamic>;
    final items = data['items'] as List;
    return items
        .map((e) => Artifact.fromBackendJson(e as Map<String, dynamic>))
        .toList();
  }

  static Future<Map<String, dynamic>> fetchArtifactDetail(dynamic id) async {
    final response = await http
        .get(
          Uri.parse(ApiConfig.artifactDetailUrl(id)),
          headers: TokenManager.authHeaders,
        )
        .timeout(const Duration(seconds: 10));
    return decodeResponse(response)['data'] as Map<String, dynamic>;
  }

  static Future<Map<String, dynamic>> fetchPublishedContent(
    dynamic artifactId, {
    String languageCode = 'vi',
  }) async {
    final response = await http
        .get(
          Uri.parse(
            ApiConfig.publishedContentUrl(artifactId, lang: languageCode),
          ),
          headers: TokenManager.authHeaders,
        )
        .timeout(const Duration(seconds: 10));
    return decodeResponse(response)['data'] as Map<String, dynamic>;
  }
}

import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'backend_api.dart';
import 'visitor_experience_api.dart';

class StaffMuseum {
  const StaffMuseum({
    required this.id,
    required this.name,
    this.address,
  });

  final int id;
  final String name;
  final String? address;

  factory StaffMuseum.fromJson(Map<String, dynamic> json) {
    final rawId = json['id'];
    final parsedId = rawId is int ? rawId : int.tryParse('$rawId') ?? 0;
    return StaffMuseum(
      id: parsedId,
      name: (json['name'] ?? '').toString().trim().isNotEmpty
          ? json['name'].toString().trim()
          : 'Bảo tàng #$parsedId',
      address: json['address']?.toString().trim(),
    );
  }
}

class AdmissionTicketInfo {
  const AdmissionTicketInfo({
    required this.orderId,
    required this.museumId,
    required this.visitDate,
    required this.code,
    required this.quantity,
    required this.used,
    required this.remaining,
    required this.canCheckIn,
  });

  final String orderId;
  final int museumId;
  final String visitDate;
  final String code;
  final int quantity;
  final int used;
  final int remaining;
  final bool canCheckIn;

  factory AdmissionTicketInfo.fromJson(Map<String, dynamic> json) {
    int parseInt(dynamic value) =>
        value is int ? value : int.tryParse('$value') ?? 0;

    return AdmissionTicketInfo(
      orderId: (json['orderId'] ?? '').toString(),
      museumId: parseInt(json['museumId']),
      visitDate: (json['visitDate'] ?? '').toString(),
      code: (json['code'] ?? '').toString().trim().toUpperCase(),
      quantity: parseInt(json['quantity']),
      used: parseInt(json['used']),
      remaining: parseInt(json['remaining']),
      canCheckIn: json['canCheckIn'] == true,
    );
  }

  String get shortOrderId {
    if (orderId.length <= 13) return orderId;
    return '${orderId.substring(0, 8)}…${orderId.substring(orderId.length - 4)}';
  }

  String get shortCode {
    if (code.length <= 16) return code;
    return '${code.substring(0, 8)}…${code.substring(code.length - 6)}';
  }
}

class AdmissionCheckInReceipt {
  const AdmissionCheckInReceipt({
    required this.operationId,
    required this.quantity,
    required this.checkedInAt,
    required this.ticket,
  });

  final String operationId;
  final int quantity;
  final DateTime checkedInAt;
  final AdmissionTicketInfo ticket;

  factory AdmissionCheckInReceipt.fromJson(Map<String, dynamic> json) {
    final rawQty = json['quantity'];
    final ticketMap = json['ticket'] is Map<String, dynamic>
        ? json['ticket'] as Map<String, dynamic>
        : Map<String, dynamic>.from(json['ticket'] as Map);
    final parsedAt = DateTime.tryParse(
          (json['checkedInAt'] ?? '').toString(),
        )?.toLocal() ??
        DateTime.now();
    return AdmissionCheckInReceipt(
      operationId: (json['operationId'] ?? '').toString(),
      quantity: rawQty is int ? rawQty : int.tryParse('$rawQty') ?? 0,
      checkedInAt: parsedAt,
      ticket: AdmissionTicketInfo.fromJson(ticketMap),
    );
  }
}

class StaffCheckInLogEntry {
  const StaffCheckInLogEntry({
    required this.operationId,
    required this.orderId,
    required this.museumId,
    required this.code,
    required this.visitDate,
    required this.checkedInQuantity,
    required this.totalQuantity,
    required this.remainingAfter,
    required this.checkedInAt,
  });

  final String operationId;
  final String orderId;
  final int museumId;
  final String code;
  final String visitDate;
  final int checkedInQuantity;
  final int totalQuantity;
  final int remainingAfter;
  final DateTime checkedInAt;

  String get shortOrderId {
    if (orderId.length <= 13) return orderId;
    return '${orderId.substring(0, 8)}…${orderId.substring(orderId.length - 4)}';
  }

  String get shortCode {
    if (code.length <= 16) return code;
    return '${code.substring(0, 8)}…${code.substring(code.length - 6)}';
  }

  Map<String, dynamic> toJson() => {
    'operationId': operationId,
    'orderId': orderId,
    'museumId': museumId,
    'code': code,
    'visitDate': visitDate,
    'checkedInQuantity': checkedInQuantity,
    'totalQuantity': totalQuantity,
    'remainingAfter': remainingAfter,
    'checkedInAt': checkedInAt.toIso8601String(),
  };

  factory StaffCheckInLogEntry.fromJson(Map<String, dynamic> json) {
    int parseInt(dynamic value) =>
        value is int ? value : int.tryParse('$value') ?? 0;

    return StaffCheckInLogEntry(
      operationId: (json['operationId'] ?? '').toString(),
      orderId: (json['orderId'] ?? '').toString(),
      museumId: parseInt(json['museumId']),
      code: (json['code'] ?? '').toString(),
      visitDate: (json['visitDate'] ?? '').toString(),
      checkedInQuantity: parseInt(json['checkedInQuantity']),
      totalQuantity: parseInt(json['totalQuantity']),
      remainingAfter: parseInt(json['remainingAfter']),
      checkedInAt:
          DateTime.tryParse((json['checkedInAt'] ?? '').toString())
              ?.toLocal() ??
          DateTime.now(),
    );
  }
}

class StaffAdmissionService {
  static final RegExp _ticketCodePattern = RegExp(r'^[A-F0-9]{64}$');
  static const int _maxStoredLogs = 100;

  /// Normalizes a scanned or pasted ticket code and checks the 64-hex format
  /// required by the backend (`^[A-F0-9]{64}$`). Returns null if invalid.
  static String? normalizeTicketCode(String raw) {
    final cleaned = raw.trim().replaceAll(RegExp(r'\s+'), '').toUpperCase();
    if (_ticketCodePattern.hasMatch(cleaned)) return cleaned;
    return null;
  }

  static String newOperationId() => ScanRequest.uuid();

  static Future<List<StaffMuseum>> fetchAssignedMuseums() async {
    final data = await BackendApi.request('me/museums');
    if (data is! List) return const [];
    return data
        .whereType<Map>()
        .map((item) => StaffMuseum.fromJson(Map<String, dynamic>.from(item)))
        .where((m) => m.id > 0)
        .toList();
  }

  static Future<AdmissionTicketInfo> inspectTicket(
    int museumId,
    String code,
  ) async {
    final data = await BackendApi.request(
      'commerce/museums/$museumId/admission/inspect',
      method: 'POST',
      body: {'code': code},
    );
    return AdmissionTicketInfo.fromJson(Map<String, dynamic>.from(data as Map));
  }

  static Future<AdmissionCheckInReceipt> checkInTicket({
    required int museumId,
    required String code,
    required int quantity,
    required String operationId,
  }) async {
    final data = await BackendApi.request(
      'commerce/museums/$museumId/admission/check-in',
      method: 'POST',
      body: {
        'operationId': operationId,
        'code': code,
        'quantity': quantity,
      },
    );
    return AdmissionCheckInReceipt.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  static String _historyKey(String staffEmail, int museumId) {
    final normalizedEmail = staffEmail.trim().toLowerCase();
    return 'smgs_staff_checkin_logs_${normalizedEmail}_$museumId';
  }

  static Future<List<StaffCheckInLogEntry>> loadShiftLogs(
    String staffEmail,
    int museumId,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_historyKey(staffEmail, museumId));
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map(
            (e) => StaffCheckInLogEntry.fromJson(Map<String, dynamic>.from(e)),
          )
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<List<StaffCheckInLogEntry>> appendShiftLog(
    String staffEmail,
    AdmissionCheckInReceipt receipt,
  ) async {
    final existing = await loadShiftLogs(staffEmail, receipt.ticket.museumId);
    final entry = StaffCheckInLogEntry(
      operationId: receipt.operationId,
      orderId: receipt.ticket.orderId,
      museumId: receipt.ticket.museumId,
      code: receipt.ticket.code,
      visitDate: receipt.ticket.visitDate,
      checkedInQuantity: receipt.quantity,
      totalQuantity: receipt.ticket.quantity,
      remainingAfter: receipt.ticket.remaining,
      checkedInAt: receipt.checkedInAt,
    );
    final merged = [
      entry,
      ...existing.where((item) => item.operationId != entry.operationId),
    ].take(_maxStoredLogs).toList();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _historyKey(staffEmail, receipt.ticket.museumId),
      jsonEncode(merged.map((e) => e.toJson()).toList()),
    );
    return merged;
  }

  static Future<void> clearShiftLogs(String staffEmail, int museumId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_historyKey(staffEmail, museumId));
  }
}

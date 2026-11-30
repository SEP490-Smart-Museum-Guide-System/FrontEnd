import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class CachedGroupKey {
  const CachedGroupKey({
    required this.key,
    required this.remainingClaims,
  });

  final String key;
  final int? remainingClaims;

  Map<String, dynamic> toJson() => {
    'key': key,
    'remainingClaims': remainingClaims,
  };

  factory CachedGroupKey.fromJson(Map<String, dynamic> json) => CachedGroupKey(
    key: (json['key'] ?? '').toString(),
    remainingClaims: json['remainingClaims'] is int
        ? json['remainingClaims'] as int
        : int.tryParse('${json['remainingClaims']}'),
  );
}

class GroupKeyStore {
  static String _keyFor(String orderId) => 'smgs_group_key_$orderId';

  static Future<void> save(
    String orderId, {
    required String key,
    int? remainingClaims,
  }) async {
    if (orderId.isEmpty || key.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _keyFor(orderId),
      jsonEncode(
        CachedGroupKey(key: key, remainingClaims: remainingClaims).toJson(),
      ),
    );
  }

  static Future<CachedGroupKey?> load(String orderId) async {
    if (orderId.isEmpty) return null;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyFor(orderId));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final item = CachedGroupKey.fromJson(Map<String, dynamic>.from(decoded));
      return item.key.isNotEmpty ? item : null;
    } catch (_) {
      return null;
    }
  }
}

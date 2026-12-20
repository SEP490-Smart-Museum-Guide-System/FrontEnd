import 'package:shared_preferences/shared_preferences.dart';
import 'backend_api.dart';

class PersonalizedTourApi {
  static const _hiddenIdsKey = 'smgs_hidden_saved_route_ids';

  static Future<Set<String>> getHiddenIds() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return (prefs.getStringList(_hiddenIdsKey) ?? const <String>[]).toSet();
    } catch (_) {
      return <String>{};
    }
  }

  static Future<void> hideSavedId(String id) async {
    if (id.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = (prefs.getStringList(_hiddenIdsKey) ?? const <String>[]).toSet();
      list.add(id);
      await prefs.setStringList(_hiddenIdsKey, list.toList());
    } catch (_) {}
  }

  static Future<void> unhideSavedId(String id) async {
    if (id.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = (prefs.getStringList(_hiddenIdsKey) ?? const <String>[]).toSet();
      if (list.remove(id)) {
        await prefs.setStringList(_hiddenIdsKey, list.toList());
      }
    } catch (_) {}
  }

  static Future<List<Map<String, dynamic>>> interests(int museumId) async {
    final result = await BackendApi.request(
      'personalized-tours/interests?museumId=$museumId',
    );
    final rawList = result is List
        ? result
        : (result is Map && result['items'] is List
            ? result['items'] as List
            : const <dynamic>[]);
    return rawList
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  static Future<Map<String, dynamic>> recommend(
    int museumId,
    int minutes,
    Iterable<String> interests,
  ) async => Map<String, dynamic>.from(
    await BackendApi.request(
      'personalized-tours/recommendations',
      method: 'POST',
      body: {
        'museumId': museumId,
        'availableMinutes': minutes,
        'interests': interests.toList(),
      },
      timeout: const Duration(seconds: 30),
    ),
  );

  static Future<Map<String, dynamic>> save(String id) async {
    await unhideSavedId('ai:$id');
    return Map<String, dynamic>.from(
      await BackendApi.request(
        'personalized-tours',
        method: 'POST',
        body: {'recommendationId': id},
      ),
    );
  }

  static Future<void> unsave(String id) async {
    await hideSavedId('ai:$id');
    try {
      await BackendApi.request(
        'personalized-tours/$id',
        method: 'DELETE',
      );
    } catch (_) {
      // Backend might not expose DELETE yet on remote server; local hide ensures immediate removal.
    }
  }

  static Future<List<Map<String, dynamic>>> saved() async {
    final hidden = await getHiddenIds();
    final list = (await BackendApi.request('personalized-tours/me?pageSize=20') as List)
        .cast<Map<String, dynamic>>();
    return list.where((p) => !hidden.contains('ai:${p['id']}')).toList();
  }
}

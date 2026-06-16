import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'preset.dart';

/// Persists user-saved Playground presets on-device (interim store via
/// shared_preferences; the richer on-device DB is architecture spec §6).
class PresetStore {
  static const _key = 'sg_user_presets_v1';

  Future<List<SgPreset>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) => SgPreset.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> save(List<SgPreset> presets) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _key, jsonEncode(presets.map((p) => p.toJson()).toList()));
  }
}

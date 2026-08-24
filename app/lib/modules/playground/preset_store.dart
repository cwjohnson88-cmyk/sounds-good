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
    List<dynamic> rows;
    try {
      rows = jsonDecode(raw) as List<dynamic>;
    } catch (_) {
      return [];
    }
    // Per-record: one unreadable preset must not wipe the user's whole saved
    // set (which the next save would then make permanent).
    final out = <SgPreset>[];
    for (final e in rows) {
      try {
        out.add(SgPreset.fromJson(e as Map<String, dynamic>));
      } catch (_) {/* skip corrupt preset */}
    }
    return out;
  }

  Future<void> save(List<SgPreset> presets) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _key, jsonEncode(presets.map((p) => p.toJson()).toList()));
  }

  // ---- last-used state (so the Playground reopens exactly as you left it) ----
  static const _lastKey = 'sg_playground_last_v1';

  Future<void> saveLast(SgPreset p) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_lastKey, jsonEncode(p.toJson()));
  }

  Future<SgPreset?> loadLast() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_lastKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      return SgPreset.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }
}

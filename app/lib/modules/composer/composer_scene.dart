// Saved meditation-composer scenes: the full layer set (with 3D positions,
// orbit, levels), the room "Space" amount, and master volume — serialized to
// on-device storage so a creation survives closing the app. (Architecture §6.)
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

const _kKey = 'composer_scenes_v1';

class ComposerScene {
  ComposerScene({required this.name, required this.space, required this.volume, required this.layers});
  final String name;
  final double space;
  final int volume;
  final List<Map<String, dynamic>> layers;

  Map<String, dynamic> toJson() => {'name': name, 'space': space, 'volume': volume, 'layers': layers};

  factory ComposerScene.fromJson(Map<String, dynamic> j) => ComposerScene(
        name: j['name'] as String? ?? 'Scene',
        space: (j['space'] as num?)?.toDouble() ?? 1.0,
        volume: (j['volume'] as num?)?.toInt() ?? 8,
        layers: ((j['layers'] as List?) ?? const [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList(),
      );
}

class ComposerSceneStore {
  Future<List<ComposerScene>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list.map((e) => ComposerScene.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _persist(List<ComposerScene> scenes) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kKey, jsonEncode(scenes.map((s) => s.toJson()).toList()));
  }

  /// Add or replace by name (case-insensitive), newest first.
  Future<List<ComposerScene>> save(List<ComposerScene> existing, ComposerScene scene) async {
    final list = [for (final s in existing) if (s.name.toLowerCase() != scene.name.toLowerCase()) s];
    list.insert(0, scene);
    await _persist(list);
    return list;
  }

  Future<List<ComposerScene>> delete(List<ComposerScene> existing, String name) async {
    final list = [for (final s in existing) if (s.name != name) s];
    await _persist(list);
    return list;
  }
}

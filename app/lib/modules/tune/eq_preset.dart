import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// A named EQ curve over the 6 bands (60, 200, 600, 2k, 6k, 12k), in dB.
class EqPreset {
  const EqPreset(this.name, this.gains);
  final String name;
  final List<double> gains;

  Map<String, dynamic> toJson() => {'name': name, 'gains': gains};
  factory EqPreset.fromJson(Map<String, dynamic> j) => EqPreset(
        j['name'] as String,
        (j['gains'] as List<dynamic>).map((e) => (e as num).toDouble()).toList(),
      );
}

/// Built-in starting curves (bands: 60 / 200 / 600 / 2k / 6k / 12k).
/// Genre curves follow conventional mixing shapes: hip-hop/dubstep = strong
/// sub + bright top with scooped low-mids; reggae = deep warm bass, relaxed
/// treble; country = clear vocals + crisp acoustic air; classical = gentle,
/// natural with a touch of air.
const List<EqPreset> kBuiltInEqPresets = [
  EqPreset('Flat',      [0, 0, 0, 0, 0, 0]),
  EqPreset('Bass',      [6, 4, 1, 0, 0, 0]),
  EqPreset('Rock',      [4, 2, -1, 1, 3, 3]),
  EqPreset('Vocal',     [-2, 0, 2, 4, 2, 0]),
  EqPreset('Bright',    [-2, -1, 0, 2, 4, 5]),
  EqPreset('Warm',      [4, 2, 0, -1, -2, -3]),
  EqPreset('Country',   [2, 1, 1, 2, 3, 2]),
  EqPreset('Hip hop',   [6, 4, -1, 1, 2, 3]),
  EqPreset('Reggae',    [5, 3, 0, 2, -1, -2]),
  EqPreset('Classical', [3, 1, 0, -1, 2, 3]),
  EqPreset('Dubstep',   [7, 5, -3, 1, 3, 4]),
];

/// A full saved "mix" — the whole My Music effects page in one preset:
/// reference tuning, the 6-band EQ, Space (room/width), the binaural tone bed,
/// and the orbital sound effect. Migration-safe: missing fields fall back to neutral.
class MixPreset {
  const MixPreset({
    required this.name,
    required this.tuning,
    required this.eq,
    this.spaceOn = false,
    this.spaceAmt = 0.5,
    this.bedOn = false,
    this.bedIndex = 3,
    this.bedLevel = 0.18,
    this.eightDOn = false,
    this.eightDRate = 0.3,
    this.volume,
  });
  final String name;
  final int tuning;            // 432 (Corrected) / 440 (Standard)
  final List<double> eq;       // 6 bands
  final bool spaceOn;
  final double spaceAmt;
  final bool bedOn;
  final int bedIndex;
  final double bedLevel;
  final bool eightDOn;
  final double eightDRate;
  final int? volume;           // 0–11; null = don't change volume (older presets)

  Map<String, dynamic> toJson() => {
        'name': name, 'tuning': tuning, 'eq': eq,
        'spaceOn': spaceOn, 'spaceAmt': spaceAmt,
        'bedOn': bedOn, 'bedIndex': bedIndex, 'bedLevel': bedLevel,
        'eightDOn': eightDOn, 'eightDRate': eightDRate,
        if (volume != null) 'volume': volume,
      };
  factory MixPreset.fromJson(Map<String, dynamic> j) => MixPreset(
        name: j['name'] as String,
        tuning: (j['tuning'] as num?)?.toInt() ?? 440,
        eq: (j['eq'] as List<dynamic>?)?.map((e) => (e as num).toDouble()).toList() ?? [0, 0, 0, 0, 0, 0],
        spaceOn: j['spaceOn'] as bool? ?? false,
        spaceAmt: (j['spaceAmt'] as num?)?.toDouble() ?? 0.5,
        bedOn: j['bedOn'] as bool? ?? false,
        bedIndex: (j['bedIndex'] as num?)?.toInt() ?? 3,
        bedLevel: (j['bedLevel'] as num?)?.toDouble() ?? 0.18,
        eightDOn: j['eightDOn'] as bool? ?? false,
        eightDRate: (j['eightDRate'] as num?)?.toDouble() ?? 0.3,
        volume: (j['volume'] as num?)?.toInt(),
      );
}

class MixPresetStore {
  static const _key = 'sg_mix_presets_v1';
  Future<List<MixPreset>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return [];
    try {
      return (jsonDecode(raw) as List<dynamic>)
          .map((e) => MixPreset.fromJson(e as Map<String, dynamic>)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> save(List<MixPreset> presets) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(presets.map((p) => p.toJson()).toList()));
  }

  // ---- last-used mix (so the player reopens with the EQ/tuning still dialed in) ----
  static const _lastKey = 'sg_mix_last_v1';

  Future<void> saveLast(MixPreset m) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_lastKey, jsonEncode(m.toJson()));
  }

  Future<MixPreset?> loadLast() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_lastKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      return MixPreset.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }
}

/// Persists user-saved EQ presets on-device (shared_preferences; spec §6 DB later).
class EqPresetStore {
  static const _key = 'sg_eq_presets_v1';

  Future<List<EqPreset>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return [];
    try {
      return (jsonDecode(raw) as List<dynamic>)
          .map((e) => EqPreset.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> save(List<EqPreset> presets) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(presets.map((p) => p.toJson()).toList()));
  }
}

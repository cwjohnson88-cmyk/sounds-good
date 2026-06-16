import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A saved voice take (stored as a WAV in the app's documents dir; on-device only).
class VoiceTake {
  const VoiceTake({required this.id, required this.name, required this.path, required this.durationSec});
  final String id;
  final String name;
  final String path;
  final double durationSec;

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'path': path, 'dur': durationSec};
  factory VoiceTake.fromJson(Map<String, dynamic> j) => VoiceTake(
        id: j['id'] as String, name: j['name'] as String, path: j['path'] as String,
        durationSec: (j['dur'] as num).toDouble(),
      );
}

class VoiceTakeStore {
  static const _key = 'sg_voice_takes_v1';

  Future<Directory> _dir() async {
    final docs = await getApplicationDocumentsDirectory();
    final d = Directory('${docs.path}/sounds_good_voice');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  Future<List<VoiceTake>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return [];
    try {
      return (jsonDecode(raw) as List<dynamic>)
          .map((e) => VoiceTake.fromJson(e as Map<String, dynamic>))
          .where((t) => File(t.path).existsSync())
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveIndex(List<VoiceTake> takes) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(takes.map((t) => t.toJson()).toList()));
  }

  /// Write a mono take to a WAV file and add it to the library. Returns the new list.
  Future<List<VoiceTake>> add(List<VoiceTake> current, Float32List samples, int sampleRate, String name) async {
    final dir = await _dir();
    final id = '${DateTime.now().microsecondsSinceEpoch}';
    final path = '${dir.path}/$id.wav';
    await File(path).writeAsBytes(_wavMono16(samples, sampleRate));
    final take = VoiceTake(id: id, name: name, path: path, durationSec: samples.length / sampleRate);
    final list = [...current, take];
    await _saveIndex(list);
    return list;
  }

  Future<List<VoiceTake>> delete(List<VoiceTake> current, VoiceTake take) async {
    try { final f = File(take.path); if (await f.exists()) await f.delete(); } catch (_) {}
    final list = [...current]..removeWhere((t) => t.id == take.id);
    await _saveIndex(list);
    return list;
  }
}

/// Write a mono recording to a WAV file (in the on-device voice folder) and return
/// its path. Used by the Meditation Composer to drop a recorded voice in as a layer.
Future<String> saveVoiceWav(Float32List samples, int sampleRate, [String? id]) async {
  final docs = await getApplicationDocumentsDirectory();
  final dir = Directory('${docs.path}/sounds_good_voice');
  if (!await dir.exists()) await dir.create(recursive: true);
  final name = id ?? '${DateTime.now().microsecondsSinceEpoch}';
  final path = '${dir.path}/$name.wav';
  await File(path).writeAsBytes(_wavMono16(samples, sampleRate));
  return path;
}

Uint8List _wavMono16(Float32List s, int sr) {
  final dataLen = s.length * 2;
  final out = BytesBuilder();
  void u32(int v) => out.add([v & 0xff, (v >> 8) & 0xff, (v >> 16) & 0xff, (v >> 24) & 0xff]);
  void u16(int v) => out.add([v & 0xff, (v >> 8) & 0xff]);
  out.add(ascii.encode('RIFF')); u32(36 + dataLen); out.add(ascii.encode('WAVE'));
  out.add(ascii.encode('fmt ')); u32(16); u16(1); u16(1); u32(sr); u32(sr * 2); u16(2); u16(16);
  out.add(ascii.encode('data')); u32(dataLen);
  final pcm = Uint8List(dataLen);
  final bd = ByteData.view(pcm.buffer);
  for (int i = 0; i < s.length; i++) {
    final v = (s[i].clamp(-1.0, 1.0) * 32767).round();
    bd.setInt16(i * 2, v, Endian.little);
  }
  out.add(pcm);
  return out.toBytes();
}

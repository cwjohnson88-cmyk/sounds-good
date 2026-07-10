import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:file_selector/file_selector.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One karaoke song: an audio track (.mp3/…) plus its optional CD+G graphics
/// (.cdg) and/or timed text lyrics (.lrc), with a per-song saved tuning + EQ.
/// Files are copied into the app's own storage on import so paths never break.
class KaraokeSong {
  KaraokeSong({
    required this.id,
    required this.title,
    required this.audioPath,
    this.cdgPath,
    this.lrcPath,
    this.tuning,
    this.eq,
    this.space,
  });

  final String id;
  String title;
  String audioPath;
  String? cdgPath;
  String? lrcPath;
  int? tuning; // 432 / 440 saved for this song
  List<double>? eq; // 6-band saved for this song
  double? space; // room / headspace amount 0..1 (0 = off) saved for this song

  bool get hasCdg => cdgPath != null;

  Map<String, dynamic> toJson() => {
        'id': id, 'title': title, 'audio': audioPath,
        'cdg': cdgPath, 'lrc': lrcPath, 'tuning': tuning, 'eq': eq, 'space': space,
      };

  factory KaraokeSong.fromJson(Map<String, dynamic> j) => KaraokeSong(
        id: j['id'] as String,
        title: j['title'] as String,
        audioPath: j['audio'] as String,
        cdgPath: j['cdg'] as String?,
        lrcPath: j['lrc'] as String?,
        tuning: j['tuning'] as int?,
        eq: (j['eq'] as List?)?.map((e) => (e as num).toDouble()).toList(),
        space: (j['space'] as num?)?.toDouble(),
      );
}

/// A "set list": an ordered group of songs (by id) with its own OPTIONAL saved
/// tuning / EQ / room. When a set list has custom settings they override each
/// song's own settings while singing through the list — so you can dial one
/// sound for a whole party set.
class KaraokePlaylist {
  KaraokePlaylist({
    required this.id,
    required this.name,
    List<String>? songIds,
    this.tuning,
    this.eq,
    this.space,
  }) : songIds = songIds ?? [];

  final String id;
  String name;
  List<String> songIds;
  int? tuning;
  List<double>? eq;
  double? space;

  bool get hasSettings => tuning != null || eq != null || space != null;

  Map<String, dynamic> toJson() => {
        'id': id, 'name': name, 'songs': songIds,
        'tuning': tuning, 'eq': eq, 'space': space,
      };

  factory KaraokePlaylist.fromJson(Map<String, dynamic> j) => KaraokePlaylist(
        id: j['id'] as String,
        name: j['name'] as String,
        songIds: (j['songs'] as List?)?.map((e) => e as String).toList() ?? [],
        tuning: j['tuning'] as int?,
        eq: (j['eq'] as List?)?.map((e) => (e as num).toDouble()).toList(),
        space: (j['space'] as num?)?.toDouble(),
      );
}

const _audioExts = {'mp3', 'wav', 'flac', 'm4a', 'aac', 'ogg', 'opus'};

/// Persists the karaoke library + owns the on-disk copies under the app docs
/// `karaoke/` folder.
class KaraokeLibraryStore {
  static const _key = 'karaoke_library_v1';
  static const _listKey = 'karaoke_playlists_v1';

  // ---- set lists ----
  Future<List<KaraokePlaylist>> loadPlaylists() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getStringList(_listKey) ?? const [];
    final out = <KaraokePlaylist>[];
    for (final s in raw) {
      try { out.add(KaraokePlaylist.fromJson(jsonDecode(s) as Map<String, dynamic>)); }
      catch (_) {/* skip corrupt */}
    }
    return out;
  }

  Future<void> savePlaylists(List<KaraokePlaylist> lists) async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList(_listKey, [for (final l in lists) jsonEncode(l.toJson())]);
  }

  Future<Directory> _dir() async {
    final d = await getApplicationDocumentsDirectory();
    final k = Directory('${d.path}${Platform.pathSeparator}karaoke');
    if (!await k.exists()) await k.create(recursive: true);
    return k;
  }

  Future<List<KaraokeSong>> load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getStringList(_key) ?? const [];
    final out = <KaraokeSong>[];
    for (final s in raw) {
      try {
        final song = KaraokeSong.fromJson(jsonDecode(s) as Map<String, dynamic>);
        if (await File(song.audioPath).exists()) out.add(song); // drop missing
      } catch (_) {/* skip corrupt */}
    }
    out.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return out;
  }

  Future<void> save(List<KaraokeSong> songs) async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList(_key, [for (final s in songs) jsonEncode(s.toJson())]);
  }

  Future<void> remove(KaraokeSong s, List<KaraokeSong> all) async {
    for (final path in [s.audioPath, s.cdgPath, s.lrcPath]) {
      if (path != null) { try { final f = File(path); if (await f.exists()) await f.delete(); } catch (_) {} }
    }
    all.removeWhere((x) => x.id == s.id);
    await save(all);
  }

  // ---- import ----
  /// Pair files by base name, copy each song's files into app storage, and return
  /// the new songs (deduped by title against [existingTitles]).
  Future<List<KaraokeSong>> _ingest(
      Map<String, Map<String, Uint8List>> byBase, Set<String> existingTitles) async {
    final dir = await _dir();
    final added = <KaraokeSong>[];
    var seq = DateTime.now().millisecondsSinceEpoch;
    for (final entry in byBase.entries) {
      final title = entry.key;
      final files = entry.value; // ext -> bytes
      final audioExt = _audioExts.firstWhere((e) => files.containsKey(e), orElse: () => '');
      if (audioExt.isEmpty) continue; // no playable audio -> skip
      if (existingTitles.contains(title.toLowerCase())) continue; // dedup
      final id = 'k${seq++}';
      Future<String> put(String ext) async {
        final f = File('${dir.path}${Platform.pathSeparator}$id.$ext');
        await f.writeAsBytes(files[ext]!, flush: true);
        return f.path;
      }
      final audioPath = await put(audioExt);
      final cdgPath = files.containsKey('cdg') ? await put('cdg') : null;
      final lrcPath = files.containsKey('lrc') ? await put('lrc') : null;
      added.add(KaraokeSong(id: id, title: title, audioPath: audioPath, cdgPath: cdgPath, lrcPath: lrcPath));
      existingTitles.add(title.toLowerCase());
    }
    return added;
  }

  static String _base(String name) {
    final slash = name.replaceAll('\\', '/');
    final file = slash.substring(slash.lastIndexOf('/') + 1);
    final dot = file.lastIndexOf('.');
    return dot > 0 ? file.substring(0, dot) : file;
  }

  static String _ext(String name) {
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(dot + 1).toLowerCase() : '';
  }

  bool _relevant(String ext) => _audioExts.contains(ext) || ext == 'cdg' || ext == 'lrc';

  Future<List<KaraokeSong>> importFiles(List<XFile> files, Set<String> existingTitles) async {
    final byBase = <String, Map<String, Uint8List>>{};
    for (final f in files) {
      final ext = _ext(f.name);
      if (!_relevant(ext)) continue;
      byBase.putIfAbsent(_base(f.name), () => {})[ext] = await f.readAsBytes();
    }
    return _ingest(byBase, existingTitles);
  }

  Future<List<KaraokeSong>> importZip(XFile zip, Set<String> existingTitles) async {
    final archive = ZipDecoder().decodeBytes(await zip.readAsBytes());
    final byBase = <String, Map<String, Uint8List>>{};
    for (final e in archive) {
      if (!e.isFile) continue;
      final ext = _ext(e.name);
      if (!_relevant(ext)) continue;
      byBase.putIfAbsent(_base(e.name), () => {})[ext] = Uint8List.fromList(e.content as List<int>);
    }
    return _ingest(byBase, existingTitles);
  }

  Future<List<KaraokeSong>> importFolder(String dirPath, Set<String> existingTitles) async {
    final byBase = <String, Map<String, Uint8List>>{};
    final entries = Directory(dirPath).listSync(recursive: true, followLinks: false);
    for (final e in entries) {
      if (e is! File) continue;
      final ext = _ext(e.path);
      if (!_relevant(ext)) continue;
      byBase.putIfAbsent(_base(e.path), () => {})[ext] = await e.readAsBytes();
    }
    return _ingest(byBase, existingTitles);
  }
}

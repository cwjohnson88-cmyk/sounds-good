import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import '../tune/eq_preset.dart';

/// A track in the on-device music library (held by file reference; decoded on play).
/// Tags (title/artist/album/genre/track #) are read once on import; missing tags
/// fall back to the filename so the file is never lost.
class MusicTrack {
  const MusicTrack({required this.id, required this.name, required this.path,
      this.title, this.artist, this.album, this.genre, this.trackNo, this.mediaUri, this.albumId,
      this.artPath, this.albumArtist, this.folder});
  final String id;
  final String name; // filename (fallback)
  final String path; // real file path (desktop / imported); '' for MediaStore tracks
  final String? title, artist, album, genre;
  // Album artist (the credited artist for the whole album). Used to group the
  // Artists view so compilations stay one entry instead of scattering by track.
  final String? albumArtist;
  // Name of the folder the file lives in (Android: MediaStore bucket; desktop:
  // parent dir). The user organizes music by folder, so it's the truth for the
  // Artists grouping — a compilation folder becomes one entry under its own name.
  final String? folder;
  final int? trackNo;
  // Cached cover-art file extracted from the file's tags on import (desktop).
  // Android tracks get art via MediaStore instead, so this stays null there.
  final String? artPath;
  // For Android auto-scanned tracks: the content:// URI. Such files have no
  // directly-playable path, so the player copies them to cache on demand.
  final String? mediaUri;
  final String? albumId; // MediaStore album id, used to fetch cover art
  bool get isMediaStore => mediaUri != null;

  String get displayTitle => (title != null && title!.trim().isNotEmpty) ? title!.trim() : _stripExt(name);
  static String _stripExt(String n) { final i = n.lastIndexOf('.'); return i > 0 ? n.substring(0, i) : n; }

  Map<String, dynamic> toJson() => {
        'id': id, 'name': name, 'path': path,
        if (title != null) 'title': title,
        if (artist != null) 'artist': artist,
        if (album != null) 'album': album,
        if (genre != null) 'genre': genre,
        if (trackNo != null) 'trackNo': trackNo,
        if (mediaUri != null) 'mediaUri': mediaUri,
        if (albumId != null) 'albumId': albumId,
        if (artPath != null) 'artPath': artPath,
        if (albumArtist != null) 'albumArtist': albumArtist,
        if (folder != null) 'folder': folder,
      };
  factory MusicTrack.fromJson(Map<String, dynamic> j) => MusicTrack(
        id: j['id'] as String, name: j['name'] as String, path: j['path'] as String,
        title: j['title'] as String?, artist: j['artist'] as String?,
        album: j['album'] as String?, genre: j['genre'] as String?,
        trackNo: (j['trackNo'] as num?)?.toInt(),
        mediaUri: j['mediaUri'] as String?,
        albumId: j['albumId'] as String?,
        artPath: j['artPath'] as String?,
        albumArtist: j['albumArtist'] as String?,
        folder: j['folder'] as String?,
      );

  MusicTrack copyWith({String? artPath}) => MusicTrack(
        id: id, name: name, path: path, title: title, artist: artist, album: album,
        genre: genre, trackNo: trackNo, mediaUri: mediaUri, albumId: albumId,
        artPath: artPath ?? this.artPath, albumArtist: albumArtist, folder: folder,
      );
}

/// Read tags from an audio file (offline). Falls back to a bare track on any error.
MusicTrack readTrackMetadata(String id, String path, String name) {
  try {
    final m = readMetadata(File(path), getImage: false);
    return MusicTrack(
      id: id, name: name, path: path,
      title: m.title, artist: m.artist, album: m.album,
      genre: m.genres.isNotEmpty ? m.genres.first : null,
      trackNo: m.trackNumber,
    );
  } catch (_) {
    return MusicTrack(id: id, name: name, path: path);
  }
}

/// On-device folder where extracted cover art is cached (one file per album).
Future<Directory> musicArtDir() async {
  final base = await getApplicationSupportDirectory();
  final d = Directory('${base.path}/sg_music_art');
  if (!await d.exists()) await d.create(recursive: true);
  return d;
}

/// Like [readTrackMetadata] but also extracts the embedded cover art (ID3 APIC,
/// FLAC/Vorbis picture, etc.) and caches it as a file — so imported tracks show
/// album art just like the Android (MediaStore) path does. Art is keyed by
/// album+artist so a whole album shares one cached image (cheap, no duplicates).
Future<MusicTrack> readTrackWithArt(String id, String path, String name, Directory artDir) async {
  try {
    final m = readMetadata(File(path), getImage: true);
    final artPath = await _artFromTagsOrFolder(path, m.album, m.artist, m.pictures, artDir);
    return MusicTrack(
      id: id, name: name, path: path,
      title: m.title, artist: m.artist, album: m.album,
      genre: m.genres.isNotEmpty ? m.genres.first : null,
      trackNo: m.trackNumber, artPath: artPath,
    );
  } catch (_) {
    // Even if tag reading fails, a folder cover may still exist next to the file.
    return MusicTrack(id: id, name: name, path: path, artPath: _folderCover(path));
  }
}

/// Resolve art for an already-imported track (used to back-fill art for tracks
/// imported before art support existed). Returns a path or null.
Future<String?> resolveArtForTrack(MusicTrack t, Directory artDir) async {
  if (t.path.isEmpty) return null;
  try {
    final m = readMetadata(File(t.path), getImage: true);
    return await _artFromTagsOrFolder(t.path, m.album ?? t.album, m.artist ?? t.artist, m.pictures, artDir);
  } catch (_) {
    return _folderCover(t.path);
  }
}

/// Prefer the file's embedded cover (cached per album); otherwise look for a
/// cover image sitting next to the track (folder.jpg / cover.jpg / etc.).
Future<String?> _artFromTagsOrFolder(
    String path, String? album, String? artist, List<Picture> pics, Directory artDir) async {
  if (pics.isNotEmpty) {
    final albumKey = '${album ?? ''}|${artist ?? ''}';
    final base = albumKey.trim().isEmpty || albumKey == '|' ? path.hashCode : albumKey.hashCode;
    final f = File('${artDir.path}/art_$base.jpg');
    try {
      if (!await f.exists()) await f.writeAsBytes(pics.first.bytes);
      return f.path;
    } catch (_) {/* fall through to folder cover */}
  }
  return _folderCover(path);
}

/// Look for a cover image file in the same folder as [audioPath]. Checks the
/// usual names first, then falls back to any image in the folder.
String? _folderCover(String audioPath) {
  try {
    final dir = File(audioPath).parent;
    const names = ['cover', 'folder', 'front', 'album', 'albumart', 'art', 'thumb'];
    const exts = ['jpg', 'jpeg', 'png', 'webp'];
    for (final n in names) {
      for (final e in exts) {
        final f = File('${dir.path}${Platform.pathSeparator}$n.$e');
        if (f.existsSync()) return f.path; // Windows FS match is case-insensitive
      }
    }
    for (final ent in dir.listSync(followLinks: false)) {
      if (ent is File) {
        final lower = ent.path.toLowerCase();
        if (exts.any((e) => lower.endsWith('.$e'))) return ent.path;
      }
    }
  } catch (_) {}
  return null;
}

/// Audio file extensions we accept for import/folder scanning.
const Set<String> kAudioExts = {'mp3', 'm4a', 'aac', 'flac', 'wav', 'ogg', 'aiff', 'aif', 'ape'};

/// A user playlist: an ordered list of track ids from the library, plus an
/// optional saved mix (tuning/EQ/space/orbital sound/tone bed) that's applied whenever the
/// playlist is played (normal song play keeps the last-used settings instead).
class MusicPlaylist {
  MusicPlaylist({required this.id, required this.name, required this.trackIds, this.mix});
  final String id;
  String name;
  List<String> trackIds;
  MixPreset? mix;

  Map<String, dynamic> toJson() => {
        'id': id, 'name': name, 'trackIds': trackIds,
        if (mix != null) 'mix': mix!.toJson(),
      };
  factory MusicPlaylist.fromJson(Map<String, dynamic> j) => MusicPlaylist(
        id: j['id'] as String, name: j['name'] as String,
        // Tolerate a missing/!null trackIds rather than throwing: an empty
        // playlist is recoverable, a lost one is not.
        trackIds: (j['trackIds'] as List?)?.whereType<String>().toList() ?? <String>[],
        mix: j['mix'] != null ? MixPreset.fromJson((j['mix'] as Map).cast<String, dynamic>()) : null,
      );
}

class MusicPlaylistStore {
  static const _key = 'sg_music_playlists_v1';

  Future<List<MusicPlaylist>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return [];
    List<dynamic> rows;
    try {
      rows = jsonDecode(raw) as List<dynamic>;
    } catch (_) {
      return [];
    }
    // Per-record, for the same reason as the library above: one bad playlist
    // must not take every other playlist with it.
    final out = <MusicPlaylist>[];
    for (final e in rows) {
      try {
        out.add(MusicPlaylist.fromJson(e as Map<String, dynamic>));
      } catch (_) {/* skip corrupt row */}
    }
    return out;
  }

  Future<void> save(List<MusicPlaylist> playlists) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(playlists.map((p) => p.toJson()).toList()));
  }
}

/// Ids of tracks the user removed from the app. Persisted so a device re-scan
/// (Android MediaStore) doesn't bring them back. App-level only — this never
/// deletes the actual audio file from the device.
class HiddenTracksStore {
  static const _key = 'sg_hidden_tracks_v1';

  Future<Set<String>> load() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_key) ?? const <String>[]).toSet();
  }

  Future<void> save(Set<String> ids) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key, ids.toList());
  }
}

class MusicLibraryStore {
  static const _key = 'sg_music_library_v1';

  Future<List<MusicTrack>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return [];
    List<dynamic> rows;
    try {
      rows = jsonDecode(raw) as List<dynamic>;
    } catch (_) {
      return []; // the whole blob is unreadable — nothing to salvage
    }
    // Decode each record on its own. Wrapping the WHOLE list in one try/catch
    // meant a single malformed row returned [] — and because the page saves the
    // library back after any edit, that empty list then overwrote the real data
    // and the user's library was gone for good. Skip the bad row instead.
    final out = <MusicTrack>[];
    for (final e in rows) {
      try {
        final t = MusicTrack.fromJson(e as Map<String, dynamic>);
        // Drop imported tracks whose files moved; keep MediaStore tracks (no
        // local path — they resolve through the device library on play).
        if (t.isMediaStore || File(t.path).existsSync()) out.add(t);
      } catch (_) {/* skip corrupt row, keep the rest of the library */}
    }
    return out;
  }

  Future<void> save(List<MusicTrack> tracks) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(tracks.map((t) => t.toJson()).toList()));
  }
}

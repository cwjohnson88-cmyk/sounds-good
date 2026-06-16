import 'dart:convert';
import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import '../tune/eq_preset.dart';

/// A track in the on-device music library (held by file reference; decoded on play).
/// Tags (title/artist/album/genre/track #) are read once on import; missing tags
/// fall back to the filename so the file is never lost.
class MusicTrack {
  const MusicTrack({required this.id, required this.name, required this.path,
      this.title, this.artist, this.album, this.genre, this.trackNo, this.mediaUri, this.albumId});
  final String id;
  final String name; // filename (fallback)
  final String path; // real file path (desktop / imported); '' for MediaStore tracks
  final String? title, artist, album, genre;
  final int? trackNo;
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
      };
  factory MusicTrack.fromJson(Map<String, dynamic> j) => MusicTrack(
        id: j['id'] as String, name: j['name'] as String, path: j['path'] as String,
        title: j['title'] as String?, artist: j['artist'] as String?,
        album: j['album'] as String?, genre: j['genre'] as String?,
        trackNo: (j['trackNo'] as num?)?.toInt(),
        mediaUri: j['mediaUri'] as String?,
        albumId: j['albumId'] as String?,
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

/// Audio file extensions we accept for import/folder scanning.
const Set<String> kAudioExts = {'mp3', 'm4a', 'aac', 'flac', 'wav', 'ogg', 'aiff', 'aif', 'ape'};

/// A user playlist: an ordered list of track ids from the library, plus an
/// optional saved mix (tuning/EQ/space/8D/tone bed) that's applied whenever the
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
        trackIds: (j['trackIds'] as List<dynamic>).map((e) => e as String).toList(),
        mix: j['mix'] != null ? MixPreset.fromJson((j['mix'] as Map).cast<String, dynamic>()) : null,
      );
}

class MusicPlaylistStore {
  static const _key = 'sg_music_playlists_v1';

  Future<List<MusicPlaylist>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return [];
    try {
      return (jsonDecode(raw) as List<dynamic>)
          .map((e) => MusicPlaylist.fromJson(e as Map<String, dynamic>)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> save(List<MusicPlaylist> playlists) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(playlists.map((p) => p.toJson()).toList()));
  }
}

class MusicLibraryStore {
  static const _key = 'sg_music_library_v1';

  Future<List<MusicTrack>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return [];
    try {
      return (jsonDecode(raw) as List<dynamic>)
          .map((e) => MusicTrack.fromJson(e as Map<String, dynamic>))
          // Drop imported tracks whose files moved; keep MediaStore tracks (no
          // local path — they resolve through the device library on play).
          .where((t) => t.isMediaStore || File(t.path).existsSync())
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> save(List<MusicTrack> tracks) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(tracks.map((t) => t.toJson()).toList()));
  }
}

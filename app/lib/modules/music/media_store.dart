import 'dart:io' show Platform;
import 'package:flutter/services.dart';
import 'music_library.dart';

/// Bridge to the native MediaStore scanner (Android only). Reads the device's
/// own audio library — internal storage and SD card — so "My Music" can show
/// everything already sorted by album/artist/genre without manual importing.
class MediaStoreService {
  static const _ch = MethodChannel('sounds_good/media');

  static bool get supported => Platform.isAndroid;

  /// Scan the device for music. Returns library tracks (tags from MediaStore).
  static Future<List<MusicTrack>> query() async {
    if (!supported) return const [];
    final raw = await _ch.invokeMethod<List<dynamic>>('queryAudio');
    if (raw == null) return const [];
    final tracks = <MusicTrack>[];
    for (final e in raw) {
      final m = (e as Map).cast<Object?, Object?>();
      final id = m['id'] as String?;
      final uri = m['uri'] as String?;
      if (id == null || uri == null) continue;
      final name = (m['name'] as String?) ?? id;
      tracks.add(MusicTrack(
        id: 'ms_$id',
        name: name,
        path: '',
        mediaUri: uri,
        albumId: m['albumId'] as String?,
        title: _clean(m['title'] as String?),
        artist: _clean(m['artist'] as String?),
        album: _clean(m['album'] as String?),
        albumArtist: _clean(m['albumArtist'] as String?),
        folder: _clean(m['folder'] as String?),
        genre: _clean(m['genre'] as String?),
        trackNo: (m['track'] as num?)?.toInt(),
      ));
    }
    return tracks;
  }

  /// Copy a MediaStore track into the app cache and return a playable path.
  /// [priority] routes the actively-tapped track to a dedicated worker so its
  /// copy isn't queued behind background prefetch/art copies (snappier switches).
  static Future<String?> cachePath(MusicTrack t, {bool priority = false}) async {
    if (!supported || t.mediaUri == null) return t.path;
    return _ch.invokeMethod<String>('cacheUri', {
      'uri': t.mediaUri,
      'id': t.id,
      'name': t.name,
      'priority': priority,
    });
  }

  // ---- cover art (cached by album, resolved on demand) ----
  static final Map<String, String?> _artCache = {}; // key -> path (null = no art)
  static final Set<String> _artPending = {};

  static String _artKey(MusicTrack t) => t.albumId ?? t.id;

  /// True once we've resolved (or failed to resolve) art for this track.
  static bool artResolved(MusicTrack t) => _artCache.containsKey(_artKey(t));

  /// Synchronously read an already-resolved art path (null if none / not ready).
  static String? artPathSync(MusicTrack t) => _artCache[_artKey(t)];

  /// Resolve cover art for a track, caching the result. Returns the file path
  /// or null when the track has no art. Safe to call repeatedly.
  static Future<String?> resolveArt(MusicTrack t) async {
    if (!supported || t.mediaUri == null) return null;
    final key = _artKey(t);
    if (_artCache.containsKey(key)) return _artCache[key];
    if (_artPending.contains(key)) return null; // already in flight
    _artPending.add(key);
    String? path;
    try {
      path = await _ch.invokeMethod<String>('albumArt', {'albumId': t.albumId, 'uri': t.mediaUri});
    } catch (_) {
      path = null;
    }
    _artCache[key] = path;
    _artPending.remove(key);
    return path;
  }

  static String? _clean(String? s) {
    if (s == null) return null;
    final v = s.trim();
    if (v.isEmpty || v == '<unknown>') return null;
    return v;
  }
}

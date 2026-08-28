import 'dart:async';
import 'dart:io';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../widgets/volume_bar.dart';
import '../../widgets/brand_footer.dart';
import '../../widgets/polish.dart';
import 'media_store.dart';
import '../../audio/sg_music_ffi.dart';
import '../../audio/audio_bus.dart';
import '../../audio/media_session.dart';
import '../tune/eq_preset.dart';
import '../../util/num_format.dart';
import '../../entitlements.dart';
import '../../upgrade.dart';
import '../../l10n/l10n.dart';
import 'music_library.dart';

const _accent = Color(0xFF9D7BFF);
const _eqLabels = ['60', '200', '600', '2k', '6k', '12k'];

/// Full binaural-beat range available as a tone bed under the music. The three
/// that map to the original use-cases carry a sublabel so the user knows which
/// to reach for. Carrier/beat match the Playground's curated presets.
class _Bed {
  final String name; final double carrier; final double beat; final String? use;
  const _Bed(this.name, this.carrier, this.beat, [this.use]);
}
const _beds = [
  _Bed('Delta', 110, 2),
  _Bed('Theta', 170, 6, 'Creativity'),
  _Bed('Schumann', 203.915, 7.83),
  _Bed('Alpha', 200, 10, 'Relaxation'),
  _Bed('Beta', 240, 18, 'Workout'),
  _Bed('Gamma', 300, 40),
];

class _Tuning { final int hz; final String label; const _Tuning(this.hz, this.label); }
const _tunings = [_Tuning(432, 'Corrected'), _Tuning(440, 'Standard')];

String _fmt(double s) {
  if (s.isNaN || s < 0) s = 0;
  return '${s ~/ 60}:${(s % 60).floor().toString().padLeft(2, '0')}';
}

/// "My Music" — the single place to import tracks, build playlists, play them,
/// and mix/tune (tuning, EQ, vinyl, space, tone bed). Merges the old Music
/// Library + Tune Your Own Music pages so there is one music experience.
class MusicPage extends StatefulWidget {
  const MusicPage({super.key});
  @override
  State<MusicPage> createState() => _MusicPageState();
}

class _MusicPageState extends State<MusicPage> with WidgetsBindingObserver {
  SgMusicEngine? _engine;
  String? _loadError;
  final _store = MusicLibraryStore();
  final _plStore = MusicPlaylistStore();
  final _hiddenStore = HiddenTracksStore();
  Set<String> _hidden = {}; // track ids removed from the app (persist across scans)
  Timer? _ticker;

  int _view = 4; // 0=Songs 1=Albums 2=Artists 3=Genres 4=Playlists (opens on Playlists)
  String? _groupSel; // drilled-into album/artist/genre (null = show the group list)
  String? _albumSel; // drilled-into album within an artist (Artists -> Albums -> Songs)
  List<MusicTrack> _library = [];
  List<MusicPlaylist> _playlists = [];
  bool _scanning = false; // Android device scan in progress
  final Map<String, String> _cachePaths = {}; // MediaStore track id -> cached file path

  // playback queue (library order, or a playlist's tracks)
  List<MusicTrack> _queue = [];
  int _current = -1; // index into _queue
  bool _playing = false;
  double _duration = 0;
  // Live position is a notifier so the 300ms ticker repaints ONLY the seek bar,
  // not the whole page — keeps buttons snappy and playback glitch-free.
  final ValueNotifier<double> _posN = ValueNotifier(0.0);
  bool _seeking = false;
  bool _shuffle = false;
  int _loop = 0; // 0=off, 1=song, 2=album/queue, 3=EVERYTHING (whole band collection)
  int _preloadedIndex = -1; // queue index currently pre-rendered for gapless advance
  bool _showList = true; // collapse to the now-playing card once a track starts
  int _playGen = 0;      // bumps each play request; an older async play aborts (no restart)
  final _scrollController = ScrollController(); // so browsing a new list jumps to the top

  final _newPlController = TextEditingController();

  // effects / mix
  int _tuning = 440;
  final List<double> _eq = List.filled(6, 0);
  final _mixStore = MixPresetStore();
  List<MixPreset> _mixPresets = [];
  final _eqNameController = TextEditingController();
  bool _bedOn = false;
  int _bedIndex = 3; // Alpha · Relaxation
  double _bedLevel = 0.18;
  bool _spatial = false;
  double _spatialMove = 0.5;
  int _volume = 8;
  bool _mixDirty = false; // a mix control changed; _tick persists it (debounced)
  // The GLOBAL (all-songs/albums) setting. Restored whenever non-playlist content
  // plays; a playlist temporarily overrides it with its own saved setting.
  MixPreset? _globalMix;
  bool _playlistContext = false;     // a playlist's setting is the active override
  bool _applyingPlaylistMix = false; // guard: a playlist/auto apply isn't a user edit to the global

  @override
  void initState() {
    super.initState();
    try { _engine = SgMusicEngine(); } catch (e) { _loadError = '$e'; }
    _globalMix = _currentMix('last'); // baseline all-songs setting until the saved one loads
    // Load the hidden set FIRST so the library load + device scan both exclude
    // tracks the user removed from the app.
    _hiddenStore.load().then((h) {
      _hidden = h;
      _store.load().then((t) {
      if (mounted) setState(() => _library = t.where((x) => !_hidden.contains(x.id)).toList());
      _resolveDesktopArtIfNeeded(); // back-fill cover art for already-imported tracks
      // Reconnect the transport to whatever the (singleton) engine is already
      // playing — e.g. after the Android UI was recreated mid-song.
      _restoreNowPlaying();
      // On Android, if audio access is already granted, refresh the device
      // library quietly so newly added music shows up without a manual tap.
      _autoScanIfGranted();
      });
    });
    _plStore.load().then((p) { if (mounted) setState(() => _playlists = p); });
    _mixStore.load().then((p) { if (mounted) setState(() => _mixPresets = p); });
    // Restore the last-used mix (tuning / EQ / space / tone bed) so the
    // player reopens exactly as the user left it — no need to re-dial it in.
    _mixStore.loadLast().then((m) {
      if (m == null || !mounted) return;
      setState(() {
        _tuning = (m.tuning == 432) ? 432 : 440; // 444 dropped -> falls back to Standard
        for (var i = 0; i < 6 && i < m.eq.length; i++) { _eq[i] = m.eq[i]; }
        _spatial = m.spaceOn; _spatialMove = m.spaceAmt;
        _bedOn = m.bedOn; _bedIndex = m.bedIndex; _bedLevel = m.bedLevel;
        if (m.volume != null) _volume = m.volume!;
      });
      _globalMix = m; // the persisted all-songs setting
      _pushFx(); // apply to the engine (doesn't start playback)
    });
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) => _tick());
    Entitlements.instance.addListener(_onEnt);
    LocaleController.instance.addListener(_onEnt);
    WidgetsBinding.instance.addObserver(this);
    // Lock-screen / notification media controls route transport presses back here.
    MediaNotification.ensureInit();
    MediaNotification.onAction = (a) {
      switch (a) {
        case 'play': _play(); break;
        case 'pause': _pause(); break;
        case 'next': _next(); break;
        case 'prev': _prev(); break;
        case 'stop': _stopReset(); MediaNotification.hide(); break;
      }
    };
    MediaNotification.onSeek = (s) {
      _engine?.seek(s);
      _posN.value = s;
      _syncMedia();
    };
  }

  // Push the current track + playback state to the lock-screen/notification media
  // controls. Called on track change / play / pause / seek (not every tick — the
  // notification's seek bar advances itself from the playback state).
  void _syncMedia() {
    if (!Platform.isAndroid) return;
    if (_current < 0 || _current >= _queue.length) return;
    final t = _queue[_current];
    MediaNotification.update(
      title: t.displayTitle,
      artist: t.artist ?? '',
      album: t.album ?? '',
      durationSec: _duration,
      positionSec: _posN.value,
      playing: _playing,
      artPath: _currentArtPath(),
    );
  }

  // Cover-art file for the now-playing track (for the notification thumbnail).
  // MediaStore tracks resolve art lazily, then refresh the notification.
  String? _currentArtPath() {
    if (_current < 0 || _current >= _queue.length) return null;
    final t = _queue[_current];
    if (t.artPath != null) return t.artPath;
    if (t.isMediaStore) {
      if (MediaStoreService.artResolved(t)) return MediaStoreService.artPathSync(t);
      MediaStoreService.resolveArt(t).then((_) { if (mounted) _syncMedia(); });
    }
    return null;
  }

  Future<void> _autoScanIfGranted() async {
    if (!MediaStoreService.supported) return;
    if (await Permission.audio.isGranted || await Permission.storage.isGranted) {
      await _scanDevice(silent: true);
    }
  }

  // ---- now-playing persistence (survives a UI/activity restart) ----
  static const _kQueueIds = 'music_queue_ids_v1';
  static const _kCurrent = 'music_current_v1';

  void _saveNowPlaying() {
    SharedPreferences.getInstance().then((p) {
      p.setStringList(_kQueueIds, [for (final t in _queue) t.id]);
      p.setInt(_kCurrent, _current);
    });
  }

  // Reattach the transport UI to the singleton engine's current playback.
  Future<void> _restoreNowPlaying() async {
    final e = _engine;
    if (e == null || _current >= 0) return; // already attached this session
    final p = await SharedPreferences.getInstance();
    final ids = p.getStringList(_kQueueIds);
    var cur = p.getInt(_kCurrent) ?? -1;
    if (ids == null || ids.isEmpty || cur < 0 || cur >= ids.length) return;
    final byId = {for (final t in _library) t.id: t};
    // Re-derive the index BY ID: ids missing from the library get filtered out
    // here, so the saved positional index can point at the wrong song.
    final curId = (cur >= 0 && cur < ids.length) ? ids[cur] : null;
    final q = [for (final id in ids) if (byId[id] != null) byId[id]!];
    if (q.isEmpty) return;
    final remapped = curId == null ? -1 : q.indexWhere((t) => t.id == curId);
    cur = remapped >= 0 ? remapped : (cur < q.length ? cur : 0);
    final playing = e.isPlaying; // true only if audio survived in the background
    final dur = e.duration;
    if (dur <= 0) return; // nothing actually loaded in the engine
    if (!mounted) return;
    _posN.value = e.position;
    setState(() {
      _queue = q;
      _current = cur;
      _duration = dur;
      _playing = playing;
      _showList = !playing; // come back to the now-playing card if it's playing
    });
    if (playing) AudioBus.instance.claim(_busStop); // own the bus again
    _syncMedia(); // reflect the reconnected track on the lock-screen controls
  }

  void _onEnt() { if (mounted) setState(() {}); }

  // Reopening the app while music plays always returns to the cover art +
  // controls — any list or artist drill the page was left on is dropped.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _playing && mounted) {
      setState(() { _groupSel = null; _albumSel = null; _showList = false; });
    }
  }

  @override
  void didHaveMemoryPressure() {
    // The OS is low on RAM and about to start killing apps. Give back what we
    // safely can BEFORE it force-kills us: the gapless preload holds a fully
    // decoded next track (~87 MB per channel), which is pure convenience — drop
    // it, and also trim the album-art image cache. The current track keeps
    // playing untouched; the preload simply re-arms later, or the next track
    // loads normally with a tiny gap. This is the cheap insurance against the
    // java.lang.OutOfMemoryError seen in ApplicationExitInfo during long
    // background sessions on budget phones.
    _engine?.clearPreload();
    _preloadedIndex = -1;
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // Static callbacks hold this State alive; clear them so a notification
    // button can't drive a defunct page.
    MediaNotification.onAction = null;
    MediaNotification.onSeek = null;
    _posN.dispose();
    Entitlements.instance.removeListener(_onEnt);
    LocaleController.instance.removeListener(_onEnt);
    _ticker?.cancel();
    _artBatch?.cancel();
    _scrollController.dispose();
    _newPlController.dispose();
    _eqNameController.dispose();
    // NOTE: deliberately do NOT dispose/stop the engine here. It is a
    // process-wide singleton; leaving it running is what lets a song keep
    // playing in the background after the UI is torn down, and lets a relaunched
    // UI reconnect to it (see _restoreNowPlaying).
    super.dispose();
  }

  // Mark the GLOBAL (all-songs) setting changed; _tick persists it (debounced).
  // Only general-context edits update the global — playlist applies/previews are
  // guarded so they never redefine your all-songs setting.
  void _markMixDirty() {
    if (_applyingPlaylistMix || _playlistContext) return;
    _mixDirty = true;
  }

  void _tick() {
    // Persist the last-used mix even while paused (runs before the play guard).
    if (_mixDirty) { _mixDirty = false; _globalMix = _currentMix('last'); _mixStore.saveLast(_globalMix!); }
    final e = _engine;
    if (e == null || !_playing || _seeking) return;
    // The engine may have GAPLESSLY advanced into the preloaded next track —
    // catch up the UI (no decode delay; audio is already playing the next song).
    if (e.takeAdvanced() && _preloadedIndex >= 0 && _preloadedIndex < _queue.length) {
      _current = _preloadedIndex;
      _posN.value = 0;
      setState(() { _duration = e.duration; _playing = true; });
      _saveNowPlaying();
      _syncMedia(); // new track auto-started — update the lock-screen controls
      _preloadUpcoming();
      return;
    }
    final pos = e.position;
    final dur = e.duration;
    if (dur != _duration) { _duration = dur; _syncMedia(); } // duration now known -> refresh seek bar
    // End of track reached without a gapless preload swap — advance ourselves so
    // playback ALWAYS continues (this is the fallback when the next track wasn't
    // pre-rendered in time).
    if (_duration > 0.5 && pos > 1.0 && pos >= _duration - 0.25) {
      if (_loop == 1) { e.seek(0); _posN.value = 0; return; }   // loop this song
      final next = _current < _queue.length - 1
          ? _current + 1
          : (_loop >= 2 ? 0 : -1);                              // album/collection loop wraps; off stops
      if (next >= 0) { _playIndex(next); } else { _stop(); }
      return;
    }
    // Pre-render the NEXT track a little into the current one (not at the very
    // start) so its render doesn't compete with this track's own start.
    // Don't start the next track's (heavy, FFT) 432 render while the CURRENT
    // track is still progressively rendering — two renders competing starve the
    // playing one, which then hits the engine's silence-wait and sounds like the
    // song skipped ahead. This retries every tick, so the preload starts the
    // moment the current render finishes.
    if (_preloadedIndex < 0 && _duration > 0 && pos > _duration * 0.25 && pos > 5 &&
        !(e.isRendering)) {
      _preloadUpcoming();
    }
    _posN.value = pos; // repaints only the seek bar (ValueListenableBuilder)
  }

  // The track that should play next (for gapless preload). -1 = none.
  int _upcoming() {
    if (_queue.isEmpty || _current < 0) return -1;
    if (_loop == 1) return -1;                          // loop song: replay, no preload
    if (_current < _queue.length - 1) return _current + 1;
    return _loop >= 2 ? 0 : -1;                          // album/collection loop wraps; off stops
  }

  // Pre-render the upcoming track (decode + 432 etc.) so it swaps in instantly.
  Future<void> _preloadUpcoming() async {
    final e = _engine;
    if (e == null) return;
    final idx = _upcoming();
    if (idx < 0) { e.clearPreload(); _preloadedIndex = -1; return; }
    if (idx == _preloadedIndex) return; // already preloading/preloaded this one
    _preloadedIndex = idx;
    final t = _queue[idx];
    String? path = t.path;
    if (t.isMediaStore) {
      path = _cachePaths[t.id] ?? await MediaStoreService.cachePath(t);
      if (path == null || _preloadedIndex != idx) return;
      _cachePaths[t.id] = path;
    }
    if (path.isNotEmpty) e.preloadNext(path);
  }

  void _pushFx() {
    final e = _engine;
    if (e == null) return;
    e..tuning = _tuning.toDouble()..spatial = _spatial..spatialMovement = _spatialMove..volumeLevel = volumeForEngine(_volume);
    for (var i = 0; i < 6; i++) { e.setEqBand(i, _eq[i]); }
    e.setToneBed(_bedOn, _beds[_bedIndex].carrier, _beds[_bedIndex].beat, _bedLevel);
    e.setEightD(false, 0); // orbital sound removed — keep the engine effect off
  }

  void _playQueue(List<MusicTrack> queue, int index, {MixPreset? mix}) {
    _shuffle = false;
    _queue = queue;
    // A playlist applies its OWN saved setting; non-playlist songs/albums revert
    // to the global (all-songs) setting. Guarded so neither apply is mistaken for
    // a user edit to the global.
    if (mix != null) {
      _playlistContext = true;
      _applyingPlaylistMix = true; _applyMixPreset(mix, 'pl'); _applyingPlaylistMix = false;
    } else {
      _playlistContext = false;
      if (_globalMix != null) { _applyingPlaylistMix = true; _applyMixPreset(_globalMix!, 'global'); _applyingPlaylistMix = false; }
    }
    _playIndex(index);
    // "Loop: everything" is a property of the MODE, not of one press of the loop
    // button. Setting a new queue (tapping a song in another album) used to
    // leave the mode lit while the queue was just that album, so it silently
    // behaved as "Loop: album". Re-expand so the mode keeps its meaning.
    if (_loop == 3) _expandQueueToCollection();
  }

  // Discrete transport (in addition to the per-row tap-to-toggle).
  // THE single resume path. _togglePlay delegates here so the two can never
  // drift apart again (they already had: only one of them handled a stolen
  // engine, and neither handled a finished queue).
  void _play() {
    final e = _engine;
    if (e == null || _playing) return;
    if (_current < 0) { _playAll(); return; }
    // Another module took the shared player — reload our track rather than
    // playing theirs. _playIndex claims the bus itself.
    if (_lostEngine) { _lostEngine = false; _playIndex(_current); return; }
    // The queue ran to the end: the engine is parked AT the end of the last
    // track, so play() would resume there, immediately re-trigger end-of-track
    // and stop again — Play looked like a dead button. Rewind first.
    if (_duration > 0.5 && e.position >= _duration - 0.25) {
      e.seek(0);
      _posN.value = 0;
    }
    AudioBus.instance.claim(_busStop);
    e.play();
    setState(() => _playing = true);
    _syncMedia();
  }

  void _pause() {
    ++_playGen; // cancel any in-flight play so it can't resume after this
    if (_engine == null || !_playing) return;
    _engine!.pause();
    AudioBus.instance.release(_busStop);
    setState(() => _playing = false);
    _syncMedia();
  }

  void _stopReset() {
    ++_playGen; // cancel any in-flight play so it can't resume after this
    final e = _engine;
    if (e == null) return;
    e.pause();
    e.seek(0);
    AudioBus.instance.release(_busStop);
    _posN.value = 0;
    setState(() => _playing = false);
    _syncMedia();
  }

  void _playAll() { if (_library.isNotEmpty) _playQueue(List.of(_library), 0); }

  void _shufflePlay() {
    if (_library.isEmpty) return;
    final q = List.of(_library)..shuffle();
    _playQueue(q, 0);
    setState(() => _shuffle = true);
  }

  void _shufflePlaylist(MusicPlaylist pl) {
    final tracks = _tracksOf(pl);
    if (tracks.isEmpty) return;
    final q = List.of(tracks)..shuffle();
    _playQueue(q, 0, mix: pl.mix);
    setState(() => _shuffle = true);
  }

  // Snapshot the current effects page into a MixPreset.
  MixPreset _currentMix(String name) => MixPreset(
        name: name, tuning: _tuning, eq: List<double>.of(_eq),
        spaceOn: _spatial, spaceAmt: _spatialMove,
        bedOn: _bedOn, bedIndex: _bedIndex, bedLevel: _bedLevel,
        eightDOn: false, eightDRate: 0, // orbital sound removed
        volume: _volume,
      );

  void _assignPlaylistMix(MusicPlaylist pl, MixPreset? m) {
    setState(() => pl.mix = m);
    _plStore.save(_playlists);
  }

  // Choose which saved mix (frequency/EQ settings) a playlist always plays with.
  void _setPlaylistMix(MusicPlaylist pl) {
    showModalBottomSheet(context: context, showDragHandle: true, isScrollControlled: true,
      builder: (_) => SafeArea(top: false, child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(tr('Playlist settings'), style: const TextStyle(fontWeight: FontWeight.bold))),
          ListTile(leading: const Icon(Icons.tune, color: _accent), title: Text(tr('Use current settings')),
              subtitle: Text(tr('Save the tuning & effects you have dialed in now.')),
              onTap: () { Navigator.pop(context); _assignPlaylistMix(pl, _currentMix(tr('Custom'))); }),
          for (final m in _mixPresets)
            ListTile(leading: const Icon(Icons.bookmark_outline), title: Text(m.name),
                onTap: () { Navigator.pop(context); _assignPlaylistMix(pl, m); }),
          if (pl.mix != null)
            ListTile(leading: const Icon(Icons.clear), title: Text(tr('Remove setting (use last-used)')),
                onTap: () { Navigator.pop(context); _assignPlaylistMix(pl, null); }),
        ]),
      )));
  }

  late final VoidCallback _busStop = _stopForBus;
  // True once another module (Karaoke, Sleep, a tone page) has taken the SHARED
  // sg_music player. The engine then holds their audio, or nothing at all, so a
  // later Play must RELOAD our track rather than call play() on whatever is
  // loaded — otherwise the karaoke backing track comes out while the cover art,
  // title and seek bar all still show the music track.
  bool _lostEngine = false;

  void _stopForBus() {
    _lostEngine = true;
    _engine?.pause();
    if (mounted) setState(() => _playing = false);
    _syncMedia();
  }

  Future<void> _playIndex(int i) async {
    final e = _engine;
    if (e == null || i < 0 || i >= _queue.length) return;
    final gen = ++_playGen; // newest request wins
    final t = _queue[i];
    // Stop the current track THE INSTANT the button is pressed (even before the
    // next file is ready), and update the now-playing info immediately.
    e.silenceNow();
    _posN.value = 0;
    setState(() { _current = i; _showList = false; _playing = true; _duration = 0; });
    MediaNotification.ensurePermission(); // first play prompts for notifications (Android 13+)
    _syncMedia(); // show title/artist/art now; _tick fills in the duration once loaded
    // Auto-scanned (Android MediaStore) tracks have no direct path — copy the
    // file into the app cache once, then play that. Imported/desktop tracks
    // already have a real path. The copy runs off the UI thread.
    String? path = t.path;
    if (t.isMediaStore) {
      // Priority copy: the user is waiting on THIS track, so it jumps ahead of
      // any background prefetch/art copies.
      path = _cachePaths[t.id] ?? await MediaStoreService.cachePath(t, priority: true);
      // A newer tap superseded this one while we were copying — abort so we don't
      // clobber the new track and "start over".
      if (gen != _playGen) return;
      if (path == null || !mounted) {
        // Copy failed: don't leave the UI + notification stuck showing a track
        // as "playing" while the engine is silent.
        if (mounted && gen == _playGen) {
          setState(() => _playing = false);
          _syncMedia();
          ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(tr("Couldn't read that file."))));
        }
        return;
      }
      _cachePaths[t.id] = path;
    }
    if (path.isEmpty || gen != _playGen) {
      if (path.isEmpty && mounted && gen == _playGen) {
        setState(() => _playing = false);
        _syncMedia();
      }
      return;
    }
    _pushFx();
    AudioBus.instance.claim(_busStop); // stop any other page that's playing
    // Decode happens on a native thread; the previous track keeps playing until
    // the new one is ready, so there's no freeze and no silent gap. _tick picks
    // up the real duration once it's loaded.
    _lostEngine = false; // we own the shared player again, holding OUR track
    e.loadAndPlayAsync(path);
    _saveNowPlaying();
    _prefetchNeighbors(i); // pre-cache next AND previous so skip both ways is instant
    // Drop the NATIVE preload too, not just our index. It still holds a fully
    // rendered buffer from the previous queue's next track, so if this track
    // reaches its end before the preload re-arms, the engine gaplessly swaps in
    // a song from the OLD queue while the card, art and notification all still
    // show this one. (_expandQueueToCollection already did both; this path only
    // reset the index.)
    e.clearPreload();
    _preloadedIndex = -1;  // _tick pre-renders the next track partway through this one
  }

  // Copy the neighbouring tracks to cache in the background so skipping forward
  // or back doesn't wait on a file copy.
  void _prefetchNeighbors(int i) {
    if (i + 1 < _queue.length) _prefetchTrack(_queue[i + 1]);
    if (i - 1 >= 0) _prefetchTrack(_queue[i - 1]);
  }

  void _prefetchTrack(MusicTrack t) {
    if (!t.isMediaStore || _cachePaths.containsKey(t.id)) return;
    MediaStoreService.cachePath(t).then((p) { if (p != null) _cachePaths[t.id] = p; });
  }

  // When a list/album is opened, cache its first few tracks in the background so
  // tapping one (or Play all) is near-instant instead of cold-loading.
  void _prefetchList(List<MusicTrack> ts, [int n = 4]) {
    for (var i = 0; i < n && i < ts.length; i++) { _prefetchTrack(ts[i]); }
  }

  void _togglePlay() {
    final e = _engine;
    if (e == null) return;
    // Delegate rather than inline the pause: _pause() does the identical engine
    // pause + bus release + setState + _syncMedia AND bumps _playGen. This was
    // the ONE stop path in the file that skipped the generation bump, so an
    // in-flight _playIndex parked on the MediaStore file copy passed its
    // `gen != _playGen` guard and started the track it had been told to abandon
    // — engine playing while Dart's _playing stayed false, which freezes the
    // seek bar, disables Pause and stops the queue ever advancing.
    if (_playing) { _pause(); return; }
    _play(); // single resume path: stolen-engine and end-of-queue handling live there
  }

  // Manual skip-forward: wraps past the last track back to the first. Uses the
  // gapless preload if it's already rendered (instant), else loads normally.
  void _next() {
    final e = _engine;
    if (e == null || _queue.isEmpty) return;
    final target = (_current + 1) % _queue.length;
    if (target == _preloadedIndex && e.advancePreloaded()) {
      ++_playGen; // cancel any in-flight _playIndex
      _posN.value = 0;
      setState(() { _current = target; _playing = true; _showList = false; _duration = e.duration; });
      AudioBus.instance.claim(_busStop);
      _saveNowPlaying();
      _syncMedia();
      _preloadedIndex = -1;
      _preloadUpcoming();
      return;
    }
    _playIndex(target);
  }

  void _prev() {
    final e = _engine;
    if (e == null) return;
    if (_posN.value > 3) { e.seek(0); _posN.value = 0; _syncMedia(); }
    else if (_current > 0) { _playIndex(_current - 1); }
    else if (_queue.isNotEmpty) { _playIndex(_queue.length - 1); } // wrap to last
  }
  void _stop() {
    ++_playGen; // cancel any in-flight play so it can't resume after this
    _engine?.pause();
    AudioBus.instance.release(_busStop);
    _posN.value = _duration;
    setState(() => _playing = false);
    _syncMedia();
  }

  bool _isCurrent(MusicTrack t) => _current >= 0 && _current < _queue.length && _queue[_current].id == t.id;

  // ---- library ----
  Future<void> _import() async {
    final files = await openFiles(acceptedTypeGroups: [
      XTypeGroup(label: 'Audio', extensions: kAudioExts.toList()),
    ]);
    if (files.isEmpty) return;
    await _addPaths([for (final f in files) (f.path, f.name)]);
  }

  // Pick a folder and pull in every audio file inside it (recursively) — drop a
  // whole album/library in at once. Tags decide album/artist/genre grouping.
  Future<void> _importFolder() async {
    String? dir;
    try {
      dir = await getDirectoryPath();
    } catch (_) {
      // Some platforms (e.g. Android) don't support a folder picker — tell the
      // user to use file import instead of failing silently.
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr('Folder import is not available here — use Import files instead.'))));
      }
      return;
    }
    if (dir == null) return;

    // Walk the tree ourselves with a stack so one unreadable subfolder (e.g. a
    // OneDrive online-only placeholder, or a permission-restricted dir) is
    // skipped instead of aborting the whole scan — the bug behind "no audio
    // files found" when listSync(recursive:true) threw partway through.
    final found = <(String, String)>[];
    final stack = <Directory>[Directory(dir)];
    var scanned = 0;
    while (stack.isNotEmpty && scanned < 50000) {
      final d = stack.removeLast();
      List<FileSystemEntity> entries;
      try {
        entries = d.listSync(followLinks: false);
      } catch (_) {
        continue; // skip this folder, keep going
      }
      for (final e in entries) {
        scanned++;
        if (e is Directory) {
          stack.add(e);
        } else if (e is File) {
          final name = e.path.split(Platform.pathSeparator).last;
          final dot = name.lastIndexOf('.');
          final ext = dot >= 0 ? name.substring(dot + 1).toLowerCase() : '';
          if (kAudioExts.contains(ext)) found.add((e.path, name));
        }
      }
    }
    if (found.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr('No audio files found in that folder.'))));
      }
      return;
    }
    await _addPaths(found);
  }

  // Shared add path: skips files already in the library, reads tags for the rest.
  Future<void> _addPaths(List<(String, String)> items) async {
    final have = {for (final t in _library) t.path};
    final added = <MusicTrack>[];
    final artDir = await musicArtDir(); // cache extracted cover art here
    var i = 0;
    for (final (path, name) in items) {
      if (have.contains(path)) continue;
      final id = '${DateTime.now().microsecondsSinceEpoch}_${i++}_${name.hashCode}';
      added.add(await readTrackWithArt(id, path, name, artDir)); // tags + embedded cover art
    }
    if (added.isEmpty) return;
    if (!mounted) return;
    setState(() => _library = [..._library, ...added]);
    await _store.save(_library);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${added.length} ${tr(added.length == 1 ? 'track added' : 'tracks added')}')));
    }
  }

  // Desktop only: fill in cover art for tracks that don't have it yet (e.g.
  // imported before art support, or where art lives in a folder.jpg). Runs once
  // in the background after load; updates + persists the library when art is found.
  Future<void> _resolveDesktopArtIfNeeded() async {
    if (MediaStoreService.supported) return; // Android uses MediaStore art
    final pending = _library.where((t) => t.artPath == null && t.path.isNotEmpty).toList();
    if (pending.isEmpty) return;
    final artDir = await musicArtDir();
    final resolved = <String, String>{}; // track id -> art path
    for (final t in pending) {
      final ap = await resolveArtForTrack(t, artDir);
      if (ap != null) resolved[t.id] = ap;
    }
    if (resolved.isEmpty || !mounted) return;
    setState(() => _library = [
          for (final t in _library) resolved.containsKey(t.id) ? t.copyWith(artPath: resolved[t.id]) : t,
        ]);
    await _store.save(_library);
  }

  // Long-press (phone) / right-click (desktop) actions for a track.
  void _trackActions(MusicTrack t) {
    final artist = t.artist?.trim();
    showModalBottomSheet(context: context, showDragHandle: true, builder: (_) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          title: Text(t.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: (artist != null && artist.isNotEmpty)
              ? Text(artist, maxLines: 1, overflow: TextOverflow.ellipsis) : null,
        ),
        const Divider(height: 1),
        ListTile(leading: const Icon(Icons.playlist_add), title: Text(tr('Add to playlist')),
            onTap: () { Navigator.pop(context); _addTrackMenu(t); }),
        ListTile(
          leading: const Icon(Icons.delete_outline, color: Colors.redAccent),
          title: Text(tr('Remove from app'), style: const TextStyle(color: Colors.redAccent)),
          subtitle: Text(tr("Hides it from songs, albums and artists. Won't delete the file from your device.")),
          onTap: () { Navigator.pop(context); _removeTrackFromApp(t); },
        ),
      ]),
    ));
  }

  // Remove a track from the app's library entirely (songs/albums/artists/genres
  // and, by extension, playlists). Persisted via the hidden set so a device
  // re-scan won't bring it back. Does NOT delete the file from the device.
  Future<void> _removeTrackFromApp(MusicTrack t) async {
    setState(() => _library = [..._library]..removeWhere((x) => x.id == t.id));
    if (t.isMediaStore) { _hidden.add(t.id); await _hiddenStore.save(_hidden); }
    await _store.save(_library);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('${tr('Removed from app')}: ${t.displayTitle}'),
      action: SnackBarAction(label: tr('Undo'), onPressed: () => _restoreHiddenTrack(t)),
    ));
  }

  Future<void> _restoreHiddenTrack(MusicTrack t) async {
    if (t.isMediaStore) { _hidden.remove(t.id); await _hiddenStore.save(_hidden); }
    if (!mounted) return;
    setState(() { if (!_library.any((x) => x.id == t.id)) _library = [..._library, t]; });
    await _store.save(_library);
  }

  // ---- Android: auto-scan the device's music library (MediaStore) ----
  Future<bool> _ensureAudioPermission() async {
    if (!Platform.isAndroid) return true;
    var st = await Permission.audio.request();      // Android 13+
    if (st.isGranted) return true;
    st = await Permission.storage.request();         // Android 12 and below
    return st.isGranted;
  }

  Future<void> _scanDevice({bool silent = false}) async {
    if (!MediaStoreService.supported || _scanning) return;
    if (!silent) {
      final ok = await _ensureAudioPermission();
      if (!ok) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(tr('Allow audio access to scan your music.'))));
        }
        return;
      }
    }
    if (mounted) setState(() => _scanning = true);
    try {
      // Exclude tracks the user removed from the app (so they don't reappear).
      final found = (await MediaStoreService.query()).where((t) => !_hidden.contains(t.id)).toList();
      // Keep anything the user imported by hand; replace the scanned set.
      final imported = _library.where((t) => !t.isMediaStore).toList();
      if (!mounted) return;
      setState(() => _library = [...imported, ...found]);
      await _store.save(_library);
      if (!silent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('${found.length} ${tr(found.length == 1 ? 'track found' : 'tracks found')}')));
      }
    } catch (_) {
      if (!silent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr('Could not scan the device library.'))));
      }
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  // ---- playlists ----
  List<MusicTrack> _tracksOf(MusicPlaylist pl) {
    final byId = {for (final t in _library) t.id: t};
    return [for (final id in pl.trackIds) if (byId[id] != null) byId[id]!];
  }

  Future<void> _createPlaylist(String name) async {
    if (name.trim().isEmpty) return;
    setState(() => _playlists = [..._playlists,
        MusicPlaylist(id: '${DateTime.now().microsecondsSinceEpoch}', name: name.trim(), trackIds: [])]);
    _newPlController.clear();
    await _plStore.save(_playlists);
  }

  Future<void> _addToPlaylist(MusicPlaylist pl, MusicTrack t) async {
    if (!pl.trackIds.contains(t.id)) {
      pl.trackIds.add(t.id);
      await _plStore.save(_playlists);
      if (!mounted) return;
      setState(() {});
    }
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${tr('Added to')} ${pl.name}')));
  }

  Future<void> _removeFromPlaylist(MusicPlaylist pl, String trackId) async {
    pl.trackIds.remove(trackId);
    await _plStore.save(_playlists);
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _deletePlaylist(MusicPlaylist pl) async {
    setState(() => _playlists = [..._playlists]..removeWhere((p) => p.id == pl.id));
    await _plStore.save(_playlists);
  }

  void _addTrackMenu(MusicTrack t) {
    showModalBottomSheet(context: context, showDragHandle: true, builder: (_) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(title: Text(tr('Add to playlist'))),
        if (_playlists.isEmpty) Padding(padding: const EdgeInsets.all(16),
            child: Text(tr('No playlists yet — create one in the Playlists tab.'))),
        for (final pl in _playlists)
          ListTile(leading: const Icon(Icons.queue_music), title: Text(pl.name),
              onTap: () { Navigator.pop(context); _addToPlaylist(pl, t); }),
      ]),
    ));
  }

  // Add a whole group (album/artist/genre) to a chosen playlist at once.
  void _addTracksToPlaylist(List<MusicTrack> tracks) {
    showModalBottomSheet(context: context, showDragHandle: true, builder: (_) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(title: Text('${tr('Add all to playlist')} (${tracks.length})')),
        if (_playlists.isEmpty) Padding(padding: const EdgeInsets.all(16),
            child: Text(tr('No playlists yet — create one in the Playlists tab.'))),
        for (final pl in _playlists)
          ListTile(leading: const Icon(Icons.queue_music), title: Text(pl.name),
              onTap: () async {
                Navigator.pop(context);
                for (final t in tracks) { if (!pl.trackIds.contains(t.id)) { pl.trackIds.add(t.id); } }
                await _plStore.save(_playlists);
                if (!mounted) return;
                setState(() {});
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('${tracks.length} ${tr('added to')} ${pl.name}')));
                }
              }),
      ]),
    ));
  }

  // Loop-everything support: swap the queue for the current band's complete
  // collection (all albums, album/track order) keeping the playing track. If
  // the track has no artist grouping, the whole library becomes the queue.
  void _expandQueueToCollection() {
    if (_current < 0 || _current >= _queue.length) return;
    final cur = _queue[_current];
    final key = _artistGroupKey(cur);
    var col = [for (final t in _library) if (_artistGroupKey(t) == key) t];
    if (col.length <= 1) col = List.of(_library);
    if (col.isEmpty) return;
    col.sort((a, b) {
      final al = _albumKey(a).compareTo(_albumKey(b));
      if (al != 0) return al;
      return (a.trackNo ?? 1 << 20).compareTo(b.trackNo ?? 1 << 20);
    });
    final idx = col.indexWhere((t) => t.id == cur.id);
    if (idx < 0) return;
    _queue = col;
    _current = idx;
    // The preloaded index refers to the OLD queue — drop it, or the engine can
    // gaplessly advance into a track that isn't _queue[next].
    _preloadedIndex = -1;
    _engine?.clearPreload();
    _saveNowPlaying();
  }

  // Jump the browse list back to the top (e.g. after opening a new album).
  // Done twice — once after the rebuild and once more after album art settles —
  // so the page reliably lands at the top instead of mid-list.
  void _scrollTop() {
    void jump() { if (_scrollController.hasClients) _scrollController.jumpTo(0); }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      jump();
      WidgetsBinding.instance.addPostFrameCallback((_) => jump());
    });
  }

  // True when the current EQ curve equals a preset's — used to highlight the
  // matching built-in EQ chip even when the curve came from a saved mix.
  bool _eqMatches(List<double> g) {
    for (var i = 0; i < 6; i++) { if (_eq[i].round() != g[i].round()) return false; }
    return true;
  }

  // True when a saved setting (MixPreset) equals the settings currently dialed in.
  // Drives the "Saved settings" chip highlight by CONTENT, so the active setting
  // lights up however it was applied (tapped, opened from a playlist, restored on
  // launch) — visual confirmation of which saved setting is on.
  bool _mixMatchesCurrent(MixPreset m) {
    if (m.tuning != _tuning) return false;
    for (var i = 0; i < 6; i++) { if (m.eq[i].round() != _eq[i].round()) return false; }
    if (m.spaceOn != _spatial) return false;
    if (m.spaceOn && (m.spaceAmt - _spatialMove).abs() > 0.01) return false;
    if (m.bedOn != _bedOn) return false;
    if (m.bedOn && m.bedIndex != _bedIndex) return false;
    if (m.bedOn && (m.bedLevel - _bedLevel).abs() > 0.005) return false;
    if (m.volume != null && m.volume != _volume) return false;
    return true;
  }

  // ---- EQ presets (quick built-in curves) ----
  void _applyEqPreset(List<double> gains, String key) {
    for (var i = 0; i < 6 && i < gains.length; i++) { _eq[i] = gains[i]; _engine?.setEqBand(i, gains[i]); }
    setState(() {}); // refresh chip highlights (built-in EQ + any matching saved setting)
    _markMixDirty();
  }

  // ---- saved MIX presets (whole effects page: tuning + EQ + space + bed) ----
  Future<void> _saveMixPreset() async {
    final name = _eqNameController.text.trim();
    if (name.isEmpty) return;
    final preset = _currentMix(name); // captures tuning/EQ/space/bed + volume
    setState(() {
      _mixPresets = [..._mixPresets, preset];
      _eqNameController.clear();
    });
    await _mixStore.save(_mixPresets); // new preset matches current settings -> auto-highlights
  }

  void _applyMixPreset(MixPreset p, String key) {
    setState(() {
      _tuning = (p.tuning == 432) ? 432 : 440; // 444 dropped -> falls back to Standard
      for (var i = 0; i < 6 && i < p.eq.length; i++) { _eq[i] = p.eq[i]; }
      _spatial = p.spaceOn; _spatialMove = p.spaceAmt;
      _bedOn = p.bedOn; _bedIndex = p.bedIndex; _bedLevel = p.bedLevel;
      if (p.volume != null) _volume = p.volume!; // restore saved volume (older presets: leave as-is)
    });
    _pushFx(); // push tuning/eq/space/bed + volume to the engine in one go
    _markMixDirty();
    _preloadedIndex = -1; _preloadUpcoming(); // tuning may have changed -> refresh gapless preload
  }

  // The creator's recommended starting point, applied in one tap: 432 Hz tuning,
  // the Rock EQ (a rich all-rounder, better than flat), Space opened to ~90%, and
  // volume 6. From here the user can tweak anything (e.g. switch genre EQ).
  void _applyCreatorSettings() {
    final rock = kBuiltInEqPresets
        .firstWhere((p) => p.name == 'Rock', orElse: () => kBuiltInEqPresets.first).gains;
    setState(() {
      _tuning = 432;
      _spatial = true; _spatialMove = 0.9;
      _volume = 6;
      for (var i = 0; i < 6 && i < rock.length; i++) { _eq[i] = rock[i]; }
    });
    _pushFx();
    _markMixDirty();
    _preloadedIndex = -1; _preloadUpcoming(); // tuning changed -> refresh gapless preload
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(tr('Creator’s settings applied: 432 Hz · Rock EQ · open space · volume 6.'))));
    }
  }

  Future<void> _deleteMixPreset(int index) async {
    setState(() { _mixPresets = [..._mixPresets]..removeAt(index); });
    await _mixStore.save(_mixPresets);
  }

  @override
  Widget build(BuildContext context) {
    if (_loadError != null) {
      return Center(child: Padding(padding: const EdgeInsets.all(24),
          child: Text('Native audio core failed to load:\n\n$_loadError', textAlign: TextAlign.center)));
    }
    final has = _current >= 0 && _current < _queue.length;
    // Collapse the long browse list into a tidy now-playing view once something
    // is playing; a "Browse library" button brings the list back.
    final showList = _showList || !has;
    // Drilled into an artist / album / genre: the browse OWNS the whole screen
    // (chips, transport, effects all hidden — only that band's stuff is
    // visible) and the playing track shrinks to a mini-player bar pinned at
    // the bottom. Back arrow (or tapping the bar) leaves the drill.
    final drilled = showList && _groupSel != null &&
        (_view == 1 || _view == 2 || _view == 3);

    return Column(children: [
      Expanded(child: ListView(
        controller: _scrollController,
        padding: const EdgeInsets.all(20),
        children: [
          if (showList) ...[
            if (!drilled) ...[
              // Chips row + a COMPACT scan icon tucked at the end (the old
              // full-width scan bar cluttered the top of every tab — scanning
              // is a rare action once the library exists; the Songs tab's
              // empty state still shows the big CTA on a fresh install).
              Row(children: [
                Expanded(child: EdgeFadeScroller(
                  child: Row(children: [
                    for (final m in const [(4, 'Playlists'), (1, 'Albums'), (2, 'Artists'), (3, 'Genres'), (0, 'Songs')])
                      Padding(padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(tr(m.$2)),
                          selected: _view == m.$1,
                          onSelected: (_) { setState(() { _view = m.$1; _groupSel = null; _albumSel = null; }); _scrollTop(); },
                        )),
                  ]),
                )),
                if (MediaStoreService.supported)
                  IconButton(
                    constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                    tooltip: tr('Scan device for music'),
                    icon: _scanning
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.library_music, size: 20, color: Colors.white54),
                    onPressed: _scanning ? null : () => _scanDevice(),
                  ),
              ]),
              const SizedBox(height: 12),
              if (!MediaStoreService.supported) ...[
                Row(children: [
                  Expanded(child: OutlinedButton.icon(
                      onPressed: _import,
                      icon: const Icon(Icons.note_add_outlined, size: 18),
                      label: Text(tr('Import files')))),
                  const SizedBox(width: 8),
                  Expanded(child: OutlinedButton.icon(
                      onPressed: _importFolder,
                      icon: const Icon(Icons.create_new_folder_outlined, size: 18),
                      label: Text(tr('Import folder')))),
                ]),
                const SizedBox(height: 12),
              ],
            ],
            if (_view == 0) ..._libraryView()
            else if (_view == 4) ..._playlistsView()
            else ..._groupedView(_view),
          ] else
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () { setState(() => _showList = true); _scrollTop(); },
                icon: const Icon(Icons.library_music_outlined, size: 18),
                label: Text(tr('Browse library')),
              ),
            ),

          if (!drilled) ...[
            // ---- transport + effects (hidden while drilled into a band) ----
            _transport(),
            const SizedBox(height: 8),
            // EQ presets + volume (capped) are free; the rest of the panel is locked
            // for the free tier (see the Gated wrappers inside _effectsPanel).
            _effectsPanel(),
            const SizedBox(height: 12),
            const BrandFooter(),
          ],
        ],
      )),
      if (drilled && has) _miniBar(),
    ]);
  }

  /// Mini-player pinned under a drill-down: thumb + title + play/pause. The
  /// music keeps playing while you browse; tapping the bar jumps back to the
  /// full now-playing view (big art + controls).
  Widget _miniBar() {
    final cur = _queue[_current];
    return Material(
      color: const Color(0xFF1A1D2A),
      child: InkWell(
        onTap: () => setState(() { _groupSel = null; _albumSel = null; _showList = false; }),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
            child: Row(children: [
              _artThumb(cur, 40, radius: 8),
              const SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(cur.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                if ((cur.artist ?? '').trim().isNotEmpty)
                  Text(cur.artist!.trim(), maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11, color: Colors.white54)),
              ])),
              IconButton(
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                icon: Icon(_playing ? Icons.pause : Icons.play_arrow, size: 26, color: _accent),
                tooltip: _playing ? tr('Pause') : tr('Play'),
                onPressed: _playing ? _pause : _play,
              ),
              IconButton(
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                icon: const Icon(Icons.skip_next, size: 24),
                tooltip: tr('Next'),
                onPressed: _next,
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _transport() {
    final has = _current >= 0 && _current < _queue.length;
    final cur = has ? _queue[_current] : null;
    final name = has ? cur!.displayTitle : tr('Nothing playing — tap a track to start');
    final artist = has ? cur!.artist?.trim() : null;
    // Large cover sized to the screen, capped so it stays a tidy square.
    final coverSide = (MediaQuery.of(context).size.width * 0.62).clamp(170.0, 300.0).toDouble();
    // Spec #16: the whole now-playing area grouped into one card.
    return Card(
      margin: const EdgeInsets.only(top: 16),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (has) ...[
              // Big now-playing cover: see the song + its art at a glance.
              Center(child: _artThumb(cur!, coverSide, radius: 14)),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                  if (artist != null && artist.isNotEmpty)
                    Text(artist, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, color: Colors.white54)),
                ])),
                if (_shuffle) const Icon(Icons.shuffle, size: 16, color: _accent),
              ]),
            ] else
              Text(name,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white70)),
            const SizedBox(height: 4),
            Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              IconButton(icon: const Icon(Icons.skip_previous, size: 24), tooltip: tr('Previous'),
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                  onPressed: has ? _prev : null, disabledColor: Colors.white38),
              // Play control in a 52dp circle (spec #16) with press scale (#46).
              PressScale(
                child: SizedBox(width: 52, height: 52, child: IconButton.filled(
                  tooltip: tr('Play'),
                  onPressed: (!_playing && (has || _library.isNotEmpty)) ? _play : null,
                  icon: const Icon(Icons.play_arrow),
                  style: IconButton.styleFrom(
                      backgroundColor: _accent, foregroundColor: const Color(0xFF0B0D18),
                      disabledBackgroundColor: Colors.white.withValues(alpha: 0.08),
                      disabledForegroundColor: Colors.white38),
                )),
              ),
              IconButton(icon: const Icon(Icons.pause, size: 24), tooltip: tr('Pause'),
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                  onPressed: _playing ? _pause : null, disabledColor: Colors.white38),
              IconButton(icon: const Icon(Icons.stop, size: 24), tooltip: tr('Stop'),
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                  onPressed: has ? _stopReset : null, disabledColor: Colors.white38),
              IconButton(icon: const Icon(Icons.skip_next, size: 24), tooltip: tr('Next'),
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                  onPressed: has ? _next : null, disabledColor: Colors.white38),
              IconButton(
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                icon: Icon(
                    _loop == 1 ? Icons.repeat_one : (_loop == 3 ? Icons.all_inclusive : Icons.repeat),
                    size: 24, color: _loop == 0 ? Colors.white38 : _accent),
                tooltip: _loop == 0
                    ? tr('Loop: off')
                    : (_loop == 1 ? tr('Loop: song') : (_loop == 2 ? tr('Loop: album') : tr('Loop: everything'))),
                // off -> song -> album -> EVERYTHING. Picking "everything"
                // expands the queue to the current band's FULL collection
                // (every album, in album/track order), which then loops.
                onPressed: () {
                  setState(() {
                    _loop = (_loop + 1) % 4;
                    if (_loop == 3) _expandQueueToCollection();
                  });
                  _preloadUpcoming();
                },
              ),
            ]),
            // Only this row repaints on the 300ms tick (ValueListenableBuilder),
            // so the rest of the page stays responsive.
            ValueListenableBuilder<double>(
              valueListenable: _posN,
              builder: (context, pos, _) => Row(children: [
                Text(_fmt(pos), style: const TextStyle(fontSize: 11, color: Colors.white54)),
                Expanded(child: Slider(
                  value: _duration > 0 ? pos.clamp(0.0, _duration).toDouble() : 0.0,
                  max: _duration > 0 ? _duration : 1.0,
                  onChangeStart: has ? (_) => _seeking = true : null,
                  onChanged: has ? (v) => _posN.value = v : null,
                  onChangeEnd: has ? (v) { _engine?.seek(v); _seeking = false; } : null,
                )),
                Text(_fmt(_duration), style: const TextStyle(fontSize: 11, color: Colors.white54)),
              ]),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _libraryView() => [
        Row(children: [
          Expanded(child: Text(
              MediaStoreService.supported
                  ? tr('Your music — on this device.')
                  : tr('Your music — local files only.'),
              style: const TextStyle(color: Colors.white70))),
          // Android: rescan the device library. Desktop: import a folder.
          if (MediaStoreService.supported)
            IconButton(
              onPressed: _scanning ? null : () => _scanDevice(),
              icon: _scanning
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.refresh),
              tooltip: tr('Scan device'),
            )
          else
            IconButton(onPressed: _importFolder, icon: const Icon(Icons.create_new_folder_outlined), tooltip: tr('Import folder')),
          IconButton(onPressed: _import, icon: const Icon(Icons.note_add_outlined), tooltip: tr('Import files')),
        ]),
        if (_library.isNotEmpty) ...[
          const SizedBox(height: 4),
          Row(children: [
            FilledButton.tonalIcon(onPressed: _playAll, icon: const Icon(Icons.play_arrow, size: 18), label: Text(tr('Play all'))),
            const SizedBox(width: 8),
            OutlinedButton.icon(onPressed: _shufflePlay, icon: const Icon(Icons.shuffle, size: 18), label: Text(tr('Shuffle'))),
          ]),
        ],
        const SizedBox(height: 8),
        if (_library.isEmpty)
          Padding(padding: const EdgeInsets.symmetric(vertical: 24),
              child: Column(children: [
                Text(
                    MediaStoreService.supported
                        ? tr('Find all the music on your phone — including your SD card — sorted by album, artist and genre.')
                        : tr('No tracks yet. Import a file or a folder (MP3 / M4A / FLAC / WAV).'),
                    textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54)),
                if (MediaStoreService.supported) ...[
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: _scanning ? null : () => _scanDevice(),
                    icon: const Icon(Icons.library_music_outlined, size: 18),
                    label: Text(tr('Scan device for music')),
                  ),
                ],
              ]))
        else
          for (var i = 0; i < _library.length; i++) _songTile(_library[i], List.of(_library), i),
      ];

  // Cover-art thumbnail for a track. Reads the cached art synchronously when
  // available (so the 300ms playback ticker doesn't make thumbnails flicker);
  // otherwise resolves it once in the background and refreshes. Falls back to a
  // tinted icon when there's no art (or on desktop).
  Widget _artThumb(MusicTrack t, double size, {IconData fallbackIcon = Icons.music_note, double radius = 6}) {
    Widget fallback() => Container(
          width: size, height: size,
          decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(radius)),
          child: Icon(fallbackIcon, color: Colors.white24, size: size * 0.42),
        );
    // Decode at DISPLAY resolution, not the file's (album art is often 1000px+
    // for a 46px thumb): far faster first paint, and the decoded entries are
    // small enough to stay in the image cache — scroll-back is instant instead
    // of re-decoding.
    final px = (size * MediaQuery.devicePixelRatioOf(context)).round();
    // Imported (desktop) tracks carry their own extracted cover-art file.
    if (t.artPath != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.file(File(t.artPath!), width: size, height: size, fit: BoxFit.cover,
            cacheWidth: px,
            gaplessPlayback: true, errorBuilder: (c, e, s) => fallback()),
      );
    }
    if (!MediaStoreService.supported || !t.isMediaStore) return fallback();
    if (MediaStoreService.artResolved(t)) {
      final p = MediaStoreService.artPathSync(t);
      if (p == null) return fallback();
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.file(File(p), width: size, height: size, fit: BoxFit.cover,
            cacheWidth: px,
            gaplessPlayback: true, errorBuilder: (c, e, s) => fallback()),
      );
    }
    // Not resolved yet — fetch once, then rebuild so the art appears. Arrivals
    // are BATCHED into one rebuild per window: with a long list, one-setState-
    // per-thumbnail meant dozens of full-page rebuilds while scrolling.
    MediaStoreService.resolveArt(t).then((_) => _artArrived());
    return fallback();
  }

  Timer? _artBatch;
  void _artArrived() {
    if (!mounted || _artBatch != null) return;
    _artBatch = Timer(const Duration(milliseconds: 80), () {
      _artBatch = null;
      if (mounted) setState(() {});
    });
  }

  // One song row, played within [queue] at [index]. Shows cover art + title/artist.
  // Long-press (phone) / right-click (desktop) opens the track actions menu.
  Widget _songTile(MusicTrack t, List<MusicTrack> queue, int index) => GestureDetector(
      onSecondaryTap: () => _trackActions(t), // desktop right-click
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        onLongPress: () => _trackActions(t),  // phone long-press
        leading: GestureDetector(
          onTap: () { if (_isCurrent(t)) { _togglePlay(); } else { _playQueue(queue, index); } },
          child: Stack(alignment: Alignment.center, children: [
            _artThumb(t, 46),
            if (_isCurrent(t))
              Container(
                width: 46, height: 46,
                decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
                child: Icon(_playing ? Icons.pause : Icons.play_arrow, color: Colors.white, size: 26),
              ),
          ]),
        ),
        title: Text(t.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: (t.artist != null && t.artist!.trim().isNotEmpty)
            ? Text(t.artist!, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: Colors.white54))
            : null,
        onTap: () { if (_isCurrent(t)) { _togglePlay(); } else { _playQueue(queue, index); } },
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(icon: const Icon(Icons.playlist_add), tooltip: tr('Add to playlist'),
              onPressed: () => _addTrackMenu(t)),
          IconButton(icon: const Icon(Icons.delete_outline), tooltip: tr('Remove from app'),
              onPressed: () => _removeTrackFromApp(t)),
        ]),
      ));

  // ---- browse by album / artist / genre ----
  String _albumKey(MusicTrack t) => (t.album?.trim().isNotEmpty ?? false) ? t.album!.trim() : tr('Unknown album');
  String _artistKey(MusicTrack t) => (t.artist?.trim().isNotEmpty ?? false) ? t.artist!.trim() : tr('Unknown artist');
  String _genreKey(MusicTrack t) => (t.genre?.trim().isNotEmpty ?? false) ? t.genre!.trim() : tr('Unknown genre');

  String Function(MusicTrack) _keyer(int mode) =>
      mode == 1 ? _albumKey : (mode == 2 ? _artistKey : _genreKey);

  // Folder segments that are containers, not the artist folder (mirror of the
  // native list) — used to find the top folder under the music root on desktop.
  static const _mediaRoots = {
    'music', 'audio', 'media', 'songs', 'sounds', 'mp3', 'itunes', 'my music',
    'download', 'downloads',
  };

  // The folder a track is grouped under in the Artists view: the TOP folder under
  // the music root — e.g. Music/<Band>/<Album>/song -> "<Band>". The user organizes
  // music by folder, so this folder name (not the per-track tags) is the truth, and
  // it keeps a band with album subfolders as ONE entry. Android computes this from
  // RELATIVE_PATH natively (t.folder); desktop derives it from the file path.
  String? _folderName(MusicTrack t) {
    final f = t.folder?.trim();
    if (f != null && f.isNotEmpty) return f;
    if (t.path.isEmpty) return null;
    final segs = t.path.split(RegExp(r'[\\/]')).map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    if (segs.length < 2) return null;
    segs.removeLast(); // drop the filename
    var lastRoot = -1;
    for (var i = 0; i < segs.length; i++) { if (_mediaRoots.contains(segs[i].toLowerCase())) lastRoot = i; }
    if (lastRoot >= 0) return (lastRoot + 1 < segs.length) ? segs[lastRoot + 1] : null;
    return segs.last; // no recognized root -> immediate parent folder
  }

  // The name a track files under in the Artists view: the top folder (the file
  // system is the source of truth), then album artist, then track artist.
  String _artistGroupKey(MusicTrack t) {
    final folder = _folderName(t);
    if (folder != null && folder.isNotEmpty) return folder;
    final aa = t.albumArtist?.trim();
    if (aa != null && aa.isNotEmpty) return aa;
    final ar = t.artist?.trim();
    if (ar != null && ar.isNotEmpty) return ar;
    return tr('Unknown artist');
  }

  Map<String, List<MusicTrack>> _groupBy(String Function(MusicTrack) keyer) {
    final m = <String, List<MusicTrack>>{};
    for (final t in _library) { (m[keyer(t)] ??= []).add(t); }
    // albums read nicer in track order; others alphabetical by title
    for (final list in m.values) {
      list.sort((a, b) {
        final ta = a.trackNo, tb = b.trackNo;
        if (ta != null && tb != null && ta != tb) return ta.compareTo(tb);
        return a.displayTitle.toLowerCase().compareTo(b.displayTitle.toLowerCase());
      });
    }
    return m;
  }

  // Sort an album's tracks by track number (then title).
  List<MusicTrack> _byTrackNo(Iterable<MusicTrack> ts) {
    final list = ts.toList();
    list.sort((a, b) {
      final ta = a.trackNo, tb = b.trackNo;
      if (ta != null && tb != null && ta != tb) return ta.compareTo(tb);
      return a.displayTitle.toLowerCase().compareTo(b.displayTitle.toLowerCase());
    });
    return list;
  }

  List<String> _sortedKeys(Map<String, List<MusicTrack>> m) =>
      m.keys.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

  // A back arrow + title header (back also returns the list to the top).
  Widget _drillHeader(String title, VoidCallback onBack) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(children: [
          IconButton(icon: const Icon(Icons.arrow_back),
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              onPressed: () { onBack(); _scrollTop(); }),
          Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
        ]),
      );

  // Play-all / shuffle / add-all toolbar for a set of tracks.
  Widget _trackToolbar(List<MusicTrack> tracks) => Row(children: [
        FilledButton.tonalIcon(onPressed: () => _playQueue(List.of(tracks), 0),
            icon: const Icon(Icons.play_arrow, size: 18), label: Text(tr('Play all'))),
        const SizedBox(width: 8),
        OutlinedButton.icon(onPressed: () { final q = List.of(tracks)..shuffle(); _playQueue(q, 0); setState(() => _shuffle = true); },
            icon: const Icon(Icons.shuffle, size: 18), label: Text(tr('Shuffle'))),
        const Spacer(),
        IconButton(icon: const Icon(Icons.playlist_add), tooltip: tr('Add all to playlist'),
            onPressed: () => _addTracksToPlaylist(tracks)),
      ]);

  // An album row (art + name + track count) used in album lists. Opening it
  // returns the list to the top so the album's first song is in view.
  Widget _albumRow(String name, List<MusicTrack> tracks, VoidCallback onTap) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: _artThumb(tracks.first, 46, fallbackIcon: Icons.album),
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text('${tracks.length} ${tr(tracks.length == 1 ? 'track' : 'tracks')}',
            style: const TextStyle(fontSize: 12, color: Colors.white54)),
        trailing: const Icon(Icons.chevron_right, color: Colors.white38),
        onTap: () { onTap(); _scrollTop(); _prefetchList(tracks); },
      );

  // The songs of one album/group: header + toolbar + song rows.
  List<Widget> _songSection(String title, List<MusicTrack> tracks, VoidCallback onBack) => [
        _drillHeader(title, onBack),
        _trackToolbar(tracks),
        const SizedBox(height: 4),
        for (var i = 0; i < tracks.length; i++) _songTile(tracks[i], List.of(tracks), i),
      ];

  List<Widget> _groupedView(int mode) {
    if (_library.isEmpty) {
      return [Padding(padding: const EdgeInsets.symmetric(vertical: 20),
          child: Text(tr('No tracks yet. Import a file or a folder (MP3 / M4A / FLAC / WAV).'),
              textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54)))];
    }
    if (mode == 2) return _artistsView(); // Artists -> Albums -> Songs

    // Albums (mode 1) and Genres (mode 3): one group level -> songs.
    final groups = _groupBy(_keyer(mode));
    if (_groupSel == null || !groups.containsKey(_groupSel)) {
      final icon = mode == 1 ? Icons.album_outlined : Icons.label_outline;
      return [
        for (final name in _sortedKeys(groups))
          if (mode == 1)
            _albumRow(name, groups[name]!, () => setState(() => _groupSel = name))
          else
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: SizedBox(width: 46, height: 46, child: Icon(icon, color: _accent)),
              title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text('${groups[name]!.length} ${tr(groups[name]!.length == 1 ? 'track' : 'tracks')}',
                  style: const TextStyle(fontSize: 12, color: Colors.white54)),
              trailing: const Icon(Icons.chevron_right, color: Colors.white38),
              onTap: () { setState(() => _groupSel = name); _scrollTop(); _prefetchList(groups[name]!); },
            ),
      ];
    }
    return _songSection(_groupSel!, groups[_groupSel]!, () => setState(() => _groupSel = null));
  }

  // Artists: artist list -> that artist's albums -> that album's songs. Grouped by
  // the TOP folder under the music root, so a band (even with album subfolders) and
  // a compilation each stay one entry named after their folder.
  List<Widget> _artistsView() {
    final artists = _groupBy(_artistGroupKey);

    // Level 0 — list of artists.
    if (_groupSel == null || !artists.containsKey(_groupSel)) {
      return [
        for (final name in _sortedKeys(artists))
          ListTile(
            contentPadding: EdgeInsets.zero,
            // Use one of the artist's album covers (falls back to a person icon
            // if that album has no art) so each band has an image.
            leading: _artThumb(_artistArtTrack(artists[name]!), 46, fallbackIcon: Icons.person_outline),
            title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(_artistSubtitle(artists[name]!),
                style: const TextStyle(fontSize: 12, color: Colors.white54)),
            trailing: const Icon(Icons.chevron_right, color: Colors.white38),
            onTap: () {
              // One-album artists skip the pointless single-row album level and
              // open straight into the songs; multi-album artists show albums.
              final albumKeys = artists[name]!.map(_albumKey).toSet();
              setState(() {
                _groupSel = name;
                _albumSel = albumKeys.length == 1 ? albumKeys.first : null;
              });
              _scrollTop();
              _prefetchList(artists[name]!);
            },
          ),
      ];
    }

    // Group this artist's tracks by album.
    final albums = <String, List<MusicTrack>>{};
    for (final t in artists[_groupSel]!) { (albums[_albumKey(t)] ??= []).add(t); }

    // Level 1 — that artist's albums.
    if (_albumSel == null || !albums.containsKey(_albumSel)) {
      return [
        _drillHeader(_groupSel!, () => setState(() => _groupSel = null)),
        for (final albName in _sortedKeys(albums))
          _albumRow(albName, _byTrackNo(albums[albName]!), () => setState(() => _albumSel = albName)),
      ];
    }

    // Level 2 — songs of the chosen album. Back from a one-album artist
    // returns to the ARTIST LIST (the album level was skipped on the way in).
    final soleAlbum = albums.length == 1;
    return _songSection(_albumSel!, _byTrackNo(albums[_albumSel]!),
        () => setState(() { _albumSel = null; if (soleAlbum) _groupSel = null; }));
  }

  // Pick which track to pull the artist's thumbnail from: prefer one whose cover
  // art is already resolved as present; otherwise the first (which lazily loads).
  MusicTrack _artistArtTrack(List<MusicTrack> tracks) {
    for (final t in tracks) {
      if (t.artPath != null) return t; // imported (desktop) art
      if (MediaStoreService.artResolved(t) && MediaStoreService.artPathSync(t) != null) return t;
    }
    return tracks.first;
  }

  String _artistSubtitle(List<MusicTrack> tracks) {
    final albums = tracks.map(_albumKey).toSet().length;
    final aLabel = tr(albums == 1 ? 'album' : 'albums');
    final tLabel = tr(tracks.length == 1 ? 'track' : 'tracks');
    return '$albums $aLabel · ${tracks.length} $tLabel';
  }

  List<Widget> _playlistsView() => [
        // Spec #14: 48dp field (radius 12) tightly paired with a 48dp Create.
        Row(children: [
          Expanded(child: SizedBox(height: 48, child: TextField(controller: _newPlController,
              decoration: InputDecoration(
                hintText: tr('New playlist…'),
                hintStyle: const TextStyle(color: Colors.white38),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onSubmitted: _createPlaylist))),
          const SizedBox(width: 12),
          PrimaryButton(label: tr('Create'), height: 48, fullWidth: false,
              onPressed: () => _createPlaylist(_newPlController.text)),
        ]),
        const SizedBox(height: 8),
        if (_playlists.isEmpty)
          // Spec #15 + copy C1: full empty-state block.
          Padding(padding: const EdgeInsets.symmetric(vertical: 22),
              child: Column(children: [
                const Icon(Icons.queue_music, size: 40, color: Colors.white38),
                const SizedBox(height: 8),
                Text(tr('No playlists yet'),
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white70)),
                const SizedBox(height: 4),
                ConstrainedBox(constraints: const BoxConstraints(maxWidth: 240),
                    child: Text(tr('Create one, then add tracks from the Songs tab.'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 12, color: Colors.white54))),
              ]))
        else
          for (final pl in _playlists)
            Card(child: ExpansionTile(
              title: Text(pl.name),
              subtitle: Text('${pl.trackIds.length} ${tr(pl.trackIds.length == 1 ? 'track' : 'tracks')}'
                  '${pl.mix != null ? ' · ${tr('setting')}: ${pl.mix!.name}' : ''}'),
              // Opening a playlist activates ITS OWN saved setting (tuning/EQ/etc.)
              // so the effects panel "pops up" with that playlist's setting rather
              // than the last-used one. Playlists with no saved setting are left
              // untouched (they keep whatever's currently dialed in).
              onExpansionChanged: (open) { if (open && pl.mix != null) { _playlistContext = true; _applyingPlaylistMix = true; _applyMixPreset(pl.mix!, 'pl'); _applyingPlaylistMix = false; } },
              children: [
                Row(children: [
                  TextButton.icon(
                    onPressed: _tracksOf(pl).isEmpty ? null : () => _playQueue(_tracksOf(pl), 0, mix: pl.mix),
                    icon: const Icon(Icons.play_arrow), label: Text(tr('Play all'))),
                  TextButton.icon(
                    onPressed: _tracksOf(pl).isEmpty ? null : () => _shufflePlaylist(pl),
                    icon: const Icon(Icons.shuffle), label: Text(tr('Shuffle'))),
                  const Spacer(),
                  TextButton.icon(onPressed: () => _deletePlaylist(pl),
                      icon: const Icon(Icons.delete_outline), label: Text(tr('Delete'))),
                ]),
                // Bind a saved setting (tuning/EQ/effects) to this playlist — it's
                // applied whenever the playlist is opened or played.
                Align(alignment: Alignment.centerLeft, child: TextButton.icon(
                  icon: const Icon(Icons.tune, size: 18),
                  label: Text(pl.mix == null ? tr('Save settings to this playlist') : '${tr('Setting')}: ${pl.mix!.name}'),
                  onPressed: () => _setPlaylistMix(pl),
                )),
                // Drag the handle to rearrange; order persists.
                ReorderableListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  itemCount: _tracksOf(pl).length,
                  // (adjusted-index callback: newIndex is already the final slot)
                  onReorderItem: (from, to) async {
                    final visible = [for (final t in _tracksOf(pl)) t.id];
                    final moved = visible.removeAt(from);
                    visible.insert(to, moved);
                    // trackIds may contain stale ids not in the library; keep
                    // them (harmless) after the visible, now-reordered ids.
                    final visibleSet = visible.toSet();
                    pl.trackIds
                      ..removeWhere(visibleSet.contains)
                      ..insertAll(0, visible);
                    await _plStore.save(_playlists);
                    setState(() {});
                  },
                  itemBuilder: (context, i) {
                    final t = _tracksOf(pl)[i];
                    return GestureDetector(
                      key: ValueKey('pl-${pl.id}-${t.id}'),
                      onSecondaryTap: () => _trackActions(t), // desktop right-click
                      child: ListTile(
                        dense: true,
                        onLongPress: () => _trackActions(t), // phone long-press
                        leading: Icon(_isCurrent(t) && _playing ? Icons.graphic_eq : Icons.music_note,
                            color: Colors.white54, size: 20),
                        title: Text(t.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                        onTap: () { final tracks = _tracksOf(pl); _playQueue(tracks, tracks.indexWhere((x) => x.id == t.id), mix: pl.mix); },
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(icon: const Icon(Icons.remove_circle_outline),
                              tooltip: tr('Remove from playlist'),
                              onPressed: () => _removeFromPlaylist(pl, t.id)),
                          ReorderableDragStartListener(index: i,
                              child: const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                                child: Icon(Icons.drag_handle, size: 20, color: Colors.white38),
                              )),
                        ]),
                      ),
                    );
                  },
                ),
              ],
            )),
      ];

  Widget _effectsPanel() => Card(
        child: ExpansionTile(
          leading: const Icon(Icons.tune, size: 22, color: _accent),
          trailing: const Icon(Icons.expand_more, color: Colors.white54),
          title: Text(tr('Track · tune & effects')),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            // FREE: EQ presets + Volume (capped). PAID (Gated when not full): the
            // creator one-tap, Hertz tuning, manual EQ, saved settings, Space,
            // tone bed, and saving a setting.
            Gated(locked: !isFull, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              // One-tap creator starting point: 432 + Rock EQ + open space + vol 6.
              SizedBox(width: double.infinity, child: FilledButton.tonalIcon(
                onPressed: _applyCreatorSettings,
                icon: const Icon(Icons.auto_awesome, size: 18),
                label: Text(tr('Try the creator’s settings')),
              )),
              Padding(padding: const EdgeInsets.only(top: 4),
                child: Text(tr('432 Hz · Rock EQ · open space · volume 6'),
                    style: const TextStyle(fontSize: 11, color: Colors.white54))),
              const Divider(height: 22),
              _label(tr('Hertz tuning')),
              Wrap(spacing: 8, children: [
                for (final t in _tunings)
                  ChoiceChip(label: Text('${t.hz} · ${tr(t.label)}'), selected: _tuning == t.hz,
                      onSelected: (_) { setState(() => _tuning = t.hz); _engine?.tuning = t.hz.toDouble(); _markMixDirty(); _preloadedIndex = -1; _preloadUpcoming(); }),
              ]),
            ])),

            // EQ presets — FREE.
            _label(tr('EQ presets')),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final p in kBuiltInEqPresets)
                // tr() the DISPLAY only; p.name stays the English lookup/persistence
                // key (used in the selection key below and in _eqMatches / saved mixes).
                ChoiceChip(label: Text(tr(p.name)), selected: _eqMatches(p.gains),
                    onSelected: (_) => _applyEqPreset(p.gains, 'b:${p.name}')),
            ]),

            // Manual 6-band EQ — paid.
            Gated(locked: !isFull, child: Column(children: [
              const SizedBox(height: 8),
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                for (var i = 0; i < 6; i++)
                  Expanded(child: Column(children: [
                    SizedBox(height: 110, child: RotatedBox(quarterTurns: 3, child: Slider(
                      value: _eq[i], min: -12, max: 12,
                      onChanged: (v) { setState(() { _eq[i] = v; }); _engine?.setEqBand(i, v); _markMixDirty(); },
                    ))),
                    Text(_eqLabels[i], style: const TextStyle(fontSize: 10, color: Colors.white54)),
                    Text(_eq[i].toStringAsFixed(0), style: const TextStyle(fontSize: 10)),
                  ])),
              ]),
            ])),
            if (_mixPresets.isNotEmpty)
              Gated(locked: !isFull, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const SizedBox(height: 8),
                _label(tr('Saved settings')),
                Wrap(spacing: 8, runSpacing: 4, children: [
                  for (int i = 0; i < _mixPresets.length; i++)
                    InputChip(label: Text(_mixPresets[i].name), selected: _mixMatchesCurrent(_mixPresets[i]),
                        onPressed: () => _applyMixPreset(_mixPresets[i], 'm:$i'),
                        onDeleted: () => _deleteMixPreset(i)),
                ]),
              ])),

            const Divider(height: 24),
            // Space / Tone bed — paid.
            Gated(locked: !isFull, child: Column(children: [
              SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Space · room & width')),
                  subtitle: Text(tr('Opens the music up with a sense of room.')),
                  value: _spatial, activeThumbColor: _accent,
                  onChanged: (v) { setState(() => _spatial = v); _engine?.spatial = v; _markMixDirty(); }),
              if (_spatial)
                Slider(value: _spatialMove, min: 0, max: 1,
                    onChanged: (v) { setState(() => _spatialMove = v); _engine?.spatialMovement = v; _markMixDirty(); }),
              SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Tone bed (headphones)')),
                  value: _bedOn, activeThumbColor: _accent,
                  onChanged: (v) { setState(() => _bedOn = v); _pushBed(); }),
              if (_bedOn) ...[
                const SizedBox(height: 4),
                Wrap(spacing: 8, runSpacing: 4, children: [
                  for (var i = 0; i < _beds.length; i++)
                    ChoiceChip(
                      selected: _bedIndex == i,
                      onSelected: (_) { setState(() => _bedIndex = i); _pushBed(); },
                      label: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text('${_beds[i].name} · ${fmtHz(_beds[i].beat)} Hz'),
                        if (_beds[i].use != null)
                          Text(tr(_beds[i].use!), style: const TextStyle(fontSize: 10, color: Colors.white60)),
                      ]),
                    ),
                ]),
                Slider(value: _bedLevel * 100, min: 0, max: 60,
                    onChanged: (v) { setState(() => _bedLevel = v / 100); _pushBed(); }),
              ],
            ])),

            // Volume — FREE (the bar itself caps at 5 for the free tier).
            VolumeBar(value: _volume, onChanged: (v) { setState(() => _volume = v); _engine?.volumeLevel = volumeForEngine(v); _markMixDirty(); }),

            const Divider(height: 24),
            // Save a setting — paid.
            Gated(locked: !isFull, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _label(tr('Save this setting')),
              Row(children: [
                Expanded(child: TextField(controller: _eqNameController,
                    decoration: InputDecoration(hintText: tr('Name this setting…'), isDense: true, border: const OutlineInputBorder()),
                    onSubmitted: (_) => _saveMixPreset())),
                const SizedBox(width: 8),
                FilledButton.tonal(onPressed: _saveMixPreset, child: Text(tr('Save'))),
              ]),
              Padding(padding: const EdgeInsets.only(top: 6),
                child: Text(tr('Saves tuning, EQ, space, tone bed and volume together.'),
                    style: const TextStyle(fontSize: 11, color: Colors.white54))),
            ])),
          ],
        ),
      );

  void _pushBed() { _engine?.setToneBed(_bedOn, _beds[_bedIndex].carrier, _beds[_bedIndex].beat, _bedLevel); _markMixDirty(); }

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 4),
        child: Text(t.toUpperCase(),
            style: const TextStyle(fontSize: 11, letterSpacing: 1.4, color: Colors.white54, fontWeight: FontWeight.w600)),
      );
}

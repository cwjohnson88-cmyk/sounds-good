import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../audio/sg_music_ffi.dart';
import '../../audio/sg_voice_ffi.dart';
import '../../audio/sg_scene_ffi.dart';
import '../../audio/audio_bus.dart';
import '../../brand.dart';
import '../../entitlements.dart';
import '../../upgrade.dart';
import '../../l10n/l10n.dart';
import '../../widgets/polish.dart';
import '../../export/export_flow.dart';
import '../tune/eq_preset.dart' show kBuiltInEqPresets;
import '../voice/voice_take.dart' show saveVoiceWav;
import 'cdg.dart';
import 'lrc.dart';
import 'karaoke_library.dart';

/// Record-along state machine: not recording / capturing / have a take to mix.
enum _KRec { off, recording, recorded }

const Color _accent = kBrandPurple;
const _eqLabels = ['60', '200', '600', '2k', '6k', '12k'];

/// "Headspace" room selector — each room maps to the FilePlayer Space amount
/// (0 = dry/off, up to 1.0 = big cathedral). Reverb + a little stereo width.
const List<(String, double)> _rooms = [
  ('Dry', 0.0),
  ('Studio', 0.22),
  ('Room', 0.45),
  ('Hall', 0.7),
  ('Cathedral', 1.0),
];

/// Pocket Karaoke: a jukebox of your karaoke songs (CD+G .cdg + .mp3, or .lrc
/// text lyrics). Import a folder / files / .zip and they're paired, stored, and
/// tap-to-play. Tune to 432 Hz + shape the 6-band EQ, saved per song.
class KaraokePage extends StatefulWidget {
  const KaraokePage({super.key});
  @override
  State<KaraokePage> createState() => _KaraokePageState();
}

class _KaraokePageState extends State<KaraokePage> {
  SgMusicEngine? _engine;
  String? _loadError;
  final KaraokeLibraryStore _store = KaraokeLibraryStore();
  List<KaraokeSong> _library = [];
  List<KaraokePlaylist> _playlists = [];
  KaraokeSong? _current;
  // True once another module has taken the SHARED sg_music player away from us.
  // The engine then holds someone else's track, so pressing Sing must reload
  // this song instead of calling play() on whatever happens to be loaded.
  bool _lostEngine = false;
  bool _importing = false;

  // library browse state
  bool _showLists = false;        // Songs vs Set lists tab
  KaraokePlaylist? _openList;      // a set list being viewed (detail)
  // set-list playback context (when singing THROUGH a list)
  KaraokePlaylist? _activeList;
  int _listIndex = 0;

  bool _playing = false;
  double _pos = 0, _dur = 0;
  Timer? _ticker;

  // effects (applied live; saved per song)
  int _tuning = 440;
  final List<double> _eq = List.filled(6, 0);
  double _space = 0; // headspace / room amount 0..1

  // CD+G
  final CdgRenderer _cdg = CdgRenderer();
  bool _hasCdg = false;
  ui.Image? _cdgImage;

  // .lrc
  List<LyricLine> _lyrics = const [];
  List<GlobalKey> _keys = const [];
  int _active = -1;
  final ScrollController _scroll = ScrollController();

  // ---- record-along ("sing & perfect") ----
  SgVoiceEngine? _voice;      // mic capture
  SgSceneEngine? _scene;      // backing + vocal mix (record playback / preview / export)
  static const int _takeSr = 48000;
  _KRec _rec = _KRec.off;
  Float32List _take = Float32List(0);
  int _vocalId = -1;
  String? _vocalPath;
  int _syncMs = 0;            // + = nudge vocal earlier (compensate capture latency)
  double _vocalLevel = 1.0;   // vocal vs backing balance
  double _recElapsed = 0;     // seconds captured so far
  bool _prevPlaying = false;  // performance preview playing
  Timer? _sceneTicker;

  late final VoidCallback _busStop = _stopForBus;

  @override
  void initState() {
    super.initState();
    try { _engine = SgMusicEngine(); } catch (e) { _loadError = '$e'; }
    try { _voice = SgVoiceEngine(sampleRate: _takeSr.toDouble()); } catch (_) {}
    try { _scene = SgSceneEngine(); } catch (_) {}
    _store.load().then((l) { if (mounted) setState(() => _library = l); });
    _store.loadPlaylists().then((l) { if (mounted) setState(() => _playlists = l); });
    Entitlements.instance.addListener(_onEnt);
    LocaleController.instance.addListener(_onEnt);
  }

  void _onEnt() { if (mounted) setState(() {}); }

  @override
  void dispose() {
    _ticker?.cancel();
    _sceneTicker?.cancel();
    Entitlements.instance.removeListener(_onEnt);
    LocaleController.instance.removeListener(_onEnt);
    AudioBus.instance.release(_busStop);
    // NOTE: do NOT dispose/pause _engine — it's the shared process-wide music
    // singleton; pausing it here would silence My Music's background playback.
    _voice?.dispose();
    _scene?.dispose();
    _cdgImage?.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _stopForBus() {
    // Another module took the shared player, so it no longer holds OUR song.
    // Resuming must reload rather than calling play() blind — see _togglePlay.
    _lostEngine = true;
    _engine?.pause();
    _ticker?.cancel();
    _sceneTicker?.cancel();
    if (_rec == _KRec.recording) {
      // Another source stole the bus mid-take — finalize what we captured.
      final v = _voice;
      _scene?.stop();
      if (v != null && v.isRecording) { v.stopRecord(); _take = v.copyTake(); }
      if (_take.isNotEmpty) { _rec = _KRec.recorded; _rebuildMix(); } else { _rec = _KRec.off; }
    } else {
      _scene?.stop();
    }
    if (mounted) setState(() { _playing = false; _prevPlaying = false; });
  }

  void _snack(String m) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m))); }

  Set<String> get _titles => {for (final s in _library) s.title.toLowerCase()};

  // ---- import ----
  Future<void> _runImport(Future<List<KaraokeSong>> Function() job) async {
    setState(() => _importing = true);
    try {
      final added = await job();
      if (added.isEmpty) { _snack(tr('No karaoke songs found to import.')); }
      else {
        _library = [..._library, ...added]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
        await _store.save(_library);
        _snack('${added.length} ${tr('songs added')}');
      }
    } catch (_) {
      _snack(tr('Import failed. Please try again.'));
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _importFiles() async {
    const g = XTypeGroup(label: 'karaoke', extensions: ['cdg', 'mp3', 'lrc', 'wav', 'flac', 'm4a', 'aac', 'ogg', 'opus']);
    final files = await openFiles(acceptedTypeGroups: [g]);
    if (files.isEmpty) return;
    await _runImport(() => _store.importFiles(files, _titles));
  }

  Future<void> _importZip() async {
    const g = XTypeGroup(label: 'zip', extensions: ['zip']);
    final f = await openFile(acceptedTypeGroups: [g]);
    if (f == null) return;
    await _runImport(() => _store.importZip(f, _titles));
  }

  Future<void> _importFolder() async {
    final dir = await getDirectoryPath();
    if (dir == null) return;
    await _runImport(() => _store.importFolder(dir, _titles));
  }

  // ---- open a song ----
  Future<bool> _openSong(KaraokeSong s, {KaraokePlaylist? viaList, int listIndex = 0}) async {
    final e = _engine;
    if (e == null) return false;
    _ticker?.cancel();
    _sceneTicker?.cancel();
    _scene?.stop();
    // The native music player is a PROCESS-WIDE SINGLETON shared with My Music.
    // Take it over cleanly: silence whatever is streaming, drop My Music's
    // gapless preload (otherwise its next queue track can swap itself in under
    // our karaoke song), and claim the bus so the other page stops claiming to
    // be playing.
    AudioBus.instance.claim(_busStop);
    e.silenceNow();
    e.clearPreload();
    if (!e.load(s.audioPath)) {
      _snack(tr('Could not load that song.'));
      AudioBus.instance.release(_busStop);
      return false;
    }
    // reset any in-progress performance from the previous song
    _rec = _KRec.off; _take = Float32List(0); _vocalId = -1; _prevPlaying = false;
    _activeList = viaList;
    _listIndex = listIndex;
    _hasCdg = false; _lyrics = const [];
    _cdgImage?.dispose(); // was leaked on every song switch
    _cdgImage = null; _active = -1;
    if (s.cdgPath != null) {
      try { _cdg.load(await File(s.cdgPath!).readAsBytes()); _hasCdg = true; } catch (_) {}
    } else if (s.lrcPath != null) {
      try { final lines = parseLrc(await File(s.lrcPath!).readAsString()); if (lines.isNotEmpty) _setLyrics(lines); } catch (_) {}
    }
    // A set list with its own saved sound overrides the per-song settings.
    final src = (viaList != null && viaList.hasSettings)
        ? (tuning: viaList.tuning, eq: viaList.eq, space: viaList.space)
        : (tuning: s.tuning, eq: s.eq, space: s.space);
    _tuning = src.tuning ?? 440;
    for (var i = 0; i < 6; i++) { _eq[i] = (src.eq != null && i < src.eq!.length) ? src.eq![i] : 0; }
    _space = src.space ?? 0;
    e.tuning = _tuning.toDouble();
    for (var i = 0; i < 6; i++) { e.setEqBand(i, _eq[i]); }
    e.spatial = _space > 0;
    e.spatialMovement = _space;
    setState(() { _current = s; _dur = e.duration; _pos = 0; _playing = false; });
    if (_hasCdg) { _cdg.seekTo(0); _renderCdgFrame(); }
    return true;
  }

  // Songs of a set list, resolved to library entries in list order (skips missing).
  List<KaraokeSong> _songsOf(KaraokePlaylist l) {
    final byId = {for (final s in _library) s.id: s};
    return [for (final id in l.songIds) if (byId[id] != null) byId[id]!];
  }

  Future<void> _playList(KaraokePlaylist l, {int from = 0}) async {
    final songs = _songsOf(l);
    if (songs.isEmpty) { _snack(tr('This set list is empty.')); return; }
    final i = from.clamp(0, songs.length - 1);
    final ok = await _openSong(songs[i], viaList: l, listIndex: i);
    if (ok && mounted) _togglePlay(); // start singing (only if it really loaded)
  }

  // Advance to the next song in the active set list (called at end of song).
  Future<bool> _advanceList() async {
    final l = _activeList;
    if (l == null) return false;
    final songs = _songsOf(l);
    final next = _listIndex + 1;
    if (next >= songs.length) return false;
    final ok = await _openSong(songs[next], viaList: l, listIndex: next);
    if (ok && mounted) _togglePlay();
    return ok;
  }

  void _closeSong() {
    _engine?.pause();
    // Drop the karaoke backing track out of the SHARED player. Leaving it loaded
    // meant that pressing play in My Music afterwards played the karaoke track
    // while the cover art, title and seek bar all showed the music track.
    _engine?.silenceNow();
    _lostEngine = false;
    _ticker?.cancel();
    _sceneTicker?.cancel();
    _voice?.stopRecord();
    _scene?.stop();
    AudioBus.instance.release(_busStop);
    setState(() { _current = null; _playing = false; _activeList = null; _rec = _KRec.off; _prevPlaying = false; });
  }

  void _setLyrics(List<LyricLine> lines) {
    _lyrics = lines;
    _keys = List.generate(lines.length, (_) => GlobalKey());
    _active = -1;
  }

  // ---- playback ----
  void _togglePlay() {
    final e = _engine;
    if (e == null || _current == null) return;
    if (_playing) {
      e.pause();
      AudioBus.instance.release(_busStop);
      _ticker?.cancel();
      setState(() => _playing = false);
    } else {
      // If another module took the shared player since we last played, it is
      // holding THEIR track — calling play() would sing along to the wrong song
      // with our lyrics scrolling. Reload this song first.
      if (_lostEngine) {
        final s = _current!;
        _lostEngine = false;
        _openSong(s, viaList: _activeList, listIndex: _listIndex)
            .then((ok) { if (ok && mounted) _togglePlay(); });
        return;
      }
      AudioBus.instance.claim(_busStop);
      e.play();
      _startTicker();
      setState(() => _playing = true);
    }
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 60), (_) {
      final e = _engine;
      if (e == null) return;
      final pos = e.position;
      final playing = e.isPlaying;
      if (_hasCdg) {
        _cdg.seekTo((pos * CdgRenderer.packetsPerSecond).floor());
        _renderCdgFrame();
      } else if (_lyrics.isNotEmpty) {
        final active = activeLineIndex(_lyrics, (pos * 1000).round());
        if (active != _active) { _active = active; _scrollTo(active); }
      }
      // The native player does NOT clear isPlaying when a track runs out (it
      // just renders silence), so a natural end MUST be detected by position.
      final ended = _dur > 0.5 && pos >= _dur - 0.25;
      if (ended) {
        _ticker?.cancel();
        e.pause(); // stop the silent-but-running stream
        if (_activeList != null) {
          _advanceList().then((advanced) {
            if (!advanced && mounted) {
              AudioBus.instance.release(_busStop);
              setState(() { _playing = false; _activeList = null; });
            }
          });
          return;
        }
        AudioBus.instance.release(_busStop);
        if (mounted) setState(() { _pos = pos; _playing = false; });
        return;
      }
      if (!playing) { // paused from elsewhere (bus steal, etc.)
        _ticker?.cancel();
        if (mounted) setState(() { _pos = pos; _dur = e.duration; _playing = false; });
        return;
      }
      if (mounted) setState(() { _pos = pos; _dur = e.duration; });
    });
  }

  void _renderCdgFrame() {
    _cdg.toImage().then((img) {
      if (!mounted) { img.dispose(); return; }
      final old = _cdgImage;
      setState(() => _cdgImage = img);
      old?.dispose();
    });
  }

  void _scrollTo(int index) {
    if (index < 0 || index >= _keys.length) return;
    final ctx = _keys[index].currentContext;
    if (ctx != null) Scrollable.ensureVisible(ctx, alignment: 0.5, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
  }

  void _seek(double s) {
    _engine?.seek(s);
    setState(() => _pos = s);
    if (_hasCdg) { _cdg.seekTo((s * CdgRenderer.packetsPerSecond).floor()); _renderCdgFrame(); }
    else if (_lyrics.isNotEmpty) { final a = activeLineIndex(_lyrics, (s * 1000).round()); setState(() => _active = a); _scrollTo(a); }
  }

  // ---- effects ----
  void _setTuning(int hz) { setState(() => _tuning = hz); _engine?.tuning = hz.toDouble(); }
  void _applyEq(List<double> g) { for (var i = 0; i < 6; i++) { _eq[i] = g[i]; _engine?.setEqBand(i, g[i]); } setState(() {}); }
  void _setRoom(double amt) {
    setState(() => _space = amt);
    _engine?.spatial = amt > 0;
    _engine?.spatialMovement = amt;
  }
  Future<void> _saveForSong() async {
    final s = _current; if (s == null) return;
    s.tuning = _tuning; s.eq = List<double>.of(_eq); s.space = _space;
    await _store.save(_library);
    _snack(tr('Saved tuning & EQ for this song.'));
  }

  // ---- record-along ("sing & perfect") ----
  Future<bool> _ensureMic() async {
    if (Entitlements.isDesktop) return true; // OS handles desktop mic permission
    return (await Permission.microphone.request()).isGranted;
  }

  Future<void> _startRecording() async {
    final song = _current; final sc = _scene; final v = _voice;
    if (song == null || sc == null || v == null) return;
    if (!await _ensureMic()) { _snack(tr('Microphone permission is needed to record.')); return; }
    _engine?.pause(); _ticker?.cancel();
    AudioBus.instance.claim(_busStop);
    sc.stop(); sc.clear();
    sc.addFile(song.audioPath, false, 1.0);
    _vocalId = -1;
    sc.seekSec(0);
    if (!v.startRecord()) {
      _snack(tr('Could not open the microphone.'));
      sc.stop(); AudioBus.instance.release(_busStop);
      return;
    }
    sc.play();
    if (!mounted) return;
    setState(() { _rec = _KRec.recording; _recElapsed = 0; _pos = 0; });
    _startSceneTicker();
  }

  void _stopRecording() {
    _sceneTicker?.cancel();
    _scene?.stop();
    _voice?.stopRecord();
    _take = _voice?.copyTake() ?? Float32List(0);
    AudioBus.instance.release(_busStop);
    if (_take.isEmpty) {
      _snack(tr('No audio was captured. Check your microphone.'));
      setState(() => _rec = _KRec.off);
      return;
    }
    setState(() { _rec = _KRec.recorded; _pos = 0; _prevPlaying = false; });
    _rebuildMix();
  }

  // Shift the vocal by _syncMs to line it up with the backing (capture latency).
  Float32List _applySync(Float32List take, int sr, int syncMs) {
    final shift = (syncMs * sr / 1000).round();
    if (shift == 0) return take;
    if (shift > 0) { // vocal earlier: drop the head
      return shift >= take.length ? Float32List(0) : Float32List.sublistView(take, shift);
    }
    final pad = -shift; // vocal later: pad silence at the head
    final out = Float32List(pad + take.length);
    out.setRange(pad, pad + take.length, take);
    return out;
  }

  Future<void> _rebuildMix() async {
    final song = _current; final sc = _scene;
    if (song == null || sc == null || _take.isEmpty) return;
    sc.stop(); sc.clear();
    if (mounted) setState(() => _prevPlaying = false);
    final adj = _applySync(_take, _takeSr, _syncMs);
    _vocalPath = await saveVoiceWav(adj, _takeSr, 'karaoke_perf_${song.id}');
    sc.addFile(song.audioPath, false, 1.0);
    _vocalId = sc.addFile(_vocalPath!, false, _vocalLevel);
    sc.seekSec(0);
    if (mounted) setState(() => _pos = 0);
  }

  void _playPreview() {
    final sc = _scene;
    if (sc == null || _vocalId < 0) return;
    AudioBus.instance.claim(_busStop);
    sc.seekSec(0);
    sc.play();
    setState(() { _prevPlaying = true; _pos = 0; });
    _startSceneTicker();
  }

  void _stopPreview() {
    _scene?.stop();
    _sceneTicker?.cancel();
    AudioBus.instance.release(_busStop);
    setState(() { _prevPlaying = false; _pos = 0; });
  }

  Future<void> _savePerformance() async {
    final song = _current; final sc = _scene;
    if (song == null || sc == null || _vocalId < 0) return;
    if (_prevPlaying) _stopPreview();
    await _rebuildMix(); // bake current sync/level
    final secs = (_dur > 0 ? _dur : _take.length / _takeSr) + 0.5;
    if (!mounted) return;
    await runExportFlow(context,
      defaultName: '${song.title} (karaoke)',
      fixedSeconds: secs,
      sheetTitle: tr('Save your performance'),
      sheetSubtitle: tr('Mixes your voice with the track into an MP3.'),
      export: (path, seconds, br) => sc.exportMp3Async(path, seconds, bitrateKbps: br));
  }

  void _discardPerformance() {
    _scene?.stop();
    _sceneTicker?.cancel();
    AudioBus.instance.release(_busStop);
    setState(() { _rec = _KRec.off; _take = Float32List(0); _vocalId = -1; _prevPlaying = false; _pos = 0; });
  }

  void _startSceneTicker() {
    _sceneTicker?.cancel();
    _sceneTicker = Timer.periodic(const Duration(milliseconds: 60), (_) {
      final sc = _scene; if (sc == null) return;
      final pos = sc.positionSec;
      final playing = sc.isPlaying;
      if (_hasCdg) {
        _cdg.seekTo((pos * CdgRenderer.packetsPerSecond).floor());
        _renderCdgFrame();
      } else if (_lyrics.isNotEmpty) {
        final active = activeLineIndex(_lyrics, (pos * 1000).round());
        if (active != _active) { _active = active; _scrollTo(active); }
      }
      // SceneEngine likewise never reports "finished" — detect by position.
      final ended = _dur > 0.5 && pos >= _dur - 0.25;
      if (_rec == _KRec.recording) {
        _recElapsed = _voice?.recordedSeconds ?? pos;
        if (ended || !playing) { _stopRecording(); return; }
        if (mounted) setState(() {});
      } else { // preview
        if (ended || !playing) {
          _sceneTicker?.cancel();
          sc.stop();
          AudioBus.instance.release(_busStop);
          if (mounted) setState(() { _prevPlaying = false; _pos = 0; });
          return;
        }
        if (mounted) setState(() => _pos = pos);
      }
    });
  }

  // ---- set list CRUD ----
  Future<String?> _promptName(String title, {String initial = ''}) async {
    final ctrl = TextEditingController(text: initial);
    return showDialog<String>(context: context, builder: (c) => AlertDialog(
      title: Text(title),
      content: TextField(controller: ctrl, autofocus: true,
          decoration: InputDecoration(hintText: tr('Name')), textCapitalization: TextCapitalization.words),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Cancel'))),
        FilledButton(onPressed: () => Navigator.pop(c, ctrl.text.trim()), child: Text(tr('Save'))),
      ],
    ));
  }

  Future<void> _createPlaylist() async {
    final name = await _promptName(tr('New set list'));
    if (name == null || name.isEmpty) return;
    final l = KaraokePlaylist(id: 'p${DateTime.now().millisecondsSinceEpoch}', name: name);
    if (!mounted) return;
    setState(() => _playlists = [..._playlists, l]);
    await _store.savePlaylists(_playlists);
  }

  Future<void> _renamePlaylist(KaraokePlaylist l) async {
    final name = await _promptName(tr('Rename set list'), initial: l.name);
    if (name == null || name.isEmpty) return;
    if (!mounted) return;
    setState(() => l.name = name);
    await _store.savePlaylists(_playlists);
  }

  Future<void> _deletePlaylist(KaraokePlaylist l) async {
    setState(() { _playlists = _playlists.where((x) => x.id != l.id).toList(); if (_openList?.id == l.id) _openList = null; });
    await _store.savePlaylists(_playlists);
  }

  Future<void> _addSongToList(KaraokeSong s) async {
    if (_playlists.isEmpty) { await _createPlaylist(); if (_playlists.isEmpty) return; }
    if (!mounted) return;
    await showModalBottomSheet<void>(context: context, showDragHandle: true, builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(padding: const EdgeInsets.all(16),
            child: Text(tr('Add to set list'), style: const TextStyle(fontWeight: FontWeight.w600))),
        for (final l in _playlists)
          ListTile(
            leading: const Icon(Icons.queue_music, color: _accent),
            title: Text(l.name),
            trailing: l.songIds.contains(s.id) ? const Icon(Icons.check, color: _accent, size: 18) : null,
            onTap: () async {
              if (!l.songIds.contains(s.id)) { setState(() => l.songIds.add(s.id)); await _store.savePlaylists(_playlists); }
              if (c.mounted) Navigator.pop(c);
              _snack('${tr('Added to')} ${l.name}');
            },
          ),
        ListTile(leading: const Icon(Icons.add), title: Text(tr('New set list')),
            onTap: () async { if (c.mounted) Navigator.pop(c); await _createPlaylist(); if (mounted) _addSongToList(s); }),
      ]),
    ));
  }

  Future<void> _removeFromList(KaraokePlaylist l, String songId) async {
    setState(() => l.songIds.remove(songId));
    await _store.savePlaylists(_playlists);
  }

  Future<void> _saveSoundToList(KaraokePlaylist l) async {
    l.tuning = _tuning; l.eq = List<double>.of(_eq); l.space = _space;
    await _store.savePlaylists(_playlists);
    _snack('${tr('Set list sound saved:')} ${l.name}');
  }

  Future<void> _clearListSound(KaraokePlaylist l) async {
    setState(() { l.tuning = null; l.eq = null; l.space = null; });
    await _store.savePlaylists(_playlists);
  }

  static String _fmt(double s) {
    if (s.isNaN || s < 0) s = 0;
    return '${s ~/ 60}:${(s % 60).floor().toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    if (!Entitlements.instance.isFull) {
      return const LockedModule(icon: Icons.lyrics, title: 'Pocket Karaoke',
          blurb: 'Sing along to your own karaoke songs. Unlock to play.');
    }
    if (_loadError != null) {
      return Center(child: Padding(padding: const EdgeInsets.all(24),
          child: Text('${tr('Audio engine unavailable')}\n$_loadError', textAlign: TextAlign.center)));
    }
    return _current == null ? _libraryView() : _playerView();
  }

  // ---- library screen ----
  Widget _libraryView() {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: SegmentedButton<bool>(
          segments: [
            ButtonSegment(value: false, label: Text(tr('Songs')), icon: const Icon(Icons.library_music_outlined, size: 18)),
            ButtonSegment(value: true, label: Text(tr('Set lists')), icon: const Icon(Icons.queue_music, size: 18)),
          ],
          selected: {_showLists},
          onSelectionChanged: (s) => setState(() { _showLists = s.first; _openList = null; }),
          showSelectedIcon: false,
        ),
      ),
      if (_importing) const LinearProgressIndicator(minHeight: 2),
      const Divider(height: 12),
      Expanded(child: _showLists
          ? (_openList == null ? _setListsList() : _playlistDetail(_openList!))
          : _songsList()),
    ]);
  }

  Widget _songsList() {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        // Spec #19: equal-width import pair (44dp, 12dp gap).
        child: Column(children: [
          Row(children: [
            Expanded(child: SizedBox(height: 44, child: FilledButton.tonalIcon(
                style: FilledButton.styleFrom(backgroundColor: kTonalContainer, foregroundColor: kTonalLabel),
                onPressed: _importing ? null : _importFiles,
                icon: const Icon(Icons.upload_file, size: 18), label: Text(tr('Import songs'))))),
            const SizedBox(width: 12),
            Expanded(child: SizedBox(height: 44, child: OutlinedButton.icon(
                onPressed: _importing ? null : _importZip,
                icon: const Icon(Icons.folder_zip_outlined, size: 18), label: Text(tr('Import .zip'))))),
          ]),
          if (Entitlements.isDesktop) ...[
            const SizedBox(height: 8),
            SizedBox(width: double.infinity, height: 44, child: OutlinedButton.icon(
                onPressed: _importing ? null : _importFolder,
                icon: const Icon(Icons.folder_open, size: 18), label: Text(tr('Import folder')))),
          ],
        ]),
      ),
      Expanded(
        child: _library.isEmpty
            ? Center(child: Padding(padding: const EdgeInsets.all(28),
                child: Text(tr('Import a folder, some files, or a .zip of karaoke songs (.cdg + .mp3). They get paired and stored, so tapping a song just loads and plays.'),
                    textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54, height: 1.4))))
            // Spec #18: 56dp tiles, purple leading icon, hairline dividers.
            : ListView.separated(
                itemCount: _library.length,
                separatorBuilder: (sc, si) => Container(height: 1, color: Colors.white.withValues(alpha: 0.08)),
                itemBuilder: (c, i) {
                  final s = _library[i];
                  return SizedBox(height: 56, child: ListTile(
                    leading: Icon(s.hasCdg ? Icons.queue_music : Icons.lyrics_outlined, size: 22, color: _accent),
                    title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14, color: Colors.white)),
                    subtitle: s.tuning != null || s.eq != null
                        ? Text(tr('Saved tuning & EQ'), style: const TextStyle(fontSize: 11, color: Colors.white38))
                        : null,
                    onTap: () => _openSong(s),
                    trailing: PopupMenuButton<String>(
                      icon: const Icon(Icons.more_vert, size: 20, color: Colors.white38),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                      onSelected: (v) async {
                        if (v == 'add') { await _addSongToList(s); }
                        else if (v == 'del') { await _store.remove(s, _library); if (mounted) setState(() {}); }
                      },
                      itemBuilder: (m) => [
                        PopupMenuItem(value: 'add', child: Row(children: [const Icon(Icons.playlist_add, size: 18), const SizedBox(width: 10), Text(tr('Add to set list'))])),
                        PopupMenuItem(value: 'del', child: Row(children: [const Icon(Icons.delete_outline, size: 18), const SizedBox(width: 10), Text(tr('Remove from library'))])),
                      ],
                    ),
                  ));
                },
              ),
      ),
    ]);
  }

  Widget _setListsList() {
    return Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Align(alignment: Alignment.centerLeft,
          child: FilledButton.tonalIcon(onPressed: _createPlaylist,
              icon: const Icon(Icons.add, size: 18), label: Text(tr('New set list'))))),
      Expanded(
        child: _playlists.isEmpty
            ? Center(child: Padding(padding: const EdgeInsets.all(28),
                child: Text(tr('Make a set list to queue songs for a session — and give the whole list its own tuning, EQ and room.'),
                    textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54, height: 1.4))))
            : ListView.builder(
                itemCount: _playlists.length,
                itemBuilder: (c, i) {
                  final l = _playlists[i];
                  final n = l.songIds.length;
                  return ListTile(
                    leading: const Icon(Icons.queue_music, color: _accent),
                    title: Text(l.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text('$n ${n == 1 ? tr('song') : tr('songs')}${l.hasSettings ? ' · ${tr('custom sound')}' : ''}',
                        style: const TextStyle(fontSize: 11, color: Colors.white38)),
                    onTap: () => setState(() => _openList = l),
                    trailing: const Icon(Icons.chevron_right, color: Colors.white38),
                  );
                },
              ),
      ),
    ]);
  }

  Widget _playlistDetail(KaraokePlaylist l) {
    final songs = _songsOf(l);
    return Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(4, 0, 12, 0),
        child: Row(children: [
          IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => setState(() => _openList = null), tooltip: tr('Back')),
          Expanded(child: Text(l.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis)),
          IconButton(icon: const Icon(Icons.edit_outlined, size: 20), onPressed: () => _renamePlaylist(l), tooltip: tr('Rename set list')),
          IconButton(icon: const Icon(Icons.delete_outline, size: 20), onPressed: () async {
            await _deletePlaylist(l);
          }, tooltip: tr('Delete set list')),
        ]),
      ),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: _accent, foregroundColor: const Color(0xFF0B0D18)),
            onPressed: songs.isEmpty ? null : () => _playList(l),
            icon: const Icon(Icons.play_arrow), label: Text(tr('Play set list'))),
          const Spacer(),
          if (l.hasSettings)
            TextButton(onPressed: () => _clearListSound(l), child: Text(tr('Clear sound'))),
        ]),
      ),
      Padding(padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
        child: Align(alignment: Alignment.centerLeft, child: Text(
          l.hasSettings
              ? '${tr('This set list has its own tuning, EQ & room.')} '
              : tr('Tip: open a song, dial the Tune & EQ, then use "Save sound to this set list".'),
          style: const TextStyle(fontSize: 11, color: Colors.white38, height: 1.3)))),
      const Divider(height: 8),
      Expanded(
        child: songs.isEmpty
            ? Center(child: Padding(padding: const EdgeInsets.all(24),
                child: Text(tr('No songs yet. Add songs from the Songs tab (⋮ → Add to set list).'),
                    textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54))))
            // Drag the handle to rearrange the set list; order persists.
            : ReorderableListView.builder(
                buildDefaultDragHandles: false,
                itemCount: songs.length,
                // (adjusted-index callback: newIndex is already the final slot)
                onReorderItem: (from, to) async {
                  final visible = [for (final x in songs) x.id];
                  final moved = visible.removeAt(from);
                  visible.insert(to, moved);
                  final visibleSet = visible.toSet();
                  l.songIds
                    ..removeWhere(visibleSet.contains)
                    ..insertAll(0, visible);
                  await _store.savePlaylists(_playlists);
                  if (mounted) setState(() {});
                },
                itemBuilder: (c, i) {
                  final s = songs[i];
                  return ListTile(
                    key: ValueKey('sl-${l.id}-${s.id}'),
                    leading: Text('${i + 1}', style: const TextStyle(color: Colors.white38)),
                    title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    onTap: () => _playList(l, from: i),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(
                        icon: const Icon(Icons.remove_circle_outline, size: 20, color: Colors.white38),
                        onPressed: () => _removeFromList(l, s.id),
                      ),
                      ReorderableDragStartListener(index: i,
                          child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                            child: Icon(Icons.drag_handle, size: 20, color: Colors.white38),
                          )),
                    ]),
                  );
                },
              ),
      ),
    ]);
  }

  // ---- player screen ----
  Widget _playerView() {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 12, 0),
        child: Row(children: [
          IconButton(icon: const Icon(Icons.arrow_back), onPressed: _closeSong, tooltip: tr('Back')),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(_current!.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                maxLines: 1, overflow: TextOverflow.ellipsis),
            if (_activeList != null)
              Text('${_activeList!.name} · ${_listIndex + 1}/${_songsOf(_activeList!).length}',
                  style: const TextStyle(fontSize: 11, color: _accent), maxLines: 1, overflow: TextOverflow.ellipsis),
          ])),
        ]),
      ),
      Expanded(child: _stage()),
      if (_rec == _KRec.off) ...[_tuneEqPanel(), _transport()],
      if (_rec == _KRec.recording) _recordingBar(),
      if (_rec == _KRec.recorded) _performancePanel(),
    ]);
  }

  Widget _stage() {
    // Spec #20 + copy C3: placeholder so the pre-playback void reads intentional.
    Widget placeholder(String caption) => Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.mic, size: 48, color: Colors.white24),
          const SizedBox(height: 10),
          ConstrainedBox(constraints: const BoxConstraints(maxWidth: 230),
              child: Text(caption, textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 13, color: Colors.white54))),
        ]));
    if (_hasCdg) {
      return Container(color: Colors.black, alignment: Alignment.center,
          child: _cdgImage == null
              ? placeholder(tr('Lyrics will appear here — press Sing to start.'))
              : AspectRatio(aspectRatio: CdgRenderer.w / CdgRenderer.h,
                  child: RawImage(image: _cdgImage, fit: BoxFit.contain, filterQuality: FilterQuality.none)));
    }
    if (_lyrics.isNotEmpty) return _lyricsView();
    return placeholder(tr('No lyrics for this song — the music will still play.'));
  }

  Widget _lyricsView() {
    final pad = MediaQuery.sizeOf(context).height * 0.28;
    return SingleChildScrollView(
      controller: _scroll,
      padding: EdgeInsets.symmetric(vertical: pad, horizontal: 20),
      child: Column(children: [
        for (int i = 0; i < _lyrics.length; i++)
          Padding(key: _keys[i], padding: const EdgeInsets.symmetric(vertical: 7),
            child: Text(_lyrics[i].text.isEmpty ? '♪' : _lyrics[i].text, textAlign: TextAlign.center,
                style: TextStyle(fontSize: i == _active ? 23 : 16, height: 1.3,
                    fontWeight: i == _active ? FontWeight.bold : FontWeight.w400,
                    color: i == _active ? _accent : Colors.white38))),
      ]),
    );
  }

  Widget _tuneEqPanel() {
    // The expanded content is taller than most phone screens, and the player
    // column doesn't scroll — so the panel gets a bounded height with its OWN
    // scroll. Everything stays reachable and the transport stays on screen.
    final maxH = MediaQuery.sizeOf(context).height * 0.42;
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
        leading: const Icon(Icons.tune, size: 20, color: _accent),
        title: Text(tr('Tune & EQ'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        childrenPadding: EdgeInsets.zero,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxH),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Column(children: [
                // Spec #22: structured panel — micro-labels, 4-col preset grid,
                // sliders in their own sub-card.
                MicroLabel(tr('Hertz tuning'), top: 0),
                Row(children: [
                  for (final t in const [[432, 'Corrected'], [440, 'Standard']]) ...[
                    if (t[0] == 440) const SizedBox(width: 8),
                    Expanded(child: SizedBox(height: 38, child: SelectCell(
                        label: '${t[0]} · ${tr(t[1] as String)}',
                        selected: _tuning == t[0],
                        onTap: () => _setTuning(t[0] as int)))),
                  ],
                ]),
                MicroLabel(tr('EQ presets'), top: 16),
                SelectGrid(columns: 4, cellHeight: 38, children: [
                  for (final p in kBuiltInEqPresets)
                    SelectCell(label: p.name, selected: _eqMatches(p.gains), onTap: () => _applyEq(p.gains)),
                ]),
                Card(
                  margin: const EdgeInsets.only(top: 12),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 6, 8, 10),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      for (var i = 0; i < 6; i++)
                        Expanded(child: Column(children: [
                          SizedBox(height: 90, child: RotatedBox(quarterTurns: 3, child: Slider(value: _eq[i], min: -12, max: 12,
                              onChanged: (v) { setState(() => _eq[i] = v); _engine?.setEqBand(i, v); }))),
                          const SizedBox(height: 8),
                          Text(_eqLabels[i], style: const TextStyle(fontSize: 11, color: Colors.white54)),
                        ])),
                    ]),
                  ),
                ),
                MicroLabel(tr('Headspace · room'), top: 16),
                Align(alignment: Alignment.centerLeft, child: Text(tr('Adds a sense of room to make it sound fuller.'), style: const TextStyle(fontSize: 10, color: Colors.white38))),
                const SizedBox(height: 6),
                Wrap(spacing: 8, runSpacing: 4, children: [
                  for (final r in _rooms)
                    ChoiceChip(label: Text(tr(r.$1)), selected: (_space - r.$2).abs() < 0.01,
                        onSelected: (_) => _setRoom(r.$2)),
                ]),
                const SizedBox(height: 8),
                SizedBox(width: double.infinity, child: FilledButton.tonalIcon(
                    onPressed: _saveForSong, icon: const Icon(Icons.save_outlined, size: 18),
                    label: Text(tr('Save tuning & EQ for this song')))),
                if (_activeList != null) ...[
                  const SizedBox(height: 6),
                  SizedBox(width: double.infinity, child: OutlinedButton.icon(
                      onPressed: () => _saveSoundToList(_activeList!), icon: const Icon(Icons.queue_music, size: 18),
                      label: Text(tr('Save sound to this set list')))),
                ],
              ]),
            ),
          ),
        ],
      ),
    );
  }

  bool _eqMatches(List<double> g) { for (var i = 0; i < 6; i++) { if (_eq[i].round() != g[i].round()) return false; } return true; }

  Widget _transport() {
    final dur = _dur > 0 ? _dur : 0.0;
    final pos = _pos.clamp(0.0, dur);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: Column(children: [
        Row(children: [
          Text(_fmt(pos), style: const TextStyle(fontSize: 11, color: Colors.white54)),
          Expanded(child: Slider(value: pos, min: 0, max: dur <= 0 ? 1 : dur,
              onChanged: dur <= 0 ? null : (v) => setState(() => _pos = v),
              onChangeEnd: dur <= 0 ? null : _seek)),
          Text(_fmt(dur), style: const TextStyle(fontSize: 11, color: Colors.white54)),
        ]),
        // Spec #21: standardized Sing (52dp primary) + disciplined Record.
        Row(children: [
          Expanded(child: PrimaryButton(
            label: _playing ? tr('Pause') : tr('Sing'),
            icon: _playing ? Icons.pause : Icons.play_arrow,
            onPressed: _togglePlay,
          )),
          const SizedBox(width: 12),
          Expanded(child: SizedBox(height: 52, child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: Color(0x99E5484D)),
              foregroundColor: const Color(0xFFE5484D),
              shape: const StadiumBorder(),
              textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            onPressed: _startRecording,
            icon: const Icon(Icons.fiber_manual_record, size: 12),
            label: Text(tr('Record')),
          ))),
        ]),
      ]),
    );
  }

  // ---- record mode ----
  Widget _recordingBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          const Icon(Icons.fiber_manual_record, size: 14, color: Color(0xFFE5484D)),
          const SizedBox(width: 8),
          Text('${tr('Recording')} · ${_fmt(_recElapsed)}',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        ]),
        const SizedBox(height: 4),
        Text(tr('Sing along — the track is playing. Tap Stop when you\'re done.'),
            textAlign: TextAlign.center, style: const TextStyle(fontSize: 11, color: Colors.white38)),
        const SizedBox(height: 8),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE5484D), foregroundColor: Colors.white),
          onPressed: _stopRecording,
          icon: const Icon(Icons.stop),
          label: Text(tr('Stop')),
        ),
      ]),
    );
  }

  Widget _performancePanel() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr('Your performance'), textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Row(children: [
          Text(tr('Voice level'), style: const TextStyle(fontSize: 11, color: Colors.white54)),
          Expanded(child: Slider(value: _vocalLevel, min: 0.2, max: 2.0,
              onChanged: (v) { setState(() => _vocalLevel = v); if (_vocalId >= 0) _scene?.setLayerLevel(_vocalId, v); })),
        ]),
        Row(children: [
          Text(tr('Sync'), style: const TextStyle(fontSize: 11, color: Colors.white54)),
          Expanded(child: Slider(value: _syncMs.toDouble(), min: -300, max: 300, divisions: 60,
              label: '$_syncMs ms',
              onChanged: (v) => setState(() => _syncMs = v.round()),
              onChangeEnd: (_) => _rebuildMix())),
          Text('$_syncMs ms', style: const TextStyle(fontSize: 11, color: Colors.white54)),
        ]),
        Align(alignment: Alignment.centerLeft, child: Text(
            tr('If your voice sounds ahead of or behind the music, nudge Sync until it lines up.'),
            style: const TextStyle(fontSize: 10, color: Colors.white38, height: 1.3))),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: _accent, foregroundColor: const Color(0xFF0B0D18)),
            onPressed: _prevPlaying ? _stopPreview : _playPreview,
            icon: Icon(_prevPlaying ? Icons.stop : Icons.play_arrow),
            label: Text(_prevPlaying ? tr('Stop') : tr('Play back')),
          )),
          const SizedBox(width: 8),
          Expanded(child: FilledButton.tonalIcon(
            onPressed: _savePerformance,
            icon: const Icon(Icons.save_alt, size: 18),
            label: Text(tr('Save to phone')),
          )),
        ]),
        const SizedBox(height: 6),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          TextButton.icon(onPressed: () { _discardPerformance(); _startRecording(); },
              icon: const Icon(Icons.mic, size: 18), label: Text(tr('Re-record'))),
          TextButton.icon(onPressed: _discardPerformance,
              icon: const Icon(Icons.delete_outline, size: 18), label: Text(tr('Discard'))),
        ]),
      ]),
    );
  }
}

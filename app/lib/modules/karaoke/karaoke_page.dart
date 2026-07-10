import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import '../../audio/sg_music_ffi.dart';
import '../../audio/audio_bus.dart';
import '../../brand.dart';
import '../../entitlements.dart';
import '../../upgrade.dart';
import '../../l10n/l10n.dart';
import '../tune/eq_preset.dart' show kBuiltInEqPresets;
import 'cdg.dart';
import 'lrc.dart';
import 'karaoke_library.dart';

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
  KaraokeSong? _current;
  bool _importing = false;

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

  late final VoidCallback _busStop = _stopForBus;

  @override
  void initState() {
    super.initState();
    try { _engine = SgMusicEngine(); } catch (e) { _loadError = '$e'; }
    _store.load().then((l) { if (mounted) setState(() => _library = l); });
    Entitlements.instance.addListener(_onEnt);
    LocaleController.instance.addListener(_onEnt);
  }

  void _onEnt() { if (mounted) setState(() {}); }

  @override
  void dispose() {
    _ticker?.cancel();
    Entitlements.instance.removeListener(_onEnt);
    LocaleController.instance.removeListener(_onEnt);
    AudioBus.instance.release(_busStop);
    _engine?.dispose();
    _cdgImage?.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _stopForBus() {
    _engine?.pause();
    _ticker?.cancel();
    if (mounted) setState(() => _playing = false);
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
  Future<void> _openSong(KaraokeSong s) async {
    final e = _engine;
    if (e == null) return;
    _ticker?.cancel();
    AudioBus.instance.release(_busStop);
    if (!e.load(s.audioPath)) { _snack(tr('Could not load that song.')); return; }
    _hasCdg = false; _lyrics = const []; _cdgImage = null; _active = -1;
    if (s.cdgPath != null) {
      try { _cdg.load(await File(s.cdgPath!).readAsBytes()); _hasCdg = true; } catch (_) {}
    } else if (s.lrcPath != null) {
      try { final lines = parseLrc(await File(s.lrcPath!).readAsString()); if (lines.isNotEmpty) _setLyrics(lines); } catch (_) {}
    }
    // apply this song's saved tuning + EQ + room
    _tuning = s.tuning ?? 440;
    for (var i = 0; i < 6; i++) { _eq[i] = (s.eq != null && i < s.eq!.length) ? s.eq![i] : 0; }
    _space = s.space ?? 0;
    e.tuning = _tuning.toDouble();
    for (var i = 0; i < 6; i++) { e.setEqBand(i, _eq[i]); }
    e.spatial = _space > 0;
    e.spatialMovement = _space;
    setState(() { _current = s; _dur = e.duration; _pos = 0; _playing = false; });
    if (_hasCdg) { _cdg.seekTo(0); _renderCdgFrame(); }
  }

  void _closeSong() {
    _engine?.pause();
    _ticker?.cancel();
    AudioBus.instance.release(_busStop);
    setState(() { _current = null; _playing = false; });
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
      if (mounted) setState(() { _pos = pos; _dur = e.duration; if (!playing) _playing = false; });
      if (!playing) _ticker?.cancel();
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
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('Your karaoke songs'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 4, children: [
            FilledButton.tonalIcon(onPressed: _importing ? null : _importFiles,
                icon: const Icon(Icons.upload_file, size: 18), label: Text(tr('Import songs'))),
            OutlinedButton.icon(onPressed: _importing ? null : _importZip,
                icon: const Icon(Icons.folder_zip_outlined, size: 18), label: Text(tr('Import .zip'))),
            if (Entitlements.isDesktop)
              OutlinedButton.icon(onPressed: _importing ? null : _importFolder,
                  icon: const Icon(Icons.folder_open, size: 18), label: Text(tr('Import folder'))),
          ]),
        ]),
      ),
      if (_importing) const LinearProgressIndicator(minHeight: 2),
      const Divider(height: 12),
      Expanded(
        child: _library.isEmpty
            ? Center(child: Padding(padding: const EdgeInsets.all(28),
                child: Text(tr('Import a folder, some files, or a .zip of karaoke songs (.cdg + .mp3). They get paired and stored, so tapping a song just loads and plays.'),
                    textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54, height: 1.4))))
            : ListView.builder(
                itemCount: _library.length,
                itemBuilder: (c, i) {
                  final s = _library[i];
                  return ListTile(
                    leading: Icon(s.hasCdg ? Icons.queue_music : Icons.lyrics_outlined, color: _accent),
                    title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: s.tuning != null || s.eq != null
                        ? Text(tr('Saved tuning & EQ'), style: const TextStyle(fontSize: 11, color: Colors.white38))
                        : null,
                    onTap: () => _openSong(s),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline, size: 20, color: Colors.white38),
                      onPressed: () async { await _store.remove(s, _library); if (mounted) setState(() {}); },
                    ),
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
          Expanded(child: Text(_current!.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              maxLines: 1, overflow: TextOverflow.ellipsis)),
        ]),
      ),
      Expanded(child: _stage()),
      _tuneEqPanel(),
      _transport(),
    ]);
  }

  Widget _stage() {
    if (_hasCdg) {
      return Container(color: Colors.black, alignment: Alignment.center,
          child: _cdgImage == null ? const SizedBox.shrink()
              : AspectRatio(aspectRatio: CdgRenderer.w / CdgRenderer.h,
                  child: RawImage(image: _cdgImage, fit: BoxFit.contain, filterQuality: FilterQuality.none)));
    }
    if (_lyrics.isNotEmpty) return _lyricsView();
    return Center(child: Padding(padding: const EdgeInsets.all(24),
        child: Text(tr('No lyrics for this song — the music will still play.'),
            textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54))));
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
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
        leading: const Icon(Icons.tune, size: 20, color: _accent),
        title: Text(tr('Tune & EQ'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        children: [
          Align(alignment: Alignment.centerLeft, child: Text(tr('Hertz tuning'), style: const TextStyle(fontSize: 11, color: Colors.white54))),
          Wrap(spacing: 8, children: [
            for (final t in const [[432, 'Corrected'], [440, 'Standard']])
              ChoiceChip(label: Text('${t[0]} · ${tr(t[1] as String)}'), selected: _tuning == t[0],
                  onSelected: (_) => _setTuning(t[0] as int)),
          ]),
          const SizedBox(height: 6),
          Align(alignment: Alignment.centerLeft, child: Text(tr('EQ presets'), style: const TextStyle(fontSize: 11, color: Colors.white54))),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final p in kBuiltInEqPresets)
              ChoiceChip(label: Text(p.name), selected: _eqMatches(p.gains), onSelected: (_) => _applyEq(p.gains)),
          ]),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (var i = 0; i < 6; i++)
              Expanded(child: Column(children: [
                SizedBox(height: 90, child: RotatedBox(quarterTurns: 3, child: Slider(value: _eq[i], min: -12, max: 12,
                    onChanged: (v) { setState(() => _eq[i] = v); _engine?.setEqBand(i, v); }))),
                Text(_eqLabels[i], style: const TextStyle(fontSize: 10, color: Colors.white54)),
              ])),
          ]),
          const SizedBox(height: 6),
          Align(alignment: Alignment.centerLeft, child: Text(tr('Headspace · room'), style: const TextStyle(fontSize: 11, color: Colors.white54))),
          const SizedBox(height: 2),
          Align(alignment: Alignment.centerLeft, child: Text(tr('Adds a sense of room to make it sound fuller.'), style: const TextStyle(fontSize: 10, color: Colors.white38))),
          const SizedBox(height: 4),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final r in _rooms)
              ChoiceChip(label: Text(tr(r.$1)), selected: (_space - r.$2).abs() < 0.01,
                  onSelected: (_) => _setRoom(r.$2)),
          ]),
          const SizedBox(height: 8),
          SizedBox(width: double.infinity, child: FilledButton.tonalIcon(
              onPressed: _saveForSong, icon: const Icon(Icons.save_outlined, size: 18),
              label: Text(tr('Save tuning & EQ for this song')))),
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
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: _accent, foregroundColor: const Color(0xFF0B0D18)),
          onPressed: _togglePlay,
          icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
          label: Text(_playing ? tr('Pause') : tr('Sing')),
        ),
      ]),
    );
  }
}

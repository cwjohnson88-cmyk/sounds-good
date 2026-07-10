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
import 'cdg.dart';
import 'lrc.dart';

const Color _accent = kBrandPurple;

/// Pocket Karaoke: play one of your karaoke songs and follow the words.
/// Two content types are supported:
///  - CD+G (.cdg + .mp3) — the standard karaoke format; renders the real karaoke
///    graphics (lyrics + sung/upcoming colour wipe) synced to the song.
///  - .lrc timed text lyrics — scroll + highlight the current line.
/// (Recording your voice + tuned mix comes in a later phase.)
class KaraokePage extends StatefulWidget {
  const KaraokePage({super.key});
  @override
  State<KaraokePage> createState() => _KaraokePageState();
}

class _KaraokePageState extends State<KaraokePage> {
  SgMusicEngine? _engine;
  String? _loadError;
  String? _songName;
  bool _playing = false;
  double _pos = 0, _dur = 0;
  Timer? _ticker;

  // CD+G mode
  final CdgRenderer _cdg = CdgRenderer();
  bool _hasCdg = false;
  ui.Image? _cdgImage;

  // .lrc mode
  List<LyricLine> _lyrics = const [];
  List<GlobalKey> _keys = const [];
  int _active = -1;
  final ScrollController _scroll = ScrollController();

  late final VoidCallback _busStop = _stopForBus;

  @override
  void initState() {
    super.initState();
    try { _engine = SgMusicEngine(); } catch (e) { _loadError = '$e'; }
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

  // ---- loading ----
  Future<void> _pickCdg() async {
    const group = XTypeGroup(label: 'karaoke', extensions: ['cdg']);
    final f = await openFile(acceptedTypeGroups: [group]);
    if (f == null) return;
    try {
      _cdg.load(await f.readAsBytes());
    } catch (_) {
      _snack(tr('Could not read that karaoke file.'));
      return;
    }
    setState(() { _hasCdg = true; _lyrics = const []; _cdgImage = null; });
    // Desktop: auto-load the matching .mp3 sitting next to the .cdg.
    final loaded = await _tryLoadSibling(f.path, 'mp3');
    if (!loaded) {
      _snack(tr('Karaoke loaded — now pick the matching song (.mp3).'));
    } else {
      _renderCdgFrame();
    }
  }

  Future<bool> _tryLoadSibling(String p, String ext) async {
    try {
      final dot = p.lastIndexOf('.');
      if (dot <= 0) return false;
      final sib = File('${p.substring(0, dot)}.$ext');
      if (!await sib.exists()) return false;
      if (ext == 'mp3') {
        final e = _engine;
        if (e == null || !e.load(sib.path)) return false;
        setState(() { _songName = _basename(sib.path); _dur = e.duration; _pos = 0; _playing = false; });
        return true;
      } else {
        final lines = parseLrc(await sib.readAsString());
        if (lines.isNotEmpty && mounted) setState(() => _setLyrics(lines));
        return lines.isNotEmpty;
      }
    } catch (_) { return false; }
  }

  Future<void> _pickSong() async {
    const group = XTypeGroup(label: 'audio', extensions: ['mp3', 'wav', 'flac', 'm4a', 'aac', 'ogg', 'opus']);
    final f = await openFile(acceptedTypeGroups: [group]);
    if (f == null) return;
    final e = _engine;
    if (e == null) return;
    if (!e.load(f.path)) { _snack(tr('Could not load that song.')); return; }
    setState(() { _songName = f.name; _dur = e.duration; _pos = 0; _playing = false; });
    if (!_hasCdg) await _tryLoadSibling(f.path, 'lrc');
  }

  Future<void> _pickLrc() async {
    const group = XTypeGroup(label: 'lyrics', extensions: ['lrc', 'txt']);
    final f = await openFile(acceptedTypeGroups: [group]);
    if (f == null) return;
    try {
      final lines = parseLrc(await File(f.path).readAsString());
      if (lines.isEmpty) { _snack(tr('No timed lyrics found in that file.')); return; }
      setState(() { _hasCdg = false; _setLyrics(lines); });
    } catch (_) {
      _snack(tr('Could not read that lyrics file.'));
    }
  }

  void _setLyrics(List<LyricLine> lines) {
    _lyrics = lines;
    _keys = List.generate(lines.length, (_) => GlobalKey());
    _active = -1;
  }

  // ---- playback ----
  void _togglePlay() {
    final e = _engine;
    if (e == null || _songName == null) return;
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
      } else {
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
    if (ctx != null) {
      Scrollable.ensureVisible(ctx, alignment: 0.5, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    }
  }

  void _seek(double s) {
    _engine?.seek(s);
    setState(() => _pos = s);
    if (_hasCdg) {
      _cdg.seekTo((s * CdgRenderer.packetsPerSecond).floor());
      _renderCdgFrame();
    } else {
      final a = activeLineIndex(_lyrics, (s * 1000).round());
      setState(() => _active = a);
      _scrollTo(a);
    }
  }

  void _snack(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  static String _basename(String p) {
    final i = p.replaceAll('\\', '/').lastIndexOf('/');
    return i >= 0 ? p.substring(i + 1) : p;
  }

  static String _fmt(double s) {
    if (s.isNaN || s < 0) s = 0;
    return '${s ~/ 60}:${(s % 60).floor().toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    if (!Entitlements.instance.isFull) {
      return const LockedModule(
        icon: Icons.lyrics,
        title: 'Pocket Karaoke',
        blurb: 'Sing along to your own karaoke songs. Unlock to play.',
      );
    }
    if (_loadError != null) {
      return Center(child: Padding(padding: const EdgeInsets.all(24),
          child: Text('${tr('Audio engine unavailable')}\n$_loadError', textAlign: TextAlign.center)));
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_songName ?? tr('Pick a karaoke song'),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                maxLines: 1, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 4, children: [
              FilledButton.tonalIcon(onPressed: _pickCdg,
                  icon: const Icon(Icons.queue_music, size: 18), label: Text(tr('Open karaoke (.cdg)'))),
              OutlinedButton.icon(onPressed: _pickSong,
                  icon: const Icon(Icons.library_music_outlined, size: 18), label: Text(tr('Pick song (.mp3)'))),
              OutlinedButton.icon(onPressed: _pickLrc,
                  icon: const Icon(Icons.lyrics_outlined, size: 18), label: Text(tr('Load lyrics (.lrc)'))),
            ]),
          ]),
        ),
        const Divider(height: 12),
        Expanded(child: _stage()),
        _transport(),
      ],
    );
  }

  Widget _stage() {
    if (_hasCdg) {
      return Container(
        color: Colors.black,
        alignment: Alignment.center,
        child: _cdgImage == null
            ? const SizedBox.shrink()
            : AspectRatio(
                aspectRatio: CdgRenderer.w / CdgRenderer.h,
                child: RawImage(image: _cdgImage, fit: BoxFit.contain, filterQuality: FilterQuality.none),
              ),
      );
    }
    if (_lyrics.isNotEmpty) return _lyricsView();
    return _empty();
  }

  Widget _empty() => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.mic_none, size: 48, color: Colors.white24),
            const SizedBox(height: 12),
            Text(tr('Open a karaoke file (.cdg with its .mp3) — the lyrics play on screen with the highlight so you can sing along. You can also load .lrc text lyrics with a song.'),
                textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54, height: 1.4)),
          ]),
        ),
      );

  Widget _lyricsView() {
    final pad = MediaQuery.sizeOf(context).height * 0.32;
    return SingleChildScrollView(
      controller: _scroll,
      padding: EdgeInsets.symmetric(vertical: pad, horizontal: 20),
      child: Column(children: [
        for (int i = 0; i < _lyrics.length; i++)
          Padding(
            key: _keys[i],
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Text(
              _lyrics[i].text.isEmpty ? '♪' : _lyrics[i].text,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: i == _active ? 23 : 16,
                height: 1.3,
                fontWeight: i == _active ? FontWeight.bold : FontWeight.w400,
                color: i == _active ? _accent : Colors.white38,
              ),
            ),
          ),
      ]),
    );
  }

  Widget _transport() {
    final dur = _dur > 0 ? _dur : 0.0;
    final pos = _pos.clamp(0.0, dur);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: Column(children: [
        Row(children: [
          Text(_fmt(pos), style: const TextStyle(fontSize: 11, color: Colors.white54)),
          Expanded(
            child: Slider(
              value: pos, min: 0, max: dur <= 0 ? 1 : dur,
              onChanged: dur <= 0 ? null : (v) => setState(() => _pos = v),
              onChangeEnd: dur <= 0 ? null : _seek,
            ),
          ),
          Text(_fmt(dur), style: const TextStyle(fontSize: 11, color: Colors.white54)),
        ]),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: _accent, foregroundColor: const Color(0xFF0B0D18)),
          onPressed: _songName == null ? null : _togglePlay,
          icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
          label: Text(_playing ? tr('Pause') : tr('Sing')),
        ),
      ]),
    );
  }
}

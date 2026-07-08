import 'dart:async';
import 'dart:io';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import '../../audio/sg_music_ffi.dart';
import '../../audio/audio_bus.dart';
import '../../brand.dart';
import '../../entitlements.dart';
import '../../upgrade.dart';
import '../../l10n/l10n.dart';
import 'lrc.dart';

const Color _accent = kBrandPurple;

/// Pocket Karaoke (Phase 1): pick one of your songs + a timed-lyrics (.lrc) file,
/// then play — the lyrics scroll and highlight in sync with the song so you can
/// sing along. Recording your voice + the tuned mix comes in a later phase.
class KaraokePage extends StatefulWidget {
  const KaraokePage({super.key});
  @override
  State<KaraokePage> createState() => _KaraokePageState();
}

class _KaraokePageState extends State<KaraokePage> {
  SgMusicEngine? _engine;
  String? _loadError;
  String? _songName;
  List<LyricLine> _lyrics = const [];
  List<GlobalKey> _keys = const [];
  bool _playing = false;
  double _pos = 0, _dur = 0;
  int _active = -1;
  Timer? _ticker;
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
    _scroll.dispose();
    super.dispose();
  }

  void _stopForBus() {
    _engine?.pause();
    _ticker?.cancel();
    if (mounted) setState(() => _playing = false);
  }

  void _setLyrics(List<LyricLine> lines) {
    _lyrics = lines;
    _keys = List.generate(lines.length, (_) => GlobalKey());
    _active = -1;
  }

  Future<void> _pickSong() async {
    const group = XTypeGroup(label: 'audio', extensions: ['mp3', 'wav', 'flac', 'm4a', 'aac', 'ogg', 'opus']);
    final f = await openFile(acceptedTypeGroups: [group]);
    if (f == null) return;
    final e = _engine;
    if (e == null) return;
    if (!e.load(f.path)) { _snack(tr('Could not load that song.')); return; }
    setState(() {
      _songName = f.name;
      _dur = e.duration;
      _pos = 0;
      _playing = false;
    });
    await _tryAutoLrc(f.path); // desktop: auto-pick a sibling .lrc
  }

  Future<void> _tryAutoLrc(String songPath) async {
    try {
      final dot = songPath.lastIndexOf('.');
      if (dot <= 0) return;
      final file = File('${songPath.substring(0, dot)}.lrc');
      if (await file.exists()) {
        final lines = parseLrc(await file.readAsString());
        if (lines.isNotEmpty && mounted) setState(() => _setLyrics(lines));
      }
    } catch (_) {/* no sibling lyrics — user can load manually */}
  }

  Future<void> _pickLrc() async {
    const group = XTypeGroup(label: 'lyrics', extensions: ['lrc', 'txt']);
    final f = await openFile(acceptedTypeGroups: [group]);
    if (f == null) return;
    try {
      final lines = parseLrc(await File(f.path).readAsString());
      if (lines.isEmpty) { _snack(tr('No timed lyrics found in that file.')); return; }
      setState(() => _setLyrics(lines));
    } catch (_) {
      _snack(tr('Could not read that lyrics file.'));
    }
  }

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
    _ticker = Timer.periodic(const Duration(milliseconds: 100), (_) {
      final e = _engine;
      if (e == null) return;
      final pos = e.position;
      final playing = e.isPlaying;
      final active = activeLineIndex(_lyrics, (pos * 1000).round());
      if (active != _active) _scrollTo(active);
      if (mounted) {
        setState(() { _pos = pos; _dur = e.duration; _active = active; if (!playing) _playing = false; });
      }
      if (!playing) _ticker?.cancel();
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
    final a = activeLineIndex(_lyrics, (s * 1000).round());
    setState(() { _pos = s; _active = a; });
    _scrollTo(a);
  }

  void _snack(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  static String _fmt(double s) {
    if (s.isNaN || s < 0) s = 0;
    final m = (s ~/ 60), sec = (s % 60).floor();
    return '$m:${sec.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    if (!Entitlements.instance.isFull) {
      return const LockedModule(
        icon: Icons.lyrics,
        title: 'Pocket Karaoke',
        blurb: 'Sing along to your own songs with scrolling lyrics. Unlock to play.',
      );
    }
    if (_loadError != null) {
      return Center(child: Padding(padding: const EdgeInsets.all(24),
          child: Text('${tr('Audio engine unavailable')}\n$_loadError', textAlign: TextAlign.center)));
    }
    return Column(
      children: [
        // Song header + pickers
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_songName ?? tr('Pick a song to sing'),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                maxLines: 1, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 4, children: [
              FilledButton.tonalIcon(onPressed: _pickSong,
                  icon: const Icon(Icons.library_music_outlined, size: 18), label: Text(tr('Pick a song'))),
              OutlinedButton.icon(onPressed: _pickLrc,
                  icon: const Icon(Icons.lyrics_outlined, size: 18), label: Text(tr('Load lyrics (.lrc)'))),
            ]),
          ]),
        ),
        const Divider(height: 12),
        // Scrolling lyrics
        Expanded(child: _lyrics.isEmpty ? _emptyLyrics() : _lyricsView()),
        // Transport
        _transport(),
      ],
    );
  }

  Widget _emptyLyrics() => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.mic_none, size: 48, color: Colors.white24),
            const SizedBox(height: 12),
            Text(tr('Load an .lrc lyrics file and the words will scroll in time as the song plays, so you can sing along.'),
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

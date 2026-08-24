import 'dart:async';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import '../../audio/sg_drift_ffi.dart';
import '../../audio/audio_bus.dart';
import '../solfeggio/solfeggio_tone.dart';
import '../chakra/chakra_tone.dart';
import '../../export/export_flow.dart';
import '../../entitlements.dart';
import '../../upgrade.dart';
import '../../l10n/l10n.dart';
import '../../widgets/polish.dart';
import '../../widgets/volume_bar.dart';
import '../../widgets/brand_footer.dart';

const _accent = Color(0xFF9D7BFF);

class _ScapeDef { final Scape scape; final String label; final IconData icon; const _ScapeDef(this.scape, this.label, this.icon); }
const _scapes = [
  _ScapeDef(Scape.rain, 'Rain', Icons.grain),
  _ScapeDef(Scape.ocean, 'Ocean', Icons.waves),
  _ScapeDef(Scape.ragingRiver, 'Raging river', Icons.water),
  _ScapeDef(Scape.babblingBrook, 'Waterfall', Icons.water_drop),
  _ScapeDef(Scape.drone, 'Warm drone', Icons.nightlight_round),
];

String _mmss(Duration d) {
  if (d.isNegative) d = Duration.zero;
  final m = d.inMinutes, s = d.inSeconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

class DriftPage extends StatefulWidget {
  const DriftPage({super.key});
  @override
  State<DriftPage> createState() => _DriftPageState();
}

class _DriftPageState extends State<DriftPage> {
  SgDriftEngine? _engine;
  String? _loadError;

  Scape _scape = Scape.rain;
  bool _scapeNone = false; // "just run my track" (no soundscape)
  double _scapeLevel = 1.0; // independent soundscape volume
  bool _space = false;      // "Space" room reverb + width
  double _spaceAmount = 0.5;
  String? _fileName;       // dropped-in track
  double _fileLevel = 0.7;
  bool _bed = false;
  int _bedBand = 0; // 0=Delta(2Hz), 1=Theta(6Hz), 2=Alpha(10Hz)
  double _bedLevel = 0.16;
  bool _toneOn = false;
  int _toneSet = 0; // 0=Solfeggio, 1=Chakra
  int _toneIndex = 0;
  double _toneLevel = 0.2;
  int _volume = 6;
  bool _playing = false;
  int _timerMin = 0; // 0 = off
  DateTime? _endAt;
  Timer? _fade, _stopTimer, _ticker;

  @override
  void initState() {
    super.initState();
    try {
      _engine = SgDriftEngine();
    } catch (e) {
      _loadError = '$e';
    }
    Entitlements.instance.addListener(_onEnt);
    LocaleController.instance.addListener(_onEnt);
  }

  void _onEnt() { if (mounted) setState(() {}); }

  @override
  void dispose() {
    Entitlements.instance.removeListener(_onEnt);
    LocaleController.instance.removeListener(_onEnt);
    _fade?.cancel();
    _stopTimer?.cancel();
    _ticker?.cancel();
    _engine?.dispose();
    super.dispose();
  }

  void _start() {
    final e = _engine;
    if (e == null) return;
    if (_scapeNone) { e.setScapeNone(); } else { e.scape = _scape; }
    e.scapeLevel = _scapeLevel;
    e.space = _space;
    e.spaceAmount = _spaceAmount;
    e.volumeLevel = volumeForEngine(_volume);
    if (_fileName != null) e.fileLevel = _fileLevel;
    _pushBed();
    _pushTone();
    if (e.play()) {
      AudioBus.instance.claim(_busStop); // stop any other page that's playing
      setState(() => _playing = true);
      _arm();
    }
  }

  late final VoidCallback _busStop = _stop;

  void _stop() {
    _fade?.cancel();
    _stopTimer?.cancel();
    _ticker?.cancel();
    _engine?.stop();
    AudioBus.instance.release(_busStop);
    setState(() { _playing = false; _endAt = null; });
  }

  void _arm() {
    _fade?.cancel();
    _stopTimer?.cancel();
    _ticker?.cancel();
    if (_timerMin <= 0 || !_playing) { setState(() => _endAt = null); return; }
    final total = _timerMin * 60;
    final taper = (total * 0.35).clamp(0, 150).toInt();
    _endAt = DateTime.now().add(Duration(seconds: total));
    _fade = Timer(Duration(seconds: total - taper), () => _engine?.beginSleepFade(taper.toDouble()));
    _stopTimer = Timer(Duration(seconds: total), _stop);
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
    setState(() {});
  }

  void _pushBed() => _engine?.setBed(_bed, const [2.0, 6.0, 10.0][_bedBand], _bedLevel);

  bool get _isCustomTimer => _timerMin > 0 && !const [10, 15, 30, 45, 60].contains(_timerMin);

  // Type in an exact sleep-timer length (minutes).
  void _editTimer() {
    final c = TextEditingController(text: _timerMin > 0 ? '$_timerMin' : '');
    showDialog(context: context, builder: (ctx) => AlertDialog(
      title: Text(tr('Custom timer')),
      content: TextField(
        controller: c, keyboardType: TextInputType.number, autofocus: true,
        decoration: InputDecoration(suffixText: tr('min'), hintText: tr('Minutes')),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel'))),
        FilledButton(
          onPressed: () {
            final v = int.tryParse(c.text.trim()) ?? 0;
            Navigator.pop(ctx);
            setState(() => _timerMin = v < 0 ? 0 : (v > 600 ? 600 : v));
            _arm();
          },
          child: Text(tr('Set')),
        ),
      ],
    ));
  }

  Future<void> _export() async {
    final e = _engine;
    if (e == null) return;
    // Stop playback + disarm the sleep timer FIRST: an armed beginSleepFade
    // firing during the offline render would fade the exported file to silence.
    _stop();
    if (_scapeNone) { e.setScapeNone(); } else { e.scape = _scape; }
    e.scapeLevel = _scapeLevel;
    e.space = _space;
    e.spaceAmount = _spaceAmount;
    e.volumeLevel = volumeForEngine(_volume);
    _pushBed();
    _pushTone();
    if (_fileName != null) e.fileLevel = _fileLevel;
    await runExportFlow(context,
        defaultName: 'My sleep track',
        export: (path, secs, br) => e.exportMp3Async(path, secs, bitrateKbps: br));
    if (mounted) setState(() { _playing = false; _endAt = null; });
  }

  // Drop in your own meditation track — overlay it under the soundscape/bed/tone,
  // or pick the "None" soundscape to just run your track with optional layers.
  Future<void> _loadFile() async {
    final f = await openFile(acceptedTypeGroups: const [
      XTypeGroup(label: 'Audio', extensions: ['mp3', 'wav', 'flac', 'm4a', 'ogg', 'aac']),
    ]);
    if (f == null) return;
    if (_engine?.loadFile(f.path) == true) {
      _engine?.fileLevel = _fileLevel;
      if (!mounted) return;
      setState(() => _fileName = f.name);
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr("Couldn't read that file."))));
    }
  }

  void _clearFile() {
    _engine?.clearFile();
    setState(() => _fileName = null);
  }

  double _toneHz() => _toneSet == 0
      ? kSolfeggioTones[_toneIndex].hz.toDouble()
      : kChakraTones[_toneIndex].hz.toDouble();

  void _pushTone() => _engine?.setTone(_toneOn ? _toneHz() : 0.0, _toneLevel);

  List<DropdownMenuItem<int>> _toneItems() {
    if (_toneSet == 0) {
      return [
        for (var i = 0; i < kSolfeggioTones.length; i++)
          DropdownMenuItem(value: i, child: Text('${kSolfeggioTones[i].hz} Hz · ${tr(kSolfeggioTones[i].label)}')),
      ];
    }
    return [
      for (var i = 0; i < kChakraTones.length; i++)
        DropdownMenuItem(value: i, child: Text('${kChakraTones[i].hz} Hz · ${tr(kChakraTones[i].chakra)}')),
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (_loadError != null) {
      return Center(child: Padding(padding: const EdgeInsets.all(24),
          child: Text('Native audio core failed to load:\n\n$_loadError', textAlign: TextAlign.center)));
    }
    final remaining = (_endAt != null && _playing) ? _endAt!.difference(DateTime.now()) : null;

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(tr('Designed to help you wind down and drift off.'), style: const TextStyle(color: Colors.white70)),
        const SizedBox(height: 16),

        // Spec #26/#27: one SOUNDSCAPE card — uniform 3-col grid with the
        // "None" dashed cell as the 6th tile, level row inside the card.
        Card(child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            MicroLabel(tr('Soundscape'), top: 0),
            SelectGrid(columns: 3, cellHeight: 92, children: [
              for (final s in _scapes)
                SelectTile(
                  label: tr(s.label),
                  icon: s.icon,
                  selected: !_scapeNone && _scape == s.scape,
                  onTap: () {
                    if (s.scape == Scape.drone && !isFull) { showUpgradeSheet(context); return; }
                    setState(() { _scape = s.scape; _scapeNone = false; }); _engine?.scape = s.scape;
                  },
                ),
              SelectTile(
                label: tr('None — just my track'),
                icon: Icons.block,
                dashed: true,
                selected: _scapeNone,
                onTap: () { setState(() => _scapeNone = true); _engine?.setScapeNone(); },
              ),
            ]),
            if (!_scapeNone) ...[
              const SizedBox(height: 16),
              SliderHeader(label: tr('Level'), value: '${(_scapeLevel * 100).round()}%'),
              Slider(value: _scapeLevel, min: 0, max: 1,
                  onChanged: (v) { setState(() => _scapeLevel = v); _engine?.scapeLevel = v; }),
            ],
          ]),
        )),
        const SizedBox(height: 16),

        // Drop in your own track
        _Label(tr('Your own track')),
        if (_fileName == null)
          OutlinedButton.icon(
            onPressed: _loadFile,
            icon: const Icon(Icons.file_open_outlined, size: 18),
            label: Text(tr('Drop in an audio file')),
          )
        else ...[
          Row(children: [
            const Icon(Icons.audiotrack, size: 18, color: _accent),
            const SizedBox(width: 8),
            Expanded(child: Text(_fileName!, maxLines: 1, overflow: TextOverflow.ellipsis)),
            IconButton(icon: const Icon(Icons.delete_outline), onPressed: _clearFile),
          ]),
          _Label(tr('Track level')),
          Slider(value: _fileLevel, min: 0, max: 1,
              onChanged: (v) { setState(() => _fileLevel = v); _engine?.fileLevel = v; }),
        ],
        const SizedBox(height: 16),

        PrimaryButton(
          label: _playing ? tr('Stop') : tr('Begin'),
          icon: _playing ? Icons.stop_rounded : Icons.play_arrow_rounded,
          background: _playing ? const Color(0xFFE5484D) : _accent,
          foreground: _playing ? Colors.white : const Color(0xFF0B0D18),
          onPressed: _playing ? _stop : _start,
        ),
        const SizedBox(height: 16),

        // Spec #29: bed + tone toggles grouped in one card.
        Card(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4), child: Column(children: [
        Gated(
          locked: !isFull,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Binaural beat bed (headphones)'),
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
              subtitle: Text(tr('A binaural beat layered under the soundscape.'),
                  style: const TextStyle(fontSize: 12, color: Colors.white54)),
              value: _bed,
              activeThumbColor: _accent,
              onChanged: (v) { setState(() => _bed = v); _pushBed(); },
            ),
            if (_bed) ...[
              Wrap(spacing: 8, children: [
                for (var i = 0; i < 3; i++)
                  ChoiceChip(
                    label: Text(const ['Delta', 'Theta', 'Alpha'][i]),
                    selected: _bedBand == i,
                    onSelected: (_) { setState(() => _bedBand = i); _pushBed(); },
                  ),
              ]),
              _Label(tr('Bed level')),
              Slider(value: _bedLevel * 100, min: 0, max: 40,
                  onChanged: (v) { setState(() => _bedLevel = v / 100); _pushBed(); }),
            ],
          ]),
        ),

        Container(height: 1, color: Colors.white.withValues(alpha: 0.08)),
        // Solfeggio / Chakra tone layer (full unlock)
        Gated(
          locked: !isFull,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Tone layer'),
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
              subtitle: Text(tr('Lay a Solfeggio or Chakra tone over the track.'),
                  style: const TextStyle(fontSize: 12, color: Colors.white54)),
              value: _toneOn,
              activeThumbColor: _accent,
              onChanged: (v) { setState(() => _toneOn = v); _pushTone(); },
            ),
            if (_toneOn) ...[
              SegmentedButton<int>(
                segments: [
                  ButtonSegment(value: 0, label: Text(tr('Solfeggio'))),
                  ButtonSegment(value: 1, label: Text(tr('Chakra'))),
                ],
                selected: {_toneSet},
                onSelectionChanged: (s) { setState(() { _toneSet = s.first; _toneIndex = 0; }); _pushTone(); },
              ),
              const SizedBox(height: 8),
              DropdownButton<int>(
                value: _toneIndex,
                isExpanded: true,
                items: _toneItems(),
                onChanged: (i) { if (i != null) { setState(() => _toneIndex = i); _pushTone(); } },
              ),
              _Label(tr('Tone level')),
              Slider(value: _toneLevel * 100, min: 0, max: 50,
                  onChanged: (v) { setState(() => _toneLevel = v / 100); _pushTone(); }),
            ],
          ]),
        ),
        ]))),

        // Space — room reverb + width over the whole mix (full unlock).
        Gated(
          locked: !isFull,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Space · room & width')),
              subtitle: Text(tr('Opens the sound up with a sense of room.')),
              value: _space,
              activeThumbColor: _accent,
              onChanged: (v) { setState(() => _space = v); _engine?.space = v; },
            ),
            if (_space)
              Slider(value: _spaceAmount, min: 0, max: 1,
                  onChanged: (v) { setState(() => _spaceAmount = v); _engine?.spaceAmount = v; }),
          ]),
        ),

        VolumeBar(value: _volume, onChanged: (v) { setState(() => _volume = v); _engine?.volumeLevel = volumeForEngine(v); }),

        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _engine == null ? null : (isFull ? _export : () => showUpgradeSheet(context)),
          icon: Icon(isFull ? Icons.download : Icons.lock, size: 18),
          label: Text(tr('Save track to phone (MP3)')),
        ),

        const SizedBox(height: 8),
        _Label(tr('Sleep timer (fades out gently)')),
        Wrap(
          spacing: 8,
          children: [
            for (final m in const [0, 10, 15, 30, 45, 60])
              ChoiceChip(
                label: Text(m == 0 ? tr('Off') : '${m}m'),
                selected: _timerMin == m,
                onSelected: (_) { setState(() => _timerMin = m); _arm(); },
              ),
            // Type in any number of minutes.
            ChoiceChip(
              label: Text(_isCustomTimer ? '${_timerMin}m' : tr('Custom…')),
              selected: _isCustomTimer,
              onSelected: (_) => _editTimer(),
            ),
          ],
        ),
        if (remaining != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Center(child: Text(
              remaining.inSeconds <= (_timerMin * 60 * 0.35).clamp(0, 150) ? '${tr('Fading out…')}  ${_mmss(remaining)}' : _mmss(remaining),
              style: const TextStyle(fontFeatures: [], fontSize: 22, color: _accent),
            )),
          ),

        const SizedBox(height: 20),
        const BrandFooter(),
      ],
    );
  }
}


class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6, top: 4),
        child: Text(text.toUpperCase(),
            style: const TextStyle(fontSize: 11, letterSpacing: 1.5, color: Colors.white54, fontWeight: FontWeight.w600)),
      );
}

import 'dart:async';
import 'dart:io' show Platform;
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../audio/sg_voice_ffi.dart';
import '../../audio/audio_bus.dart';
import '../solfeggio/solfeggio_tone.dart';
import '../chakra/chakra_tone.dart';
import '../../export/export_flow.dart';
import '../../util/num_format.dart';
import '../../entitlements.dart';
import '../../upgrade.dart';
import '../../l10n/l10n.dart';
import '../../widgets/brand_footer.dart';
import '../../widgets/volume_bar.dart';
import 'voice_take.dart';

const _accent = Color(0xFF9D7BFF);
const int _sr = 48000;

const Map<String, List<double>> _eqPresets = {
  'Natural': [0, 0, 0, 0, 0],
  'De-tinny': [3, 1, 0, -5, -6],
  'Warm': [4, 2, -1, -2, -3],
  'Radio': [-4, -2, 3, 1, -1],
  'Close': [2, 3, -1, -3, -4],
};

class VoicePage extends StatefulWidget {
  const VoicePage({super.key});
  @override
  State<VoicePage> createState() => _VoicePageState();
}

class _VoicePageState extends State<VoicePage> {
  SgVoiceEngine? _engine;
  String? _loadError;
  final _store = VoiceTakeStore();
  final _nameController = TextEditingController();

  bool _recording = false;
  double _recSecs = 0;
  bool _hasTake = false;     // an unsaved take is in the engine
  List<VoiceTake> _takes = [];
  String? _loadedName;
  bool _playing = false;
  Timer? _recTicker;

  // params
  bool _rumble = true, _gate = false;
  double _gateDepth = 0.4;
  String _eqPreset = 'Natural';
  double _voiceVol = 0.8;
  bool _loop = true;
  int _bgScape = -1; // -1 none, 0 rain, 1 ocean, 2 drone
  double _bgLevel = 0.3;
  bool _toneOn = false;
  int _toneSet = 0; // 0=Solfeggio, 1=Chakra
  int _toneIndex = 0;
  double _toneLevel = 0.2;

  bool _binOn = false;
  double _binCarrier = 200, _binBeat = 6;
  double _binLevel = 0.2;
  int _volume = 8;

  @override
  void initState() {
    super.initState();
    try { _engine = SgVoiceEngine(); } catch (e) { _loadError = '$e'; }
    _store.load().then((t) { if (mounted) setState(() => _takes = t); });
    Entitlements.instance.addListener(_onEnt);
    LocaleController.instance.addListener(_onEnt);
  }

  void _onEnt() { if (mounted) setState(() {}); }

  // Free tier records up to this many seconds; full unlock is uncapped.
  static const double _freeRecordCap = 120;

  @override
  void dispose() {
    Entitlements.instance.removeListener(_onEnt);
    LocaleController.instance.removeListener(_onEnt);
    _recTicker?.cancel();
    _nameController.dispose();
    _engine?.dispose();
    super.dispose();
  }

  Future<bool> _ensureMic() async {
    if (Platform.isAndroid || Platform.isIOS) {
      final s = await Permission.microphone.request();
      return s.isGranted;
    }
    return true; // desktop relies on the OS mic setting; recording fails gracefully if blocked
  }

  Future<void> _toggleRecord() async {
    final e = _engine;
    if (e == null) return;
    if (_recording) {
      e.stopRecord();
      _recTicker?.cancel();
      setState(() { _recording = false; _hasTake = e.takeFrames > 0; _recSecs = e.recordedSeconds; _loadedName = null; });
      _nameController.text = 'Take ${_takes.length + 1}';
      return;
    }
    if (_playing) { _stopMix(); }
    AudioBus.instance.stopActive(); // silence any other page before recording
    if (!await _ensureMic()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Microphone permission is needed to record.'))));
      }
      return;
    }
    if (!e.startRecord()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Could not open the microphone.'))));
      }
      return;
    }
    setState(() { _recording = true; _hasTake = false; });
    _recTicker = Timer.periodic(const Duration(milliseconds: 200), (_) {
      // Free tier auto-stops at the 2-minute cap.
      if (!isFull && e.recordedSeconds >= _freeRecordCap) {
        _toggleRecord();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr('Free recordings are capped at 2 minutes — unlock for longer.'))));
        }
        return;
      }
      setState(() => _recSecs = e.recordedSeconds);
    });
  }

  Future<void> _saveTake() async {
    final e = _engine;
    if (e == null || !_hasTake) return;
    final samples = e.copyTake();
    if (samples.isEmpty) return;
    final name = _nameController.text.trim().isEmpty ? 'Take ${_takes.length + 1}' : _nameController.text.trim();
    final list = await _store.add(_takes, samples, _sr, name);
    setState(() { _takes = list; _hasTake = false; _loadedName = name; });
  }

  void _loadTake(VoiceTake t) {
    if (_playing) { _stopMix(); }
    if (_engine?.loadFile(t.path) == true) {
      setState(() { _loadedName = t.name; _hasTake = false; });
    }
  }

  // Drop in an existing audio file (a meditation track, music, etc.) as the base
  // track — then overlay tones / ambience / binaural and play through the chain.
  Future<void> _loadAudioFile() async {
    if (_playing) { _stopMix(); }
    final f = await openFile(acceptedTypeGroups: const [
      XTypeGroup(label: 'Audio', extensions: ['mp3', 'wav', 'flac', 'm4a', 'ogg', 'aac']),
    ]);
    if (f == null) return;
    if (_engine?.loadFile(f.path) == true) {
      setState(() { _loadedName = f.name; _hasTake = false; });
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr("Couldn't read that file."))));
    }
  }

  Future<void> _deleteTake(VoiceTake t) async {
    final list = await _store.delete(_takes, t);
    setState(() => _takes = list);
  }

  void _pushParams() {
    final e = _engine;
    if (e == null) return;
    e..rumble = _rumble..gate = _gate..gateDepth = _gateDepth..voiceVolume = _voiceVol
     ..loop = _loop..volumeLevel = _volume;
    final g = _eqPresets[_eqPreset]!;
    for (var i = 0; i < 5; i++) { e.setEq(i, g[i]); }
    e.setBackground(_bgScape, _bgLevel);
    _pushTone();
    _pushBin();
  }

  double _toneHz() => _toneSet == 0
      ? kSolfeggioTones[_toneIndex].hz.toDouble()
      : kChakraTones[_toneIndex].hz.toDouble();

  void _pushTone() => _engine?.setTone(_toneOn ? _toneHz() : 0.0, _toneLevel);
  void _pushBin() => _engine?.setBinaural(_binCarrier, _binBeat, _binOn ? _binLevel : 0.0);

  static String _band(double beat) {
    if (beat < 4) return 'Delta';
    if (beat < 8) return 'Theta';
    if (beat < 13) return 'Alpha';
    if (beat < 30) return 'Beta';
    return 'Gamma';
  }

  // Voice-EQ preset names. A dedicated map (not tr) so "Close" = proximity
  // ("Cercano"), not the dialog "Close" (Cerrar).
  String _eqLabel(String n) {
    if (LocaleController.instance.locale.languageCode != 'es') return n;
    const m = {'Natural': 'Natural', 'De-tinny': 'Sin lata', 'Warm': 'Cálido', 'Radio': 'Radio', 'Close': 'Cercano'};
    return m[n] ?? n;
  }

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

  late final VoidCallback _busStop = _stopMix;

  void _playMix() {
    final e = _engine;
    if (e == null || _recording) { return; }
    if (e.takeFrames <= 0) { return; } // nothing recorded/loaded
    _pushParams();
    if (e.play()) { AudioBus.instance.claim(_busStop); setState(() => _playing = true); }
  }

  void _stopMix() {
    _engine?.stop();
    AudioBus.instance.release(_busStop);
    setState(() => _playing = false);
  }

  Future<void> _export() async {
    final e = _engine;
    if (e == null) return;
    _pushParams(); // make sure the chain reflects the current UI before bouncing
    await runExportFlow(context,
        defaultName: _loadedName ?? 'My voice mix',
        export: (path, secs, br) => e.exportMp3(path, secs, bitrateKbps: br));
    if (mounted) setState(() => _playing = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_loadError != null) {
      return Center(child: Padding(padding: const EdgeInsets.all(24),
          child: Text('Native audio core failed to load:\n\n$_loadError', textAlign: TextAlign.center)));
    }
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: _accent.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            const Icon(Icons.lock_outline, size: 18, color: _accent), const SizedBox(width: 10),
            Expanded(child: Text(tr('Your recordings stay on your device. Nothing is uploaded.'),
                style: const TextStyle(fontSize: 12))),
          ]),
        ),
        const SizedBox(height: 16),

        // Record
        Center(
          child: Column(children: [
            IconButton.filled(
              iconSize: 40,
              onPressed: _toggleRecord,
              icon: Icon(_recording ? Icons.stop : Icons.mic),
              style: IconButton.styleFrom(
                backgroundColor: _recording ? Colors.redAccent.shade200 : _accent,
                foregroundColor: const Color(0xFF0B0D18),
                padding: const EdgeInsets.all(20),
              ),
            ),
            const SizedBox(height: 8),
            Text(_recording ? '${tr('Recording…')}  ${_recSecs.toStringAsFixed(1)}s' : tr('Tap to record'),
                style: const TextStyle(color: Colors.white70)),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _recording ? null : _loadAudioFile,
              icon: const Icon(Icons.file_open_outlined, size: 18),
              label: Text(tr('Load an audio file instead')),
            ),
          ]),
        ),
        if (_hasTake) ...[
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: TextField(
              controller: _nameController,
              decoration: InputDecoration(hintText: tr('Name this take…'), isDense: true, border: const OutlineInputBorder()),
              onSubmitted: (_) => _saveTake(),
            )),
            const SizedBox(width: 8),
            FilledButton.tonal(onPressed: _saveTake, child: Text(tr('Save'))),
          ]),
        ],
        const Divider(height: 28),

        // Library
        _Label(tr('Your takes')),
        if (_takes.isEmpty)
          Text(tr('No saved takes yet. Record one above and save it.'),
              style: const TextStyle(fontSize: 12, color: Colors.white54, fontStyle: FontStyle.italic))
        else
          for (final t in _takes)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: IconButton(icon: const Icon(Icons.play_arrow), color: _accent, onPressed: () => _loadTake(t)),
              title: Text(t.name),
              subtitle: Text('${t.durationSec.toStringAsFixed(1)}s'),
              trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => _deleteTake(t)),
            ),
        if (_loadedName != null)
          Padding(padding: const EdgeInsets.only(top: 4),
              child: Text('${tr('Loaded:')} $_loadedName', style: const TextStyle(fontSize: 12, color: _accent))),
        const Divider(height: 28),

        // Clean-up + Voice EQ (full unlock)
        Gated(
          locked: !isFull,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _Label(tr('Clean up')),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Cut rumble (low-end)')),
                value: _rumble, activeThumbColor: _accent,
                onChanged: (v) { setState(() => _rumble = v); _engine?.rumble = v; }),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Noise gate (quiet the gaps)')),
                value: _gate, activeThumbColor: _accent,
                onChanged: (v) { setState(() => _gate = v); _engine?.gate = v; }),
            if (_gate)
              Slider(value: _gateDepth, min: 0, max: 1,
                  onChanged: (v) { setState(() => _gateDepth = v); _engine?.gateDepth = v; }),
            const SizedBox(height: 8),
            _Label(tr('Voice tone (EQ)')),
            Wrap(spacing: 8, children: [
              for (final name in _eqPresets.keys)
                ChoiceChip(
                  label: Text(_eqLabel(name)),
                  selected: _eqPreset == name,
                  onSelected: (_) { setState(() => _eqPreset = name);
                    final g = _eqPresets[name]!; for (var i = 0; i < 5; i++) { _engine?.setEq(i, g[i]); } },
                ),
            ]),
          ]),
        ),
        const Divider(height: 28),

        // Mix
        _Label(tr('Mix')),
        Text(tr('Voice level'), style: const TextStyle(fontSize: 12, color: Colors.white54)),
        Slider(value: _voiceVol, min: 0, max: 1,
            onChanged: (v) { setState(() => _voiceVol = v); _engine?.voiceVolume = v; }),
        Gated(
          locked: !isFull,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('Background ambience'), style: const TextStyle(fontSize: 12, color: Colors.white54)),
            Wrap(spacing: 8, children: [
              for (final e in const [MapEntry(-1, 'None'), MapEntry(0, 'Rain'), MapEntry(1, 'Ocean'),
                  MapEntry(3, 'Raging river'), MapEntry(4, 'Waterfall'), MapEntry(2, 'Warm drone')])
                ChoiceChip(
                  label: Text(tr(e.value)),
                  selected: _bgScape == e.key,
                  onSelected: (_) { setState(() => _bgScape = e.key); _engine?.setBackground(_bgScape, _bgLevel); },
                ),
            ]),
            if (_bgScape >= 0)
              Slider(value: _bgLevel, min: 0, max: 1,
                  onChanged: (v) { setState(() => _bgLevel = v); _engine?.setBackground(_bgScape, v); }),
          ]),
        ),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Loop voice')),
            value: _loop, activeThumbColor: _accent,
            onChanged: (v) { setState(() => _loop = v); _engine?.loop = v; }),

        // Tone layer + binaural (full unlock)
        Gated(
          locked: !isFull,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Tone layer')),
              subtitle: Text(tr('Lay a Solfeggio or Chakra tone under your voice.')),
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
                value: _toneIndex, isExpanded: true, items: _toneItems(),
                onChanged: (i) { if (i != null) { setState(() => _toneIndex = i); _pushTone(); } },
              ),
              Text(tr('Tone level'), style: const TextStyle(fontSize: 12, color: Colors.white54)),
              Slider(value: _toneLevel, min: 0, max: 0.6,
                  onChanged: (v) { setState(() => _toneLevel = v); _pushTone(); }),
            ],
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Binaural beat')),
              subtitle: Text(tr('Two tones a few Hz apart under your voice. Headphones.')),
              value: _binOn,
              activeThumbColor: _accent,
              onChanged: (v) { setState(() => _binOn = v); _pushBin(); },
            ),
            if (_binOn) ...[
              Text('${tr('Carrier')} · ${_binCarrier.round()} Hz', style: const TextStyle(fontSize: 12, color: Colors.white54)),
              Slider(value: _binCarrier, min: 80, max: 400, divisions: 32, label: '${_binCarrier.round()} Hz',
                  onChanged: (v) { setState(() => _binCarrier = v); _pushBin(); }),
              Text('${tr('Beat')} · ${fmtHz(_binBeat)} Hz  (${_band(_binBeat)})', style: const TextStyle(fontSize: 12, color: Colors.white54)),
              Slider(value: _binBeat, min: 0.5, max: 40, divisions: 79, label: '${fmtHz(_binBeat)} Hz',
                  onChanged: (v) { setState(() => _binBeat = v); _pushBin(); }),
              Wrap(spacing: 8, children: [
                for (final p in const [ // (label, carrier, beat)
                  ('Delta', 110.0, 2.0), ('Theta', 170.0, 6.0), ('Schumann', 203.915, 7.83),
                  ('Alpha', 200.0, 10.0), ('Beta', 240.0, 18.0), ('Gamma', 300.0, 40.0)])
                  ActionChip(label: Text(p.$1), onPressed: () { setState(() { _binCarrier = p.$2; _binBeat = p.$3; }); _pushBin(); }),
              ]),
              Text(tr('Binaural level'), style: const TextStyle(fontSize: 12, color: Colors.white54)),
              Slider(value: _binLevel, min: 0, max: 0.6,
                  onChanged: (v) { setState(() => _binLevel = v); _pushBin(); }),
            ],
          ]),
        ),

        const SizedBox(height: 8),
        SizedBox(
          height: 52,
          child: FilledButton.icon(
            onPressed: _playing ? _stopMix : _playMix,
            icon: Icon(_playing ? Icons.stop_rounded : Icons.play_arrow_rounded),
            label: Text(_playing ? tr('Stop') : tr('Play mix')),
            style: FilledButton.styleFrom(
              backgroundColor: _playing ? Colors.redAccent.shade200 : _accent,
              foregroundColor: const Color(0xFF0B0D18),
              textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
          ),
        ),

        const SizedBox(height: 12),
        VolumeBar(value: _volume, onChanged: (v) { setState(() => _volume = v); _engine?.volumeLevel = v; }),

        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: !isFull
              ? () => showUpgradeSheet(context)
              : ((_engine != null && (_hasTake || _loadedName != null)) ? _export : null),
          icon: Icon(isFull ? Icons.download : Icons.lock, size: 18),
          label: Text(tr('Save mix to phone (MP3)')),
        ),

        const SizedBox(height: 12),
        const Divider(),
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

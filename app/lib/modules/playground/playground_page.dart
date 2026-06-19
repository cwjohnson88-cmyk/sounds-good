import 'dart:async';
import 'package:flutter/material.dart';
import '../../audio/sg_audio_ffi.dart';
import '../../audio/audio_bus.dart';
import '../../util/num_format.dart';
import '../../entitlements.dart';
import '../../upgrade.dart';
import '../../l10n/l10n.dart';
import '../../widgets/volume_bar.dart';
import '../../widgets/brand_footer.dart';
import 'preset.dart';
import 'preset_store.dart';

const _accent = Color(0xFF9D7BFF); // violet/purple accent

/// Brainwave band map (research findings §7). Describes the range only —
/// never a claimed effect (see docs/sound-app-store-compliance-guide.md).
String bandFor(double beat) {
  if (beat < 4) return 'Delta range (0.5–4 Hz)';
  if (beat < 8) return 'Theta range (4–8 Hz)';
  if (beat < 13) return 'Alpha range (8–13 Hz)';
  if (beat < 30) return 'Beta range (13–30 Hz)';
  return 'Gamma range (30 Hz+)';
}

class PlaygroundPage extends StatefulWidget {
  const PlaygroundPage({super.key});
  @override
  State<PlaygroundPage> createState() => _PlaygroundPageState();
}

class _PlaygroundPageState extends State<PlaygroundPage> {
  SgAudioEngine? _engine;
  String? _loadError;
  final _store = PresetStore();
  final _nameController = TextEditingController();

  final SgMode _mode = SgMode.binaural;
  double _carrier = 200;
  double _beat = 10;
  SgWaveform _waveform = SgWaveform.sine;
  double _volL = 0.5;
  double _volR = 0.5;
  int _volume = 7;
  bool _spatial = false;
  double _spatialMovement = 0.5;
  bool _space = false;
  double _spaceAmount = 0.5;
  bool _playing = false;
  List<SgPreset> _userPresets = [];
  // The selected STARTING POINT (curated band, sets Hz only) and the selected
  // saved SOUND preset (volume/spatial/space) are tracked separately so each can
  // stay highlighted independently of the other.
  String? _activeBand; // e.g. 'c:Alpha · calm focus'
  String? _activeMix;  // e.g. 'u:0'

  @override
  void initState() {
    super.initState();
    try {
      _engine = SgAudioEngine();
      _pushAll();
    } catch (err) {
      _loadError = '$err';
    }
    _store.load().then((p) => setState(() => _userPresets = p));
    // Reopen with the last-used settings (everything: band, volume, spatial, space).
    _store.loadLast().then((p) {
      if (p == null || !mounted) return;
      setState(() {
        _carrier = p.carrier; _beat = p.beat; _waveform = p.waveform;
        _volL = p.volL; _volR = p.volR; _volume = p.volume;
        _spatial = p.spatial; _spatialMovement = p.spatialMovement;
        _space = p.space; _spaceAmount = p.spaceAmount;
        // Re-highlight the matching starting point, if the restored Hz is one.
        for (final c in kCuratedPresets) {
          if ((c.carrier - p.carrier).abs() < 0.01 && (c.beat - p.beat).abs() < 0.01) {
            _activeBand = 'c:${c.name}';
            break;
          }
        }
      });
      _pushAll(); // apply to the engine (does not start playback)
    });
    Entitlements.instance.addListener(_onEnt);
    LocaleController.instance.addListener(_onEnt);
  }

  void _onEnt() { if (mounted) setState(() {}); }

  @override
  void dispose() {
    Entitlements.instance.removeListener(_onEnt);
    LocaleController.instance.removeListener(_onEnt);
    _saveDebounce?.cancel();
    _nameController.dispose();
    _engine?.dispose();
    super.dispose();
  }

  void _pushAll() {
    final e = _engine;
    if (e == null) return;
    e
      ..mode = _mode
      ..carrier = _carrier
      ..beat = _beat
      ..waveform = _waveform
      ..volumeLevel = volumeForEngine(_volume)
      ..setChannelGains(_volL, _volR)
      ..spatial = _spatial
      ..spatialMovement = _spatialMovement
      ..space = _space
      ..spaceAmount = _spaceAmount;
  }

  // band=true → a manual Hz change (carrier/beat), which no longer matches the
  // selected starting point. band=false → a sound change (volume/spatial/space/…),
  // which no longer matches a saved sound preset but KEEPS the starting point
  // highlighted (that's what the user wants).
  void _apply({bool band = false}) {
    _pushAll();
    _saveLast();
    setState(() {
      if (band) { _activeBand = null; } else { _activeMix = null; }
    });
  }

  // Persist the FULL current state (debounced) so the Playground reopens exactly
  // as the user left it, and stays put until they change/save something new.
  Timer? _saveDebounce;
  void _saveLast() {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 500), () {
      _store.saveLast(SgPreset(
        name: '_last', mode: _mode, carrier: _carrier, beat: _beat, waveform: _waveform,
        volL: _volL, volR: _volR, volume: _volume,
        spatial: _spatial, spatialMovement: _spatialMovement,
        space: _space, spaceAmount: _spaceAmount,
      ));
    });
  }

  late final VoidCallback _busStop = _stopForBus;
  void _stopForBus() { _engine?.stop(); if (mounted) setState(() => _playing = false); }

  void _togglePlay() {
    final e = _engine;
    if (e == null) return;
    if (_playing) {
      e.stop();
      AudioBus.instance.release(_busStop);
    } else {
      AudioBus.instance.claim(_busStop); // stop any other page that's playing
      e.start();
    }
    setState(() => _playing = e.isPlaying);
  }

  void _loadPreset(SgPreset p, String key, {bool band = false}) {
    setState(() {
      if (band) {
        // Starting point (Delta/Alpha/…): change ONLY the frequency band; keep the
        // user's volume, spatial, space, waveform and channel levels as they are.
        _carrier = p.carrier;
        _beat = p.beat;
        _activeBand = key; // stays highlighted; sound changes won't clear it
      } else {
        // Saved SOUND preset: apply volume/spatial/space (NOT the Hz/band), so it
        // layers onto whatever starting point is currently playing.
        _waveform = p.waveform;
        _volL = p.volL;
        _volR = p.volR;
        _volume = p.volume;
        _spatial = p.spatial;
        _spatialMovement = p.spatialMovement;
        _space = p.space;
        _spaceAmount = p.spaceAmount;
        _activeMix = key;
      }
    });
    _pushAll();
    _saveLast();
  }

  Future<void> _saveCurrent() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) return;
    // A saved preset captures the SOUND settings only (volume/spatial/space/…),
    // not the Hz/starting point. carrier/beat are stored for completeness but are
    // ignored when the preset is recalled (see _loadPreset), so loading it never
    // changes the band you're on.
    final preset = SgPreset(
      name: name, mode: _mode, carrier: _carrier, beat: _beat,
      waveform: _waveform, volL: _volL, volR: _volR, volume: _volume,
      spatial: _spatial, spatialMovement: _spatialMovement,
      space: _space, spaceAmount: _spaceAmount,
    );
    setState(() {
      _userPresets = [..._userPresets, preset];
      _nameController.clear();
      _activeMix = 'u:${_userPresets.length - 1}'; // the just-saved preset is now active
    });
    await _store.save(_userPresets);
  }

  Future<void> _deletePreset(int index) async {
    setState(() {
      _userPresets = [..._userPresets]..removeAt(index);
      _activeMix = null; // indices shifted; clear the highlight
    });
    await _store.save(_userPresets);
  }

  @override
  Widget build(BuildContext context) {
    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Native audio core failed to load:\n\n$_loadError',
              textAlign: TextAlign.center),
        ),
      );
    }
    // Readouts computed locally (no per-frame FFI calls into the audio engine).
    final leftF = (_carrier - _beat / 2).clamp(20.0, double.infinity);
    final rightF = _carrier + _beat / 2;

    return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          // Live readouts from the native engine.
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _Readout(tr('Left'), '${fmtHz(leftF)} Hz'),
                      _Readout(tr('Center beat'), '${fmtHz(_beat)} Hz', accent: true),
                      _Readout(tr('Right'), '${fmtHz(rightF)} Hz'),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(tr(bandFor(_beat)), style: Theme.of(context).textTheme.titleMedium),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 56,
            child: FilledButton.icon(
              onPressed: _togglePlay,
              icon: Icon(_playing ? Icons.stop_rounded : Icons.play_arrow_rounded),
              label: Text(_playing ? tr('Stop') : tr('Play')),
              style: FilledButton.styleFrom(
                backgroundColor: _playing ? Colors.redAccent.shade200 : _accent,
                foregroundColor: const Color(0xFF0B0D18),
                textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              ),
            ),
          ),
          const SizedBox(height: 16),

          _SectionLabel(tr('Starting points')),
          Wrap(
            spacing: 8, runSpacing: 8,
            children: [
              for (final p in kCuratedPresets)
                ChoiceChip(
                  label: Text(tr(p.name)),
                  selected: _activeBand == 'c:${p.name}',
                  onSelected: (_) => _loadPreset(p, 'c:${p.name}', band: true),
                ),
            ],
          ),
          const SizedBox(height: 16),

          Gated(
            locked: !isFull,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _Slider(
                label: tr('Carrier frequency'), value: _carrier, min: 40, max: 600, suffix: 'Hz',
                step: 1, // − / + lands on an exact Hz
                onChanged: (v) { _carrier = v; _apply(band: true); },
              ),
              _Slider(
                label: tr('Beat rate (L/R difference)'),
                value: _beat, min: 0.5, max: 45, suffix: 'Hz',
                step: 0.1, // fine 0.1 Hz steps
                onChanged: (v) { _beat = v; _apply(band: true); },
              ),
              _Slider(label: tr('Left level'), value: _volL * 100, min: 0, max: 100, suffix: '',
                  onChanged: (v) { _volL = v / 100; _apply(); }),
              _Slider(label: tr('Right level'), value: _volR * 100, min: 0, max: 100, suffix: '',
                  onChanged: (v) { _volR = v / 100; _apply(); }),
            ]),
          ),
          VolumeBar(value: _volume, onChanged: (v) { _volume = v; _apply(); }),

          const SizedBox(height: 8),
          Gated(
            locked: !isFull,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Spatial mode')),
                subtitle: Text(_spatial
                    ? tr('The tone orbits around your head — use headphones.')
                    : tr('Off — standard stereo.')),
                value: _spatial,
                activeThumbColor: _accent,
                onChanged: (v) { _spatial = v; _apply(); },
              ),
              if (_spatial)
                _Slider(label: tr('Movement (orbit speed)'), value: _spatialMovement * 100,
                    min: 0, max: 100, suffix: '',
                    onChanged: (v) { _spatialMovement = v / 100; _apply(); }),

              // Space — room reverb + width (same effect as My Music's Space).
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Space · room & width')),
                subtitle: Text(tr('Opens the sound up with a sense of room.')),
                value: _space,
                activeThumbColor: _accent,
                onChanged: (v) { _space = v; _apply(); },
              ),
              if (_space)
                _Slider(label: tr('Space · room & width'), value: _spaceAmount * 100,
                    min: 0, max: 100, suffix: '',
                    onChanged: (v) { _spaceAmount = v / 100; _apply(); }),

              const SizedBox(height: 16),
              _SectionLabel(tr('Save current as a preset')),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _nameController,
                      decoration: InputDecoration(
                        hintText: tr('Name this setting…'),
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _saveCurrent(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonal(onPressed: _saveCurrent, child: Text(tr('Save'))),
                ],
              ),
              const SizedBox(height: 12),
              if (_userPresets.isEmpty)
                Text(tr('No saved presets yet — they persist on this device.'),
                    style: const TextStyle(fontSize: 12, color: Colors.white54, fontStyle: FontStyle.italic))
              else
                Wrap(
                  spacing: 8, runSpacing: 8,
                  children: [
                    for (int i = 0; i < _userPresets.length; i++)
                      InputChip(
                        label: Text(_userPresets[i].name),
                        selected: _activeMix == 'u:$i',
                        onPressed: () => _loadPreset(_userPresets[i], 'u:$i'),
                        onDeleted: () => _deletePreset(i),
                      ),
                  ],
                ),
            ]),
          ),

          const SizedBox(height: 22),
          Text(
            tr('Binaural tones need stereo headphones — each ear gets its own tone.'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          const BrandFooter(),
        ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text.toUpperCase(),
            style: const TextStyle(
                fontSize: 11, letterSpacing: 1.5, color: Colors.white54, fontWeight: FontWeight.w600)),
      );
}

class _Readout extends StatelessWidget {
  const _Readout(this.label, this.value, {this.accent = false});
  final String label;
  final String value;
  final bool accent;
  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(label, style: const TextStyle(fontSize: 11, color: Colors.white54)),
        const SizedBox(height: 4),
        Text(value,
            style: TextStyle(
                fontSize: 20, fontWeight: FontWeight.bold,
                color: accent ? _accent : Colors.white)),
      ],
    );
  }
}

class _Slider extends StatelessWidget {
  const _Slider({
    required this.label, required this.value, required this.min, required this.max,
    required this.onChanged, required this.suffix, this.step,
  });
  final String label;
  final double value, min, max;
  final String suffix;
  // When set, show − / + nudge buttons that step by exactly [step] and snap to
  // that grid, so you can dial in an exact value (e.g. an exact Hz). Like the
  // Meditation Composer's precise sliders.
  final double? step;
  final ValueChanged<double> onChanged;
  @override
  Widget build(BuildContext context) {
    final label2 = '$label: ${suffix == 'Hz' ? fmtHz(value) : value.toStringAsFixed(0)} $suffix';
    final slider = Slider(value: value.clamp(min, max).toDouble(), min: min, max: max, onChanged: onChanged);
    if (step == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(top: 8), child: Text(label2)),
          slider,
        ],
      );
    }
    void bump(double dir) {
      final s = step!;
      final snapped = (value / s).round() * s;     // align to the step grid…
      onChanged((snapped + dir * s).clamp(min, max).toDouble()); // …then ± one step
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(padding: const EdgeInsets.only(top: 8), child: Text(label2)),
        Row(children: [
          IconButton(visualDensity: VisualDensity.compact, iconSize: 24,
              icon: const Icon(Icons.remove_circle_outline), tooltip: '−$step', onPressed: () => bump(-1)),
          Expanded(child: slider),
          IconButton(visualDensity: VisualDensity.compact, iconSize: 24,
              icon: const Icon(Icons.add_circle_outline), tooltip: '+$step', onPressed: () => bump(1)),
        ]),
      ],
    );
  }
}

import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../audio/sg_audio_ffi.dart';
import '../../audio/audio_bus.dart';
import '../../util/num_format.dart';
import '../../entitlements.dart';
import '../../upgrade.dart';
import '../../l10n/l10n.dart';
import '../../widgets/volume_bar.dart';
import '../../widgets/brand_footer.dart';
import '../../widgets/polish.dart';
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

// Dial-in range for the carrier. The TOP is not a product choice — it's the
// device's Nyquist limit (half the sample rate, so 24,000 Hz at 48 kHz). There's
// no point offering frequencies the hardware physically cannot reproduce, so the
// dial simply stops where the sound does. The fallback is only used if the audio
// engine failed to load.
const double kMinCarrier = 0.1;
const double kMaxCarrierFallback = 24000.0;

/// Plain-language note about what the hardware does at [hz]. Deliberately
/// honest: the dial goes to 100,000 Hz, but sampling can only carry frequencies
/// below half the sample rate, and ears top out far lower than that. Rather than
/// silently playing a different (aliased) tone, the engine mutes above the
/// ceiling — and this line says so.
///
/// Returns text already translated. Values are substituted AFTER lookup, since
/// [tr] keys on the exact English source string (an interpolated one never hits).
String rangeNoteFor(double hz, double ceilingHz) {
  // Defensive: the dial now STOPS at the ceiling, so this shouldn't be reachable
  // from the UI — but a restored preset from an older build could still carry a
  // higher value, and it must not silently play a different tone.
  if (hz >= ceilingHz) {
    return tr('Above this device’s ceiling of {hz} Hz — silent, so it can never '
            'play a different tone than the one you dialed.')
        .replaceFirst('{hz}', fmtHz(ceilingHz));
  }
  if (hz > 20000) return tr('Above human hearing — generated, but you won’t hear it.');
  if (hz < 20) return tr('Below hearing range — felt as pulses more than heard.');
  return tr('Audible range.');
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

  // binaural = a separate tone in each ear (needs headphones); isochronic = the
  // engine's steady, un-pulsed single tone, shown to the user as "Flat tone".
  SgMode _mode = SgMode.binaural;
  double _carrier = 200;
  double _beat = 10;
  SgWaveform _waveform = SgWaveform.sine;
  double _volL = 0.5;
  double _volR = 0.5;
  int _volume = 7;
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
        _mode = p.mode;
        // A preset saved when the dial ran to 100 kHz could hold a value this
        // device can't reproduce — pull it back to the ceiling on restore.
        _carrier = p.carrier.clamp(kMinCarrier, _engine?.ceilingHz ?? kMaxCarrierFallback);
        _beat = p.beat; _waveform = p.waveform;
        _volL = p.volL; _volR = p.volR; _volume = p.volume;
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
      ..spatial = false
      ..spatialMovement = 0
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
        spatial: false, spatialMovement: 0,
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
        // Saved SOUND preset: apply mode + volume/spatial/space (NOT the Hz/band),
        // so it layers onto whatever starting point is currently playing.
        _mode = p.mode;
        _waveform = p.waveform;
        _volL = p.volL;
        _volR = p.volR;
        _volume = p.volume;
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
      spatial: false, spatialMovement: 0,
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

  // Spec #10: one channel-level row — leading L/R, slider, live value.
  Widget _channelRow(String side, double vol, ValueChanged<double> onChanged) => Row(children: [
        SizedBox(width: 14, child: Text(side,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white54))),
        Expanded(child: Slider(value: (vol * 100).clamp(0, 100).toDouble(), min: 0, max: 100,
            onChanged: (v) => onChanged(v / 100))),
        SizedBox(width: 28, child: Text((vol * 100).toStringAsFixed(0), textAlign: TextAlign.end,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _accent))),
      ]);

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
    // Floor matches the engine's own (Generators.h leftFreq): 0.1 Hz, so the
    // beat stays exact even when the carrier is dialed down near zero.
    final leftF = (_carrier - _beat / 2).clamp(kMinCarrier, double.infinity);
    final rightF = _carrier + _beat / 2;
    final binaural = _mode == SgMode.binaural;
    final ceiling = _engine?.ceilingHz ?? kMaxCarrierFallback;
    // In binaural mode the ears sit half a beat either side of the carrier, so
    // the RIGHT tone is the one that reaches the ceiling first.
    final topTone = binaural ? rightF : _carrier;

    return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          // Live readouts — the beat is the hero number in binaural (spec #8);
          // a flat tone has no beat, so the tone itself is the hero.
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                children: [
                  if (binaural)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        _Readout(tr('Left'), '${fmtHz(leftF)} Hz'),
                        _Readout(tr('Center beat'), '${fmtHz(_beat)} Hz', accent: true),
                        _Readout(tr('Right'), '${fmtHz(rightF)} Hz'),
                      ],
                    )
                  else
                    _Readout(tr('Tone'), '${fmtHz(_carrier)} Hz', accent: true),
                  Container(
                    margin: const EdgeInsets.only(top: 12, bottom: 10),
                    height: 1,
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                  Text(binaural ? tr(bandFor(_beat)) : rangeNoteFor(_carrier, ceiling),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 13, color: Colors.white70)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          PrimaryButton(
            label: _playing ? tr('Stop') : tr('Play'),
            icon: _playing ? Icons.stop_rounded : Icons.play_arrow_rounded,
            background: _playing ? const Color(0xFFE5484D) : _accent,
            foreground: _playing ? Colors.white : const Color(0xFF0B0D18),
            onPressed: _togglePlay,
          ),

          MicroLabel(tr('Tone type')),
          SelectGrid(
            columns: 2,
            cellHeight: 40,
            children: [
              SelectCell(
                label: tr('Binaural'),
                selected: binaural,
                onTap: () { setState(() => _mode = SgMode.binaural); _apply(); },
              ),
              SelectCell(
                label: tr('Flat tone'),
                selected: !binaural,
                onTap: () { setState(() => _mode = SgMode.isochronic); _apply(); },
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            binaural
                ? tr('A separate tone in each ear — the difference is the beat. Headphones needed.')
                : tr('One steady tone, the same in both ears. Works on speakers.'),
            style: const TextStyle(fontSize: 12, color: Colors.white54),
          ),

          MicroLabel(tr('Starting points')),
          SelectGrid(
            columns: 2,
            cellHeight: 40,
            children: [
              for (final p in kCuratedPresets)
                SelectCell(
                  label: tr(p.name),
                  selected: _activeBand == 'c:${p.name}',
                  onTap: () => _loadPreset(p, 'c:${p.name}', band: true),
                ),
            ],
          ),
          const SizedBox(height: 16),

          Gated(
            locked: !isFull,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              // Full-range carrier: 0.1 Hz up to whatever this device can
              // actually reproduce, on a logarithmic track (a linear one would
              // squeeze everything audible into the first fraction of travel),
              // plus tap-to-type for an exact value.
              _FreqDial(
                label: tr(binaural ? 'Carrier frequency' : 'Tone frequency'),
                value: _carrier,
                maxHz: ceiling,
                onChanged: (v) { _carrier = v; _apply(band: true); },
              ),
              // Only the frequency actually being played can breach the ceiling,
              // and in binaural that's the right ear — warn on the real value.
              if (topTone >= ceiling)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(rangeNoteFor(topTone, ceiling),
                      style: const TextStyle(fontSize: 12, color: Color(0xFFE5A03A))),
                ),
              if (binaural) ...[
                _Slider(
                  label: tr('Beat rate (L/R difference)'),
                  value: _beat, min: 0.5, max: 45, suffix: 'Hz',
                  step: 0.1, // fine 0.1 Hz steps
                  onChanged: (v) { _beat = v; _apply(band: true); },
                ),
                // Channel levels grouped into one card (spec #10). Binaural only —
                // a flat tone is mono, so per-ear levels would do nothing.
                Card(
                  margin: const EdgeInsets.only(top: 12),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      MicroLabel(tr('Channel levels'), top: 0),
                      _channelRow('L', _volL, (v) { _volL = v; _apply(); }),
                      const SizedBox(height: 16),
                      _channelRow('R', _volR, (v) { _volR = v; _apply(); }),
                    ]),
                  ),
                ),
              ],
            ]),
          ),
          VolumeBar(value: _volume, onChanged: (v) { _volume = v; _apply(); }),

          const SizedBox(height: 8),
          Gated(
            locked: !isFull,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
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
              MicroLabel(tr('Save current as a preset'), top: 16),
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
            binaural
                ? tr('Binaural tones need stereo headphones — each ear gets its own tone.')
                : tr('Playback tops out at {hz} Hz on this device, and most people '
                        'hear nothing above about 20,000 Hz.')
                    .replaceFirst('{hz}', fmtHz(ceiling)),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          const BrandFooter(),
        ],
    );
  }
}

class _Readout extends StatelessWidget {
  const _Readout(this.label, this.value, {this.accent = false});
  final String label;
  final String value;
  final bool accent;
  @override
  Widget build(BuildContext context) {
    // Spec #8: caps labels 11sp white54; L/R 22sp w700 white; beat 28sp purple.
    return Column(
      children: [
        Text(label.toUpperCase(),
            style: const TextStyle(
                fontSize: 11, letterSpacing: 1.2, color: Colors.white54,
                fontWeight: FontWeight.w500)),
        const SizedBox(height: 4),
        Text(value,
            style: TextStyle(
                fontSize: accent ? 28 : 22, fontWeight: FontWeight.w700,
                color: accent ? _accent : Colors.white)),
      ],
    );
  }
}

/// The carrier control: 0.1 Hz up to [maxHz], dialable to the decimal.
///
/// [maxHz] is the device's Nyquist limit, not a product decision — the dial
/// stops exactly where the hardware stops being able to produce a tone.
///
/// The track is LOGARITHMIC. On a linear track, everything a person can hear
/// would live in the first fraction of the travel and the musically useful part
/// (100–1000 Hz) in a sliver of it — unusable. Log spacing gives every decade
/// the same width, so 5 Hz is as easy to hit as 5,000 Hz.
///
/// For exactness the value itself is a button: tap it and type the frequency.
/// The − / + keys step by a decade-appropriate amount (0.01 Hz down low, 1,000
/// Hz up high) so they stay useful across five orders of magnitude.
class _FreqDial extends StatelessWidget {
  const _FreqDial({
    required this.label,
    required this.value,
    required this.maxHz,
    required this.onChanged,
  });
  final String label;
  final double value;
  final double maxHz;
  final ValueChanged<double> onChanged;

  static const double _minLog = -1.0; // 0.1 Hz -> 10^-1
  double get _maxLog => math.log(maxHz) / math.ln10;

  double _toSlider(double hz) =>
      ((math.log(hz.clamp(kMinCarrier, maxHz)) / math.ln10) - _minLog) / (_maxLog - _minLog);
  double _fromSlider(double t) =>
      math.pow(10, _minLog + t * (_maxLog - _minLog)).toDouble();

  // Round to a sensible precision for the magnitude, so dragging produces clean
  // numbers (7.83 Hz, 528 Hz, 40,000 Hz) instead of 527.9994218.
  static double _tidy(double hz) {
    if (hz < 10) return double.parse(hz.toStringAsFixed(2));
    if (hz < 1000) return double.parse(hz.toStringAsFixed(1));
    return hz.roundToDouble();
  }

  // One nudge = one small step at the current magnitude.
  static double _stepFor(double hz) {
    if (hz < 10) return 0.01;
    if (hz < 100) return 0.1;
    if (hz < 1000) return 1;
    if (hz < 10000) return 10;
    return 1000;
  }

  Future<void> _typeValue(BuildContext context) async {
    final controller = TextEditingController(text: fmtHz(value));
    final entered = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Set frequency')),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          decoration: InputDecoration(
            suffixText: 'Hz',
            helperText: tr('0.1 to {hz}').replaceFirst('{hz}', fmtHz(maxHz)),
            border: const OutlineInputBorder(),
          ),
          onSubmitted: (t) => Navigator.pop(ctx, double.tryParse(t)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel'))),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, double.tryParse(controller.text)),
            child: Text(tr('Set')),
          ),
        ],
      ),
    );
    if (entered != null && entered > 0) {
      onChanged(entered.clamp(kMinCarrier, maxHz).toDouble());
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget nudge(IconData icon, double dir) => IconButton(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          iconSize: 22,
          color: Colors.white70,
          icon: Icon(icon),
          onPressed: () {
            final s = _stepFor(value);
            final snapped = (value / s).round() * s;
            onChanged(_tidy((snapped + dir * s).clamp(kMinCarrier, maxHz).toDouble()));
          },
        );
    final overCeiling = value >= maxHz;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 10),
          child: Row(children: [
            Expanded(
                child: Text(label,
                    style: const TextStyle(fontSize: 13, color: Colors.white70))),
            // Tap the number to type an exact frequency.
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => _typeValue(context),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('${fmtHz(value)} Hz',
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: overCeiling ? const Color(0xFFE5A03A) : _accent)),
                  const SizedBox(width: 4),
                  const Icon(Icons.edit, size: 13, color: Colors.white38),
                ]),
              ),
            ),
          ]),
        ),
        Row(children: [
          nudge(Icons.remove_circle, -1),
          Expanded(
            child: Slider(
              value: _toSlider(value).clamp(0.0, 1.0),
              onChanged: (t) => onChanged(_tidy(_fromSlider(t))),
            ),
          ),
          nudge(Icons.add_circle, 1),
        ]),
        // Decade marks, so the log spacing is readable rather than mysterious.
        // Positioned by their real log fraction — the range no longer spans a
        // whole number of decades, so evenly spacing them would misplace them.
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 44),
          child: _TickRow(
            fractions: [
              for (final hz in const [0.1, 1.0, 10.0, 100.0, 1000.0, 10000.0])
                if (hz <= maxHz) MapEntry(_labelFor(hz), _toSlider(hz)),
            ],
          ),
        ),
      ],
    );
  }
}

String _labelFor(double hz) {
  if (hz >= 1000) return '${(hz / 1000).toStringAsFixed(0)}k';
  return fmtHz(hz);
}

/// Scale marks laid out at explicit 0..1 positions across the track's width,
/// each centred on its mark (a plain Row can't do this — the spacing between
/// decades is even, but the labels themselves are not evenly wide).
class _TickRow extends StatelessWidget {
  const _TickRow({required this.fractions});
  final List<MapEntry<String, double>> fractions;

  @override
  Widget build(BuildContext context) {
    const h = 14.0, boxW = 34.0;
    return SizedBox(
      height: h,
      child: LayoutBuilder(
        builder: (context, c) => Stack(
          children: [
            for (final e in fractions)
              Positioned(
                left: (e.value * c.maxWidth) - boxW / 2,
                width: boxW,
                child: Text(e.key,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 10, color: Colors.white38)),
              ),
          ],
        ),
      ),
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
    // Spec #3: label left, live value right in purple, slider beneath.
    final valueText =
        '${suffix == 'Hz' ? fmtHz(value) : value.toStringAsFixed(0)}${suffix.isEmpty ? '' : ' $suffix'}';
    final slider = Slider(value: value.clamp(min, max).toDouble(), min: min, max: max, onChanged: onChanged);
    final header = Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SliderHeader(label: label, value: valueText),
    );
    if (step == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [header, slider],
      );
    }
    void bump(double dir) {
      final s = step!;
      final snapped = (value / s).round() * s;     // align to the step grid…
      onChanged((snapped + dir * s).clamp(min, max).toDouble()); // …then ± one step
    }
    // Spec #11: 44dp nudge targets, remove_circle / add_circle 22dp white70.
    Widget nudge(IconData icon, String tip, VoidCallback onTap) => IconButton(
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        iconSize: 22,
        color: Colors.white70,
        icon: Icon(icon), tooltip: tip, onPressed: onTap);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        header,
        Row(children: [
          nudge(Icons.remove_circle, '−$step', () => bump(-1)),
          Expanded(child: slider),
          nudge(Icons.add_circle, '+$step', () => bump(1)),
        ]),
      ],
    );
  }
}

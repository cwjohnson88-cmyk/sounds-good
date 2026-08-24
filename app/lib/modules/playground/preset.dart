import '../../audio/sg_audio_ffi.dart';

/// A saved Playground configuration. Mirrors the engine's controllable surface.
/// (Forerunner of the on-device Preset data model in architecture spec §6.)
class SgPreset {
  const SgPreset({
    required this.name,
    required this.mode,
    required this.carrier,
    required this.beat,
    required this.waveform,
    required this.volL,
    required this.volR,
    required this.volume,
    this.spatial = false,
    this.spatialMovement = 0.5,
    this.space = false,
    this.spaceAmount = 0.5,
  });

  final String name;
  final SgMode mode;
  final double carrier;
  final double beat;
  final SgWaveform waveform;
  final double volL;
  final double volR;
  final int volume;
  final bool spatial;
  final double spatialMovement;
  final bool space;
  final double spaceAmount;

  Map<String, dynamic> toJson() => {
        'name': name,
        'mode': mode.index,
        'carrier': carrier,
        'beat': beat,
        'waveform': waveform.index,
        'volL': volL,
        'volR': volR,
        'volume': volume,
        'spatial': spatial,
        'spatialMovement': spatialMovement,
        'space': space,
        'spaceAmount': spaceAmount,
      };

  /// Reads one persisted enum index safely. A raw `Values[j[k] as int]` throws
  /// on a missing key and on any index outside the enum — which would be a
  /// RangeError if the enum ever loses a member, and takes the whole preset
  /// with it. Fall back to the first member instead.
  static T _enumAt<T>(List<T> values, Object? raw) {
    final i = raw is int ? raw : (raw is num ? raw.toInt() : 0);
    return (i >= 0 && i < values.length) ? values[i] : values.first;
  }

  factory SgPreset.fromJson(Map<String, dynamic> j) => SgPreset(
        name: j['name'] as String,
        mode: _enumAt(SgMode.values, j['mode']),
        carrier: (j['carrier'] as num).toDouble(),
        beat: (j['beat'] as num).toDouble(),
        waveform: _enumAt(SgWaveform.values, j['waveform']),
        volL: (j['volL'] as num).toDouble(),
        volR: (j['volR'] as num).toDouble(),
        volume: j['volume'] as int,
        spatial: j['spatial'] as bool? ?? false,                       // back-compat
        spatialMovement: (j['spatialMovement'] as num?)?.toDouble() ?? 0.5,
        space: j['space'] as bool? ?? false,
        spaceAmount: (j['spaceAmount'] as num?)?.toDouble() ?? 0.5,
      );
}

/// Curated starting points, organized by band x neutral use-case (research §7).
/// Wording describes the range/experience only — never a claimed effect.
const List<SgPreset> kCuratedPresets = [
  SgPreset(name: 'Delta · deep rest', mode: SgMode.binaural, carrier: 110, beat: 2,
      waveform: SgWaveform.sine, volL: 0.5, volR: 0.5, volume: 6),
  SgPreset(name: 'Theta · meditation', mode: SgMode.binaural, carrier: 170, beat: 6,
      waveform: SgWaveform.sine, volL: 0.5, volR: 0.5, volume: 6),
  // Center 203.915 so the ears land exactly on 200.0 L / 207.83 R (beat 7.83).
  SgPreset(name: 'Schumann · 7.83 Hz', mode: SgMode.binaural, carrier: 203.915, beat: 7.83,
      waveform: SgWaveform.sine, volL: 0.5, volR: 0.5, volume: 6),
  SgPreset(name: 'Alpha · calm focus', mode: SgMode.binaural, carrier: 200, beat: 10,
      waveform: SgWaveform.sine, volL: 0.5, volR: 0.5, volume: 7),
  SgPreset(name: 'Beta · alert focus', mode: SgMode.binaural, carrier: 240, beat: 18,
      waveform: SgWaveform.sine, volL: 0.5, volR: 0.5, volume: 7),
  SgPreset(name: 'Gamma · peak attention', mode: SgMode.binaural, carrier: 300, beat: 40,
      waveform: SgWaveform.sine, volL: 0.5, volR: 0.5, volume: 7),
];

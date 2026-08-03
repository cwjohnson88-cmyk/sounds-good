// Dart FFI bindings for the shared C++ audio core (native/audio_core, capi.h).
// This is the Dart side of the architecture spec §3 FFI boundary. It loads the
// native shared library and exposes a small, idiomatic Dart API over the flat
// C ABI. Keep the signatures here in lockstep with include/sg/capi.h.
import 'dart:ffi' as ffi;
import 'dart:io' show Platform;
import 'dart:typed_data';
import 'package:ffi/ffi.dart';

// ---- native function typedefs (must match capi.h) -------------------------
typedef _CreateC = ffi.Pointer<ffi.Void> Function(ffi.Double);
typedef _CreateD = ffi.Pointer<ffi.Void> Function(double);
typedef _DestroyC = ffi.Void Function(ffi.Pointer<ffi.Void>);
typedef _DestroyD = void Function(ffi.Pointer<ffi.Void>);
typedef _SetIntC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Int32);
typedef _SetIntD = void Function(ffi.Pointer<ffi.Void>, int);
typedef _SetDblC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Double);
typedef _SetDblD = void Function(ffi.Pointer<ffi.Void>, double);
typedef _SetGainsC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Float, ffi.Float);
typedef _SetGainsD = void Function(ffi.Pointer<ffi.Void>, double, double);
typedef _GetDblC = ffi.Double Function(ffi.Pointer<ffi.Void>);
typedef _GetDblD = double Function(ffi.Pointer<ffi.Void>);
typedef _RenderC = ffi.Void Function(
    ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Float>, ffi.Pointer<ffi.Float>, ffi.Int32);
typedef _RenderD = void Function(
    ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Float>, ffi.Pointer<ffi.Float>, int);
typedef _CentsC = ffi.Double Function(ffi.Double);
typedef _CentsD = double Function(double);
typedef _RetIntC = ffi.Int32 Function(ffi.Pointer<ffi.Void>);
typedef _RetIntD = int Function(ffi.Pointer<ffi.Void>);
typedef _SetFloatC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Float);
typedef _SetFloatD = void Function(ffi.Pointer<ffi.Void>, double);

enum SgMode { binaural, isochronic }
enum SgWaveform { sine, triangle, square, sawtooth }

/// Loads `libsg_audio_core_ffi` for the current platform.
/// [path] overrides the default name (used by host tests pointing at a build dir).
ffi.DynamicLibrary _open([String? path]) {
  if (path != null) return ffi.DynamicLibrary.open(path);
  if (Platform.isWindows) return ffi.DynamicLibrary.open('sg_audio_core_ffi.dll');
  if (Platform.isMacOS || Platform.isIOS) {
    // On iOS the symbols are statically linked into the runner process.
    return Platform.isIOS
        ? ffi.DynamicLibrary.process()
        : ffi.DynamicLibrary.open('libsg_audio_core_ffi.dylib');
  }
  return ffi.DynamicLibrary.open('libsg_audio_core_ffi.so'); // Android / Linux
}

/// Thin, safe Dart wrapper over the native AudioCore.
///
/// Real-time output is driven by the native audio glue (spec §3 ios/android);
/// [renderToFloat32] is the offline path used for tests and waveform previews.
class SgAudioEngine {
  SgAudioEngine({double sampleRate = 48000.0, String? libraryPath})
      : _lib = _open(libraryPath) {
    _create = _lib.lookupFunction<_CreateC, _CreateD>('sg_create');
    _destroy = _lib.lookupFunction<_DestroyC, _DestroyD>('sg_destroy');
    _setMode = _lib.lookupFunction<_SetIntC, _SetIntD>('sg_set_mode');
    _setCarrier = _lib.lookupFunction<_SetDblC, _SetDblD>('sg_set_carrier');
    _setBeat = _lib.lookupFunction<_SetDblC, _SetDblD>('sg_set_beat');
    _setWaveform = _lib.lookupFunction<_SetIntC, _SetIntD>('sg_set_waveform');
    _setGains = _lib.lookupFunction<_SetGainsC, _SetGainsD>('sg_set_channel_gains');
    _setVolume = _lib.lookupFunction<_SetIntC, _SetIntD>('sg_set_volume_level');
    _leftFreq = _lib.lookupFunction<_GetDblC, _GetDblD>('sg_left_freq');
    _rightFreq = _lib.lookupFunction<_GetDblC, _GetDblD>('sg_right_freq');
    _beat = _lib.lookupFunction<_GetDblC, _GetDblD>('sg_beat');
    _render = _lib.lookupFunction<_RenderC, _RenderD>('sg_render');
    _start = _lib.lookupFunction<_RetIntC, _RetIntD>('sg_start');
    _stop = _lib.lookupFunction<_DestroyC, _DestroyD>('sg_stop');
    _isPlaying = _lib.lookupFunction<_RetIntC, _RetIntD>('sg_is_playing');
    _setSpatial = _lib.lookupFunction<_SetIntC, _SetIntD>('sg_set_spatial');
    _setSpatialMovement = _lib.lookupFunction<_SetFloatC, _SetFloatD>('sg_set_spatial_movement');
    _setSpace = _lib.lookupFunction<_SetIntC, _SetIntD>('sg_set_space');
    _setSpaceAmount = _lib.lookupFunction<_SetFloatC, _SetFloatD>('sg_set_space_amount');
    _handle = _create(sampleRate);
    this.sampleRate = sampleRate;
  }

  /// The rate the engine renders at. Sampling can only carry frequencies below
  /// half of this (Nyquist) — see [ceilingHz].
  late final double sampleRate;

  /// Highest frequency this engine can actually reproduce. Ask for more and the
  /// native oscillator mutes rather than folding the tone down to a wrong pitch.
  double get ceilingHz => sampleRate * 0.5;

  final ffi.DynamicLibrary _lib;
  late final _CreateD _create;
  late final _DestroyD _destroy;
  late final _SetIntD _setMode;
  late final _SetDblD _setCarrier;
  late final _SetDblD _setBeat;
  late final _SetIntD _setWaveform;
  late final _SetGainsD _setGains;
  late final _SetIntD _setVolume;
  late final _GetDblD _leftFreq;
  late final _GetDblD _rightFreq;
  late final _GetDblD _beat;
  late final _RenderD _render;
  late final _RetIntD _start;
  late final _DestroyD _stop;
  late final _RetIntD _isPlaying;
  late final _SetIntD _setSpatial;
  late final _SetFloatD _setSpatialMovement;
  late final _SetIntD _setSpace;
  late final _SetFloatD _setSpaceAmount;
  late final ffi.Pointer<ffi.Void> _handle;
  bool _disposed = false;

  set mode(SgMode m) => _setMode(_handle, m.index);
  set carrier(double hz) => _setCarrier(_handle, hz);
  set beat(double hz) => _setBeat(_handle, hz);
  set waveform(SgWaveform w) => _setWaveform(_handle, w.index);
  void setChannelGains(double l, double r) => _setGains(_handle, l, r);
  set volumeLevel(int level) => _setVolume(_handle, level);

  double get leftFreq => _leftFreq(_handle);
  double get rightFreq => _rightFreq(_handle);
  double get centerBeat => _beat(_handle);

  /// Start real-time playback to the system audio device. Returns true on success.
  bool start() => _start(_handle) == 1;
  void stop() => _stop(_handle);
  bool get isPlaying => _isPlaying(_handle) == 1;

  /// Orbital sound layer (headphones): toggle and orbit speed (0..1).
  set spatial(bool on) => _setSpatial(_handle, on ? 1 : 0);
  set spatialMovement(double rate) => _setSpatialMovement(_handle, rate);

  /// "Space" room reverb + width (same effect as My Music's Space control).
  set space(bool on) => _setSpace(_handle, on ? 1 : 0);
  set spaceAmount(double amount) => _setSpaceAmount(_handle, amount);

  /// Renders [frames] stereo samples. Returns interleaved-by-channel pair (L, R).
  (Float32List, Float32List) renderToFloat32(int frames) {
    final l = calloc<ffi.Float>(frames);
    final r = calloc<ffi.Float>(frames);
    try {
      _render(_handle, l, r, frames);
      final outL = Float32List.fromList(l.asTypedList(frames));
      final outR = Float32List.fromList(r.asTypedList(frames));
      return (outL, outR);
    } finally {
      calloc.free(l);
      calloc.free(r);
    }
  }

  /// Pure tuning helper: cents of [targetA] relative to A=440.
  double centsFromA(double targetA) =>
      _lib.lookupFunction<_CentsC, _CentsD>('sg_cents_from_a')(targetA);

  void dispose() {
    if (_disposed) return;
    _destroy(_handle);
    _disposed = true;
  }
}

// Dart FFI bindings for the native music file player (capi.h sg_music_*).
// Separate handle from the tone engine; same shared library.
import 'dart:ffi' as ffi;
import 'dart:io' show Platform;
import 'package:ffi/ffi.dart';

typedef _CreateC = ffi.Pointer<ffi.Void> Function(ffi.Double);
typedef _CreateD = ffi.Pointer<ffi.Void> Function(double);
typedef _VoidC = ffi.Void Function(ffi.Pointer<ffi.Void>);
typedef _VoidD = void Function(ffi.Pointer<ffi.Void>);
typedef _LoadC = ffi.Int32 Function(ffi.Pointer<ffi.Void>, ffi.Pointer<Utf8>);
typedef _LoadD = int Function(ffi.Pointer<ffi.Void>, ffi.Pointer<Utf8>);
typedef _LoadVoidC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Pointer<Utf8>);
typedef _LoadVoidD = void Function(ffi.Pointer<ffi.Void>, ffi.Pointer<Utf8>);
typedef _GetDblC = ffi.Double Function(ffi.Pointer<ffi.Void>);
typedef _GetDblD = double Function(ffi.Pointer<ffi.Void>);
typedef _GetIntC = ffi.Int32 Function(ffi.Pointer<ffi.Void>);
typedef _GetIntD = int Function(ffi.Pointer<ffi.Void>);
typedef _SetDblC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Double);
typedef _SetDblD = void Function(ffi.Pointer<ffi.Void>, double);
typedef _SetIntC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Int32);
typedef _SetIntD = void Function(ffi.Pointer<ffi.Void>, int);
typedef _SetFloatC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Float);
typedef _SetFloatD = void Function(ffi.Pointer<ffi.Void>, double);
typedef _EqBandC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Int32, ffi.Float);
typedef _EqBandD = void Function(ffi.Pointer<ffi.Void>, int, double);
typedef _BedC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Int32, ffi.Double, ffi.Double, ffi.Float);
typedef _BedD = void Function(ffi.Pointer<ffi.Void>, int, double, double, double);
typedef _VinylC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Int32, ffi.Float);
typedef _VinylD = void Function(ffi.Pointer<ffi.Void>, int, double);

ffi.DynamicLibrary _open() {
  if (Platform.isWindows) return ffi.DynamicLibrary.open('sg_audio_core_ffi.dll');
  if (Platform.isMacOS) return ffi.DynamicLibrary.open('libsg_audio_core_ffi.dylib');
  if (Platform.isIOS) return ffi.DynamicLibrary.process();
  return ffi.DynamicLibrary.open('libsg_audio_core_ffi.so');
}

/// High-level wrapper over the native FilePlayer ("Tune Your Own Music").
class SgMusicEngine {
  SgMusicEngine({double sampleRate = 48000.0}) : _lib = _open() {
    _create = _lib.lookupFunction<_CreateC, _CreateD>('sg_music_create');
    _destroy = _lib.lookupFunction<_VoidC, _VoidD>('sg_music_destroy');
    _load = _lib.lookupFunction<_LoadC, _LoadD>('sg_music_load');
    _loadPlayAsync = _lib.lookupFunction<_LoadVoidC, _LoadVoidD>('sg_music_load_play_async');
    _silence = _lib.lookupFunction<_VoidC, _VoidD>('sg_music_silence');
    _preload = _lib.lookupFunction<_LoadVoidC, _LoadVoidD>('sg_music_preload');
    _clearPreload = _lib.lookupFunction<_VoidC, _VoidD>('sg_music_clear_preload');
    _advancePreloaded = _lib.lookupFunction<_GetIntC, _GetIntD>('sg_music_advance_preloaded');
    _takeAdvanced = _lib.lookupFunction<_GetIntC, _GetIntD>('sg_music_take_advanced');
    _duration = _lib.lookupFunction<_GetDblC, _GetDblD>('sg_music_duration');
    _position = _lib.lookupFunction<_GetDblC, _GetDblD>('sg_music_position');
    _play = _lib.lookupFunction<_GetIntC, _GetIntD>('sg_music_play');
    _pause = _lib.lookupFunction<_VoidC, _VoidD>('sg_music_pause');
    _seek = _lib.lookupFunction<_SetDblC, _SetDblD>('sg_music_seek');
    _isPlaying = _lib.lookupFunction<_GetIntC, _GetIntD>('sg_music_is_playing');
    _isRendering = _lib.lookupFunction<_GetIntC, _GetIntD>('sg_music_is_rendering');
    _setTuning = _lib.lookupFunction<_SetDblC, _SetDblD>('sg_music_set_tuning');
    _setCents = _lib.lookupFunction<_SetDblC, _SetDblD>('sg_music_set_cents');
    _setEqBand = _lib.lookupFunction<_EqBandC, _EqBandD>('sg_music_set_eq_band');
    _setBed = _lib.lookupFunction<_BedC, _BedD>('sg_music_set_tonebed');
    _setSpatial = _lib.lookupFunction<_SetIntC, _SetIntD>('sg_music_set_spatial');
    _setSpatialMovement = _lib.lookupFunction<_SetFloatC, _SetFloatD>('sg_music_set_spatial_movement');
    _setEightD = _lib.lookupFunction<_VinylC, _VinylD>('sg_music_set_eightd');
    _setVinyl = _lib.lookupFunction<_VinylC, _VinylD>('sg_music_set_vinyl');
    _setVolume = _lib.lookupFunction<_SetIntC, _SetIntD>('sg_music_set_volume');
    _handle = _create(sampleRate);
  }

  final ffi.DynamicLibrary _lib;
  late final _CreateD _create;
  late final _VoidD _destroy, _pause, _silence, _clearPreload;
  late final _LoadD _load;
  late final _LoadVoidD _loadPlayAsync, _preload;
  late final _GetIntD _advancePreloaded, _takeAdvanced;
  late final _GetDblD _duration, _position;
  late final _GetIntD _play, _isPlaying, _isRendering;
  late final _SetDblD _seek, _setTuning, _setCents;
  late final _EqBandD _setEqBand;
  late final _BedD _setBed;
  late final _SetIntD _setSpatial, _setVolume;
  late final _SetFloatD _setSpatialMovement;
  late final _VinylD _setVinyl, _setEightD;
  late final ffi.Pointer<ffi.Void> _handle;
  bool _disposed = false;

  /// Decode + load a local file. Returns true on success.
  bool load(String path) {
    final p = path.toNativeUtf8();
    try {
      return _load(_handle, p) == 1;
    } finally {
      malloc.free(p);
    }
  }

  /// Decode on a native background thread and start playing when ready (the
  /// current track keeps playing until then). Returns immediately — no UI freeze.
  void loadAndPlayAsync(String path) {
    final p = path.toNativeUtf8();
    try {
      _loadPlayAsync(_handle, p);
    } finally {
      malloc.free(p);
    }
  }

  double get duration => _duration(_handle);
  double get position => _position(_handle);
  bool play() => _play(_handle) == 1;
  void pause() => _pause(_handle);
  void silenceNow() => _silence(_handle); // instant mute (e.g. on skip)

  // ---- gapless preload ----
  void preloadNext(String path) {
    final p = path.toNativeUtf8();
    try { _preload(_handle, p); } finally { malloc.free(p); }
  }
  void clearPreload() => _clearPreload(_handle);
  bool advancePreloaded() => _advancePreloaded(_handle) == 1; // swap preloaded next in now
  bool takeAdvanced() => _takeAdvanced(_handle) == 1;         // did the engine auto-advance?
  void seek(double seconds) => _seek(_handle, seconds);
  bool get isPlaying => _isPlaying(_handle) == 1;
  /// True while the progressive 432 render is still filling the CURRENT track's
  /// buffer. Starting another heavy render (the gapless preload) during this
  /// starves the current one and playback stalls/skips — so callers wait.
  bool get isRendering => _isRendering(_handle) == 1;

  set tuning(double a) => _setTuning(_handle, a);
  set cents(double c) => _setCents(_handle, c);
  void setEqBand(int index, double db) => _setEqBand(_handle, index, db);
  void setToneBed(bool on, double carrier, double beat, double level) =>
      _setBed(_handle, on ? 1 : 0, carrier, beat, level);
  set spatial(bool on) => _setSpatial(_handle, on ? 1 : 0);
  set spatialMovement(double rate) => _setSpatialMovement(_handle, rate);
  void setEightD(bool on, double rate) => _setEightD(_handle, on ? 1 : 0, rate);
  void setVinyl(bool on, double amount) => _setVinyl(_handle, on ? 1 : 0, amount);
  set volumeLevel(int level) => _setVolume(_handle, level);

  void dispose() {
    if (_disposed) return;
    _pause(_handle);
    _destroy(_handle);
    _disposed = true;
  }
}

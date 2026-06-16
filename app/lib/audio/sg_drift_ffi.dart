// Dart FFI bindings for the native Sleep/Drift engine (capi.h sg_drift_*).
import 'dart:ffi' as ffi;
import 'dart:io' show Platform;
import 'dart:isolate';
import 'package:ffi/ffi.dart';

typedef _CreateC = ffi.Pointer<ffi.Void> Function(ffi.Double);
typedef _CreateD = ffi.Pointer<ffi.Void> Function(double);
typedef _VoidC = ffi.Void Function(ffi.Pointer<ffi.Void>);
typedef _VoidD = void Function(ffi.Pointer<ffi.Void>);
typedef _SetIntC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Int32);
typedef _SetIntD = void Function(ffi.Pointer<ffi.Void>, int);
typedef _GetIntC = ffi.Int32 Function(ffi.Pointer<ffi.Void>);
typedef _GetIntD = int Function(ffi.Pointer<ffi.Void>);
typedef _SetDblC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Double);
typedef _SetDblD = void Function(ffi.Pointer<ffi.Void>, double);
typedef _BedC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Int32, ffi.Double, ffi.Float);
typedef _BedD = void Function(ffi.Pointer<ffi.Void>, int, double, double);
typedef _ToneC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Double, ffi.Float);
typedef _ToneD = void Function(ffi.Pointer<ffi.Void>, double, double);
typedef _LoadC = ffi.Int32 Function(ffi.Pointer<ffi.Void>, ffi.Pointer<Utf8>);
typedef _LoadD = int Function(ffi.Pointer<ffi.Void>, ffi.Pointer<Utf8>);
typedef _SetFloatC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Float);
typedef _SetFloatD = void Function(ffi.Pointer<ffi.Void>, double);
typedef _ExportC = ffi.Int32 Function(ffi.Pointer<ffi.Void>, ffi.Pointer<Utf8>, ffi.Double, ffi.Int32);
typedef _ExportD = int Function(ffi.Pointer<ffi.Void>, ffi.Pointer<Utf8>, double, int);

ffi.DynamicLibrary _open() {
  if (Platform.isWindows) return ffi.DynamicLibrary.open('sg_audio_core_ffi.dll');
  if (Platform.isMacOS) return ffi.DynamicLibrary.open('libsg_audio_core_ffi.dylib');
  if (Platform.isIOS) return ffi.DynamicLibrary.process();
  return ffi.DynamicLibrary.open('libsg_audio_core_ffi.so');
}

enum Scape { rain, ocean, drone, ragingRiver, babblingBrook }

class SgDriftEngine {
  SgDriftEngine({double sampleRate = 48000.0}) : _lib = _open() {
    _create = _lib.lookupFunction<_CreateC, _CreateD>('sg_drift_create');
    _destroy = _lib.lookupFunction<_VoidC, _VoidD>('sg_drift_destroy');
    _setScape = _lib.lookupFunction<_SetIntC, _SetIntD>('sg_drift_set_scape');
    _setBed = _lib.lookupFunction<_BedC, _BedD>('sg_drift_set_bed');
    _setTone = _lib.lookupFunction<_ToneC, _ToneD>('sg_drift_set_tone');
    _setScapeLevel = _lib.lookupFunction<_SetFloatC, _SetFloatD>('sg_drift_set_scape_level');
    _setSpace = _lib.lookupFunction<_SetIntC, _SetIntD>('sg_drift_set_space');
    _setSpaceAmount = _lib.lookupFunction<_SetFloatC, _SetFloatD>('sg_drift_set_space_amount');
    _loadFile = _lib.lookupFunction<_LoadC, _LoadD>('sg_drift_load_file');
    _setFileLevel = _lib.lookupFunction<_SetFloatC, _SetFloatD>('sg_drift_set_file_level');
    _clearFile = _lib.lookupFunction<_VoidC, _VoidD>('sg_drift_clear_file');
    _setVolume = _lib.lookupFunction<_SetIntC, _SetIntD>('sg_drift_set_volume');
    _play = _lib.lookupFunction<_GetIntC, _GetIntD>('sg_drift_play');
    _stop = _lib.lookupFunction<_VoidC, _VoidD>('sg_drift_stop');
    _isPlaying = _lib.lookupFunction<_GetIntC, _GetIntD>('sg_drift_is_playing');
    _sleepFade = _lib.lookupFunction<_SetDblC, _SetDblD>('sg_drift_begin_sleep_fade');
    _exportMp3 = _lib.lookupFunction<_ExportC, _ExportD>('sg_drift_export_mp3');
    _handle = _create(sampleRate);
  }

  final ffi.DynamicLibrary _lib;
  late final _CreateD _create;
  late final _VoidD _destroy, _stop;
  late final _SetIntD _setScape, _setVolume, _setSpace;
  late final _BedD _setBed;
  late final _ToneD _setTone;
  late final _SetFloatD _setScapeLevel, _setSpaceAmount;
  late final _LoadD _loadFile;
  late final _SetFloatD _setFileLevel;
  late final _VoidD _clearFile;
  late final _GetIntD _play, _isPlaying;
  late final _SetDblD _sleepFade;
  late final _ExportD _exportMp3;
  late final ffi.Pointer<ffi.Void> _handle;
  bool _disposed = false;

  set scape(Scape s) => _setScape(_handle, s.index);
  void setScapeNone() => _setScape(_handle, -1); // no soundscape
  void setBed(bool on, double beat, double level) => _setBed(_handle, on ? 1 : 0, beat, level);
  void setTone(double hz, double level) => _setTone(_handle, hz, level);
  set scapeLevel(double level) => _setScapeLevel(_handle, level);
  set space(bool on) => _setSpace(_handle, on ? 1 : 0);
  set spaceAmount(double amount) => _setSpaceAmount(_handle, amount);
  /// Drop in your own track (decoded to memory, loops under the mix). Returns false on failure.
  bool loadFile(String path) {
    final p = path.toNativeUtf8();
    try { return _loadFile(_handle, p) == 1; } finally { malloc.free(p); }
  }
  set fileLevel(double level) => _setFileLevel(_handle, level);
  void clearFile() => _clearFile(_handle);
  set volumeLevel(int level) => _setVolume(_handle, level);
  bool play() => _play(_handle) == 1;
  void stop() => _stop(_handle);
  bool get isPlaying => _isPlaying(_handle) == 1;
  void beginSleepFade(double seconds) => _sleepFade(_handle, seconds);

  /// Render the sleep mix (soundscape + bed + tone + dropped track) to an MP3.
  bool exportMp3(String path, double seconds, {int bitrateKbps = 192}) {
    final p = path.toNativeUtf8();
    try { return _exportMp3(_handle, p, seconds, bitrateKbps) == 1; } finally { malloc.free(p); }
  }

  /// Same render, but OFF the UI thread (a background isolate) so a long export
  /// can't freeze the app and trigger an Android "not responding" kill.
  Future<bool> exportMp3Async(String path, double seconds, {int bitrateKbps = 192}) {
    final addr = _handle.address;
    return Isolate.run(() {
      final lib = _open();
      final fn = lib.lookupFunction<_ExportC, _ExportD>('sg_drift_export_mp3');
      final p = path.toNativeUtf8();
      try { return fn(ffi.Pointer.fromAddress(addr), p, seconds, bitrateKbps) == 1; }
      finally { malloc.free(p); }
    });
  }

  void dispose() {
    if (_disposed) return;
    _stop(_handle);
    _destroy(_handle);
    _disposed = true;
  }
}

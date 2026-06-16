// Dart FFI bindings for the native VoiceEngine (capi.h sg_voice_*).
import 'dart:ffi' as ffi;
import 'dart:io' show Platform;
import 'dart:typed_data';
import 'package:ffi/ffi.dart';

typedef _CreateC = ffi.Pointer<ffi.Void> Function(ffi.Double);
typedef _CreateD = ffi.Pointer<ffi.Void> Function(double);
typedef _VoidC = ffi.Void Function(ffi.Pointer<ffi.Void>);
typedef _VoidD = void Function(ffi.Pointer<ffi.Void>);
typedef _GetIntC = ffi.Int32 Function(ffi.Pointer<ffi.Void>);
typedef _GetIntD = int Function(ffi.Pointer<ffi.Void>);
typedef _GetDblC = ffi.Double Function(ffi.Pointer<ffi.Void>);
typedef _GetDblD = double Function(ffi.Pointer<ffi.Void>);
typedef _SetIntC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Int32);
typedef _SetIntD = void Function(ffi.Pointer<ffi.Void>, int);
typedef _SetDblC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Double);
typedef _SetDblD = void Function(ffi.Pointer<ffi.Void>, double);
typedef _SetFloatC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Float);
typedef _SetFloatD = void Function(ffi.Pointer<ffi.Void>, double);
typedef _CopyC = ffi.Int32 Function(ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Float>, ffi.Int32);
typedef _CopyD = int Function(ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Float>, int);
typedef _LoadC = ffi.Int32 Function(ffi.Pointer<ffi.Void>, ffi.Pointer<Utf8>);
typedef _LoadD = int Function(ffi.Pointer<ffi.Void>, ffi.Pointer<Utf8>);
typedef _EqC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Int32, ffi.Float);
typedef _EqD = void Function(ffi.Pointer<ffi.Void>, int, double);
typedef _BgC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Int32, ffi.Float);
typedef _BgD = void Function(ffi.Pointer<ffi.Void>, int, double);
typedef _ToneC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Double, ffi.Float);
typedef _ToneD = void Function(ffi.Pointer<ffi.Void>, double, double);
typedef _BinC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Double, ffi.Double, ffi.Float);
typedef _BinD = void Function(ffi.Pointer<ffi.Void>, double, double, double);
typedef _ExportC = ffi.Int32 Function(ffi.Pointer<ffi.Void>, ffi.Pointer<Utf8>, ffi.Double, ffi.Int32);
typedef _ExportD = int Function(ffi.Pointer<ffi.Void>, ffi.Pointer<Utf8>, double, int);

ffi.DynamicLibrary _open() {
  if (Platform.isWindows) return ffi.DynamicLibrary.open('sg_audio_core_ffi.dll');
  if (Platform.isMacOS) return ffi.DynamicLibrary.open('libsg_audio_core_ffi.dylib');
  if (Platform.isIOS) return ffi.DynamicLibrary.process();
  return ffi.DynamicLibrary.open('libsg_audio_core_ffi.so');
}

class SgVoiceEngine {
  SgVoiceEngine({double sampleRate = 48000.0}) : _lib = _open() {
    _create = _lib.lookupFunction<_CreateC, _CreateD>('sg_voice_create');
    _destroy = _lib.lookupFunction<_VoidC, _VoidD>('sg_voice_destroy');
    _startRec = _lib.lookupFunction<_GetIntC, _GetIntD>('sg_voice_start_record');
    _stopRec = _lib.lookupFunction<_VoidC, _VoidD>('sg_voice_stop_record');
    _isRec = _lib.lookupFunction<_GetIntC, _GetIntD>('sg_voice_is_recording');
    _recSecs = _lib.lookupFunction<_GetDblC, _GetDblD>('sg_voice_recorded_seconds');
    _takeFrames = _lib.lookupFunction<_GetIntC, _GetIntD>('sg_voice_take_frames');
    _copyTake = _lib.lookupFunction<_CopyC, _CopyD>('sg_voice_copy_take');
    _loadFile = _lib.lookupFunction<_LoadC, _LoadD>('sg_voice_load_file');
    _play = _lib.lookupFunction<_GetIntC, _GetIntD>('sg_voice_play');
    _stop = _lib.lookupFunction<_VoidC, _VoidD>('sg_voice_stop');
    _isPlaying = _lib.lookupFunction<_GetIntC, _GetIntD>('sg_voice_is_playing');
    _sleepFade = _lib.lookupFunction<_SetDblC, _SetDblD>('sg_voice_begin_sleep_fade');
    _setRumble = _lib.lookupFunction<_SetIntC, _SetIntD>('sg_voice_set_rumble');
    _setGate = _lib.lookupFunction<_SetIntC, _SetIntD>('sg_voice_set_gate');
    _setGateDepth = _lib.lookupFunction<_SetFloatC, _SetFloatD>('sg_voice_set_gate_depth');
    _setEq = _lib.lookupFunction<_EqC, _EqD>('sg_voice_set_eq');
    _setVoiceVol = _lib.lookupFunction<_SetFloatC, _SetFloatD>('sg_voice_set_voice_volume');
    _setLoop = _lib.lookupFunction<_SetIntC, _SetIntD>('sg_voice_set_loop');
    _setBg = _lib.lookupFunction<_BgC, _BgD>('sg_voice_set_background');
    _setTone = _lib.lookupFunction<_ToneC, _ToneD>('sg_voice_set_tone');
    _setBin = _lib.lookupFunction<_BinC, _BinD>('sg_voice_set_binaural');
    _setVolume = _lib.lookupFunction<_SetIntC, _SetIntD>('sg_voice_set_volume');
    _exportMp3 = _lib.lookupFunction<_ExportC, _ExportD>('sg_voice_export_mp3');
    _handle = _create(sampleRate);
  }

  final ffi.DynamicLibrary _lib;
  late final _CreateD _create;
  late final _VoidD _destroy, _stopRec, _stop;
  late final _GetIntD _startRec, _isRec, _takeFrames, _play, _isPlaying;
  late final _GetDblD _recSecs;
  late final _CopyD _copyTake;
  late final _LoadD _loadFile;
  late final _SetDblD _sleepFade;
  late final _SetIntD _setRumble, _setGate, _setLoop, _setVolume;
  late final _SetFloatD _setGateDepth, _setVoiceVol;
  late final _EqD _setEq;
  late final _BgD _setBg;
  late final _ToneD _setTone;
  late final _BinD _setBin;
  late final _ExportD _exportMp3;
  late final ffi.Pointer<ffi.Void> _handle;
  bool _disposed = false;

  bool startRecord() => _startRec(_handle) == 1;
  void stopRecord() => _stopRec(_handle);
  bool get isRecording => _isRec(_handle) == 1;
  double get recordedSeconds => _recSecs(_handle);
  int get takeFrames => _takeFrames(_handle);

  /// Copy the current take out to Dart (for saving to a WAV).
  Float32List copyTake() {
    final n = _takeFrames(_handle);
    if (n <= 0) return Float32List(0);
    final ptr = calloc<ffi.Float>(n);
    try {
      final got = _copyTake(_handle, ptr, n);
      return Float32List.fromList(ptr.asTypedList(got));
    } finally {
      calloc.free(ptr);
    }
  }

  bool loadFile(String path) {
    final p = path.toNativeUtf8();
    try {
      return _loadFile(_handle, p) == 1;
    } finally {
      malloc.free(p);
    }
  }

  bool play() => _play(_handle) == 1;
  void stop() => _stop(_handle);
  bool get isPlaying => _isPlaying(_handle) == 1;
  void beginSleepFade(double seconds) => _sleepFade(_handle, seconds);

  set rumble(bool on) => _setRumble(_handle, on ? 1 : 0);
  set gate(bool on) => _setGate(_handle, on ? 1 : 0);
  set gateDepth(double d) => _setGateDepth(_handle, d);
  void setEq(int band, double db) => _setEq(_handle, band, db);
  set voiceVolume(double v) => _setVoiceVol(_handle, v);
  set loop(bool on) => _setLoop(_handle, on ? 1 : 0);
  void setBackground(int scape, double level) => _setBg(_handle, scape, level);
  void setTone(double hz, double level) => _setTone(_handle, hz, level);
  /// Binaural beat bed under the voice (carrier + beat Hz). level<=0 turns it off.
  void setBinaural(double carrier, double beat, double level) => _setBin(_handle, carrier, beat, level);
  set volumeLevel(int level) => _setVolume(_handle, level);

  /// Render the voice mix (take + cleanup + EQ + overlays) to an MP3. Returns true on success.
  bool exportMp3(String path, double seconds, {int bitrateKbps = 192}) {
    final p = path.toNativeUtf8();
    try { return _exportMp3(_handle, p, seconds, bitrateKbps) == 1; } finally { malloc.free(p); }
  }

  void dispose() {
    if (_disposed) return;
    _stopRec(_handle);
    _stop(_handle);
    _destroy(_handle);
    _disposed = true;
  }
}

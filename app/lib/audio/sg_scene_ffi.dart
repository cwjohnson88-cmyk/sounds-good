// Dart FFI bindings for the native SceneEngine (capi.h sg_scene_*).
import 'dart:ffi' as ffi;
import 'dart:io' show Platform;
import 'dart:isolate';
import 'package:ffi/ffi.dart';

typedef _CreateC = ffi.Pointer<ffi.Void> Function(ffi.Double);
typedef _CreateD = ffi.Pointer<ffi.Void> Function(double);
typedef _VoidC = ffi.Void Function(ffi.Pointer<ffi.Void>);
typedef _VoidD = void Function(ffi.Pointer<ffi.Void>);
typedef _AddToneC = ffi.Int32 Function(ffi.Pointer<ffi.Void>, ffi.Double, ffi.Float);
typedef _AddToneD = int Function(ffi.Pointer<ffi.Void>, double, double);
typedef _AddBinC = ffi.Int32 Function(ffi.Pointer<ffi.Void>, ffi.Double, ffi.Double, ffi.Float);
typedef _AddBinD = int Function(ffi.Pointer<ffi.Void>, double, double, double);
typedef _AddElemC = ffi.Int32 Function(ffi.Pointer<ffi.Void>, ffi.Int32, ffi.Float);
typedef _AddElemD = int Function(ffi.Pointer<ffi.Void>, int, double);
typedef _BinC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Int32, ffi.Double, ffi.Double);
typedef _BinD = void Function(ffi.Pointer<ffi.Void>, int, double, double);
typedef _AddScapeC = ffi.Int32 Function(ffi.Pointer<ffi.Void>, ffi.Int32, ffi.Float);
typedef _AddScapeD = int Function(ffi.Pointer<ffi.Void>, int, double);
typedef _AddFileC = ffi.Int32 Function(ffi.Pointer<ffi.Void>, ffi.Pointer<Utf8>, ffi.Int32, ffi.Float);
typedef _AddFileD = int Function(ffi.Pointer<ffi.Void>, ffi.Pointer<Utf8>, int, double);
typedef _LevelC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Int32, ffi.Float);
typedef _LevelD = void Function(ffi.Pointer<ffi.Void>, int, double);
typedef _PosC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Int32, ffi.Double, ffi.Double, ffi.Double);
typedef _PosD = void Function(ffi.Pointer<ffi.Void>, int, double, double, double);
typedef _SpatC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Int32, ffi.Int32);
typedef _SpatD = void Function(ffi.Pointer<ffi.Void>, int, int);
typedef _OrbitC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Int32, ffi.Int32, ffi.Double);
typedef _OrbitD = void Function(ffi.Pointer<ffi.Void>, int, int, double);
typedef _FloatC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Float);
typedef _FloatD = void Function(ffi.Pointer<ffi.Void>, double);
typedef _IdC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Int32);
typedef _IdD = void Function(ffi.Pointer<ffi.Void>, int);
typedef _GetIntC = ffi.Int32 Function(ffi.Pointer<ffi.Void>);
typedef _GetIntD = int Function(ffi.Pointer<ffi.Void>);
typedef _SetIntC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Int32);
typedef _SetIntD = void Function(ffi.Pointer<ffi.Void>, int);
typedef _ExportC = ffi.Int32 Function(ffi.Pointer<ffi.Void>, ffi.Pointer<Utf8>, ffi.Double, ffi.Int32);
typedef _ExportD = int Function(ffi.Pointer<ffi.Void>, ffi.Pointer<Utf8>, double, int);
typedef _SchedC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Int32, ffi.Double, ffi.Double, ffi.Double, ffi.Double);
typedef _SchedD = void Function(ffi.Pointer<ffi.Void>, int, double, double, double, double);
// Clips: (handle, layerId, [index,] start, len, srcOffset, fadeIn, fadeOut, gain)
typedef _ClipAddC = ffi.Int32 Function(ffi.Pointer<ffi.Void>, ffi.Int32, ffi.Double, ffi.Double,
    ffi.Double, ffi.Double, ffi.Double, ffi.Float);
typedef _ClipAddD = int Function(ffi.Pointer<ffi.Void>, int, double, double,
    double, double, double, double);
typedef _ClipUpdC = ffi.Int32 Function(ffi.Pointer<ffi.Void>, ffi.Int32, ffi.Int32, ffi.Double,
    ffi.Double, ffi.Double, ffi.Double, ffi.Double, ffi.Float);
typedef _ClipUpdD = int Function(ffi.Pointer<ffi.Void>, int, int, double,
    double, double, double, double, double);
typedef _ClipIdxC = ffi.Int32 Function(ffi.Pointer<ffi.Void>, ffi.Int32, ffi.Int32);
typedef _ClipIdxD = int Function(ffi.Pointer<ffi.Void>, int, int);
typedef _ClipLayerC = ffi.Int32 Function(ffi.Pointer<ffi.Void>, ffi.Int32);
typedef _ClipLayerD = int Function(ffi.Pointer<ffi.Void>, int);
typedef _ClipClearC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Int32);
typedef _ClipClearD = void Function(ffi.Pointer<ffi.Void>, int);
typedef _StageAddC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Double, ffi.Double,
    ffi.Double, ffi.Double, ffi.Double, ffi.Float);
typedef _StageAddD = void Function(ffi.Pointer<ffi.Void>, double, double,
    double, double, double, double);
typedef _GetDblC = ffi.Double Function(ffi.Pointer<ffi.Void>);
typedef _GetDblD = double Function(ffi.Pointer<ffi.Void>);
typedef _SeekC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Double);
typedef _SeekD = void Function(ffi.Pointer<ffi.Void>, double);

ffi.DynamicLibrary _open() {
  if (Platform.isWindows) return ffi.DynamicLibrary.open('sg_audio_core_ffi.dll');
  if (Platform.isMacOS) return ffi.DynamicLibrary.open('libsg_audio_core_ffi.dylib');
  if (Platform.isIOS) return ffi.DynamicLibrary.process();
  return ffi.DynamicLibrary.open('libsg_audio_core_ffi.so');
}

class SgSceneEngine {
  SgSceneEngine({double sampleRate = 48000.0}) : _lib = _open() {
    _create = _lib.lookupFunction<_CreateC, _CreateD>('sg_scene_create');
    _destroy = _lib.lookupFunction<_VoidC, _VoidD>('sg_scene_destroy');
    _addTone = _lib.lookupFunction<_AddToneC, _AddToneD>('sg_scene_add_tone');
    _addBin = _lib.lookupFunction<_AddBinC, _AddBinD>('sg_scene_add_binaural');
    _addElem = _lib.lookupFunction<_AddElemC, _AddElemD>('sg_scene_add_element');
    _setBin = _lib.lookupFunction<_BinC, _BinD>('sg_scene_set_layer_binaural');
    _addScape = _lib.lookupFunction<_AddScapeC, _AddScapeD>('sg_scene_add_soundscape');
    _addFile = _lib.lookupFunction<_AddFileC, _AddFileD>('sg_scene_add_file');
    _setLevel = _lib.lookupFunction<_LevelC, _LevelD>('sg_scene_set_layer_level');
    _setPos = _lib.lookupFunction<_PosC, _PosD>('sg_scene_set_layer_position');
    _setSpat = _lib.lookupFunction<_SpatC, _SpatD>('sg_scene_set_layer_spatial');
    _setOrbit = _lib.lookupFunction<_OrbitC, _OrbitD>('sg_scene_set_layer_orbit');
    _setSchedule = _lib.lookupFunction<_SchedC, _SchedD>('sg_scene_set_layer_schedule');
    _clipAdd = _lib.lookupFunction<_ClipAddC, _ClipAddD>('sg_scene_clip_add');
    _clipUpdate = _lib.lookupFunction<_ClipUpdC, _ClipUpdD>('sg_scene_clip_update');
    _clipRemove = _lib.lookupFunction<_ClipIdxC, _ClipIdxD>('sg_scene_clip_remove');
    _clipClear = _lib.lookupFunction<_ClipClearC, _ClipClearD>('sg_scene_clip_clear');
    _clipCount = _lib.lookupFunction<_ClipLayerC, _ClipLayerD>('sg_scene_clip_count');
    // NOTE: the C function is VOID — bind with the void (ptr,int,int) shape
    // (_SpatC), not the Int32-returning clip typedefs. Declaring a non-void
    // return on a void native is undefined behavior under dart:ffi.
    _clipMode = _lib.lookupFunction<_SpatC, _SpatD>('sg_scene_set_layer_clip_mode');
    _stageBegin = _lib.lookupFunction<_VoidC, _VoidD>('sg_scene_clips_stage_begin');
    _stageAdd = _lib.lookupFunction<_StageAddC, _StageAddD>('sg_scene_clips_stage_add');
    _stageCommit = _lib.lookupFunction<_IdC, _IdD>('sg_scene_clips_stage_commit');
    _position = _lib.lookupFunction<_GetDblC, _GetDblD>('sg_scene_position');
    _seek = _lib.lookupFunction<_SeekC, _SeekD>('sg_scene_seek');
    _setLoop = _lib.lookupFunction<_SpatC, _SpatD>('sg_scene_set_layer_loop');
    _setReverb = _lib.lookupFunction<_FloatC, _FloatD>('sg_scene_set_reverb');
    _remove = _lib.lookupFunction<_IdC, _IdD>('sg_scene_remove_layer');
    _clear = _lib.lookupFunction<_VoidC, _VoidD>('sg_scene_clear');
    _count = _lib.lookupFunction<_GetIntC, _GetIntD>('sg_scene_layer_count');
    _play = _lib.lookupFunction<_GetIntC, _GetIntD>('sg_scene_play');
    _stop = _lib.lookupFunction<_VoidC, _VoidD>('sg_scene_stop');
    _isPlaying = _lib.lookupFunction<_GetIntC, _GetIntD>('sg_scene_is_playing');
    _setVolume = _lib.lookupFunction<_SetIntC, _SetIntD>('sg_scene_set_volume');
    _exportMp3 = _lib.lookupFunction<_ExportC, _ExportD>('sg_scene_export_mp3');
    _handle = _create(sampleRate);
  }

  final ffi.DynamicLibrary _lib;
  late final _CreateD _create;
  late final _VoidD _destroy, _clear, _stop;
  late final _AddToneD _addTone;
  late final _AddBinD _addBin;
  late final _AddElemD _addElem;
  late final _BinD _setBin;
  late final _AddScapeD _addScape;
  late final _AddFileD _addFile;
  late final _LevelD _setLevel;
  late final _PosD _setPos;
  late final _SpatD _setSpat;
  late final _OrbitD _setOrbit;
  late final _SchedD _setSchedule;
  late final _ClipAddD _clipAdd;
  late final _ClipUpdD _clipUpdate;
  late final _ClipIdxD _clipRemove;
  late final _ClipClearD _clipClear;
  late final _ClipLayerD _clipCount;
  late final _SpatD _clipMode;
  late final _VoidD _stageBegin;
  late final _StageAddD _stageAdd;
  late final _IdD _stageCommit;
  late final _GetDblD _position;
  late final _SeekD _seek;
  late final _SpatD _setLoop;
  late final _FloatD _setReverb;
  late final _IdD _remove;
  late final _GetIntD _count, _play, _isPlaying;
  late final _SetIntD _setVolume;
  late final _ExportD _exportMp3;
  late final ffi.Pointer<ffi.Void> _handle;
  bool _disposed = false;

  int addTone(double hz, double level) => _addTone(_handle, hz, level);
  /// Add a built-in instrument element (kind 0..7: heartbeat, drum, flute, bell,
  /// chimes, bowl, harp, wood block). Returns the layer id.
  int addElement(int kind, double level) => _addElem(_handle, kind, level);
  /// Add a binaural beat layer (carrier Hz + beat Hz). Headphones; not 3D-placed.
  int addBinaural(double carrier, double beat, double level) => _addBin(_handle, carrier, beat, level);
  void setLayerBinaural(int id, double carrier, double beat) => _setBin(_handle, id, carrier, beat);
  int addSoundscape(int scape, double level) => _addScape(_handle, scape, level);
  int addFile(String path, bool loop, double level) {
    final p = path.toNativeUtf8();
    try { return _addFile(_handle, p, loop ? 1 : 0, level); } finally { malloc.free(p); }
  }
  void setLayerLevel(int id, double level) => _setLevel(_handle, id, level);
  /// Place a layer on the sphere around the head. [azimuth] 0=front, +right;
  /// [elevation] +pi/2=above, -pi/2=below; [distance] 1=reference (radians).
  void setLayerPosition(int id, double azimuth, double elevation, double distance) =>
      _setPos(_handle, id, azimuth, elevation, distance);
  void setLayerSpatial(int id, bool on) => _setSpat(_handle, id, on ? 1 : 0);
  /// Auto-orbit a layer around the head (bakes into export). [revsPerSec] e.g. 0.1.
  void setLayerOrbit(int id, bool on, double revsPerSec) => _setOrbit(_handle, id, on ? 1 : 0, revsPerSec);
  /// Timeline schedule for a track (shared playhead). stop=0 means "until stopped".
  void setLayerSchedule(int id, {double start = 0, double fadeIn = 0, double stop = 0, double fadeOut = 0}) =>
      _setSchedule(_handle, id, start, fadeIn, stop, fadeOut);

  // ---- Clips ----------------------------------------------------------------
  // Several placements of one track's source on the timeline. A track with no
  // clips still obeys setLayerSchedule, so older saved scenes play unchanged.
  // [len] <= 0 means the clip runs to the end of the session.
  // [srcOffset] only matters for file tracks: where in the audio the clip starts.

  /// Adds a clip; returns its index on that track (-1 if the track is unknown).
  int clipAdd(int layerId, {required double start, required double len,
          double srcOffset = 0, double fadeIn = 0, double fadeOut = 0, double gain = 1.0}) =>
      _clipAdd(_handle, layerId, start, len, srcOffset, fadeIn, fadeOut, gain);

  bool clipUpdate(int layerId, int index, {required double start, required double len,
          double srcOffset = 0, double fadeIn = 0, double fadeOut = 0, double gain = 1.0}) =>
      _clipUpdate(_handle, layerId, index, start, len, srcOffset, fadeIn, fadeOut, gain) == 1;

  bool clipRemove(int layerId, int index) => _clipRemove(_handle, layerId, index) == 1;
  void clipClear(int layerId) => _clipClear(_handle, layerId);
  int clipCount(int layerId) => _clipCount(_handle, layerId);

  /// With clip mode on, an empty lane is SILENT rather than falling back to the
  /// old single schedule. The arrangement view turns this on for every track.
  void setClipMode(int layerId, bool on) => _clipMode(_handle, layerId, on ? 1 : 0);

  // ---- Atomic whole-lane clip rewrite ----------------------------------------
  // Rewriting a lane as clipClear + N clipAdd takes the engine lock N+1 times,
  // so the audio callback can land mid-rewrite and render a lane that is
  // momentarily EMPTY — an audible dropout while editing during playback. Stage
  // the new list, then commit it in one locked swap.
  void clipsStageBegin() => _stageBegin(_handle);
  void clipsStageAdd({required double start, required double len, double srcOffset = 0,
          double fadeIn = 0, double fadeOut = 0, double gain = 1.0}) =>
      _stageAdd(_handle, start, len, srcOffset, fadeIn, fadeOut, gain);
  void clipsStageCommit(int layerId) => _stageCommit(_handle, layerId);
  /// Current shared-playhead position in seconds.
  double get positionSec => _position(_handle);
  void seekSec(double sec) => _seek(_handle, sec);
  void setLayerLoop(int id, bool on) => _setLoop(_handle, id, on ? 1 : 0);
  /// Room "Space" amount for 3D-placed sounds: 0 = dry, 1 = default, up to ~2 = spacious.
  set reverbAmount(double amount) => _setReverb(_handle, amount);
  void removeLayer(int id) => _remove(_handle, id);
  void clear() => _clear(_handle);
  int get layerCount => _count(_handle);

  bool play() => _play(_handle) == 1;
  void stop() => _stop(_handle);
  bool get isPlaying => _isPlaying(_handle) == 1;
  set volumeLevel(int level) => _setVolume(_handle, level);

  /// Render the current mix to an MP3 at [path] for [seconds]. Returns true on success.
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
      final fn = lib.lookupFunction<_ExportC, _ExportD>('sg_scene_export_mp3');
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

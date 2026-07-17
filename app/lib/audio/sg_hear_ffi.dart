import 'dart:ffi' as ffi;
import 'dart:io' show Platform;

// Dart bindings for the Sound Amplifier engine (sg_hear_* in the shared core):
// live mic -> clean-up -> EQ -> boost -> limiter -> earbuds (duplex device).

typedef _CreateC = ffi.Pointer<ffi.Void> Function(ffi.Double);
typedef _CreateD = ffi.Pointer<ffi.Void> Function(double);
typedef _VoidC = ffi.Void Function(ffi.Pointer<ffi.Void>);
typedef _VoidD = void Function(ffi.Pointer<ffi.Void>);
typedef _GetIntC = ffi.Int32 Function(ffi.Pointer<ffi.Void>);
typedef _GetIntD = int Function(ffi.Pointer<ffi.Void>);
typedef _SetIntC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Int32);
typedef _SetIntD = void Function(ffi.Pointer<ffi.Void>, int);
typedef _SetFloatC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Float);
typedef _SetFloatD = void Function(ffi.Pointer<ffi.Void>, double);
typedef _EqC = ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Int32, ffi.Float);
typedef _EqD = void Function(ffi.Pointer<ffi.Void>, int, double);

ffi.DynamicLibrary _open() {
  if (Platform.isWindows) return ffi.DynamicLibrary.open('sg_audio_core_ffi.dll');
  if (Platform.isMacOS) return ffi.DynamicLibrary.open('libsg_audio_core_ffi.dylib');
  if (Platform.isIOS) return ffi.DynamicLibrary.process();
  return ffi.DynamicLibrary.open('libsg_audio_core_ffi.so');
}

class SgHearEngine {
  SgHearEngine({double sampleRate = 48000.0}) : _lib = _open() {
    _create = _lib.lookupFunction<_CreateC, _CreateD>('sg_hear_create');
    _destroy = _lib.lookupFunction<_VoidC, _VoidD>('sg_hear_destroy');
    _start = _lib.lookupFunction<_GetIntC, _GetIntD>('sg_hear_start');
    _stop = _lib.lookupFunction<_VoidC, _VoidD>('sg_hear_stop');
    _isRunning = _lib.lookupFunction<_GetIntC, _GetIntD>('sg_hear_is_running');
    _setBoost = _lib.lookupFunction<_SetIntC, _SetIntD>('sg_hear_set_boost');
    _setBalance = _lib.lookupFunction<_SetFloatC, _SetFloatD>('sg_hear_set_balance');
    _setEq = _lib.lookupFunction<_EqC, _EqD>('sg_hear_set_eq');
    _setGate = _lib.lookupFunction<_SetIntC, _SetIntD>('sg_hear_set_gate');
    _handle = _create(sampleRate);
  }

  final ffi.DynamicLibrary _lib;
  late final _CreateD _create;
  late final _VoidD _destroy, _stop;
  late final _GetIntD _start, _isRunning;
  late final _SetIntD _setBoost, _setGate;
  late final _SetFloatD _setBalance;
  late final _EqD _setEq;
  late final ffi.Pointer<ffi.Void> _handle;
  bool _disposed = false;

  bool start() => _start(_handle) == 1;
  void stop() => _stop(_handle);
  bool get isRunning => _isRunning(_handle) == 1;

  set boost(int level) => _setBoost(_handle, level);
  set balance(double b) => _setBalance(_handle, b);
  void setEqBand(int band, double dB) => _setEq(_handle, band, dB);
  set gate(bool on) => _setGate(_handle, on ? 1 : 0);

  void dispose() {
    if (_disposed) return;
    _stop(_handle);
    _destroy(_handle);
    _disposed = true;
  }
}

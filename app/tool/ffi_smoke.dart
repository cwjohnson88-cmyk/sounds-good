// Runtime FFI smoke test: loads the COMPILED sg_audio_core_ffi.dll on the Dart
// VM and exercises the real native calls. Proves the Dart<->C++ bridge works at
// runtime (build success alone doesn't, since FFI symbols resolve at runtime).
//
// Run from the app/ dir:
//   dart run tool/ffi_smoke.dart
// Optionally pass a DLL path; defaults to the Windows debug build output.
// ignore_for_file: avoid_print
import 'dart:io';
import 'package:sounds_good/audio/sg_audio_ffi.dart';

void main(List<String> args) {
  final libPath = args.isNotEmpty
      ? args[0]
      : 'build\\windows\\x64\\runner\\Debug\\sg_audio_core_ffi.dll';

  if (!File(libPath).existsSync()) {
    stderr.writeln('DLL not found: $libPath (build the app first)');
    exit(2);
  }

  var failures = 0;
  void check(bool ok, String what, [String detail = '']) {
    print('  [${ok ? 'PASS' : 'FAIL'}] $what${detail.isNotEmpty ? '  ($detail)' : ''}');
    if (!ok) failures++;
  }

  print('Loading native engine: $libPath\n');
  final e = SgAudioEngine(libraryPath: libPath);
  try {
    e
      ..mode = SgMode.binaural
      ..carrier = 200
      ..beat = 10
      ..setChannelGains(0.5, 0.5)
      ..volumeLevel = 7;

    check((e.leftFreq - 195).abs() < 1e-9, 'leftFreq == 195', '${e.leftFreq}');
    check((e.rightFreq - 205).abs() < 1e-9, 'rightFreq == 205', '${e.rightFreq}');
    check((e.centerBeat - 10).abs() < 1e-9, 'centerBeat == 10', '${e.centerBeat}');
    check((e.centsFromA(432) - (-31.766654)).abs() < 0.01, 'cents(432) ~= -31.77',
        e.centsFromA(432).toStringAsFixed(4));
    check((e.centsFromA(444) - 15.667422).abs() < 0.01, 'cents(444) ~= +15.67',
        e.centsFromA(444).toStringAsFixed(4));

    final (l, r) = e.renderToFloat32(48000);
    double peakL = 0, peakR = 0;
    for (final v in l) { if (v.abs() > peakL) peakL = v.abs(); }
    for (final v in r) { if (v.abs() > peakR) peakR = v.abs(); }
    check(peakL > 0.1 && peakR > 0.1, 'render produced non-silent stereo',
        'peakL=${peakL.toStringAsFixed(3)} peakR=${peakR.toStringAsFixed(3)}');
    check(l.length == 48000 && r.length == 48000, 'render returned 48000 frames/channel');
  } finally {
    e.dispose();
  }

  print('');
  if (failures > 0) {
    print('$failures CHECK(S) FAILED');
    exit(1);
  }
  print('ALL CHECKS PASSED - Dart <-> native C++ FFI bridge works at runtime');
}

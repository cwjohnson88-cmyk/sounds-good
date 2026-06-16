import 'dart:io' show Platform;
import 'package:flutter/services.dart';
import 'audio_bus.dart';

/// Bridges Android audio focus to playback. When another app or the system takes
/// audio focus — most importantly an incoming phone call — Android tells us, and
/// we stop whatever is playing so we never play over a call. Focus is requested
/// when playback starts and abandoned when it stops (driven by [AudioBus]).
class AudioFocus {
  static const _ch = MethodChannel('sounds_good/audio');
  static bool _inited = false;

  static void ensureInit() {
    if (_inited || !Platform.isAndroid) return;
    _inited = true;
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'focusLoss') {
        // A call came in (or another app grabbed audio) — stop our playback.
        AudioBus.instance.stopActive();
      }
      return null;
    });
  }

  /// Ask the system for audio focus (call when playback starts).
  static void request() {
    if (!Platform.isAndroid) return;
    ensureInit();
    _ch.invokeMethod('requestFocus');
  }

  /// Give audio focus back (call when playback stops).
  static void abandon() {
    if (!Platform.isAndroid) return;
    _ch.invokeMethod('abandonFocus');
  }
}

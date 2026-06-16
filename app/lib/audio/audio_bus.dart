import 'package:flutter/foundation.dart';
import 'audio_focus.dart';

/// Ensures only one page makes sound at a time. Every page owns its own audio
/// engine and they all stay alive in the navigation stack, so without this they
/// can layer. When a page starts playback it [claim]s the bus with a stable stop
/// callback; the previously-playing owner is stopped. Pages [release] when they
/// stop themselves, and the shell calls [stopActive] on page switch.
///
/// The bus is also the single place playback starts/stops, so it requests and
/// abandons system audio focus here (so a phone call pauses us).
class AudioBus {
  AudioBus._();
  static final AudioBus instance = AudioBus._();

  VoidCallback? _activeStop;

  /// Become the sole audio owner; stops whoever was playing. Pass a STABLE
  /// callback (store it in a `late final` field) so [release] can match it.
  void claim(VoidCallback stop) {
    final prev = _activeStop;
    _activeStop = stop;
    if (prev != null && !identical(prev, stop)) prev();
    AudioFocus.request(); // we're about to make sound — grab focus
  }

  /// Clear ownership if [stop] currently holds it (called when an owner stops
  /// itself). No-op if another owner has since claimed the bus.
  void release(VoidCallback stop) {
    if (identical(_activeStop, stop)) {
      _activeStop = null;
      AudioFocus.abandon();
    }
  }

  /// Stop whatever is currently playing (e.g. when leaving a page).
  void stopActive() {
    final s = _activeStop;
    _activeStop = null;
    s?.call();
    AudioFocus.abandon();
  }
}

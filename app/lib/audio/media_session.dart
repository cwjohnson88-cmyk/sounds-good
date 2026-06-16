import 'dart:io' show Platform;
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

/// Android lock-screen / notification media controls. Pushes the now-playing
/// metadata + state to a native MediaSession (which shows the notification with
/// album art, title and transport buttons) and routes button presses back here
/// so the existing player handles them. No-op off Android.
class MediaNotification {
  static const _ch = MethodChannel('sounds_good/media_session');
  static bool _inited = false;

  /// Called when the user taps a transport button on the lock screen /
  /// notification: 'play' | 'pause' | 'next' | 'prev' | 'stop'.
  static void Function(String action)? onAction;

  /// Called when the user drags the lock-screen seek bar (seconds).
  static void Function(double seconds)? onSeek;

  static void ensureInit() {
    if (_inited || !Platform.isAndroid) return;
    _inited = true;
    _ch.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'action':
          onAction?.call(call.arguments as String);
          break;
        case 'seek':
          onSeek?.call((call.arguments as int) / 1000.0);
          break;
      }
      return null;
    });
  }

  /// Ask for the Android 13+ notification permission (needed to show controls).
  static Future<void> ensurePermission() async {
    if (!Platform.isAndroid) return;
    try {
      if (!await Permission.notification.isGranted) {
        await Permission.notification.request();
      }
    } catch (_) {/* best-effort */}
  }

  /// Show / refresh the media notification with the current track + state.
  static void update({
    required String title,
    required String artist,
    required String album,
    required double durationSec,
    required double positionSec,
    required bool playing,
    String? artPath,
  }) {
    if (!Platform.isAndroid) return;
    ensureInit();
    _ch.invokeMethod('update', {
      'title': title,
      'artist': artist,
      'album': album,
      'durationMs': (durationSec * 1000).round(),
      'positionMs': (positionSec * 1000).round(),
      'playing': playing,
      'artPath': artPath,
    });
  }

  /// Remove the media notification (playback fully stopped).
  static void hide() {
    if (!Platform.isAndroid) return;
    _ch.invokeMethod('hide');
  }
}

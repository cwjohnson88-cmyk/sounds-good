import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Single source of truth for what the user has unlocked. Today it's a local
/// flag; when store billing is wired, `purchaseFullUnlock` (in upgrade.dart)
/// and a "restore purchases" call become the only things that flip it — every
/// gated screen already listens here, so unlocking updates the whole app live.
class Entitlements extends ChangeNotifier {
  Entitlements._();
  static final Entitlements instance = Entitlements._();

  static const _key = 'full_unlock_v1';
  bool _full = false;

  // Desktop (Windows/macOS/Linux) builds are always fully unlocked — the paid
  // "Full Unlock" model is for the mobile app stores only. Mobile keeps the gate.
  static bool get _desktopUnlocked =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux ||
          defaultTargetPlatform == TargetPlatform.macOS);

  bool get isFull => _full || _desktopUnlocked;

  /// Load the persisted flag at startup. Safe to call fire-and-forget; it
  /// notifies listeners when done so any already-built screens refresh.
  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _full = prefs.getBool(_key) ?? false;
    notifyListeners();
  }

  Future<void> setFull(bool value) async {
    if (_full == value) return;
    _full = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key, value);
    notifyListeners();
  }
}

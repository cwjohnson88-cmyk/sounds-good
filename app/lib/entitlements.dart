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
  static const _trialKey = 'trial_start_v1';
  // Everyone gets a one-time, full-access free trial that auto-starts on first
  // launch and reverts to the free tier when it ends. Tracked locally; Android's
  // automatic backup restores the start time on reinstall, so a reinstall does
  // not hand out a fresh trial for most users. (No accounts/server — that would
  // contradict the app's no-tracking promise.)
  static const int kTrialDays = 7;
  static const int _trialMs = kTrialDays * 24 * 60 * 60 * 1000;

  bool _full = false;
  int? _trialStartMs;

  // Desktop (Windows/macOS/Linux) builds are always fully unlocked — the paid
  // "Full Unlock" model is for the mobile app stores only. Mobile keeps the gate.
  static bool get _desktopUnlocked =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux ||
          defaultTargetPlatform == TargetPlatform.macOS);

  int get _now => DateTime.now().millisecondsSinceEpoch;

  /// True while the free trial is running (and not already purchased).
  bool get inTrial =>
      !_full && !_desktopUnlocked && _trialStartMs != null && (_now - _trialStartMs!) < _trialMs;

  /// True once the trial has been used up (purchase is the only way back to full).
  bool get trialEnded =>
      !_full && !_desktopUnlocked && _trialStartMs != null && (_now - _trialStartMs!) >= _trialMs;

  /// Whole days remaining in the trial (0 if not in a trial).
  int get trialDaysLeft {
    if (!inTrial) return 0;
    final leftMs = _trialMs - (_now - _trialStartMs!);
    return (leftMs / (24 * 60 * 60 * 1000)).ceil();
  }

  bool get isFull => _full || _desktopUnlocked || inTrial;

  /// Load the persisted state at startup. Auto-starts the trial on the very first
  /// launch (unless already purchased). Safe to call fire-and-forget; it notifies
  /// listeners when done so any already-built screens refresh.
  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _full = prefs.getBool(_key) ?? false;
    _trialStartMs = prefs.getInt(_trialKey);
    if (!_full && !_desktopUnlocked && _trialStartMs == null) {
      _trialStartMs = _now;                 // auto-start the 7-day full trial
      await prefs.setInt(_trialKey, _trialStartMs!);
    }
    notifyListeners();
  }

  Future<void> setFull(bool value) async {
    if (_full == value) return;
    _full = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key, value);
    notifyListeners();
  }

  // ---- testing helpers (used by the hidden control in the About dialog) ----
  /// Current tier label for the dev control: FULL (purchased), TRIAL, or FREE.
  String get devState => _full ? 'FULL' : (inTrial ? 'TRIAL' : 'FREE');

  /// Force a tier for on-device testing of the free/paid split.
  Future<void> devSet({required bool full, required bool trialActive}) async {
    final prefs = await SharedPreferences.getInstance();
    _full = full;
    await prefs.setBool(_key, full);
    _trialStartMs = trialActive ? _now : (_now - _trialMs - 1); // active vs expired
    await prefs.setInt(_trialKey, _trialStartMs!);
    notifyListeners();
  }
}

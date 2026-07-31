import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Single source of truth for what the user has unlocked.
///
/// - MOBILE (Google Play): free tier + a one-time $19.99 unlock, plus a 7-day
///   full-access trial that auto-starts on first launch then reverts to free.
/// - DESKTOP (Windows): a separate paid product sold on Lemon Squeezy. There is
///   NO free tier — the app is gated behind a license key (see license.dart and
///   the activation screen). Once a valid key is activated, the whole app unlocks.
///
/// Every gated screen listens here, so unlocking updates the app live.
class Entitlements extends ChangeNotifier {
  Entitlements._();
  static final Entitlements instance = Entitlements._();

  static const _key = 'full_unlock_v1';        // mobile Play purchase
  static const _trialKey = 'trial_start_v1';   // mobile trial start (ms)
  static const _licActiveKey = 'license_active_v1';   // desktop license activated
  static const _licKeyKey = 'license_key_v1';         // desktop license key
  static const _licInstKey = 'license_instance_v1';   // desktop activation instance id

  // 7-day full trial (mobile only). Tracked locally; Android backup restores the
  // start time across most reinstalls (no accounts/server — fits the no-tracking promise).
  static const int kTrialDays = 7;
  static const int _trialMs = kTrialDays * 24 * 60 * 60 * 1000;

  // Creator's build. Compile with --dart-define=OWNER_UNLOCK=true to get a copy
  // that is fully unlocked from launch with NO trial/upgrade wording — for the
  // owner's own phones. Public store builds don't pass the flag, so they behave
  // normally (free tier + trial). Never pass this flag to a store build.
  static const bool ownerUnlock = bool.fromEnvironment('OWNER_UNLOCK');

  bool _full = false;
  int? _trialStartMs;
  bool _licensed = false;
  String? _licenseKey;
  String? _licenseInstanceId;

  /// Desktop builds (Windows/macOS/Linux). These are the paid, license-gated apps.
  static bool get isDesktop =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux ||
          defaultTargetPlatform == TargetPlatform.macOS);

  int get _now => DateTime.now().millisecondsSinceEpoch;

  // ---- mobile trial ----
  bool get inTrial =>
      !ownerUnlock && !isDesktop && !_full && _trialStartMs != null &&
      _now >= _trialStartMs! && // clock rolled BACK past the start = not in trial
      (_now - _trialStartMs!) < _trialMs;
  bool get trialEnded =>
      !ownerUnlock && !isDesktop && !_full && _trialStartMs != null && (_now - _trialStartMs!) >= _trialMs;
  int get trialDaysLeft {
    if (!inTrial) return 0;
    return ((_trialMs - (_now - _trialStartMs!)) / (24 * 60 * 60 * 1000)).ceil();
  }

  // ---- desktop license ----
  bool get isLicensed => _licensed;
  String? get licenseKey => _licenseKey;
  String? get licenseInstanceId => _licenseInstanceId;
  /// Desktop, not yet activated -> show the activation screen instead of the app.
  bool get desktopNeedsActivation => isDesktop && !_licensed;

  /// The master flag every gated control reads.
  bool get isFull => ownerUnlock ? true : (isDesktop ? _licensed : (_full || inTrial));

  /// Load persisted state at startup. On mobile, auto-starts the 7-day trial on
  /// first launch. On desktop, loads the saved license (no trial).
  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _full = prefs.getBool(_key) ?? false;
    _licensed = prefs.getBool(_licActiveKey) ?? false;
    _licenseKey = prefs.getString(_licKeyKey);
    _licenseInstanceId = prefs.getString(_licInstKey);
    if (!isDesktop && !ownerUnlock) {
      _trialStartMs = prefs.getInt(_trialKey);
      if (!_full && _trialStartMs == null) {
        _trialStartMs = _now; // auto-start the trial
        await prefs.setInt(_trialKey, _trialStartMs!);
      }
    }
    notifyListeners();
  }

  // ---- mobile purchase ----
  Future<void> setFull(bool value) async {
    if (_full == value) return;
    _full = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key, value);
    notifyListeners();
  }

  // ---- desktop license activation (called by license.dart) ----
  Future<void> setLicense(String key, String instanceId) async {
    _licensed = true;
    _licenseKey = key;
    _licenseInstanceId = instanceId;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_licActiveKey, true);
    await prefs.setString(_licKeyKey, key);
    await prefs.setString(_licInstKey, instanceId);
    notifyListeners();
  }

  Future<void> clearLicense() async {
    _licensed = false;
    _licenseKey = null;
    _licenseInstanceId = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_licActiveKey);
    await prefs.remove(_licKeyKey);
    await prefs.remove(_licInstKey);
    notifyListeners();
  }

  // ---- testing helpers (hidden control in the About dialog; mobile tiers) ----
  String get devState => _full ? 'FULL' : (inTrial ? 'TRIAL' : 'FREE');
  Future<void> devSet({required bool full, required bool trialActive}) async {
    final prefs = await SharedPreferences.getInstance();
    _full = full;
    await prefs.setBool(_key, full);
    _trialStartMs = trialActive ? _now : (_now - _trialMs - 1);
    await prefs.setInt(_trialKey, _trialStartMs!);
    notifyListeners();
  }
}

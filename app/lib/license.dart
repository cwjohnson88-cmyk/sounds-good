import 'dart:convert';
import 'dart:io' show Platform;
import 'package:http/http.dart' as http;
import 'entitlements.dart';

/// Desktop license activation via the Lemon Squeezy License API.
///
/// The endpoints are public — the license key itself is the credential, so no
/// secret is embedded. Activation is limited (set to 3 in the product), which is
/// what stops a key from being shared with the whole internet. We also check the
/// key belongs to OUR product, so a key for a different product in the same store
/// can't unlock this app.
class LicenseService {
  static const _base = 'https://api.lemonsqueezy.com/v1/licenses';
  // Verified from the live product: a key only unlocks if it's for this product.
  static const int _expectedProductId = 1159559;

  static String get _instanceName {
    try {
      final h = Platform.localHostname;
      return h.isNotEmpty ? h : 'Sounds Great Desktop';
    } catch (_) {
      return 'Sounds Great Desktop';
    }
  }

  /// Activate a license key on this machine. On success the whole app unlocks.
  static Future<LicenseResult> activate(String rawKey) async {
    final key = rawKey.trim();
    if (key.isEmpty) return LicenseResult(false, 'Please enter your license key.');
    Map<String, dynamic> j;
    try {
      final r = await http
          .post(Uri.parse('$_base/activate'),
              headers: {'Accept': 'application/json'},
              body: {'license_key': key, 'instance_name': _instanceName})
          .timeout(const Duration(seconds: 20));
      j = jsonDecode(r.body) as Map<String, dynamic>;
    } catch (_) {
      return LicenseResult(false, 'Could not reach the license server. Check your internet connection and try again.');
    }
    if (j['activated'] != true) {
      // LS returns a human message in "error" (e.g. invalid key / activation limit reached).
      final msg = (j['error'] as String?) ?? 'That license key could not be activated.';
      return LicenseResult(false, msg);
    }
    final productId = (j['meta']?['product_id'] as num?)?.toInt();
    if (productId != _expectedProductId) {
      return LicenseResult(false, 'That key is for a different product.');
    }
    final instanceId = j['instance']?['id'] as String?;
    if (instanceId == null) {
      return LicenseResult(false, 'Activation did not return an instance. Please try again.');
    }
    await Entitlements.instance.setLicense(key, instanceId);
    return LicenseResult(true, null);
  }

  /// Re-check a stored license on startup. Revokes ONLY on a definitive "invalid"
  /// (e.g. refunded or the device was deactivated elsewhere). On any network error
  /// it leaves the license intact, so activated users still work offline.
  static Future<void> revalidateStored() async {
    final key = Entitlements.instance.licenseKey;
    final inst = Entitlements.instance.licenseInstanceId;
    if (key == null || inst == null) return;
    try {
      final r = await http
          .post(Uri.parse('$_base/validate'),
              headers: {'Accept': 'application/json'},
              body: {'license_key': key, 'instance_id': inst})
          .timeout(const Duration(seconds: 20));
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      // Only revoke on an explicit negative answer from the server.
      if (j['valid'] == false) {
        await Entitlements.instance.clearLicense();
      }
    } catch (_) {
      // Offline / transient — keep the license active (grace).
    }
  }

  /// Release this machine's activation (frees a slot) and lock the app again.
  static Future<void> deactivateThisDevice() async {
    final key = Entitlements.instance.licenseKey;
    final inst = Entitlements.instance.licenseInstanceId;
    if (key != null && inst != null) {
      try {
        await http.post(Uri.parse('$_base/deactivate'),
            headers: {'Accept': 'application/json'},
            body: {'license_key': key, 'instance_id': inst}).timeout(const Duration(seconds: 20));
      } catch (_) {/* deactivate locally regardless */}
    }
    await Entitlements.instance.clearLicense();
  }
}

class LicenseResult {
  LicenseResult(this.ok, this.error);
  final bool ok;
  final String? error;
}

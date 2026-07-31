import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'entitlements.dart';

/// Google Play Billing (and iOS StoreKit later) for the one-time "Full Unlock".
///
/// Mobile only — desktop is licensed separately (see license.dart). The flow:
/// init() subscribes to the purchase stream so purchases/restores (including ones
/// completed out-of-band) flip Entitlements.setFull(true); buy() launches the
/// store sheet; restore() re-delivers a prior purchase. The product id here must
/// match the managed product created in Play Console exactly.
class BillingService {
  BillingService._();
  static final BillingService instance = BillingService._();

  static const String productId = 'full_unlock';

  final InAppPurchase _iap = InAppPurchase.instance;
  StreamSubscription<List<PurchaseDetails>>? _sub;
  ProductDetails? _product;
  bool _available = false;

  bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// Localized store price (e.g. "$19.99"), or null until product details load.
  String? get price => _product?.price;

  Future<void> init() async {
    if (!isSupported) return;
    // Subscribe BEFORE the availability check: if Play is briefly unreachable
    // at launch, a later buy()/restore() still delivers results here. Without
    // this, a purchase made in that state never unlocks and Google refunds it.
    _sub ??= _iap.purchaseStream.listen(_onPurchases, onError: (_) {});
    _available = await _iap.isAvailable();
    if (!_available) return;
    await _loadProduct();
  }

  Future<void> _loadProduct() async {
    try {
      final resp = await _iap.queryProductDetails({productId});
      if (resp.productDetails.isNotEmpty) _product = resp.productDetails.first;
    } catch (_) {/* leave _product null; buy() reports unavailable */}
  }

  Future<void> _onPurchases(List<PurchaseDetails> purchases) async {
    for (final p in purchases) {
      if ((p.status == PurchaseStatus.purchased || p.status == PurchaseStatus.restored) &&
          p.productID == productId) {
        await Entitlements.instance.setFull(true);
      }
      // Always finish a completed/pending transaction so Play doesn't refund it.
      if (p.pendingCompletePurchase) {
        await _iap.completePurchase(p);
      }
    }
  }

  /// Launch the purchase sheet. Returns null once the flow is started; the actual
  /// result arrives asynchronously on the purchase stream. Returns an error
  /// message string if the flow can't start.
  Future<String?> buy() async {
    if (!isSupported) return 'In-app purchase is not available on this device.';
    if (!_available) _available = await _iap.isAvailable();
    if (!_available) return 'The store is unavailable right now. Please try again later.';
    if (_product == null) await _loadProduct();
    if (_product == null) {
      return 'The unlock is not available yet. Please make sure you are signed in to Google Play and try again.';
    }
    await _iap.buyNonConsumable(purchaseParam: PurchaseParam(productDetails: _product!));
    return null;
  }

  Future<void> restore() async {
    if (!isSupported) return;
    if (!_available) _available = await _iap.isAvailable();
    if (!_available) return;
    await _iap.restorePurchases();
  }

  void dispose() {
    _sub?.cancel();
    _sub = null;
  }
}

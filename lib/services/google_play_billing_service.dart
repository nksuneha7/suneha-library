import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';

import 'play_owner_binding.dart';

/// Google Play Billing service for Suneha Library.
///
/// IMPORTANT:
/// - Google Play is responsible for collecting the payment.
/// - Firebase/backend verification is responsible for granting entitlement.
/// - Never grant a subscription only because PurchaseStatus.purchased
///   was received on the client.
///
/// Product structure:
///
/// suneha_starter
///   ├── monthly
///   ├── six-month
///   └── yearly
///
/// suneha_growth
///   ├── monthly
///   ├── six-month
///   └── yearly
///
/// suneha_enterprise
///   ├── monthly
///   ├── six-month
///   └── yearly
///
/// The actual product/base-plan IDs must match Play Console.
class GooglePlayBillingService {
  GooglePlayBillingService._();

  static final GooglePlayBillingService instance = GooglePlayBillingService._();

  final InAppPurchase _iap = InAppPurchase.instance;

  StreamSubscription<List<PurchaseDetails>>? _purchaseSubscription;

  bool _initialized = false;
  bool _processingPurchase = false;

  final Map<String, ProductDetails> _products = {};

  bool get isInitialized => _initialized;

  List<ProductDetails> get products => _products.values.toList(growable: false);

  /// Initialize Google Play Billing.
  /// Initialize Google Play Billing.
  ///
  /// Products are loaded dynamically from the plan selected in Firestore.
  /// No Google Play Product ID is hardcoded in the app.
  Future<void> initialize() async {
    if (_initialized) {
      return;
    }

    if (kIsWeb) {
      return;
    }

    _purchaseSubscription ??= _iap.purchaseStream.listen(
      _onPurchaseUpdated,
      onDone: () {
        _purchaseSubscription = null;
      },
      onError: (Object error, StackTrace stackTrace) {
        debugPrint(
          'Google Play purchase stream error: $error',
        );
      },
    );

    final available = await _iap.isAvailable();

    if (!available) {
      throw const GooglePlayBillingException(
        'Google Play Billing is not available on this device.',
      );
    }

    _initialized = true;
  }

  /// Loads subscription products from Google Play.
  /// Loads only the requested Google Play subscription products.
  ///
  /// Product IDs come from the active plans stored in Firestore/Super Admin.
  Future<List<ProductDetails>> loadProducts(
    Iterable<String> productIds,
  ) async {
    if (kIsWeb) {
      return const <ProductDetails>[];
    }

    final ids =
        productIds.map((id) => id.trim()).where((id) => id.isNotEmpty).toSet();

    if (ids.isEmpty) {
      return const <ProductDetails>[];
    }

    final response = await _iap.queryProductDetails(ids);

    if (response.error != null) {
      throw GooglePlayBillingException(
        response.error!.message,
      );
    }

    _products.addEntries(
      response.productDetails.map(
        (product) => MapEntry(
          product.id,
          product,
        ),
      ),
    );

    if (response.notFoundIDs.isNotEmpty) {
      debugPrint(
        'Google Play products not found: ${response.notFoundIDs}',
      );
    }

    return response.productDetails;
  }

  Future<void> buySubscription({
    required String planId,
    required String basePlanId,
  }) async {
    if (kIsWeb) {
      throw GooglePlayBillingException(
        'Google Play Billing is only available on Android.',
      );
    }

    if (!_initialized) {
      await initialize();
    }

    ProductDetails? product = _products[planId];

    if (product == null) {
      await loadProducts(<String>{planId});
      product = _products[planId];
    }

    if (product == null) {
      throw GooglePlayBillingException(
        'Google Play product "$planId" is not available.',
      );
    }

    String? offerToken;

    if (product is GooglePlayProductDetails) {
      final androidProduct = product;

      final wrapper = androidProduct.productDetails.subscriptionOfferDetails;

      if (wrapper != null) {
        for (final offer in wrapper) {
          if (offer.basePlanId == basePlanId) {
            offerToken = offer.offerIdToken;
            break;
          }
        }
      }

      if (offerToken == null) {
        throw GooglePlayBillingException(
          'Base plan "$basePlanId" is not available for "$planId".',
        );
      }

      final purchaseParam = GooglePlayPurchaseParam(
        productDetails: product,
        offerToken: offerToken,
        applicationUserName: playOwnerBinding(_requirePurchaseOwnerUid()),
      );

      final launched = await _iap.buyNonConsumable(
        purchaseParam: purchaseParam,
      );

      if (!launched) {
        throw GooglePlayBillingException(
          'Google Play could not start the purchase flow.',
        );
      }

      return;
    }

    throw GooglePlayBillingException(
      'This product is not a Google Play subscription product.',
    );
  }

  Future<void> restorePurchases() async {
    if (kIsWeb) {
      return;
    }

    if (!_initialized) {
      await initialize();
    }

    await _iap.restorePurchases(
      applicationUserName: playOwnerBinding(_requirePurchaseOwnerUid()),
    );
  }

  String _requirePurchaseOwnerUid() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid.isEmpty) {
      throw const GooglePlayBillingException(
        'User must be logged in before purchasing.',
      );
    }
    return uid;
  }

  Future<void> _onPurchaseUpdated(
    List<PurchaseDetails> purchases,
  ) async {
    for (final purchase in purchases) {
      try {
        await _processPurchase(purchase);
      } catch (error, stackTrace) {
        debugPrint(
          'Purchase processing failed: $error\n$stackTrace',
        );
      }
    }
  }

  Future<void> _processPurchase(
    PurchaseDetails purchase,
  ) async {
    if (_processingPurchase) {
      return;
    }

    switch (purchase.status) {
      case PurchaseStatus.pending:
        debugPrint(
          'Google Play purchase pending: ${purchase.productID}',
        );
        return;

      case PurchaseStatus.error:
        debugPrint(
          'Google Play purchase error: ${purchase.error}',
        );

        if (purchase.pendingCompletePurchase) {
          await _iap.completePurchase(purchase);
        }

        return;

      case PurchaseStatus.canceled:
        debugPrint(
          'Google Play purchase cancelled: ${purchase.productID}',
        );

        if (purchase.pendingCompletePurchase) {
          await _iap.completePurchase(purchase);
        }

        return;

      case PurchaseStatus.restored:
      case PurchaseStatus.purchased:
        break;
    }

    final verificationData = purchase.verificationData;

    if (verificationData.serverVerificationData.isEmpty) {
      throw GooglePlayBillingException(
        'Google Play purchase token is missing.',
      );
    }

    _processingPurchase = true;

    try {
      await _sendPurchaseForServerVerification(
        purchase: purchase,
        purchaseToken: verificationData.serverVerificationData,
      );

      if (purchase.pendingCompletePurchase) {
        await _iap.completePurchase(purchase);
      }
    } finally {
      _processingPurchase = false;
    }
  }

  Future<void> _sendPurchaseForServerVerification({
    required PurchaseDetails purchase,
    required String purchaseToken,
  }) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;

    if (uid == null || uid.isEmpty) {
      throw const GooglePlayBillingException(
        'User must be logged in before purchasing.',
      );
    }

    try {
      final callable = FirebaseFunctions.instance.httpsCallable(
        'verifyGooglePlaySubscription',
      );

      final result = await callable.call(
        <String, dynamic>{
          'productId': purchase.productID,
          'purchaseToken': purchaseToken,
        },
      );

      final data = result.data;

      if (data is! Map || data['ok'] != true) {
        throw const GooglePlayBillingException(
          'Google Play purchase verification failed.',
        );
      }
    } on FirebaseFunctionsException catch (error) {
      final message = error.message?.trim();

      throw GooglePlayBillingException(
        message != null && message.isNotEmpty
            ? message
            : 'Google Play purchase verification failed.',
      );
    } on GooglePlayBillingException {
      rethrow;
    } catch (_) {
      throw const GooglePlayBillingException(
        'Could not verify the Google Play purchase. Please try again.',
      );
    }
  }

  Future<void> dispose() async {
    await _purchaseSubscription?.cancel();
    _purchaseSubscription = null;
    _initialized = false;
    _products.clear();
  }
}

class GooglePlayBillingException implements Exception {
  final String message;

  const GooglePlayBillingException(this.message);

  @override
  String toString() => message;
}

import 'package:cloud_functions/cloud_functions.dart';

class GooglePlayCatalogException implements Exception {
  final String message;

  const GooglePlayCatalogException(this.message);

  @override
  String toString() => message;
}

class GooglePlayCatalogSyncResult {
  final String planId;
  final String productId;
  final bool createdNow;
  final bool disabled;

  const GooglePlayCatalogSyncResult({
    required this.planId,
    required this.productId,
    required this.createdNow,
    required this.disabled,
  });
}

class GooglePlayCatalogService {
  GooglePlayCatalogService({
    FirebaseFunctions? functions,
  }) : _functions = functions ?? FirebaseFunctions.instance;

  final FirebaseFunctions _functions;

  Future<GooglePlayCatalogSyncResult> syncPlan({
    required String planId,
  }) async {
    final cleanPlanId = planId.trim();

    if (cleanPlanId.isEmpty) {
      throw const GooglePlayCatalogException(
        'Plan ID is required for Google Play sync.',
      );
    }

    try {
      final callable = _functions.httpsCallable(
        'createGooglePlayPlanCatalog',
      );

      final response = await callable.call(
        <String, dynamic>{
          'planId': cleanPlanId,
        },
      );

      final rawData = response.data;

      if (rawData is! Map) {
        throw const GooglePlayCatalogException(
          'Invalid response received from Google Play sync.',
        );
      }

      final data = Map<String, dynamic>.from(rawData);

      if (data['ok'] != true) {
        throw const GooglePlayCatalogException(
          'Google Play plan sync failed.',
        );
      }

      final productId = (data['productId'] ?? '').toString().trim();
      final disabled = data['disabled'] == true;
      final returnedPlanId = (data['planId'] ?? cleanPlanId).toString().trim();

      if (!disabled && productId.isEmpty) {
        throw const GooglePlayCatalogException(
          'Google Play Product ID was not returned after sync.',
        );
      }

      return GooglePlayCatalogSyncResult(
        planId: returnedPlanId,
        productId: productId,
        createdNow: data['createdNow'] == true,
        disabled: disabled,
      );
    } on FirebaseFunctionsException catch (error) {
      final message = error.message?.trim();

      throw GooglePlayCatalogException(
        message != null && message.isNotEmpty
            ? message
            : 'Google Play plan sync failed.',
      );
    } on GooglePlayCatalogException {
      rethrow;
    } catch (_) {
      throw const GooglePlayCatalogException(
        'Could not sync the plan with Google Play.',
      );
    }
  }
}

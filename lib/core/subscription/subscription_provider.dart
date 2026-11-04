import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'subscription_model.dart';
import 'subscription_service.dart';

class SubscriptionNotifier extends StateNotifier<SubscriptionModel> {
  SubscriptionNotifier()
      : super(const SubscriptionModel(
          instituteId: '',
          plan: PlanTier.free,
          status: 'active',
        ));

  Future<void> loadSubscription(String instituteId) async {
    if (instituteId.isEmpty) return;
    final model = await SubscriptionService.instance.fetchAndVerifyLicense(instituteId);
    state = model;
  }

  Future<bool> startTrial(String instituteId) async {
    final success = await SubscriptionService.instance.startTrial(instituteId);
    if (success) {
      state = SubscriptionService.instance.current;
    }
    return success;
  }

  void refresh() {
    state = SubscriptionService.instance.current;
  }
}

final subscriptionProvider =
    StateNotifierProvider<SubscriptionNotifier, SubscriptionModel>((ref) {
  return SubscriptionNotifier();
});

final subscriptionPlansProvider =
    FutureProvider<List<Map<String, dynamic>>>((ref) async {
  return await SubscriptionService.instance.apiClient.fetchPlans();
});

final featureEntitlementProvider =
    Provider.family<bool, FeatureKey>((ref, feature) {
  final sub = ref.watch(subscriptionProvider);
  return sub.canAccess(feature);
});


import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'subscription_model.dart';
import 'subscription_service.dart';

class SubscriptionNotifier extends StateNotifier<SubscriptionModel> {
  SubscriptionNotifier() : super(SubscriptionModel.unsubscribed(''));

  Future<void> loadSubscription(
    String instituteId, {
    bool forceRefresh = false,
  }) async {
    if (instituteId.isEmpty) return;
    final model = await SubscriptionService.instance.fetchAndVerifyLicense(
      instituteId,
      forceRefresh: forceRefresh,
    );
    state = model;
  }

  Future<bool> startTrial(String instituteId) async {
    final success = await SubscriptionService.instance.startTrial(instituteId);
    if (success) {
      state = SubscriptionService.instance.current;
    }
    return success;
  }

  Future<void> refreshBackupQuota(String instituteId) async {
    if (instituteId.isEmpty) return;
    await SubscriptionService.instance.refreshBackupQuota(instituteId);
    state = SubscriptionService.instance.current;
  }

  void refresh() {
    state = SubscriptionService.instance.current;
  }

  void reset() {
    SubscriptionService.instance.reset();
    state = SubscriptionModel.unsubscribed('');
  }
}

final subscriptionProvider =
    StateNotifierProvider<SubscriptionNotifier, SubscriptionModel>((ref) {
  return SubscriptionNotifier();
});

final subscriptionPlansProvider =
    FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  return await SubscriptionService.instance.fetchPlans();
});

final dynamicPlansProvider = Provider<List<DynamicPlanInfo>>((ref) {
  final raw =
      ref.watch(subscriptionPlansProvider).valueOrNull ??
      SubscriptionService.instance.cachedPlans;
  return raw.map(DynamicPlanInfo.fromJson).toList();
});

final subscriptionHistoryProvider =
    FutureProvider.autoDispose<List<SubscriptionHistoryEntry>>((ref) async {
  final sub = ref.watch(subscriptionProvider);
  if (sub.instituteId.isEmpty) return const [];
  return await SubscriptionService.instance.fetchSubscriptionHistory(sub.instituteId);
});

final screenEntitlementProvider =
    Provider.family<AccessMode, AppScreenKey>((ref, screen) {
  final sub = ref.watch(subscriptionProvider);
  return sub.screenAccess(screen);
});

final featureAccessProvider =
    Provider.family<AccessMode, FeatureKey>((ref, feature) {
  final sub = ref.watch(subscriptionProvider);
  return sub.featureAccess(feature);
});

final featureEntitlementProvider =
    Provider.family<bool, FeatureKey>((ref, feature) {
  final sub = ref.watch(subscriptionProvider);
  return sub.canAccess(feature);
});

final backupQuotaProvider = Provider<DailyBackupOpsSummary>((ref) {
  final sub = ref.watch(subscriptionProvider);
  return sub.dailyBackupOps;
});

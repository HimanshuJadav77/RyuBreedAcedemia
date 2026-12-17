import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ryubreedacedemia/core/config/app_config_model.dart';
import 'package:ryubreedacedemia/core/config/app_config_provider.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_guard_modal.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_model.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_provider.dart';
import 'package:ryubreedacedemia/features/about/presentation/about_app_screen.dart';
import 'package:ryubreedacedemia/routes/app_routes.dart';

class _TestSubscriptionNotifier extends SubscriptionNotifier {
  _TestSubscriptionNotifier(SubscriptionModel initial) {
    state = initial;
  }
}

class _TestAppConfigNotifier extends AppConfigNotifier {
  _TestAppConfigNotifier(AppConfigData initial) {
    state = AppRuntimeConfigState(config: initial);
  }

  @override
  Future<void> refresh({String? instituteId, bool forceRefresh = false}) async {}
}

void main() {
  group('Phase 6: Route-based screen access control', () {
    test('AppScreenKey.fromRoute maps / and /dashboard and all screen routes', () {
      expect(AppScreenKey.fromRoute('/'), AppScreenKey.dashboard);
      expect(AppScreenKey.fromRoute('/dashboard'), AppScreenKey.dashboard);
      expect(AppScreenKey.fromRoute('/students'), AppScreenKey.students);
      expect(AppScreenKey.fromRoute('/batches'), AppScreenKey.batches);
      expect(AppScreenKey.fromRoute('/attendance'), AppScreenKey.attendance);
      expect(AppScreenKey.fromRoute('/fees'), AppScreenKey.fees);
      expect(AppScreenKey.fromRoute('/academics'), AppScreenKey.academics);
      expect(AppScreenKey.fromRoute('/reports'), AppScreenKey.reports);
      expect(AppScreenKey.fromRoute('/staff'), AppScreenKey.staff);
      expect(AppScreenKey.fromRoute('/scheduling'), AppScreenKey.scheduling);
      expect(AppScreenKey.fromRoute('/settings'), AppScreenKey.settings);
      expect(AppScreenKey.fromRoute('/subscription'), isNull);
      expect(AppScreenKey.fromRoute('/profile'), isNull);
      expect(AppRoutes.isAlwaysAccessibleRoute(AppRoutes.about), isTrue);
    });

    test('SubscriptionModel enforces locked screenPermissions for any screen including dashboard and settings', () {
      final sub = SubscriptionModel(
        instituteId: 'inst-p6',
        planId: 'smart199',
        plan: PlanTier.smart199,
        status: 'active',
        validUntil: DateTime.now().toUtc().add(const Duration(days: 30)),
        serverIsValid: true,
        quotas: const PlanQuotas(
          maxStudents: 500,
          maxBatches: 25,
          maxStaff: 25,
          dailyBackupRestoreLimit: -1,
        ),
        screenPermissions: const {
          AppScreenKey.dashboard: AccessMode.locked,
          AppScreenKey.settings: AccessMode.locked,
          AppScreenKey.students: AccessMode.full,
        },
      );

      expect(sub.screenAccess(AppScreenKey.dashboard), AccessMode.locked);
      expect(sub.screenAccess(AppScreenKey.settings), AccessMode.locked);
      expect(sub.screenAccess(AppScreenKey.students), AccessMode.full);
    });

    testWidgets('SubscriptionGuardModal shows Unavailable without plan upgrade for admin-restricted screen', (tester) async {
      final restrictedSub = SubscriptionModel(
        instituteId: 'inst-p6',
        planId: 'smart199',
        plan: PlanTier.smart199,
        status: 'active',
        validUntil: DateTime.now().toUtc().add(const Duration(days: 30)),
        serverIsValid: true,
        screenPermissions: const {AppScreenKey.students: AccessMode.locked},
        effectiveEntitlements: const {
          'students': EffectiveFeatureEntitlement(
            featureId: 'students',
            planAllowed: AccessMode.full,
            globallyEnabled: true,
            instituteRestricted: true,
            effectiveAccess: AccessMode.locked,
            allowedActions: [],
            restrictionReason: 'restricted_by_admin',
          ),
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            subscriptionProvider.overrideWith((ref) => _TestSubscriptionNotifier(restrictedSub)),
            dynamicPlansProvider.overrideWithValue(const []),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: SubscriptionGuardModal(screen: AppScreenKey.students),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Students Unavailable'), findsOneWidget);
      expect(find.text('OK'), findsOneWidget);
      expect(find.textContaining('Upgrade'), findsNothing);
      expect(find.text('View Plans'), findsNothing);
      expect(find.text('Start 7-Day Free Trial'), findsNothing);
    });

    testWidgets('SubscriptionGuardModal shows Upgrade popup for plan-based restriction', (tester) async {
      final planRestrictedSub = SubscriptionModel(
        instituteId: 'inst-p6',
        planId: 'core99',
        plan: PlanTier.core99,
        status: 'active',
        validUntil: DateTime.now().toUtc().add(const Duration(days: 30)),
        serverIsValid: true,
        screenPermissions: const {AppScreenKey.reports: AccessMode.locked},
        effectiveEntitlements: const {
          'reports': EffectiveFeatureEntitlement(
            featureId: 'reports',
            planAllowed: AccessMode.locked,
            globallyEnabled: true,
            instituteRestricted: false,
            effectiveAccess: AccessMode.locked,
            allowedActions: [],
            restrictionReason: 'plan_excluded',
          ),
        },
      );

      final smartPlan = DynamicPlanInfo(
        id: 'smart199',
        name: 'Smart Plan',
        description: 'Full access',
        price: 199,
        annualPrice: 1999,
        quotas: const PlanQuotas(
          maxStudents: -1,
          maxBatches: -1,
          maxStaff: -1,
          dailyBackupRestoreLimit: -1,
        ),
        screenPermissions: const {AppScreenKey.reports: AccessMode.full},
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            subscriptionProvider.overrideWith((ref) => _TestSubscriptionNotifier(planRestrictedSub)),
            dynamicPlansProvider.overrideWithValue([smartPlan]),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: SubscriptionGuardModal(screen: AppScreenKey.reports),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Upgrade Required'), findsOneWidget);
      expect(find.textContaining('Upgrade to Smart Plan'), findsOneWidget);
      expect(find.text('Reports Unavailable'), findsNothing);
    });

    testWidgets('AboutAppScreen displays admin config versions, update status, and download button', (tester) async {
      final cfg = AppConfigData(
        minimumSupportedAppVersion: '1.0.0',
        latestRecommendedAppVersion: '2.0.0',
        supportEmail: 'support@ryubreed.com',
        supportPhone: '+91 99999 00000',
        helpUrl: 'https://ryubreed.com/download',
        fetchedAt: DateTime.now().toUtc(),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appConfigProvider.overrideWith((ref) => _TestAppConfigNotifier(cfg)),
          ],
          child: const MaterialApp(
            home: AboutAppScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('About App'), findsOneWidget);
      expect(find.text('Update Available'), findsOneWidget);
      expect(find.text('Check for Updates'), findsOneWidget);
      expect(find.text('Download Update'), findsOneWidget);
      expect(find.text('support@ryubreed.com'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) => w is Image && w.image is AssetImage && (w.image as AssetImage).assetName == 'assets/images/app_logo.png',
        ),
        findsOneWidget,
      );
    });
  });
}


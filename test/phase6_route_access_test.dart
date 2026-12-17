import 'package:flutter_test/flutter_test.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_model.dart';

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
  });
}


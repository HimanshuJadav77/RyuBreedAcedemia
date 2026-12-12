import 'package:flutter_test/flutter_test.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_model.dart';
import 'package:ryubreedacedemia/routes/app_routes.dart';

void main() {
  group('Phase 1 Feature Registry & Entitlement Contract', () {
    test('Profile and Subscription routes are always accessible and unknown routes fail check', () {
      expect(AppRoutes.isAlwaysAccessibleRoute(AppRoutes.profile), isTrue);
      expect(AppRoutes.isAlwaysAccessibleRoute(AppRoutes.subscription), isTrue);
      expect(AppRoutes.isRegisteredRoute(AppRoutes.students), isTrue);
      expect(AppRoutes.isRegisteredRoute('/arbitrary-remote-route'), isFalse);
    });

    test('Unknown feature IDs fail safely to AccessMode.locked', () {
      final sub = SubscriptionModel.fromBackendJson('inst_1', {
        'planId': 'smart199',
        'status': 'active',
        'isValid': true,
        'endAt': DateTime.now().toUtc().add(const Duration(days: 30)).toIso8601String(),
      });
      expect(sub.resolveFeatureById('students'), equals(AccessMode.full));
      expect(sub.resolveFeatureById('nonexistent_feature'), equals(AccessMode.locked));
    });

    test('effectiveEntitlements overrides plan access for global disablement and institute restriction', () {
      final sub = SubscriptionModel.fromBackendJson('inst_1', {
        'planId': 'smart199',
        'status': 'active',
        'isValid': true,
        'endAt': DateTime.now().toUtc().add(const Duration(days: 30)).toIso8601String(),
        'screenPermissions': {'students': 'full', 'notices': 'locked'},
        'featurePermissions': {'homework': 'locked'},
        'effectiveEntitlements': {
          'students': {
            'feature_id': 'students',
            'plan_allowed': 'full',
            'globally_enabled': true,
            'institute_restricted': false,
            'effective_access': 'full',
            'allowed_actions': ['view', 'create', 'edit', 'delete'],
          },
          'notices': {
            'feature_id': 'notices',
            'plan_allowed': 'full',
            'globally_enabled': false,
            'institute_restricted': false,
            'effective_access': 'locked',
            'allowed_actions': [],
            'restriction_reason': 'globally_disabled',
          },
          'homework': {
            'feature_id': 'homework',
            'plan_allowed': 'full',
            'globally_enabled': true,
            'institute_restricted': true,
            'effective_access': 'locked',
            'allowed_actions': [],
            'restriction_reason': 'admin_hold',
          },
        },
      });

      expect(sub.screenAccess(AppScreenKey.students), equals(AccessMode.full));
      expect(sub.screenAccess(AppScreenKey.notices), equals(AccessMode.locked));
      expect(sub.featureAccess(FeatureKey.homework), equals(AccessMode.locked));
      expect(sub.restrictionReasonFor('notices'), equals('globally_disabled'));
      expect(sub.restrictionReasonFor('homework'), equals('admin_hold'));
    });

    test('Legacy plans without effectiveEntitlements remain backward compatible', () {
      final legacyCore = SubscriptionModel.fromBackendJson('inst_2', {
        'planId': 'core99',
        'status': 'active',
        'isValid': true,
        'endAt': DateTime.now().toUtc().add(const Duration(days: 15)).toIso8601String(),
      });
      expect(legacyCore.screenAccess(AppScreenKey.students), equals(AccessMode.full));
      expect(legacyCore.screenAccess(AppScreenKey.academics), equals(AccessMode.locked));
      expect(legacyCore.featureAccess(FeatureKey.cloudSync), equals(AccessMode.full));
      expect(legacyCore.featureAccess(FeatureKey.homework), equals(AccessMode.locked));
    });
  });
}


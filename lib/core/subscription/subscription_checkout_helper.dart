import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';
import '../../database/sqlite_service.dart';
import '../../state/app_state.dart';
import '../payment/web_razorpay.dart';
import '../security/app_logger.dart';
import '../ui/app_dialogs.dart';
import 'subscription_provider.dart';
import 'subscription_service.dart';

/// Shared subscription trial & Razorpay checkout coordinator.
/// Reused cleanly by both [SubscriptionPage] and [PricingTierModal].
class SubscriptionCheckoutController {
  SubscriptionCheckoutController({
    required this.onLoadingChanged,
    required this.onPaymentVerifiedSuccess,
    this.onErrorDialog,
  });

  final void Function({bool? isPaymentLoading, bool? isTrialLoading}) onLoadingChanged;
  final void Function(String planTitle, String paymentId, String licenseKey) onPaymentVerifiedSuccess;
  final Future<void> Function(String message)? onErrorDialog;

  Razorpay? _razorpay;
  String? _pendingPlanId;
  String? _pendingPlanTitle;
  BuildContext? _activeContext;
  AppState? _activeState;
  WidgetRef? _activeRef;
  bool _popAfterTrial = false;
  String? _inFlightPaymentId;
  final Set<String> _completedPaymentIds = <String>{};

  void init() {
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)) {
      _razorpay = Razorpay();
      _razorpay!.on(Razorpay.EVENT_PAYMENT_SUCCESS, _handlePaymentSuccess);
      _razorpay!.on(Razorpay.EVENT_PAYMENT_ERROR, _handlePaymentError);
      _razorpay!.on(Razorpay.EVENT_EXTERNAL_WALLET, _handleExternalWallet);
    }
  }

  void dispose() {
    _razorpay?.clear();
    _razorpay = null;
    _activeContext = null;
    _activeState = null;
    _activeRef = null;
  }

  Future<void> _showNotice(
    BuildContext context,
    String message, {
    AppDialogTone tone = AppDialogTone.warning,
    String? title,
  }) async {
    if (!context.mounted) return;
    if (tone == AppDialogTone.error && onErrorDialog != null) {
      await onErrorDialog!(message);
      return;
    }
    await AppDialogs.showInfo(
      context,
      title: title,
      message: message,
      tone: tone,
    );
  }

  Future<void> startTrial(
    BuildContext context,
    AppState state,
    WidgetRef ref, {
    bool popOnSuccess = false,
  }) async {
    if (state.instituteId.isEmpty || state.instituteId.startsWith('mock-')) {
      await _showNotice(
        context,
        'Please sign in with an authenticated institute account to activate the 7-day trial.',
        title: 'Sign In Required',
      );
      return;
    }

    _activeContext = context;
    _activeState = state;
    _activeRef = ref;
    _popAfterTrial = popOnSuccess;

    onLoadingChanged(isTrialLoading: true);
    final success = await SubscriptionService.instance.startTrial(state.instituteId);
    onLoadingChanged(isTrialLoading: false);

    if (!context.mounted) return;
    if (success) {
      final verified = SubscriptionService.instance.current;
      state.activateSmartLicense(
        verified.effectivePlanId,
        verified.licenseKey ?? 'LIC-TRIAL',
      );
      ref.read(subscriptionProvider.notifier).refresh();
      ref.invalidate(subscriptionHistoryProvider);
      if (_popAfterTrial && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
      if (context.mounted) {
        await AppDialogs.showSuccess(
          context,
          'Your 7-day free trial is now active with full cloud access.',
          title: 'Trial Activated',
        );
      }
    } else {
      final lastErr =
          await SQLiteService().getSetting('trial_last_error_${state.instituteId}') ?? '';
      final isOffline = lastErr.contains('offline') ||
          lastErr.contains('unreachable') ||
          lastErr.contains('SocketException') ||
          lastErr.contains('Failed host lookup');
      if (!context.mounted) return;
      await _showNotice(
        context,
        isOffline
            ? 'Server unreachable. Your trial request has been queued and will activate automatically once online.'
            : (lastErr.isNotEmpty
                ? lastErr
                : 'Trial activation is unavailable or has already been consumed for this institute.'),
        tone: isOffline ? AppDialogTone.warning : AppDialogTone.error,
        title: isOffline ? 'Offline' : 'Trial Unavailable',
      );
    }
  }

  Future<void> initiateCheckout(
    BuildContext context,
    AppState state,
    WidgetRef ref, {
    String? planId,
    PlanTier? plan,
    required String planTitle,
    required bool isAnnual,
    num? amount,
    int? amountINR,
    String currency = 'INR',
  }) async {
    final resolvedPlanId = (planId != null && planId.trim().isNotEmpty)
        ? planId.trim()
        : (plan != null && !plan.isFree ? plan.planId : '');

    if (resolvedPlanId.isEmpty) {
      await _showNotice(
        context,
        'Please select a valid subscription plan.',
        title: 'Plan Required',
      );
      return;
    }

    if (state.instituteId.isEmpty || state.instituteId.startsWith('mock-')) {
      await _showNotice(
        context,
        'Please sign in with an authenticated institute account before subscribing.',
        title: 'Sign In Required',
      );
      return;
    }

    User? authUser;
    try {
      if (Firebase.apps.isNotEmpty) {
        authUser = FirebaseAuth.instance.currentUser;
      }
    } catch (_) {}

    if (authUser == null) {
      await _showNotice(
        context,
        'Authentication session is missing. Please sign out and sign in again to continue.',
        tone: AppDialogTone.error,
        title: 'Session Expired',
      );
      return;
    }

    _activeContext = context;
    _activeState = state;
    _activeRef = ref;

    onLoadingChanged(isPaymentLoading: true);
    try {
      final orderRes = await SubscriptionService.instance.apiClient.createOrder(
        state.instituteId,
        resolvedPlanId,
        isAnnual: isAnnual,
      );
      final orderId =
          (orderRes['orderId'] as String?) ??
          (orderRes['data']?['orderId'] as String?);
      if (orderRes['configured'] == false ||
          orderRes['success'] == false ||
          orderId == null) {
        if (context.mounted) {
          String msg = orderRes['message'] as String? ??
              orderRes['error']?['message'] as String? ??
              'Payment service is temporarily unavailable. Please try again later.';
          if (msg.contains('SocketException') ||
              msg.contains('Failed host lookup') ||
              msg.contains('ClientException') ||
              msg.contains('Network is unreachable')) {
            msg = 'Subscription server is offline or unreachable. Please check your internet connection.';
          }
          await _showNotice(
            context,
            msg,
            tone: AppDialogTone.warning,
            title: 'Payment Unavailable',
          );
        }
        return;
      }

      final razorpayKey = (orderRes['keyId'] as String?)?.isNotEmpty == true
          ? (orderRes['keyId'] as String)
          : ((orderRes['data']?['keyId'] as String?)?.isNotEmpty == true
              ? (orderRes['data']['keyId'] as String)
              : const String.fromEnvironment('RAZORPAY_KEY', defaultValue: ''));
      if (razorpayKey.isEmpty) {
        if (context.mounted) {
          await _showNotice(
            context,
            'Payment gateway configuration is incomplete on the server.',
            title: 'Configuration Notice',
          );
        }
        return;
      }

      final fallbackAmount = amount ?? amountINR ?? 0;
      final effectiveAmountInSmallestUnit =
          (orderRes['amount'] as num?)?.toInt() ??
          (orderRes['data']?['amount'] as num?)?.toInt() ??
          (fallbackAmount * 100).round();
      final effectiveCurrency =
          (orderRes['currency'] as String?) ??
          (orderRes['data']?['currency'] as String?) ??
          currency;

      final options = <String, dynamic>{
        'key': razorpayKey,
        'order_id': orderId,
        'amount': effectiveAmountInSmallestUnit,
        'currency': effectiveCurrency,
        'name': 'RyuBreed Academia',
        'description': 'Subscription - $planTitle',
        'prefill': {
          if (state.instituteEmail.isNotEmpty) 'email': state.instituteEmail,
        },
        'notes': {
          'instituteId': state.instituteId,
          'planId': resolvedPlanId,
        },
        'theme': {'color': '#2563EB'},
      };

      _pendingPlanId = resolvedPlanId;
      _pendingPlanTitle = planTitle;

      if (kIsWeb && WebRazorpayCheckout.isSupported) {
        await WebRazorpayCheckout.open(
          options: options,
          onSuccess: (payId, resOrderId, sig) {
            _verifyAndCompleteCheckout(
              paymentId: payId,
              orderId: resOrderId.isNotEmpty ? resOrderId : orderId,
              signature: sig,
              planIdOverride: resolvedPlanId,
              planTitleOverride: planTitle,
            );
          },
          onError: (msg) {
            if (context.mounted) {
              _showNotice(
                context,
                msg,
                tone: AppDialogTone.error,
                title: 'Payment Failed',
              );
            }
          },
        );
      } else if (_razorpay != null) {
        _razorpay!.open(options);
      } else {
        if (context.mounted) {
          await _showNotice(
            context,
            'Online Razorpay checkout is supported on Android, iOS, and Web. Please complete payment from a supported device.',
            tone: AppDialogTone.info,
            title: 'Checkout Info',
          );
        }
      }
    } catch (e) {
      AppLogger.warning('Error initiating payment: $e');
      if (context.mounted) {
        await _showNotice(
          context,
          'Payment could not be started: $e',
          tone: AppDialogTone.error,
          title: 'Payment Error',
        );
      }
    } finally {
      onLoadingChanged(isPaymentLoading: false);
    }
  }

  Future<void> _verifyAndCompleteCheckout({
    required String paymentId,
    required String? orderId,
    required String? signature,
    String? planIdOverride,
    String? planTitleOverride,
  }) async {
    final context = _activeContext;
    final state = _activeState;
    final ref = _activeRef;
    if (context == null || state == null || ref == null) return;

    if (paymentId.trim().isEmpty) {
      if (context.mounted) {
        await _showNotice(
          context,
          'Payment verification failed due to a missing transaction ID.',
          tone: AppDialogTone.error,
          title: 'Verification Failed',
        );
      }
      return;
    }

    final normalizedPid = paymentId.trim();
    if (_inFlightPaymentId == normalizedPid || _completedPaymentIds.contains(normalizedPid)) {
      return;
    }
    _inFlightPaymentId = normalizedPid;

    final planId = planIdOverride ?? _pendingPlanId ?? '';
    final planTitle = planTitleOverride ?? _pendingPlanTitle ?? 'Subscription Plan';

    try {
      onLoadingChanged(isPaymentLoading: true);
      final result = await SubscriptionService.instance.verifyAndActivateSubscription(
        instituteId: state.instituteId,
        planId: planId,
        paymentId: normalizedPid,
        orderId: orderId,
        signature: signature,
      );

      if (!result.isSuccess) {
        final msg = (result.errorMessage ?? '').toLowerCase();
        final alreadyProcessed =
            msg.contains('already been processed') || msg.contains('already activated');
        if (alreadyProcessed) {
          ref.read(subscriptionProvider.notifier).refresh();
          var refreshed = ref.read(subscriptionProvider);
          if (!refreshed.isValid || refreshed.clockTampered) {
            await ref.read(subscriptionProvider.notifier).loadSubscription(
              state.instituteId,
              forceRefresh: true,
            );
            refreshed = ref.read(subscriptionProvider);
          }
          if (refreshed.isValid && !refreshed.clockTampered) {
            final activeKey = refreshed.licenseKey ?? 'LIC-RYU-${planId.toUpperCase()}';
            state.activateSmartLicense(
              refreshed.planId.isNotEmpty ? refreshed.planId : planId,
              activeKey,
            );
            ref.invalidate(subscriptionHistoryProvider);
            _completedPaymentIds.add(normalizedPid);
            onPaymentVerifiedSuccess(planTitle, normalizedPid, activeKey);
            return;
          }
          if (context.mounted) {
            await _showNotice(
              context,
              'Your payment ($normalizedPid) was received, and subscription activation is still synchronizing. Please tap Refresh shortly.',
              tone: AppDialogTone.info,
              title: 'Activation Pending',
            );
          }
          return;
        }

        if (context.mounted) {
          await _showNotice(
            context,
            result.errorMessage ?? 'Server payment verification was rejected.',
            tone: AppDialogTone.error,
            title: 'Verification Failed',
          );
        }
        return;
      }

      // The service already force-refreshes the license after a successful
      // worker verification, so reuse that state instead of issuing another
      // status request (which can observe stale eventual consistency).
      ref.read(subscriptionProvider.notifier).refresh();
      var refreshed = ref.read(subscriptionProvider);
      if (!refreshed.isValid || refreshed.clockTampered) {
        await ref.read(subscriptionProvider.notifier).loadSubscription(
          state.instituteId,
          forceRefresh: true,
        );
        refreshed = ref.read(subscriptionProvider);
      }
      if (!refreshed.isValid || refreshed.clockTampered) {
        if (context.mounted) {
          await _showNotice(
            context,
            'Payment ($normalizedPid) was verified, but subscription activation is still pending. Please tap Refresh.',
            tone: AppDialogTone.warning,
            title: 'Activation Pending',
          );
        }
        return;
      }

      final licenseKey = refreshed.licenseKey ?? result.licenseKey ?? 'LIC-RYU-${planId.toUpperCase()}';
      state.activateSmartLicense(
        refreshed.planId.isNotEmpty ? refreshed.planId : planId,
        licenseKey,
      );
      ref.invalidate(subscriptionHistoryProvider);
      _completedPaymentIds.add(normalizedPid);
      onPaymentVerifiedSuccess(planTitle, normalizedPid, licenseKey);
    } finally {
      _inFlightPaymentId = null;
      onLoadingChanged(isPaymentLoading: false);
    }
  }

  void _handlePaymentSuccess(PaymentSuccessResponse response) {
    _verifyAndCompleteCheckout(
      paymentId: response.paymentId ?? '',
      orderId: response.orderId,
      signature: response.signature,
    );
  }

  void _handlePaymentError(PaymentFailureResponse response) {
    final context = _activeContext;
    if (context == null || !context.mounted) return;
    _showNotice(
      context,
      'Payment failed: ${response.message ?? 'Unknown error'}',
      tone: AppDialogTone.error,
      title: 'Payment Failed',
    );
  }

  void _handleExternalWallet(ExternalWalletResponse response) {}
}

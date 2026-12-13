import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:firebase_auth/firebase_auth.dart';
import 'subscription_model.dart';
import '../security/app_logger.dart';

class SubscriptionApiClient {
  SubscriptionApiClient({String? baseUrl, http.Client? client})
    : _baseUrl =
          (baseUrl ??
                  const String.fromEnvironment(
                    'SUBSCRIPTION_API_URL',
                    defaultValue:
                        'https://ryubreed-cloudflare-worker.bigbhai1wr.workers.dev',
                  ))
              .replaceAll(RegExp(r'/+$'), ''),
      _client = client ?? http.Client();

  final String _baseUrl;
  final http.Client _client;

  String get baseUrl => _baseUrl;

  Future<String?> _getIdToken({bool forceRefresh = false}) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return null;
      return await user.getIdToken(forceRefresh);
    } catch (e) {
      AppLogger.warning('Error getting Firebase ID token: $e');
      return null;
    }
  }

  Future<Map<String, String>> _getAuthHeaders({
    bool forceRefresh = false,
  }) async {
    final token = await _getIdToken(forceRefresh: forceRefresh);
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'Cache-Control': 'no-cache',
      'X-App-Version': '1.0.0', //Get from package_info_plus
    };
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  /// Sends an authenticated HTTP request and retries once with a force-refreshed
  /// Firebase ID token if the backend rejects a stale cached token with 401.
  Future<http.Response> _sendAuthenticated(
    Future<http.Response> Function(Map<String, String> headers) requestFn,
  ) async {
    var headers = await _getAuthHeaders(forceRefresh: false);
    var res = await requestFn(headers);
    if (res.statusCode == 401) {
      final refreshedHeaders = await _getAuthHeaders(forceRefresh: true);
      if (refreshedHeaders.containsKey('Authorization') &&
          refreshedHeaders['Authorization'] != headers['Authorization']) {
        res = await requestFn(refreshedHeaders);
      }
    }
    return res;
  }

  Map<String, dynamic> _formatError(dynamic e) {
    final errStr = e.toString();
    final isNetworkOrDns =
        errStr.contains('SocketException') ||
        errStr.contains('Failed host lookup') ||
        errStr.contains('Connection refused') ||
        errStr.contains('Network is unreachable') ||
        errStr.contains('ClientException') ||
        errStr.contains('TimeoutException');

    final message = isNetworkOrDns
        ? 'Subscription server is offline or unreachable. Please check your internet connection.'
        : 'Subscription service error: $errStr';

    return {
      'success': false,
      'configured': false,
      'isNetworkError': isNetworkOrDns,
      'error': {'message': message},
    };
  }

  Future<SubscriptionModel?> fetchStatus(String instituteId) async {
    if (_baseUrl.isEmpty ||
        (_baseUrl.contains('workers.dev') && !kReleaseMode && false)) {
      return null;
    }

    try {
      final uri = Uri.parse(
        '$_baseUrl/subscription/status?instituteId=${Uri.encodeComponent(instituteId)}',
      );
      final res = await _sendAuthenticated(
        (headers) => _client
            .get(uri, headers: headers)
            .timeout(const Duration(seconds: 15)),
      );

      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        if (body['success'] == true && body['data'] is Map<String, dynamic>) {
          return SubscriptionModel.fromBackendJson(
            instituteId,
            body['data'] as Map<String, dynamic>,
          );
        }
      } else {
        AppLogger.warning(
          'SubscriptionApiClient.fetchStatus HTTP ${res.statusCode}: ${res.body}',
        );
      }
    } catch (e) {
      AppLogger.info('SubscriptionApiClient.fetchStatus notice: $e');
    }
    return null;
  }

  Future<Map<String, dynamic>> startTrial(String instituteId) async {
    try {
      final uri = Uri.parse('$_baseUrl/subscription/start-trial');
      final res = await _sendAuthenticated(
        (headers) => _client
            .post(
              uri,
              headers: headers,
              body: jsonEncode({'instituteId': instituteId}),
            )
            .timeout(const Duration(seconds: 12)),
      );

      if (res.statusCode >= 200 && res.statusCode < 300) {
        return jsonDecode(res.body) as Map<String, dynamic>;
      } else {
        try {
          return jsonDecode(res.body) as Map<String, dynamic>;
        } catch (_) {
          return {
            'success': false,
            'configured': false,
            'error': {
              'message':
                  'Subscription server returned error status (${res.statusCode})',
            },
          };
        }
      }
    } catch (e) {
      AppLogger.warning('SubscriptionApiClient.startTrial failed: $e');
      return _formatError(e);
    }
  }

  Future<List<Map<String, dynamic>>> fetchPlans() async {
    // 1. Attempt retrieval from Worker API
    try {
      final uri = Uri.parse('$_baseUrl/subscription/plans');
      final res = await _client
          .get(uri, headers: const {'Cache-Control': 'no-cache'})
          .timeout(const Duration(seconds: 12));

      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        if (body['success'] == true && body['plans'] is List) {
          final plansList = (body['plans'] as List)
              .whereType<Map>()
              .map((p) => Map<String, dynamic>.from(p))
              .where((p) => p.isNotEmpty)
              .toList();
          if (plansList.isNotEmpty) {
            return plansList;
          }
        }
      }
    } catch (e) {
      AppLogger.info('SubscriptionApiClient.fetchPlans worker notice: $e');
    }

    // 2. Direct Firestore fallback (handles local dev, offline mode, or worker domain DNS propagation)
    try {
      final snapshot = await FirebaseFirestore.instance
          .doc('system_config/plans')
          .get();
      if (snapshot.exists) {
        final data = snapshot.data();
        if (data != null && data['plans'] is List) {
          final rawPlans = data['plans'] as List;
          return rawPlans
              .whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item))
              .where((p) => p.isNotEmpty)
              .toList();
        }
      }
    } catch (e) {
      AppLogger.warning(
        'SubscriptionApiClient.fetchPlans Firestore fallback notice: $e',
      );
    }

    return [];
  }

  /// Fetches validated public application configuration & active in-app announcements.
  /// Returns null when offline so cached signed-license validation remains uninterrupted.
  Future<Map<String, dynamic>?> fetchPublicAppConfig({
    String? instituteId,
  }) async {
    if (_baseUrl.isEmpty) return null;
    try {
      final query = (instituteId != null && instituteId.isNotEmpty)
          ? '?instituteId=${Uri.encodeComponent(instituteId)}'
          : '';
      final uri = Uri.parse('$_baseUrl/app/config$query');
      final res = await _client
          .get(uri, headers: const {'Cache-Control': 'no-cache'})
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        return jsonDecode(res.body) as Map<String, dynamic>;
      }
    } catch (e) {
      AppLogger.info('SubscriptionApiClient.fetchPublicAppConfig notice: $e');
    }
    return null;
  }

  Future<Map<String, dynamic>> createOrder(
    String instituteId,
    String planId, {
    bool isAnnual = false,
  }) async {
    try {
      final uri = Uri.parse('$_baseUrl/subscription/create-order');
      final res = await _sendAuthenticated(
        (headers) => _client
            .post(
              uri,
              headers: headers,
              body: jsonEncode({
                'instituteId': instituteId,
                'planId': planId,
                'isAnnual': isAnnual,
              }),
            )
            .timeout(const Duration(seconds: 12)),
      );

      if (res.statusCode >= 200 && res.statusCode < 300) {
        return jsonDecode(res.body) as Map<String, dynamic>;
      } else {
        try {
          return jsonDecode(res.body) as Map<String, dynamic>;
        } catch (_) {
          return {
            'success': false,
            'configured': false,
            'error': {
              'message':
                  'Subscription server returned error status (${res.statusCode})',
            },
          };
        }
      }
    } catch (e) {
      AppLogger.warning('SubscriptionApiClient.createOrder failed: $e');
      return _formatError(e);
    }
  }

  Future<Map<String, dynamic>?> fetchBackupQuota(String instituteId) async {
    if (_baseUrl.isEmpty) return null;
    try {
      final uri = Uri.parse(
        '$_baseUrl/backup/quota?instituteId=${Uri.encodeComponent(instituteId)}',
      );
      final res = await _sendAuthenticated(
        (headers) => _client
            .get(uri, headers: headers)
            .timeout(const Duration(seconds: 15)),
      );
      if (res.statusCode == 200) {
        return jsonDecode(res.body) as Map<String, dynamic>;
      }
    } catch (e) {
      AppLogger.info('SubscriptionApiClient.fetchBackupQuota notice: $e');
    }
    return null;
  }

  Future<Map<String, dynamic>> authorizeBackupOperation({
    required String instituteId,
    required String operation,
    required String requestId,
  }) async {
    try {
      final uri = Uri.parse('$_baseUrl/backup/authorize');
      final res = await _sendAuthenticated(
        (headers) => _client
            .post(
              uri,
              headers: headers,
              body: jsonEncode({
                'instituteId': instituteId,
                'operation': operation,
                'requestId': requestId,
              }),
            )
            .timeout(const Duration(seconds: 12)),
      );
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      body['httpStatus'] = res.statusCode;
      return body;
    } catch (e) {
      AppLogger.warning(
        'SubscriptionApiClient.authorizeBackupOperation failed: $e',
      );
      return _formatError(e);
    }
  }

  Future<Map<String, dynamic>> verifyPayment({
    required String instituteId,
    required String planId,
    required String paymentId,
    required String orderId,
    required String signature,
  }) async {
    try {
      final uri = Uri.parse('$_baseUrl/subscription/verify-payment');
      final res = await _sendAuthenticated(
        (headers) => _client
            .post(
              uri,
              headers: {
                ...headers,
                'Idempotency-Key': 'pay_${orderId}_$paymentId',
              },
              body: jsonEncode({
                'instituteId': instituteId,
                'planId': planId,
                'paymentId': paymentId,
                'orderId': orderId,
                'signature': signature,
              }),
            )
            .timeout(const Duration(seconds: 15)),
      );

      if (res.statusCode >= 200 && res.statusCode < 300) {
        return jsonDecode(res.body) as Map<String, dynamic>;
      } else {
        try {
          return jsonDecode(res.body) as Map<String, dynamic>;
        } catch (_) {
          return {
            'success': false,
            'configured': false,
            'error': {
              'message':
                  'Payment verification failed with status code ${res.statusCode}',
            },
          };
        }
      }
    } catch (e) {
      AppLogger.warning('SubscriptionApiClient.verifyPayment failed: $e');
      return _formatError(e);
    }
  }

  /// Sends a 6-digit OTP to [email] for [purpose] (valid for 5 minutes;
  /// rate-limited on backend with a 15-minute window).
  Future<Map<String, dynamic>> sendEmailOtp({
    required String email,
    String purpose = 'email_verification',
  }) async {
    try {
      final uri = Uri.parse('$_baseUrl/auth/otp/send');
      final res = await _sendAuthenticated(
        (headers) => _client
            .post(
              uri,
              headers: headers,
              body: jsonEncode({'email': email.trim(), 'purpose': purpose}),
            )
            .timeout(const Duration(seconds: 15)),
      );

      final decoded = jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode == 429) {
        final retryAfter =
            int.tryParse(res.headers['retry-after'] ?? '') ??
            (decoded['error'] is Map
                ? (decoded['error']['retryAfter'] as int?)
                : null);
        return {
          ...decoded,
          'success': false,
          'rateLimited': true,
          'retryAfter': ?retryAfter,
        };
      }
      return decoded;
    } catch (e) {
      AppLogger.warning('SubscriptionApiClient.sendEmailOtp failed: $e');
      return _formatError(e);
    }
  }

  /// Verifies a 6-digit [otp] for [email] and [purpose].
  Future<Map<String, dynamic>> verifyEmailOtp({
    required String email,
    required String otp,
    String purpose = 'email_verification',
  }) async {
    try {
      final uri = Uri.parse('$_baseUrl/auth/otp/verify');
      final res = await _sendAuthenticated(
        (headers) => _client
            .post(
              uri,
              headers: headers,
              body: jsonEncode({
                'email': email.trim(),
                'otp': otp.trim(),
                'purpose': purpose,
              }),
            )
            .timeout(const Duration(seconds: 15)),
      );
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (e) {
      AppLogger.warning('SubscriptionApiClient.verifyEmailOtp failed: $e');
      return _formatError(e);
    }
  }

  /// Best-effort login notification email to the authenticated user.
  /// Never throws so offline or email-provider issues never block sign-in.
  Future<Map<String, dynamic>> notifyLogin({
    String method = 'Email & Password',
    String? deviceInfo,
  }) async {
    try {
      final uri = Uri.parse('$_baseUrl/auth/login-notify');
      final res = await _sendAuthenticated(
        (headers) => _client
            .post(
              uri,
              headers: headers,
              body: jsonEncode({
                'method': method,
                if (deviceInfo != null && deviceInfo.trim().isNotEmpty)
                  'deviceInfo': deviceInfo.trim(),
              }),
            )
            .timeout(const Duration(seconds: 10)),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        return jsonDecode(res.body) as Map<String, dynamic>;
      }
      return {'success': false, 'statusCode': res.statusCode};
    } catch (e) {
      AppLogger.warning('SubscriptionApiClient.notifyLogin skipped: $e');
      return {'success': false};
    }
  }
}

import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:firebase_auth/firebase_auth.dart';
import 'subscription_model.dart';
import '../security/app_logger.dart';

class SubscriptionApiClient {
  SubscriptionApiClient({String? baseUrl, http.Client? client})
      : _baseUrl = (baseUrl ??
                const String.fromEnvironment(
                  'SUBSCRIPTION_API_URL',
                  defaultValue: 'https://ryubreed-subscription-api.workers.dev',
                ))
            .replaceAll(RegExp(r'/+$'), ''),
        _client = client ?? http.Client();

  final String _baseUrl;
  final http.Client _client;

  String get baseUrl => _baseUrl;

  Future<String?> _getIdToken() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return null;
      return await user.getIdToken();
    } catch (e) {
      AppLogger.warning('Error getting Firebase ID token: $e');
      return null;
    }
  }

  Future<Map<String, String>> _getAuthHeaders() async {
    final token = await _getIdToken();
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  Future<SubscriptionModel?> fetchStatus(String instituteId) async {
    if (_baseUrl.isEmpty || _baseUrl.contains('workers.dev') && !kReleaseMode && false) {
      return null;
    }

    try {
      final headers = await _getAuthHeaders();
      final uri = Uri.parse('$_baseUrl/subscription/status');
      final res = await _client.get(uri, headers: headers).timeout(const Duration(seconds: 10));

      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        if (body['success'] == true && body['data'] is Map<String, dynamic>) {
          return SubscriptionModel.fromBackendJson(
            instituteId,
            body['data'] as Map<String, dynamic>,
          );
        }
      }
    } catch (e) {
      AppLogger.info('SubscriptionApiClient.fetchStatus notice: $e');
    }
    return null;
  }

  Future<Map<String, dynamic>> startTrial(String instituteId) async {
    try {
      final headers = await _getAuthHeaders();
      final uri = Uri.parse('$_baseUrl/subscription/start-trial');
      final res = await _client.post(uri, headers: headers).timeout(const Duration(seconds: 12));

      final body = jsonDecode(res.body) as Map<String, dynamic>;
      return body;
    } catch (e) {
      AppLogger.error('SubscriptionApiClient.startTrial error', e);
      return {'success': false, 'error': {'message': e.toString()}};
    }
  }

  Future<List<Map<String, dynamic>>> fetchPlans() async {
    try {
      final uri = Uri.parse('$_baseUrl/subscription/plans');
      final res = await _client.get(uri).timeout(const Duration(seconds: 8));

      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        if (body['success'] == true && body['plans'] is List) {
          return (body['plans'] as List).cast<Map<String, dynamic>>();
        }
      }
    } catch (e) {
      AppLogger.info('SubscriptionApiClient.fetchPlans notice: $e');
    }
    return [];
  }

  Future<Map<String, dynamic>> createOrder(String instituteId, String planId) async {
    try {
      final headers = await _getAuthHeaders();
      final uri = Uri.parse('$_baseUrl/subscription/create-order');
      final res = await _client.post(
        uri,
        headers: headers,
        body: jsonEncode({'planId': planId}),
      ).timeout(const Duration(seconds: 12));

      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (e) {
      return {'success': false, 'error': {'message': e.toString()}};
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
      final headers = await _getAuthHeaders();
      final uri = Uri.parse('$_baseUrl/subscription/verify-payment');
      final res = await _client.post(
        uri,
        headers: headers,
        body: jsonEncode({
          'planId': planId,
          'paymentId': paymentId,
          'orderId': orderId,
          'signature': signature,
        }),
      ).timeout(const Duration(seconds: 15));

      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (e) {
      return {'success': false, 'error': {'message': e.toString()}};
    }
  }
}


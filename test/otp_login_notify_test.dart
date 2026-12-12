import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_api_client.dart';

void main() {
  group('SubscriptionApiClient OTP & Login Notification', () {
    test('sendEmailOtp sends POST /auth/otp/send and returns 5-min expiry metadata', () async {
      late Uri capturedUri;
      late Map<String, dynamic> capturedBody;

      final client = MockClient((request) async {
        capturedUri = request.url;
        capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'sent': true,
              'email': 'owner@institute.com',
              'purpose': 'email_verification',
              'expiresInSeconds': 300,
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final api = SubscriptionApiClient(baseUrl: 'https://worker.test', client: client);
      final res = await api.sendEmailOtp(email: 'owner@institute.com');

      expect(capturedUri.toString(), 'https://worker.test/auth/otp/send');
      expect(capturedBody['email'], 'owner@institute.com');
      expect(capturedBody['purpose'], 'email_verification');
      expect(res['success'], true);
      expect(res['data']['expiresInSeconds'], 300);
    });

    test('sendEmailOtp surfaces 429 rate-limit and Retry-After cleanly', () async {
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'success': false,
            'error': {'code': 'RATE_LIMIT_EXCEEDED', 'retryAfter': 900},
          }),
          429,
          headers: {
            'content-type': 'application/json',
            'retry-after': '900',
          },
        );
      });

      final api = SubscriptionApiClient(baseUrl: 'https://worker.test', client: client);
      final res = await api.sendEmailOtp(email: 'owner@institute.com');

      expect(res['success'], false);
      expect(res['rateLimited'], true);
      expect(res['retryAfter'], 900);
    });

    test('verifyEmailOtp sends POST /auth/otp/verify and returns verification result', () async {
      final client = MockClient((request) async {
        expect(request.url.toString(), 'https://worker.test/auth/otp/verify');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['otp'], '482910');
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {'verified': true, 'email': 'owner@institute.com'},
          }),
          200,
        );
      });

      final api = SubscriptionApiClient(baseUrl: 'https://worker.test', client: client);
      final res = await api.verifyEmailOtp(email: 'owner@institute.com', otp: '482910');

      expect(res['success'], true);
      expect(res['data']['verified'], true);
    });

    test('notifyLogin is best-effort and never throws on network error', () async {
      final client = MockClient((request) async {
        throw http.ClientException('Offline');
      });

      final api = SubscriptionApiClient(baseUrl: 'https://worker.test', client: client);
      final res = await api.notifyLogin(method: 'Email & Password', deviceInfo: 'android');

      expect(res['success'], false);
    });
  });
}


import 'package:flutter/foundation.dart';

/// Production-ready structured logger that automatically silences debug output
/// in release builds (kReleaseMode) and sanitizes sensitive user/financial information.
class AppLogger {
  AppLogger._();

  /// Regex pattern to detect and redact email addresses, phone numbers, and bearer tokens.
  static final RegExp _emailRegex = RegExp(r'[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}');
  static final RegExp _phoneRegex = RegExp(r'\b\d{10}\b');
  static final RegExp _tokenRegex = RegExp(r'Bearer\s+[A-Za-z0-9-_=]+\.[A-Za-z0-9-_=]+\.?[A-Za-z0-9-_.+/=]*');
  static final RegExp _authHeaderRegex = RegExp(
    r'\b(Basic|Bearer)\s+[A-Za-z0-9\-._~+/]+=*',
    caseSensitive: false,
  );
  static final RegExp _secretKeyValueRegex = RegExp(
    r'''\b(password|passwd|pwd|secret|client_secret|key_secret|api[_-]?key|apikey|access_token|refresh_token|token)\s*=\s*("[^"]*"|'[^']*'|[^\s,;&]+)''',
    caseSensitive: false,
  );
  static final RegExp _secretJsonRegex = RegExp(
    r'''("(?:password|passwd|pwd|secret|client_secret|key_secret|api[_-]?key|apikey|access_token|refresh_token|token|otp)"\s*:\s*)("[^"]*"|[^,}\s]+)''',
    caseSensitive: false,
  );
  static final RegExp _otpAssignmentRegex = RegExp(
    r'\botp\s*=\s*\d{4,8}\b',
    caseSensitive: false,
  );
  static final RegExp _razorpayKeyRegex = RegExp(r'\brzp_(?:test|live)_[A-Za-z0-9]+');
  static final RegExp _googleApiKeyRegex = RegExp(r'\bAIza[0-9A-Za-z\-_]{35}\b');

  /// Sanitizes sensitive PII data before logging
  static String sanitize(String message) {
    var clean = message;
    clean = clean.replaceAllMapped(_tokenRegex, (_) => 'Bearer [REDACTED_TOKEN]');
    clean = clean.replaceAllMapped(_authHeaderRegex, (_) => '[REDACTED_AUTH_HEADER]');
    clean = clean.replaceAllMapped(
      _secretJsonRegex,
      (m) => '${m[1]}[REDACTED]',
    );
    clean = clean.replaceAllMapped(
      _secretKeyValueRegex,
      (m) => '${m[1]}=[REDACTED]',
    );
    clean = clean.replaceAll(_otpAssignmentRegex, 'otp=[REDACTED]');
    clean = clean.replaceAll(_razorpayKeyRegex, '[REDACTED_RAZORPAY_KEY]');
    clean = clean.replaceAll(_googleApiKeyRegex, '[REDACTED_FIREBASE_KEY]');
    clean = clean.replaceAllMapped(_emailRegex, (_) => '[REDACTED_EMAIL]');
    clean = clean.replaceAllMapped(_phoneRegex, (_) => '[REDACTED_PHONE]');
    return clean;
  }

  /// Logs debug information. Completely suppressed in release builds.
  static void debug(String message, [Object? error, StackTrace? stackTrace]) {
    if (kReleaseMode) return;
    final sanitized = sanitize(message);
    if (error != null) {
      debugPrint('[DEBUG] $sanitized: $error');
      if (stackTrace != null) {
        debugPrint(stackTrace.toString());
      }
    } else {
      debugPrint('[DEBUG] $sanitized');
    }
  }

  /// Logs informational events. Completely suppressed in release builds.
  static void info(String message) {
    if (kReleaseMode) return;
    debugPrint('[INFO] ${sanitize(message)}');
  }

  /// Logs security or operational warnings.
  static void warning(String message, [Object? error]) {
    if (kReleaseMode) return;
    final sanitized = sanitize(message);
    if (error != null) {
      debugPrint('[WARNING] $sanitized: $error');
    } else {
      debugPrint('[WARNING] $sanitized');
    }
  }

  /// Logs errors. In release builds, only non-PII error messages are printed without stack traces.
  static void error(String message, [Object? error, StackTrace? stackTrace]) {
    final sanitized = sanitize(message);
    if (kReleaseMode) {
      // In production release mode, log safe high-level description only
      debugPrint('[ERROR] $sanitized');
      return;
    }
    if (error != null) {
      debugPrint('[ERROR] $sanitized: $error');
      if (stackTrace != null) {
        debugPrint(stackTrace.toString());
      }
    } else {
      debugPrint('[ERROR] $sanitized');
    }
  }
}


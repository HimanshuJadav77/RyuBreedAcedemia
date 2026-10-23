/// Centralized, robust input validation and normalization rules for RyuBreed Academia.
/// Enforces consistent error messages, boundary checks, and sanitization across all forms and Excel imports.
class Validators {
  Validators._();

  /// Validates that a string field is not null or empty.
  static String? required(String? val, {String fieldName = 'This field'}) {
    if (val == null || val.trim().isEmpty) {
      return '$fieldName is required';
    }
    return null;
  }

  /// Normalizes a phone string by stripping non-digit characters.
  /// Retains full digit sequence (preserving leading zeros).
  static String normalizePhone(String? val) {
    if (val == null) return '';
    return val.replaceAll(RegExp(r'\D'), '');
  }

  /// Checks if a phone number contains at least 10 valid digits.
  static bool isValidPhone(String? val) {
    if (val == null) return false;
    final digits = normalizePhone(val);
    return digits.length >= 10 && digits.length <= 15;
  }

  /// Form validator for phone numbers.
  static String? phone(String? val, {bool isRequired = false, String fieldName = 'Phone number'}) {
    if (val == null || val.trim().isEmpty) {
      if (isRequired) return '$fieldName is required';
      return null;
    }
    final digits = normalizePhone(val);
    if (digits.length < 10) {
      return 'Enter a valid 10-digit $fieldName';
    }
    if (digits.length > 15) {
      return '$fieldName must not exceed 15 digits';
    }
    return null;
  }

  /// Form validator for email addresses.
  static String? email(String? val, {bool isRequired = false}) {
    if (val == null || val.trim().isEmpty) {
      if (isRequired) return 'Email address is required';
      return null;
    }
    final trimmed = val.trim();
    final emailRegex = RegExp(r'^[\w\.-]+@([\w-]+\.)+[\w-]{2,4}$');
    if (!emailRegex.hasMatch(trimmed)) {
      return 'Enter a valid email address';
    }
    return null;
  }

  /// Form validator for positive currency or fee amounts.
  static String? positiveAmount(String? val, {bool isRequired = true, String fieldName = 'Amount'}) {
    if (val == null || val.trim().isEmpty) {
      if (isRequired) return '$fieldName is required';
      return null;
    }
    final parsed = double.tryParse(val.trim());
    if (parsed == null) {
      return 'Enter a valid numeric $fieldName';
    }
    if (parsed <= 0) {
      return '$fieldName must be greater than zero';
    }
    return null;
  }

  /// Form validator for student roll numbers.
  static String? rollNumber(String? val, {bool isRequired = true}) {
    if (val == null || val.trim().isEmpty) {
      if (isRequired) return 'Roll number is required';
      return null;
    }
    final trimmed = val.trim();
    if (trimmed.length > 20) {
      return 'Roll number too long (max 20 chars)';
    }
    return null;
  }
}

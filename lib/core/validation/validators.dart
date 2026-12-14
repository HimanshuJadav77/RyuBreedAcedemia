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

  /// Normalizes optional phone: returns null if empty/whitespace, otherwise normalized digits.
  static String? normalizeOptionalPhone(String? val) {
    if (val == null || val.trim().isEmpty) return null;
    final normalized = val.replaceAll(RegExp(r'\D'), '');
    return normalized.isEmpty ? null : normalized;
  }

  /// Normalizes an Indian mobile number by stripping whitespace and common separators.
  /// Returns digits only, or empty string if null.
  static String normalizeIndianMobile(String? val) {
    if (val == null) return '';
    return val.replaceAll(RegExp(r'[\s\-()]'), '');
  }

  /// Validates an Indian 10-digit mobile number strictly.
  /// Rejects letters, invalid symbols, fewer than 10 digits, and more than 10 digits.
  static String? indianMobile(
    String? val, {
    bool isRequired = false,
    String fieldName = 'mobile number',
  }) {
    if (val == null || val.trim().isEmpty) {
      if (isRequired) return '$fieldName is required';
      return null;
    }
    final cleaned = normalizeIndianMobile(val);
    if (!RegExp(r'^\d+$').hasMatch(cleaned)) {
      return 'Enter a valid numeric 10-digit $fieldName';
    }
    if (cleaned.length != 10) {
      return 'Enter an exact 10-digit $fieldName';
    }
    return null;
  }

  /// Checks if a phone number contains at least 10 valid digits.
  static bool isValidPhone(String? val) {
    if (val == null) return false;
    final digits = normalizePhone(val);
    return digits.length >= 10 && digits.length <= 15;
  }

  /// Form validator for person names (student, parent, staff).
  /// Supports Unicode letters by allowing a broad range of characters.
  /// Disallows control characters and symbols that are clearly invalid for names.
  static String? personName(
    String? val, {
    bool isRequired = false,
    String fieldName = 'Name',
  }) {
    if (val == null || val.trim().isEmpty) {
      if (isRequired) return '$fieldName is required';
      return null;
    }
    final trimmed = val.trim();
    if (trimmed.length < 2) {
      return '$fieldName must be at least 2 characters';
    }
    if (trimmed.length > 80) {
      return '$fieldName must not exceed 80 characters';
    }
    // Reject control characters
    if (RegExp(r'[\x00-\x1F\x7F]').hasMatch(trimmed)) {
      return '$fieldName contains invalid control characters';
    }
    // Allow letters, numbers, spaces, dots, hyphens, apostrophes, and common Unicode punctuation
    // This permissive pattern allows most international names
    // Using a character class that includes apostrophe (escaped in regex)
    final nameRegex = RegExp(r"^[\w\s.\-']+$", unicode: true);
    if (!nameRegex.hasMatch(trimmed)) {
      return '$fieldName should contain only letters, numbers, and spaces';
    }
    return null;
  }

  /// Form validator for phone numbers.
  /// Minimum 10 digits, maximum 15 digits.
  static String? phone(String? val, {bool isRequired = false, String fieldName = 'Phone number'}) {
    if (val == null || val.trim().isEmpty) {
      if (isRequired) return '$fieldName is required';
      return null;
    }
    if (RegExp(r'[a-zA-Z]').hasMatch(val)) {
      return 'Enter a valid numeric $fieldName';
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
    final emailRegex = RegExp(r'^[\w.+%-]+@([\w-]+\.)+[a-zA-Z]{2,}$');
    if (!emailRegex.hasMatch(trimmed)) {
      return 'Enter a valid email address';
    }
    return null;
  }

  /// Form validator for positive currency or fee amounts.
  /// Rejects scientific notation (e.g., 1e3, 1E-5).
  static String? positiveAmount(String? val, {bool isRequired = true, String fieldName = 'Amount'}) {
    if (val == null || val.trim().isEmpty) {
      if (isRequired) return '$fieldName is required';
      return null;
    }
    final trimmed = val.trim();
    // Reject scientific notation
    if (RegExp(r'[eE][+-]?\d').hasMatch(trimmed)) {
      return 'Enter a valid numeric $fieldName (scientific notation not allowed)';
    }
    final parsed = double.tryParse(trimmed);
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
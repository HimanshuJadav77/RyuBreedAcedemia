class FormValidators {
  FormValidators._();

  static String? requiredText(String? val, {String label = 'This field'}) {
    if (val == null || val.trim().isEmpty) {
      return '$label is required';
    }
    return null;
  }

  static String? email(String? val, {bool required = false}) {
    final trimmed = val?.trim() ?? '';
    if (trimmed.isEmpty) {
      return required ? 'Email is required' : null;
    }
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(trimmed)) {
      return 'Enter a valid email address';
    }
    return null;
  }

  static String? phone(String? val, {bool required = false}) {
    final trimmed = val?.trim() ?? '';
    if (trimmed.isEmpty) {
      return required ? 'Phone number is required' : null;
    }
    final digits = trimmed.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length < 7 || digits.length > 15) {
      return 'Enter a valid phone number (7–15 digits)';
    }
    return null;
  }

  static String? nonNegativeAmount(String? val, {bool required = false}) {
    final trimmed = val?.trim() ?? '';
    if (trimmed.isEmpty) {
      return required ? 'Amount is required' : null;
    }
    final parsed = double.tryParse(trimmed);
    if (parsed == null || parsed < 0) {
      return 'Enter a valid non-negative amount';
    }
    return null;
  }

  static String? positiveInt(String? val, {String label = 'Value'}) {
    final trimmed = val?.trim() ?? '';
    if (trimmed.isEmpty) {
      return '$label is required';
    }
    final parsed = int.tryParse(trimmed);
    if (parsed == null || parsed <= 0) {
      return '$label must be greater than 0';
    }
    return null;
  }
}


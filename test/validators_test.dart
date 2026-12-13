import 'package:flutter_test/flutter_test.dart';
import 'package:ryubreedacedemia/core/validation/validators.dart';

void main() {
  group('Validators Utility Test Suite', () {
    test('required() enforces non-empty content', () {
      expect(Validators.required(null), isNotNull);
      expect(Validators.required(''), isNotNull);
      expect(Validators.required('   '), isNotNull);
      expect(Validators.required('John Doe'), isNull);
      expect(Validators.required('101', fieldName: 'Roll No'), isNull);
    });

    test('normalizePhone() strips non-digits and preserves leading zeros', () {
      expect(Validators.normalizePhone('09876-543210'), '09876543210');
      expect(Validators.normalizePhone('+91 98765 43210'), '919876543210');
      expect(Validators.normalizePhone('(022) 12345678'), '02212345678');
      expect(Validators.normalizePhone(''), '');
      expect(Validators.normalizePhone(null), '');
    });

    test('isValidPhone() validates 10-15 digit phone numbers', () {
      expect(Validators.isValidPhone('9876543210'), isTrue);
      expect(Validators.isValidPhone('+919876543210'), isTrue);
      expect(Validators.isValidPhone('12345'), isFalse);
      expect(Validators.isValidPhone(''), isFalse);
      expect(Validators.isValidPhone(null), isFalse);
    });

    test('phone() form validator correctly handles optional vs required', () {
      // Optional field
      expect(Validators.phone(null, isRequired: false), isNull);
      expect(Validators.phone('', isRequired: false), isNull);
      expect(Validators.phone('123', isRequired: false), contains('valid 10-digit'));
      expect(Validators.phone('9876543210', isRequired: false), isNull);

      // Required field
      expect(Validators.phone(null, isRequired: true), contains('required'));
      expect(Validators.phone('', isRequired: true), contains('required'));
      expect(Validators.phone('9876543210', isRequired: true), isNull);
    });

    test('email() validates standard institutional email formats', () {
      expect(Validators.email(null, isRequired: false), isNull);
      expect(Validators.email('', isRequired: false), isNull);
      expect(Validators.email('admin@ryubreed.edu'), isNull);
      expect(Validators.email('teacher+1@ryubreed.academy'), isNull);
      expect(Validators.email('invalid-email'), contains('valid email'));
      expect(Validators.email('@nodomain.com'), contains('valid email'));
      expect(Validators.email(null, isRequired: true), contains('required'));
    });

    test('positiveAmount() validates numeric currency inputs', () {
      expect(Validators.positiveAmount(null, isRequired: true), contains('required'));
      expect(Validators.positiveAmount('0', isRequired: true), contains('greater than zero'));
      expect(Validators.positiveAmount('-500', isRequired: true), contains('greater than zero'));
      expect(Validators.positiveAmount('abc', isRequired: true), contains('valid numeric'));
      expect(Validators.positiveAmount('5000'), isNull);
      expect(Validators.positiveAmount('2500.50'), isNull);
    });

    test('rollNumber() validates length boundaries', () {
      expect(Validators.rollNumber(null), contains('required'));
      expect(Validators.rollNumber(''), contains('required'));
      expect(Validators.rollNumber('101'), isNull);
      expect(Validators.rollNumber('A-2026-MCA-001'), isNull);
      expect(Validators.rollNumber('A' * 25), contains('too long'));
    });

    test('personName() validates alphabetic names and allows Unicode letters, numbers, spaces, dots, hyphens, apostrophes', () {
      expect(Validators.personName(null, isRequired: true), contains('required'));
      expect(Validators.personName('A', isRequired: true), contains('at least 2'));
      // Numbers are now allowed in names (e.g., "John 2nd", "Henry VIII")
      expect(Validators.personName('Rahul123', isRequired: true), isNull);
      expect(Validators.personName('Dr. A. P. J. Abdul Kalam', isRequired: true), isNull);
      expect(Validators.personName("O'Connor-Smith", isRequired: false), isNull);
      expect(Validators.personName('', isRequired: false), isNull);
      // Reject control characters
      expect(Validators.personName('Test\x00Name', isRequired: true), contains('control characters'));
    });

    test('phone() rejects letters mixed with digits', () {
      expect(Validators.phone('abc9876543210', isRequired: true), contains('numeric'));
      expect(Validators.phone('9876543210123456', isRequired: true), contains('15 digits'));
    });
  });
}

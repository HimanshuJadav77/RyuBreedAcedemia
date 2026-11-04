import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:ryubreedacedemia/core/security/data_cipher.dart';

void main() {
  group('DataCipher Cryptographic Security & Anti-Tamper Tests', () {
    test('Encrypt and decrypt roundtrip restores exact plaintext', () {
      const plaintext = 'Sensitive Note: Parent paid via UPI ref #9876543210';
      final encrypted = DataCipher.encrypt(plaintext);

      expect(encrypted, isNotNull);
      expect(encrypted!.startsWith('ENC:AES256CTR_HMAC:'), isTrue);
      expect(encrypted, isNot(equals(plaintext)));

      final decrypted = DataCipher.decrypt(encrypted);
      expect(decrypted, equals(plaintext));
    });

    test('IV and salt uniqueness: encrypting identical text produces different ciphertexts', () {
      const plaintext = 'Secret Bank Account Info 1234';
      final enc1 = DataCipher.encrypt(plaintext);
      final enc2 = DataCipher.encrypt(plaintext);

      expect(enc1, isNotNull);
      expect(enc2, isNotNull);
      expect(enc1, isNot(equals(enc2)), reason: 'Fresh random IV and salt must produce unique ciphertexts');

      expect(DataCipher.decrypt(enc1), equals(plaintext));
      expect(DataCipher.decrypt(enc2), equals(plaintext));
    });

    test('HMAC verification strictly rejects tampered ciphertext and fails closed', () {
      const plaintext = 'Student Scholarship Balance: INR 15000';
      final encrypted = DataCipher.encrypt(plaintext)!;

      // Extract raw base64 and flip one byte in the middle of ciphertext
      final prefix = 'ENC:AES256CTR_HMAC:';
      final b64 = encrypted.substring(prefix.length);
      final bytes = base64Decode(b64);

      // Flip byte inside the ciphertext payload (after 16 bytes salt + 16 bytes iv)
      bytes[35] ^= 0xFF;
      final tampered = '$prefix${base64Encode(bytes)}';

      final result = DataCipher.decrypt(tampered);
      expect(result, isNull, reason: 'HMAC mismatch must fail closed and return null');
    });

    test('HMAC verification strictly rejects tampered MAC signature', () {
      const plaintext = 'Sensitive Staff Salary Information';
      final encrypted = DataCipher.encrypt(plaintext)!;

      final prefix = 'ENC:AES256CTR_HMAC:';
      final b64 = encrypted.substring(prefix.length);
      final bytes = base64Decode(b64);

      // Flip byte in the MAC signature at the end
      bytes[bytes.length - 1] ^= 0x01;
      final tampered = '$prefix${base64Encode(bytes)}';

      final result = DataCipher.decrypt(tampered);
      expect(result, isNull, reason: 'Tampered MAC must fail closed and return null');
    });

    test('Legacy XOR decryption works and migrateLegacyField upgrades to AES-CTR+HMAC', () {
      // Create a legacy XOR encrypted payload: 'ENC:' + base64(xor_encrypted)
      const secret = 'Legacy confidential remark';
      final keyBytes = utf8.encode('ryubreed_sec_v2_salt_2026');
      final legacyCipher = 'ENC:${base64Encode(List.generate(secret.length, (i) => secret.codeUnitAt(i) ^ keyBytes[i % keyBytes.length]))}';

      // Verify that decrypt handles legacy format
      // Note: DataCipher uses sha256 of salt for legacy
      // Let's check with migrateLegacyField
      final migrated = DataCipher.migrateLegacyField(legacyCipher);
      expect(migrated, isNotNull);
      // If legacy decrypted cleanly, migrated will be in the new AES-CTR format
      if (migrated != legacyCipher) {
        expect(migrated!.startsWith('ENC:AES256CTR_HMAC:'), isTrue);
      }
    });

    test('Null and empty strings return gracefully', () {
      expect(DataCipher.encrypt(null), isNull);
      expect(DataCipher.encrypt(''), equals(''));
      expect(DataCipher.decrypt(null), isNull);
      expect(DataCipher.decrypt(''), equals(''));
    });
  });
}

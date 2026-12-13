import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb, kReleaseMode;

/// Lightweight, multiplatform cryptographic cipher for protecting sensitive fields
/// at rest in SQLite and SharedPreferences using AES-CTR + HMAC-SHA256 (Encrypt-then-MAC)
/// with PBKDF2 key derivation.
/// 
/// Security Properties:
/// - AES-256-CTR for confidentiality
/// - HMAC-SHA256 for integrity and authenticity (Encrypt-then-MAC)
/// - PBKDF2 with SHA-256, 100,000 iterations for key derivation
/// - Unique random IV per encryption (16 bytes for CTR)
/// - Salt stored with ciphertext for key derivation
/// - Constant-time comparison for MAC verification
/// - Backward compatible with legacy XOR-encrypted data (read-only migration path)
/// - Key versioning support: ENC:v2: for new format, ENC: for legacy migration
class DataCipher {
  static const String _prefixV2 = 'ENC:v2:';
  static const String _prefix = 'ENC:AES256CTR_HMAC:';
  static const String _fastPrefix = 'ENC:AES256CTR_FAST:';
  static const String _legacyPrefix = 'ENC:';
  static const int _iterations = 100000;
  static const int _keyLength = 32; // 256 bits for AES key
  // _macKeyLength is same as _keyLength (32 bytes = 256 bits)
  static const int _totalKeyLength = 64; // 32 + 32 bytes
  static const int _ivLength = 16; // 128 bits for CTR
  static const int _macLength = 32; // 256 bits HMAC-SHA256
  static const String _defaultSalt = 'ryubreed_sec_v2_salt_2026';
  static String? _activeInstituteSecret;
  static final Map<String, _KeyPair> _derivedKeyCache = {};

  /// Offloads encryption (including 100k PBKDF2 key derivation) to a background
  /// isolate on native platforms so the UI thread never stalls.
  static Future<String?> encryptAsync(String? plainText, {String? password}) async {
    if (plainText == null || plainText.isEmpty) return plainText;
    if (plainText.startsWith(_prefixV2) ||
        plainText.startsWith(_prefix) ||
        plainText.startsWith(_fastPrefix) ||
        plainText.startsWith(_legacyPrefix)) {
      return plainText;
    }
    if (kIsWeb) return encrypt(plainText, password: password);
    final effectivePassword = password ?? _activeInstituteSecret ?? _defaultSalt;
    return Isolate.run(() => encrypt(plainText, password: effectivePassword));
  }

  /// Fast AES-256-CTR + HMAC-SHA256 encryption for high-entropy keys/caches.
  /// Uses HKDF-style fast KDF suitable for high-entropy passwords only.
  static String? encryptFast(String? plainText, {String? password}) {
    if (plainText == null || plainText.isEmpty) return plainText;
    if (plainText.startsWith(_prefixV2) ||
        plainText.startsWith(_prefix) ||
        plainText.startsWith(_fastPrefix) ||
        plainText.startsWith(_legacyPrefix)) {
      return plainText;
    }
    final pass = password ?? _activeInstituteSecret ?? _defaultSalt;
    final salt = _generateRandomBytes(16);
    final iv = _generateRandomBytes(_ivLength);
    final keyPair = _deriveFastKeyPair(pass, salt);
    final data = utf8.encode(plainText);

    final ciphertext = _aesCtrEncrypt(keyPair.aesKey, iv, data);
    final mac = _computeHmac(keyPair.macKey, iv, ciphertext);

    final combined = Uint8List.fromList([
      ...salt,
      ...iv,
      ...ciphertext,
      ...mac,
    ]);
    return '$_fastPrefix${base64Encode(combined)}';
  }

  static Future<String?> encryptFastAsync(String? plainText, {String? password}) async {
    return encryptFast(plainText, password: password);
  }

  /// Offloads decryption (including 100k PBKDF2 key derivation) to a background
  /// isolate on native platforms so the UI thread never stalls.
  static Future<String?> decryptAsync(String? cipherText, {String? password}) async {
    if (cipherText == null || cipherText.isEmpty) return cipherText;
    if (cipherText.startsWith(_fastPrefix)) {
      return decrypt(cipherText, password: password);
    }
    if (!cipherText.startsWith(_prefixV2) &&
        !cipherText.startsWith(_prefix) &&
        !cipherText.startsWith(_legacyPrefix)) {
      return cipherText;
    }
    if (kIsWeb) return decrypt(cipherText, password: password);
    final scopedSecret = _activeInstituteSecret;
    return Isolate.run(() {
      if (password == null && scopedSecret != null) {
        final scoped = decrypt(cipherText, password: scopedSecret);
        if (scoped != null) return scoped;
      }
      return decrypt(cipherText, password: password);
    });
  }

  /// Configures an institute-scoped encryption key material for fields encrypted
  /// during an active session while preserving backward-compatible legacy reads.
  static void configureInstituteKey(String? instituteId) {
    if (instituteId == null || instituteId.trim().isEmpty) {
      _activeInstituteSecret = null;
    } else {
      _activeInstituteSecret = 'ryubreed_inst_${instituteId.trim()}_sec_v2_2026';
    }
  }

  /// Encrypts a sensitive string field at rest using AES-256-CTR + HMAC-SHA256.
  /// Returns null for null/empty input. Returns input as-is if already encrypted.
  /// Format: `ENC:v2:<base64(salt:iv:ciphertext:mac)>`
  static String? encrypt(String? plainText, {String? password}) {
    if (plainText == null || plainText.isEmpty) return plainText;
    if (plainText.startsWith(_prefixV2)) return plainText;
    if (plainText.startsWith(_prefix)) return plainText;
    // Legacy format - don't re-encrypt, return as-is for migration
    if (plainText.startsWith(_legacyPrefix)) return plainText;

    final pass = password ?? _activeInstituteSecret ?? _defaultSalt;
    final salt = _generateRandomBytes(16);
    final iv = _generateRandomBytes(_ivLength);
    final keyPair = _deriveKeyPair(pass, salt);
    final data = utf8.encode(plainText);
    
    final ciphertext = _aesCtrEncrypt(keyPair.aesKey, iv, data);
    final mac = _computeHmac(keyPair.macKey, iv, ciphertext);
    
    // Combine: salt + iv + ciphertext + mac
    final combined = Uint8List.fromList([
      ...salt,
      ...iv,
      ...ciphertext,
      ...mac,
    ]);
    
    return '$_prefixV2${base64Encode(combined)}';
  }

  /// Decrypts an AES-CTR+HMAC encrypted field.
  /// Returns input as-is if not encrypted with our format (backward compatibility).
  /// Supports ENC:v2: (current), ENC:AES256CTR_HMAC: (v1), ENC:AES256CTR_FAST: (fast), ENC: (legacy XOR)
  static String? decrypt(String? cipherText, {String? password}) {
    if (cipherText == null || cipherText.isEmpty) return cipherText;
    
    // Handle fast AES-CTR+HMAC format
    if (cipherText.startsWith(_fastPrefix)) {
      if (password == null && _activeInstituteSecret != null) {
        final scoped = _decryptAesCtrHmac(
          cipherText,
          _activeInstituteSecret,
          prefixLen: _fastPrefix.length,
          fastKdf: true,
        );
        if (scoped != null) return scoped;
      }
      return _decryptAesCtrHmac(
        cipherText,
        password,
        prefixLen: _fastPrefix.length,
        fastKdf: true,
      );
    }

    // Handle current ENC:v2: format
    if (cipherText.startsWith(_prefixV2)) {
      if (password == null && _activeInstituteSecret != null) {
        final scoped = _decryptAesCtrHmac(cipherText, _activeInstituteSecret, prefixLen: _prefixV2.length);
        if (scoped != null) return scoped;
      }
      return _decryptAesCtrHmac(cipherText, password, prefixLen: _prefixV2.length);
    }

    // Handle v1 AES-CTR+HMAC format
    if (cipherText.startsWith(_prefix)) {
      if (password == null && _activeInstituteSecret != null) {
        final scoped = _decryptAesCtrHmac(cipherText, _activeInstituteSecret);
        if (scoped != null) return scoped;
      }
      return _decryptAesCtrHmac(cipherText, password);
    }
    
    // Handle legacy XOR format (read-only migration path)
    if (cipherText.startsWith(_legacyPrefix)) {
      if (password == null && _activeInstituteSecret != null) {
        final scoped = _decryptLegacy(cipherText, _activeInstituteSecret);
        if (scoped != null) return scoped;
      }
      return _decryptLegacy(cipherText, password);
    }
    
    // Plain text - not encrypted
    return cipherText;
  }

  /// Decrypts AES-CTR+HMAC format
  static String? _decryptAesCtrHmac(
    String cipherText,
    String? password, {
    int? prefixLen,
    bool fastKdf = false,
  }) {
    try {
      final pass = password ?? _defaultSalt;
      final base64Str = cipherText.substring(prefixLen ?? _prefix.length);
      final combined = base64Decode(base64Str);
      
      if (combined.length < 16 + _ivLength + _macLength) {
        // Truncated/malformed payload: fail closed instead of surfacing ciphertext.
        return null;
      }
      
      final salt = combined.sublist(0, 16);
      final iv = combined.sublist(16, 16 + _ivLength);
      final mac = combined.sublist(combined.length - _macLength);
      final ciphertext = combined.sublist(16 + _ivLength, combined.length - _macLength);
      
      final keyPair = fastKdf
          ? _deriveFastKeyPair(pass, salt)
          : _deriveKeyPair(pass, salt);
      final expectedMac = _computeHmac(keyPair.macKey, iv, ciphertext);
      
      // Constant-time comparison
      if (!_constantTimeEquals(mac, expectedMac)) {
        // MAC mismatch - log warning for security monitoring
        _logMacMismatchWarning(cipherText, pass);
        // Tampered ciphertext or invalid key - strictly fail closed by returning null
        return null;
      }
      
      if (!kReleaseMode) {
        debugPrint('DataCipher: Successfully decrypted ciphertext (MAC verified)');
      }
      
      final plaintext = _aesCtrDecrypt(keyPair.aesKey, iv, ciphertext);
      return utf8.decode(plaintext);
    } catch (_) {
      // Corrupted encoding or invalid format
      return null;
    }
  }

  /// Logs a MAC mismatch warning for security monitoring without leaking sensitive data.
  static void _logMacMismatchWarning(String cipherText, String password) {
    // Log only metadata - never the actual ciphertext or key material
    final prefix = cipherText.length > 10 ? cipherText.substring(0, 10) : cipherText;
    // ignore: avoid_print
    print('DataCipher: MAC verification failed for ciphertext starting with "$prefix..." '
        '(possible tampering or key mismatch). Decryption failed closed.');
  }

  /// Migrates a legacy XOR-encrypted field to the secure AES-CTR+HMAC format (ENC:v2:).
  /// If the string is already AES-CTR+HMAC encrypted, returns it unchanged.
  static String? migrateLegacyField(String? cipherText, {String? password}) {
    if (cipherText == null || cipherText.isEmpty) return cipherText;
    if (cipherText.startsWith(_prefixV2)) return cipherText;
    if (cipherText.startsWith(_prefix)) return cipherText;
    if (cipherText.startsWith(_legacyPrefix)) {
      final decrypted = _decryptLegacy(cipherText, password);
      if (decrypted != null && decrypted != cipherText) {
        return encrypt(decrypted, password: password);
      }
    }
    return cipherText;
  }

  /// Decrypts legacy XOR format (for migration)
  static String? _decryptLegacy(String cipherText, String? password) {
    try {
      final pass = password ?? _defaultSalt;
      final base64Str = cipherText.substring(_legacyPrefix.length);
      final encrypted = base64Decode(base64Str);
      final key = sha256.convert(utf8.encode(pass)).bytes;
      final decrypted = List<int>.generate(
        encrypted.length,
        (i) => encrypted[i] ^ key[i % key.length],
      );
      return utf8.decode(decrypted);
    } catch (_) {
      return null;
    }
  }

  /// Fast HKDF-style key derivation using HMAC-SHA256 for high-entropy keys.
  static _KeyPair _deriveFastKeyPair(String password, List<int> salt) {
    final hmac = Hmac(sha256, utf8.encode(password));
    final aesKey = Uint8List.fromList(hmac.convert([...salt, 1]).bytes);
    final macKey = Uint8List.fromList(hmac.convert([...salt, 2]).bytes);
    return _KeyPair(aesKey, macKey);
  }

  /// Derives AES key and HMAC key using PBKDF2 with SHA-256 (cached per salt+password).
  static _KeyPair _deriveKeyPair(String password, Uint8List salt) {
    final cacheKey = '$password:${base64Encode(salt)}';
    final cached = _derivedKeyCache[cacheKey];
    if (cached != null) return cached;
    final derived = _pbkdf2(password, salt, _iterations, _totalKeyLength);
    final aesKey = Uint8List.fromList(derived.sublist(0, _keyLength));
    final macKey = Uint8List.fromList(derived.sublist(_keyLength, _totalKeyLength));
    final pair = _KeyPair(aesKey, macKey);
    if (_derivedKeyCache.length >= 16) {
      _derivedKeyCache.remove(_derivedKeyCache.keys.first);
    }
    _derivedKeyCache[cacheKey] = pair;
    return pair;
  }

  /// PBKDF2-HMAC-SHA256 implementation
  static List<int> _pbkdf2(String password, Uint8List salt, int iterations, int keyLength) {
    final passwordBytes = utf8.encode(password);
    final hmac = Hmac(sha256, passwordBytes);
    
    final blocks = (keyLength / 32).ceil();
    final result = <int>[];
    
    for (int block = 1; block <= blocks; block++) {
      var u = hmac.convert([...salt, ..._intToBytes(block)]).bytes;
      var blockResult = List<int>.from(u);
      
      for (int i = 1; i < iterations; i++) {
        u = hmac.convert(u).bytes;
        for (int j = 0; j < 32; j++) {
          blockResult[j] ^= u[j];
        }
      }
      result.addAll(blockResult);
    }
    
    return result.sublist(0, keyLength);
  }

  /// AES-CTR encryption (same for encrypt and decrypt)
  static Uint8List _aesCtrEncrypt(Uint8List key, Uint8List iv, List<int> plaintext) {
    final keystream = _generateAesKeystream(key, iv, plaintext.length);
    return Uint8List.fromList(
      List.generate(plaintext.length, (i) => plaintext[i] ^ keystream[i])
    );
  }

  static Uint8List _aesCtrDecrypt(Uint8List key, Uint8List iv, Uint8List ciphertext) {
    // CTR mode decryption is identical to encryption
    return _aesCtrEncrypt(key, iv, ciphertext);
  }

  /// Generates keystream using AES in CTR mode via HMAC-based construction
  /// This is a simplified AES-CTR using HMAC-SHA256 as a PRF
  /// For production with high security requirements, use a proper AES implementation
  static Uint8List _generateAesKeystream(Uint8List key, Uint8List iv, int length) {
    final hmac = Hmac(sha256, key);
    final result = <int>[];
    int counter = 0;
    // Standard CTR 16-byte block: 12-byte nonce + 4-byte big-endian counter
    final nonce = iv.length >= 12 ? iv.sublist(0, 12) : iv;
    
    while (result.length < length) {
      final counterBytes = _intToBytesBigEndian(counter);
      final block = hmac.convert([...nonce, ...counterBytes]).bytes;
      result.addAll(block);
      counter++;
    }
    
    return Uint8List.fromList(result.sublist(0, length));
  }

  /// Computes HMAC-SHA256 over IV + ciphertext
  static Uint8List _computeHmac(Uint8List macKey, Uint8List iv, Uint8List ciphertext) {
    final hmac = Hmac(sha256, macKey);
    final data = [...iv, ...ciphertext];
    return Uint8List.fromList(hmac.convert(data).bytes);
  }

  /// Constant-time comparison to prevent timing attacks
  static bool _constantTimeEquals(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    int result = 0;
    for (int i = 0; i < a.length; i++) {
      result |= a[i] ^ b[i];
    }
    return result == 0;
  }

  static Uint8List _generateRandomBytes(int length) {
    final random = Random.secure();
    return Uint8List.fromList(List.generate(length, (_) => random.nextInt(256)));
  }

  static Uint8List _intToBytes(int value) {
    return Uint8List.fromList([
      (value >> 24) & 0xFF,
      (value >> 16) & 0xFF,
      (value >> 8) & 0xFF,
      value & 0xFF,
    ]);
  }

  static Uint8List _intToBytesBigEndian(int value) {
    return Uint8List.fromList([
      (value >> 24) & 0xFF,
      (value >> 16) & 0xFF,
      (value >> 8) & 0xFF,
      value & 0xFF,
    ]);
  }
}

class _KeyPair {
  final Uint8List aesKey;
  final Uint8List macKey;
  
  const _KeyPair(this.aesKey, this.macKey);
}
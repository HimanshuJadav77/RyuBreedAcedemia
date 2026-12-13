import 'dart:io';
import 'dart:math';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'data_cipher.dart';

/// Platform-appropriate secure key storage used to protect cached license keys
/// and offline entitlement payloads without storing secrets in plain SharedPreferences.
/// - Android: backed by AndroidKeyStore hardware/OS keystore via MethodChannel.
/// - Desktop (Windows/Linux/macOS): encrypted private keystore file in Application Support dir.
/// - Web: encrypted vault stored via SharedPreferences (`window.localStorage`) using DataCipher.
/// 
/// Key derivation is now stable and app-scoped (not hostname-dependent). Migration for
/// existing keys is preserved by trying the legacy hostname-derived key first.
class SecureKeyStorage {
  SecureKeyStorage._internal();
  static final SecureKeyStorage instance = SecureKeyStorage._internal();

  static const MethodChannel _channel = MethodChannel(
    'com.ryubreed.academia/secure_storage',
  );
  static const String _masterKeyName = 'ryubreed_license_vault_key_v1';
  static const String _webPrefix = 'ryu_sec_v1_';

  final Map<String, String> _memoryStore = {};
  bool _useMemoryOnlyForTesting = false;

  @visibleForTesting
  void enableTestingMode([bool enabled = true]) {
    _useMemoryOnlyForTesting = enabled;
    if (!enabled) _memoryStore.clear();
  }

  /// Derives a stable app-scoped key (not hostname-dependent).
  /// Format: `<platform>:ryubreed_app_vault_v2:<fixed_salt>`
  String _deriveStableAppKey() {
    final platform = kIsWeb ? 'web' : Platform.operatingSystem;
    final material = '$platform:ryubreed_app_vault_v2:ryubreed_fixed_salt_2026';
    return sha256.convert(utf8.encode(material)).toString();
  }

  /// Derives the legacy hostname-dependent key for migration purposes.
  String _deriveLegacyHostKey() {
    final hostMaterial = kIsWeb
        ? 'web:ryubreed_browser_vault:ryubreed_ks_v1'
        : '${Platform.operatingSystem}:${Platform.localHostname}:ryubreed_ks_v1';
    return sha256.convert(utf8.encode(hostMaterial)).toString();
  }

  Future<String> getOrCreateVaultMasterKey() async {
    final existing = await readSecret(_masterKeyName);
    if (existing != null && existing.length >= 32) {
      return existing;
    }
    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    final generated = base64UrlEncode(bytes);
    await writeSecret(_masterKeyName, generated);
    return generated;
  }

  Future<String?> readSecret(String key) async {
    if (_useMemoryOnlyForTesting) {
      return _memoryStore[key];
    }

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final val = await _channel.invokeMethod<String>('read', {'key': key});
        if (val != null) return val;
      } on MissingPluginException {
        // Running inside widget/unit test without Android host
      } catch (_) {}
    }

    if (!kIsWeb) {
      try {
        final file = await _resolveDesktopKeyFile();
        if (file != null && await file.exists()) {
          final encrypted = await file.readAsString();
          
          // Try stable app-scoped key first (new format)
          var decrypted = DataCipher.decrypt(
            encrypted,
            password: _deriveStableAppKey(),
          );
          
          // Fallback to legacy hostname-derived key for migration
          if (decrypted == null) {
            decrypted = DataCipher.decrypt(
              encrypted,
              password: _deriveLegacyHostKey(),
            );
            // If legacy key worked, re-encrypt with stable key for future reads
            if (decrypted != null) {
              await _reEncryptDesktopStoreWithStableKey(decrypted);
            }
          }
          
          if (decrypted != null) {
            final map = jsonDecode(decrypted) as Map<String, dynamic>;
            return map[key] as String?;
          }
        }
      } on MissingPluginException {
        // path_provider unavailable in unit test environment
      } catch (_) {}
    }

    if (kIsWeb) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final enc = prefs.getString('$_webPrefix$key');
        if (enc != null && enc.isNotEmpty) {
          // Try stable app-scoped key first
          var dec = DataCipher.decrypt(enc, password: _deriveStableAppKey());
          
          // Fallback to legacy key for migration
          if (dec == null) {
            dec = DataCipher.decrypt(enc, password: _deriveLegacyHostKey());
            if (dec != null) {
              // Re-encrypt with stable key
              await _reEncryptWebKeyWithStableKey(key, dec);
            }
          }
          
          if (dec != null) {
            _memoryStore[key] = dec;
            return dec;
          }
        }
      } catch (_) {}
    }

    return _memoryStore[key];
  }

  Future<void> writeSecret(String key, String value) async {
    _memoryStore[key] = value;
    if (_useMemoryOnlyForTesting) return;

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _channel.invokeMethod('write', {'key': key, 'value': value});
        return;
      } on MissingPluginException {
        // Test environment
      } catch (_) {}
    }

    if (!kIsWeb) {
      try {
        final file = await _resolveDesktopKeyFile();
        if (file != null) {
          Map<String, dynamic> map = {};
          if (await file.exists()) {
            final existing = await file.readAsString();
            // Try stable key first
            var dec = DataCipher.decrypt(
              existing,
              password: _deriveStableAppKey(),
            );
            // Fallback to legacy key
            dec ??= DataCipher.decrypt(
              existing,
              password: _deriveLegacyHostKey(),
            );
            if (dec != null) {
              map = Map<String, dynamic>.from(jsonDecode(dec) as Map);
            }
          }
          map[key] = value;
          final enc = DataCipher.encrypt(
            jsonEncode(map),
            password: _deriveStableAppKey(),
          );
          if (enc != null) {
            await file.parent.create(recursive: true);
            await file.writeAsString(enc, flush: true);
          }
        }
      } on MissingPluginException {
        // Test environment
      } catch (_) {}
    }

    if (kIsWeb) {
      try {
        final enc = DataCipher.encrypt(value, password: _deriveStableAppKey());
        if (enc != null) {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('$_webPrefix$key', enc);
        }
      } catch (_) {}
    }
  }

  Future<void> deleteSecret(String key) async {
    _memoryStore.remove(key);
    if (_useMemoryOnlyForTesting) return;

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _channel.invokeMethod('delete', {'key': key});
      } catch (_) {}
    }

    if (kIsWeb) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove('$_webPrefix$key');
      } catch (_) {}
    }
  }

  Future<File?> _resolveDesktopKeyFile() async {
    final dir = await getApplicationSupportDirectory();
    return File(p.join(dir.path, '.ryubreed_keystore.dat'));
  }

  /// Re-encrypts the entire desktop keystore with the stable app-scoped key
  /// after successfully reading with the legacy hostname key.
  Future<void> _reEncryptDesktopStoreWithStableKey(String decryptedJson) async {
    try {
      final file = await _resolveDesktopKeyFile();
      if (file != null) {
        final enc = DataCipher.encrypt(
          decryptedJson,
          password: _deriveStableAppKey(),
        );
        if (enc != null) {
          await file.parent.create(recursive: true);
          await file.writeAsString(enc, flush: true);
        }
      }
    } catch (_) {}
  }

  /// Re-encrypts a single web key with the stable app-scoped key.
  Future<void> _reEncryptWebKeyWithStableKey(String key, String value) async {
    try {
      final enc = DataCipher.encrypt(value, password: _deriveStableAppKey());
      if (enc != null) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('$_webPrefix$key', enc);
      }
    } catch (_) {}
  }
}
package com.example.ryubreedacedemia

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.nio.charset.StandardCharsets
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterActivity() {
  private val channelName = "com.ryubreed.academia/secure_storage"
  private val keyAlias = "ryubreed_license_keystore_aes_v1"
  private val prefsName = "ryubreed_secure_vault"

  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
      .setMethodCallHandler { call, result ->
        try {
          when (call.method) {
            "read" -> {
              val key = call.argument<String>("key")
              if (key.isNullOrEmpty()) {
                result.error("INVALID_KEY", "Key is required", null)
              } else {
                result.success(readEncrypted(key))
              }
            }
            "write" -> {
              val key = call.argument<String>("key")
              val value = call.argument<String>("value")
              if (key.isNullOrEmpty() || value == null) {
                result.error("INVALID_ARGS", "Key and value are required", null)
              } else {
                writeEncrypted(key, value)
                result.success(true)
              }
            }
            "delete" -> {
              val key = call.argument<String>("key")
              if (key.isNullOrEmpty()) {
                result.error("INVALID_KEY", "Key is required", null)
              } else {
                getSharedPreferences(prefsName, Context.MODE_PRIVATE)
                  .edit()
                  .remove(key)
                  .apply()
                result.success(true)
              }
            }
            else -> result.notImplemented()
          }
        } catch (e: Exception) {
          result.error("SECURE_STORAGE_ERROR", e.message ?: "Unknown keystore error", null)
        }
      }
  }

  private fun getOrCreateSecretKey(): SecretKey {
    val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
    val existing = keyStore.getKey(keyAlias, null) as? SecretKey
    if (existing != null) return existing

    val keyGen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
    val spec = KeyGenParameterSpec.Builder(
      keyAlias,
      KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
    )
      .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
      .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
      .setKeySize(256)
      .build()
    keyGen.init(spec)
    return keyGen.generateKey()
  }

  private fun writeEncrypted(key: String, plainText: String) {
    val cipher = Cipher.getInstance("AES/GCM/NoPadding")
    cipher.init(Cipher.ENCRYPT_MODE, getOrCreateSecretKey())
    val iv = cipher.iv
    val cipherBytes = cipher.doFinal(plainText.toByteArray(StandardCharsets.UTF_8))
    val combined = ByteArray(1 + iv.size + cipherBytes.size)
    combined[0] = iv.size.toByte()
    System.arraycopy(iv, 0, combined, 1, iv.size)
    System.arraycopy(cipherBytes, 0, combined, 1 + iv.size, cipherBytes.size)
    val encoded = Base64.encodeToString(combined, Base64.NO_WRAP)
    getSharedPreferences(prefsName, Context.MODE_PRIVATE)
      .edit()
      .putString(key, encoded)
      .apply()
  }

  private fun readEncrypted(key: String): String? {
    val encoded = getSharedPreferences(prefsName, Context.MODE_PRIVATE).getString(key, null)
      ?: return null
    val combined = Base64.decode(encoded, Base64.NO_WRAP)
    if (combined.isEmpty()) return null
    val ivLen = combined[0].toInt() and 0xFF
    if (combined.size <= 1 + ivLen) return null
    val iv = combined.copyOfRange(1, 1 + ivLen)
    val cipherBytes = combined.copyOfRange(1 + ivLen, combined.size)
    val cipher = Cipher.getInstance("AES/GCM/NoPadding")
    cipher.init(Cipher.DECRYPT_MODE, getOrCreateSecretKey(), GCMParameterSpec(128, iv))
    val plainBytes = cipher.doFinal(cipherBytes)
    return String(plainBytes, StandardCharsets.UTF_8)
  }
}

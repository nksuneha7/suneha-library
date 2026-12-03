package com.sunehalibrary.app

import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.Signature
import java.security.spec.ECGenParameterSpec

/** Non-exportable installation key. No Android ID, signing cert, or software fallback. */
class InstallationProofChannel(messenger: BinaryMessenger) {
    private val alias = "suneha.installation.proof.v1"
    private val flags = Base64.URL_SAFE or Base64.NO_WRAP or Base64.NO_PADDING

    init {
        MethodChannel(messenger, "suneha/installation_proof_v1").setMethodCallHandler { call, result ->
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
                result.error("unsupported-device", "Android Keystore proof unavailable.", null)
            } else try {
                // This API creates no key until explicitly called by the disabled Dart path.
                val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
                when (call.method) {
                    "publicKey" -> {
                        if (!store.containsAlias(alias)) {
                            KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, "AndroidKeyStore").apply {
                                initialize(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_SIGN)
                                    .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
                                    .setDigests(KeyProperties.DIGEST_SHA256).build())
                            }.generateKeyPair()
                        }
                        result.success(Base64.encodeToString(store.getCertificate(alias).publicKey.encoded, flags))
                    }
                    "sign" -> {
                        val encoded = call.arguments as? String
                            ?: throw IllegalArgumentException()
                        require(encoded.length in 1..8192 && encoded.matches(Regex("[A-Za-z0-9_-]+")))
                        val bytes = Base64.decode(encoded, flags)
                        // Only server challenge-domain messages, never arbitrary caller bytes.
                        require(bytes.toString(Charsets.UTF_8).startsWith("[\"suneha-owner-authorization\",1,"))
                        val key = store.getKey(alias, null) as? java.security.PrivateKey
                            ?: throw IllegalStateException()
                        val signature = Signature.getInstance("SHA256withECDSA").apply {
                            initSign(key)
                            update(bytes)
                        }.sign()
                        result.success(Base64.encodeToString(signature, flags))
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                // Never log key material, signatures, account details, or raw exceptions.
                result.error("installation-proof-failed", "Installation proof unavailable.", null)
            }
        }
    }
}

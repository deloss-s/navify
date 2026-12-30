package net.delosss.home.navify

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.GeneralSecurityException
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Passwords, encrypted with a key that never leaves the Android Keystore. */
class Secrets(context: Context) {
    private val values = context.getSharedPreferences("secrets", Context.MODE_PRIVATE)
    private val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    fun read(key: String): String? {
        val (iv, data) = values.getString(key, null)?.split(':')
            ?.map { Base64.decode(it, Base64.NO_WRAP) } ?: return null
        val secret = store.getKey(ALIAS, null) as? SecretKey ?: return null
        val cipher = Cipher.getInstance(CIPHER)
        cipher.init(Cipher.DECRYPT_MODE, secret, GCMParameterSpec(128, iv))
        return String(cipher.doFinal(data))
    }

    fun write(key: String, value: String) {
        val cipher = Cipher.getInstance(CIPHER)
        try {
            cipher.init(Cipher.ENCRYPT_MODE, store.getKey(ALIAS, null) as? SecretKey ?: newKey())
        } catch (_: GeneralSecurityException) {
            // Android may drop a key, for example with the screen lock.
            cipher.init(Cipher.ENCRYPT_MODE, newKey())
        }
        val saved = listOf(cipher.iv, cipher.doFinal(value.toByteArray()))
            .joinToString(":") { Base64.encodeToString(it, Base64.NO_WRAP) }
        check(values.edit().putString(key, saved).commit()) { "Cannot write to the storage" }
    }

    fun delete(key: String) {
        check(values.edit().remove(key).commit()) { "Cannot write to the storage" }
    }

    private fun newKey(): SecretKey =
        KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
            init(
                KeyGenParameterSpec.Builder(
                    ALIAS,
                    KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
                )
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .build(),
            )
            generateKey()
        }

    private companion object {
        const val ALIAS = "navify"
        const val CIPHER = "AES/GCM/NoPadding"
    }
}

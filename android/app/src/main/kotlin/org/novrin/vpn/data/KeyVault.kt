package org.novrin.vpn.data

import java.io.File
import java.security.GeneralSecurityException
import javax.crypto.Cipher
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import org.novrin.vpn.core.SurfsharkKey

/** The AES key that seals the Surfshark key: the Android Keystore one on the phone ([AndroidKeystoreKey]). */
interface KeySource {
    fun get(): SecretKey?
    fun getOrCreate(): SecretKey
    fun delete()
}

/**
 * The imported Surfshark key material, sealed with AES-256-GCM under a [KeySource] key into one
 * app-private file: version byte 1, the 12-byte IV, ciphertext and 16-byte tag. Nothing here logs
 * or shows the key. A file the key cannot open (another phone, a deleted Keystore key, tampering)
 * reads as no key. Calls do file I/O: keep them off the main thread.
 */
class KeyVault(private val file: File, private val keys: KeySource) {
    private companion object {
        const val VERSION: Byte = 1
        const val IV_BYTES = 12
        const val TAG_BITS = 128
        const val TRANSFORMATION = "AES/GCM/NoPadding"
    }

    fun hasKey(): Boolean = load() != null

    fun save(key: SurfsharkKey) {
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, keys.getOrCreate()) // the provider picks a fresh IV
        val iv = cipher.iv
        check(iv.size == IV_BYTES)
        val sealed = cipher.doFinal(key.encode().toByteArray(Charsets.UTF_8))
        writeAtomically(file, byteArrayOf(VERSION) + iv + sealed)
    }

    fun load(): SurfsharkKey? {
        val secret = keys.get() ?: return null
        val bytes = try { file.readBytes() } catch (_: java.io.IOException) { return null }
        if (bytes.size < 1 + IV_BYTES + TAG_BITS / 8 || bytes[0] != VERSION) return null
        return try {
            val cipher = Cipher.getInstance(TRANSFORMATION)
            cipher.init(Cipher.DECRYPT_MODE, secret, GCMParameterSpec(TAG_BITS, bytes, 1, IV_BYTES))
            SurfsharkKey.decode(String(cipher.doFinal(bytes, 1 + IV_BYTES, bytes.size - 1 - IV_BYTES), Charsets.UTF_8))
        } catch (_: GeneralSecurityException) {
            null
        }
    }

    /** "Remove Surfshark key": the file and the Keystore key both go. */
    fun remove() {
        file.delete()
        keys.delete()
    }
}

package org.novrin.vpn.data

import java.io.File
import javax.crypto.Cipher
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** The AES key that seals a [SealedFile]: the Android Keystore one on the phone ([AndroidKeystoreKey]). */
interface KeySource {
    fun get(): SecretKey?
    fun getOrCreate(): SecretKey
    fun delete()
}

/**
 * Secret bytes sealed with AES-256-GCM under a [KeySource] key into one app-private file: the
 * [version] byte, the 12-byte IV, ciphertext and 16-byte tag. Nothing here logs or shows the
 * bytes. A file the key cannot open (another phone, a deleted Keystore key, tampering, another
 * version) reads as nothing. Calls do file I/O: keep them off the main thread.
 */
class SealedFile(private val file: File, private val keys: KeySource, private val version: Byte) {
    private companion object {
        const val IV_BYTES = 12
        const val TAG_BITS = 128
        const val TRANSFORMATION = "AES/GCM/NoPadding"
    }

    /**
     * Seals and writes [plain]; false when that fails (the Keystore cannot make or use its key, the
     * disk is full).
     */
    fun seal(plain: ByteArray): Boolean = try {
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, keys.getOrCreate()) // the provider picks a fresh IV
        val iv = cipher.iv
        check(iv.size == IV_BYTES)
        writeAtomically(file, byteArrayOf(version) + iv + cipher.doFinal(plain))
        true
    } catch (_: Exception) {
        // Keystore and JCE failures are not all GeneralSecurityException (ProviderException, IOException).
        false
    }

    /** The bytes, or null for no file or one that cannot be opened: any failure, the Keystore's included. */
    fun open(): ByteArray? = try {
        read()
    } catch (_: Exception) {
        null
    }

    private fun read(): ByteArray? {
        val secret = keys.get() ?: return null
        val bytes = try { file.readBytes() } catch (_: java.io.IOException) { return null }
        if (bytes.size < 1 + IV_BYTES + TAG_BITS / 8 || bytes[0] != version) return null
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.DECRYPT_MODE, secret, GCMParameterSpec(TAG_BITS, bytes, 1, IV_BYTES))
        return cipher.doFinal(bytes, 1 + IV_BYTES, bytes.size - 1 - IV_BYTES)
    }

    /** The file and the Keystore key both go: the file first, so a Keystore that throws on delete still leaves nothing usable. */
    fun remove() {
        file.delete()
        try {
            keys.delete()
        } catch (_: Exception) {
            // The Keystore entry stays; without the sealed file it decrypts nothing.
        }
    }
}

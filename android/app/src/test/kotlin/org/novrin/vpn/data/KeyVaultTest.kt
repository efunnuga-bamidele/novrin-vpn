package org.novrin.vpn.data

import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.security.KeyStoreException
import java.security.NoSuchAlgorithmException
import java.security.ProviderException
import java.security.UnrecoverableKeyException
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.io.TempDir
import org.novrin.vpn.core.Fixtures
import org.novrin.vpn.core.SurfsharkKey

/** KeyVault with a software AES key standing in for the Android Keystore one. */
class KeyVaultTest {
    @TempDir lateinit var dir: File

    private class SoftKeys : KeySource {
        var key: SecretKey? = null
        override fun get() = key
        override fun getOrCreate() = key ?: KeyGenerator.getInstance("AES").apply { init(256) }.generateKey().also { key = it }
        override fun delete() { key = null }
    }

    private val secret = Fixtures.newKey()
    private val material = SurfsharkKey(secret, listOf("10.14.0.2/16"), listOf("162.252.172.57"))

    @Test
    fun `saves encrypted, reads back, and the file never holds the key`() {
        val keys = SoftKeys()
        val vault = KeyVault(File(dir, "k.bin"), keys)
        assertFalse(vault.hasKey())
        assertTrue(vault.save(material))
        assertTrue(vault.hasKey())
        assertEquals(material, vault.load())
        val bytes = Files.readAllBytes(File(dir, "k.bin").toPath())
        assertFalse(String(bytes, Charsets.ISO_8859_1).contains(secret))
        assertFalse(String(bytes, Charsets.ISO_8859_1).contains("10.14.0.2"))
        assertEquals(listOf("k.bin"), dir.list()!!.toList())
    }

    /** A Keystore that fails the way the Android one can: [get] for load, [getOrCreate] for save. */
    private class FailingKeys(private val failure: Exception) : KeySource {
        override fun get(): SecretKey? = throw failure
        override fun getOrCreate(): SecretKey = throw failure
        override fun delete() = Unit
    }

    /** A key the cipher's init fails on with an unchecked ProviderException, as Android Keystore keys can. */
    private class ProviderFailingKey : SecretKey {
        override fun getAlgorithm() = "AES"
        override fun getFormat() = "RAW"
        override fun getEncoded(): ByteArray = throw ProviderException("keystore")
    }

    /** A file sealed with a working key, so only the failing Keystore stands between it and the key. */
    private fun sealed(): File = File(dir, "k.bin").also { assertTrue(KeyVault(it, SoftKeys()).save(material)) }

    @Test
    fun `load reads no key when the Keystore throws KeyStoreException`() {
        assertNull(KeyVault(sealed(), FailingKeys(KeyStoreException("x"))).load())
    }

    @Test
    fun `load reads no key when the Keystore throws IOException`() {
        assertNull(KeyVault(sealed(), FailingKeys(IOException("x"))).load())
    }

    @Test
    fun `load reads no key when the Keystore throws UnrecoverableKeyException`() {
        assertNull(KeyVault(sealed(), FailingKeys(UnrecoverableKeyException("x"))).load())
    }

    @Test
    fun `load reads no key when the cipher's init throws ProviderException`() {
        val keys = object : KeySource {
            override fun get(): SecretKey = ProviderFailingKey()
            override fun getOrCreate(): SecretKey = ProviderFailingKey()
            override fun delete() = Unit
        }
        val vault = KeyVault(sealed(), keys)
        assertNull(vault.load())
        assertFalse(vault.hasKey())
    }

    @Test
    fun `remove deletes the sealed key even when the Keystore throws`() {
        val f = sealed()
        val keys = object : KeySource {
            override fun get(): SecretKey? = null
            override fun getOrCreate(): SecretKey = throw KeyStoreException("x")
            override fun delete() = throw KeyStoreException("x")
        }
        KeyVault(f, keys).remove()
        assertFalse(f.exists())
    }

    @Test
    fun `save reports failure when the Keystore cannot make its key`() {
        for (e in listOf(ProviderException("x"), KeyStoreException("x"), NoSuchAlgorithmException("x"))) {
            val vault = KeyVault(File(dir, "k.bin"), FailingKeys(e))
            assertFalse(vault.save(material), e.toString())
        }
        assertFalse(File(dir, "k.bin").exists())
    }

    @Test
    fun `save reports failure when the file cannot be written (a full disk)`() {
        val blocked = File(dir, "not-a-dir").apply { writeText("") }
        assertFalse(KeyVault(File(blocked, "k.bin"), SoftKeys()).save(material))
    }

    @Test
    fun `remove deletes the file and the Keystore key`() {
        val keys = SoftKeys()
        val vault = KeyVault(File(dir, "k.bin"), keys)
        vault.save(material)
        vault.remove()
        assertFalse(File(dir, "k.bin").exists())
        assertNull(keys.key)
        assertNull(vault.load())
    }

    @Test
    fun `a file the Keystore key cannot open (restored elsewhere, tampered) reads as no key`() {
        val keys = SoftKeys()
        val vault = KeyVault(File(dir, "k.bin"), keys)
        vault.save(material)
        keys.key = null
        assertNull(vault.load())
        keys.getOrCreate()
        assertNull(vault.load())
        vault.save(material)
        val f = File(dir, "k.bin")
        val b = f.readBytes(); b[b.size - 1] = (b[b.size - 1].toInt() xor 1).toByte(); f.writeBytes(b)
        assertNull(vault.load())
        f.writeBytes(byteArrayOf(1, 2))
        assertNull(vault.load())
    }
}

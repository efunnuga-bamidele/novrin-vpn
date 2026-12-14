package org.novrin.vpn.data

import java.io.File
import java.nio.file.Files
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
        vault.save(material)
        assertTrue(vault.hasKey())
        assertEquals(material, vault.load())
        val bytes = Files.readAllBytes(File(dir, "k.bin").toPath())
        assertFalse(String(bytes, Charsets.ISO_8859_1).contains(secret))
        assertFalse(String(bytes, Charsets.ISO_8859_1).contains("10.14.0.2"))
        assertEquals(listOf("k.bin"), dir.list()!!.toList())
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

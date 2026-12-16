package org.novrin.vpn.data

import java.io.File
import java.security.KeyStoreException
import javax.crypto.SecretKey
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.io.TempDir
import org.novrin.vpn.core.ConfResult
import org.novrin.vpn.core.Fixtures
import org.novrin.vpn.core.Profile
import org.novrin.vpn.core.WgConf

/** ProfileVault with a software AES key standing in for the Android Keystore one. */
class ProfileVaultTest {
    @TempDir lateinit var dir: File

    private val file get() = File(dir, ProfileVault.FILE)

    private fun profile(name: String, key: String = Fixtures.newKey(), extraPeer: String = ""): Profile =
        (WgConf.parse(name, Fixtures.conf(key = key, peer = "PublicKey = ${Fixtures.newKey()}\nAllowedIPs = 0.0.0.0/0\nEndpoint = home.example.net:51820\n$extraPeer")) as ConfResult.Imported).profile

    @Test
    fun `no file lists no profiles`() {
        assertEquals(emptyList<Profile>(), ProfileVault(file, SoftKeys()).list())
    }

    @Test
    fun `adds profiles in order, reads them back whole, and the file holds no key or address`() {
        val keys = SoftKeys()
        val secret = Fixtures.newKey()
        val home = profile("Home", key = secret, extraPeer = "PresharedKey = ${Fixtures.newKey()}\nPersistentKeepalive = 25")
        val office = profile("office-1")
        val vault = ProfileVault(file, keys)
        assertEquals(AddResult.ADDED, vault.add(home))
        assertEquals(AddResult.ADDED, vault.add(office))
        assertEquals(listOf(home, office), ProfileVault(file, keys).list())
        val raw = String(file.readBytes(), Charsets.ISO_8859_1)
        assertFalse(raw.contains(secret))
        assertFalse(raw.contains(home.presharedKey!!))
        assertFalse(raw.contains("10.8.0.2"))
        assertEquals(ProfileVault.VERSION, file.readBytes()[0])
        assertEquals(listOf(ProfileVault.FILE), dir.list()!!.toList())
    }

    @Test
    fun `a second profile of the same name is refused and the first stays`() {
        val keys = SoftKeys()
        val vault = ProfileVault(file, keys)
        val first = profile("Home")
        vault.add(first)
        assertEquals(AddResult.DUPLICATE, vault.add(profile("Home")))
        assertEquals(listOf(first), vault.list())
    }

    @Test
    fun `remove takes out only that profile, and a name not there is already gone`() {
        val keys = SoftKeys()
        val vault = ProfileVault(file, keys)
        val a = profile("a"); val b = profile("b"); val c = profile("c")
        listOf(a, b, c).forEach { vault.add(it) }
        assertTrue(vault.remove("b"))
        assertEquals(listOf(a, c), vault.list())
        assertTrue(vault.remove("nope"))
        assertEquals(listOf(a, c), vault.list())
    }

    @Test
    fun `removing the last profile removes the file and the Keystore key`() {
        val keys = SoftKeys()
        val vault = ProfileVault(file, keys)
        vault.add(profile("Home"))
        assertTrue(vault.remove("Home"))
        assertFalse(file.exists())
        assertNull(keys.key)
        assertEquals(emptyList<Profile>(), vault.list())
    }

    @Test
    fun `add reports failure when the Keystore cannot make its key`() {
        val keys = object : KeySource {
            override fun get(): SecretKey? = null
            override fun getOrCreate(): SecretKey = throw KeyStoreException("x")
            override fun delete() = Unit
        }
        assertEquals(AddResult.FAILED, ProfileVault(file, keys).add(profile("Home")))
        assertFalse(file.exists())
    }

    @Test
    fun `a file the key cannot open lists no profiles`() {
        val keys = SoftKeys()
        ProfileVault(file, keys).add(profile("Home"))
        keys.key = null
        keys.getOrCreate()
        assertEquals(emptyList<Profile>(), ProfileVault(file, keys).list())
    }

    @Test
    fun `encode and decode round-trip, skipping a block that no longer reads as a profile`() {
        val a = profile("a"); val b = profile("b")
        val text = ProfileVault.encode(listOf(a, b))
        assertEquals(listOf(a, b), ProfileVault.decode(text))
        assertEquals(listOf(b), ProfileVault.decode("### profile a\n[Interface]\nPrivateKey = broken\n" + ProfileVault.encode(listOf(b))))
    }
}

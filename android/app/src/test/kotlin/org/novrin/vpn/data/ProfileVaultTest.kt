package org.novrin.vpn.data

import java.io.File
import java.security.KeyStoreException
import javax.crypto.SecretKey
import org.junit.jupiter.api.Assertions.assertArrayEquals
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
    fun `the same profile again is a duplicate and the first stays`() {
        val vault = ProfileVault(file, SoftKeys())
        val first = profile("Home")
        vault.add(first)
        assertEquals(AddResult.DUPLICATE, vault.add(first))
        assertEquals(listOf(first), vault.list())
    }

    @Test
    fun `a different profile under a taken name is stored under the first free NAME-n`() {
        val vault = ProfileVault(file, SoftKeys())
        val first = profile("home")
        val second = profile("home")
        val third = profile("home")
        assertEquals(AddResult.ADDED, vault.add(first))
        assertEquals(AddResult.AddedAs("home-2"), vault.add(second))
        assertEquals(AddResult.AddedAs("home-3"), vault.add(third))
        assertEquals(listOf(first, second.copy(name = "home-2"), third.copy(name = "home-3")), vault.list())
    }

    @Test
    fun `the same profile as an earlier NAME-2 copy is a duplicate, not NAME-3`() {
        val vault = ProfileVault(file, SoftKeys())
        val first = profile("home")
        val second = profile("home")
        vault.add(first)
        assertEquals(AddResult.AddedAs("home-2"), vault.add(second))
        assertEquals(AddResult.DUPLICATE, vault.add(second))
        assertEquals(listOf(first, second.copy(name = "home-2")), vault.list())
    }

    @Test
    fun `a free name skips a taken one and a long name is cut to stay within 48 characters`() {
        val vault = ProfileVault(file, SoftKeys())
        val long = "a".repeat(48)
        vault.add(profile("x-2"))
        vault.add(profile("x"))
        assertEquals(AddResult.AddedAs("x-3"), vault.add(profile("x")))
        vault.add(profile(long))
        assertEquals(AddResult.AddedAs("a".repeat(46) + "-2"), vault.add(profile(long)))
        assertEquals(AddResult.AddedAs("a".repeat(46) + "-3"), vault.add(profile(long)))
        assertTrue(vault.list()!!.all { WgConf.validName(it.name) })
    }

    @Test
    fun `remove takes out only that profile, and a name not there is already gone`() {
        val keys = SoftKeys()
        val vault = ProfileVault(file, keys)
        val a = profile("a"); val b = profile("b"); val c = profile("c")
        listOf(a, b, c).forEach { vault.add(it) }
        assertEquals(RemoveResult.REMOVED, vault.remove("b"))
        assertEquals(listOf(a, c), vault.list())
        assertEquals(RemoveResult.REMOVED, vault.remove("nope"))
        assertEquals(listOf(a, c), vault.list())
    }

    @Test
    fun `removing the last profile removes the file and the Keystore key`() {
        val keys = SoftKeys()
        val vault = ProfileVault(file, keys)
        vault.add(profile("Home"))
        assertEquals(RemoveResult.REMOVED, vault.remove("Home"))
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
    fun `a file whose Keystore key is gone can never open, so it counts as no profiles`() {
        val keys = SoftKeys()
        ProfileVault(file, keys).add(profile("Home"))
        keys.key = null
        assertEquals(emptyList<Profile>(), ProfileVault(file, keys).list())
        val office = profile("office")
        assertEquals(AddResult.ADDED, ProfileVault(file, keys).add(office))
        assertEquals(listOf(office), ProfileVault(file, keys).list())
    }

    /** A working software key that throws while [failing], as the Keystore can for a moment. */
    private class FlakyKeys : KeySource {
        val soft = SoftKeys()
        var failing = false
        override fun get(): SecretKey? = if (failing) throw KeyStoreException("busy") else soft.get()
        override fun getOrCreate(): SecretKey = if (failing) throw KeyStoreException("busy") else soft.getOrCreate()
        override fun delete() = if (failing) throw KeyStoreException("busy") else soft.delete()
    }

    @Test
    fun `while the Keystore fails, the stored profiles are unreadable, not gone, and nothing seals over them`() {
        val keys = FlakyKeys()
        val a = profile("a")
        ProfileVault(file, keys).add(a)
        keys.failing = true
        val vault = ProfileVault(file, keys)
        assertNull(vault.list())
        assertEquals(AddResult.UNREADABLE, vault.add(profile("b")))
        assertEquals(RemoveResult.UNREADABLE, vault.remove("a"))
        assertTrue(file.exists())
        keys.failing = false
        assertEquals(listOf(a), vault.list())
    }

    @Test
    fun `a tampered file is unreadable and left as it is`() {
        val keys = SoftKeys()
        ProfileVault(file, keys).add(profile("a"))
        val b = file.readBytes(); b[b.size - 1] = (b[b.size - 1].toInt() xor 1).toByte(); file.writeBytes(b)
        val vault = ProfileVault(file, keys)
        assertNull(vault.list())
        assertEquals(AddResult.UNREADABLE, vault.add(profile("c")))
        assertArrayEquals(b, file.readBytes())
    }

    @Test
    fun `adds from many threads at once all land`() {
        val keys = SoftKeys()
        val names = (1..16).map { "p$it" }
        val profiles = names.map { profile(it) }
        val start = java.util.concurrent.CountDownLatch(1)
        val threads = profiles.map { p -> Thread { start.await(); ProfileVault(file, keys).add(p) }.apply { start() } }
        start.countDown()
        threads.forEach { it.join() }
        assertEquals(names.toSet(), ProfileVault(file, keys).list()!!.map { it.name }.toSet())
    }

    @Test
    fun `encode and decode round-trip, skipping a block that no longer reads as a profile`() {
        val a = profile("a"); val b = profile("b")
        val text = ProfileVault.encode(listOf(a, b))
        assertEquals(listOf(a, b), ProfileVault.decode(text))
        assertEquals(listOf(b), ProfileVault.decode("### profile a\n[Interface]\nPrivateKey = broken\n" + ProfileVault.encode(listOf(b))))
    }
}

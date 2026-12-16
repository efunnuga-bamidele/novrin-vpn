package org.novrin.vpn.data

import java.io.File
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.io.TempDir
import org.novrin.vpn.core.LastProfileState

class MigrationTest {
    @TempDir lateinit var root: File

    private val noBackup get() = File(root, "no_backup").apply { mkdirs() }
    private val cache get() = File(root, "cache").apply { mkdirs() }
    private var keyDeletes = 0

    private fun migration() = Migration(noBackup, cache) { keyDeletes++ }

    private fun oldInstall(lastLocation: String = "reconnect_last=off\nlast_location=Germany – Berlin\n") {
        File(noBackup, Migration.OLD_KEY_FILE).writeBytes(byteArrayOf(1, 2, 3))
        File(cache, Migration.OLD_SERVERS).writeText("[]")
        File(noBackup, Migration.OLD_LAST_LOCATION).writeText(lastLocation)
    }

    private fun lastProfile() = LastProfileStore(File(noBackup, LastProfileStore.FILE)).load()

    @Test
    fun `deletes the Surfshark key, its Keystore key and the server list`() {
        oldInstall()
        migration().run()
        assertFalse(File(noBackup, Migration.OLD_KEY_FILE).exists())
        assertFalse(File(cache, Migration.OLD_SERVERS).exists())
        assertEquals(1, keyDeletes)
    }

    @Test
    fun `keeps only reconnect_last from the old last location and deletes that file`() {
        oldInstall()
        migration().run()
        assertEquals(LastProfileState(reconnectLast = false, profile = null), lastProfile())
        assertFalse(File(noBackup, Migration.OLD_LAST_LOCATION).exists())
        assertFalse(File(noBackup, LastProfileStore.FILE).readText().contains("Berlin"))
    }

    @Test
    fun `runs once, a second run touches nothing`() {
        oldInstall()
        migration().run()
        oldInstall(lastLocation = "reconnect_last=on\n")
        migration().run()
        assertEquals(1, keyDeletes)
        assertTrue(File(noBackup, Migration.OLD_KEY_FILE).exists())
        assertTrue(File(noBackup, Migration.OLD_LAST_LOCATION).exists())
        assertEquals(LastProfileState(reconnectLast = false), lastProfile())
    }

    @Test
    fun `a fresh install gets the marker and nothing else`() {
        migration().run()
        assertEquals(listOf(Migration.MARKER), noBackup.list()!!.toList())
        assertEquals(1, keyDeletes)
    }

    @Test
    fun `a Keystore that throws on delete does not stop the rest`() {
        oldInstall()
        Migration(noBackup, cache) { throw java.security.KeyStoreException("x") }.run()
        assertFalse(File(noBackup, Migration.OLD_KEY_FILE).exists())
        assertEquals(LastProfileState(reconnectLast = false), lastProfile())
        assertTrue(File(noBackup, Migration.MARKER).exists())
    }

    @Test
    fun `an existing last-profile file is kept over the old one`() {
        LastProfileStore(File(noBackup, LastProfileStore.FILE)).save(LastProfileState(reconnectLast = true, profile = "Home"))
        oldInstall()
        migration().run()
        assertEquals(LastProfileState(reconnectLast = true, profile = "Home"), lastProfile())
        assertFalse(File(noBackup, Migration.OLD_LAST_LOCATION).exists())
    }
}

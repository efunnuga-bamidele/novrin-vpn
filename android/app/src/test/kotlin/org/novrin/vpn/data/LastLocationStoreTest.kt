package org.novrin.vpn.data

import java.io.File
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.io.TempDir
import org.novrin.vpn.core.LastLocationState

class LastLocationStoreTest {
    @TempDir lateinit var dir: File

    @Test
    fun `no file reads as the default, and a saved state reads back`() {
        val store = LastLocationStore(File(dir, "vpn.conf"))
        assertEquals(LastLocationState(), store.load())
        val s = LastLocationState(reconnectLast = false, location = "Germany – Berlin")
        store.save(s)
        assertEquals(s, LastLocationStore(File(dir, "vpn.conf")).load())
        assertEquals(listOf("vpn.conf"), dir.list()!!.toList())
    }
}

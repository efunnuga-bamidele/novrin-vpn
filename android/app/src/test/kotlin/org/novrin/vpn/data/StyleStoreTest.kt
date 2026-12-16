package org.novrin.vpn.data

import java.io.File
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.io.TempDir
import org.novrin.vpn.ui.look.NovrinStyle

class StyleStoreTest {
    @TempDir lateinit var dir: File

    @Test
    fun `each style survives a save and a load`() {
        val store = StyleStore(File(dir, StyleStore.FILE))
        for (style in NovrinStyle.entries) {
            store.save(style)
            assertEquals(style, StyleStore(File(dir, StyleStore.FILE)).load())
        }
    }

    @Test
    fun `no file, or a file with something else in it, is the default style`() {
        assertEquals(NovrinStyle.Novrin, StyleStore(File(dir, StyleStore.FILE)).load())
        File(dir, StyleStore.FILE).writeText("Mauve")
        assertEquals(NovrinStyle.Novrin, StyleStore(File(dir, StyleStore.FILE)).load())
    }
}

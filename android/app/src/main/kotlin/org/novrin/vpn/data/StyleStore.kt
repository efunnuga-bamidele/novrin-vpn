package org.novrin.vpn.data

import java.io.File
import java.io.IOException
import org.novrin.vpn.ui.look.NovrinStyle

/** The chosen colour style in one small app-private file. File I/O: call off the main thread. */
class StyleStore(private val file: File) {
    companion object {
        const val FILE = "colour-style.conf"
    }

    fun load(): NovrinStyle = try { NovrinStyle.parse(file.readText(Charsets.UTF_8)) } catch (_: IOException) { NovrinStyle.Novrin }

    fun save(style: NovrinStyle) = writeAtomically(file, "${style.name}\n".toByteArray(Charsets.UTF_8))
}

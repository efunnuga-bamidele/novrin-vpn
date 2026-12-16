package org.novrin.vpn.data

import java.io.File
import java.io.IOException
import org.novrin.vpn.core.LastProfileState

/** [LastProfileState] in one app-private file. File I/O: call off the main thread. */
class LastProfileStore(private val file: File) {
    companion object {
        const val FILE = "last-profile.conf"
    }

    fun load(): LastProfileState =
        try { LastProfileState.decode(file.readText(Charsets.UTF_8)) } catch (_: IOException) { LastProfileState() }

    fun save(state: LastProfileState) = writeAtomically(file, state.encode().toByteArray(Charsets.UTF_8))
}

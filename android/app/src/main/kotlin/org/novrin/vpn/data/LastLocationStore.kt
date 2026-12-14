package org.novrin.vpn.data

import java.io.File
import java.io.IOException
import org.novrin.vpn.core.LastLocationState

/** [LastLocationState] in one app-private file. File I/O: call off the main thread. */
class LastLocationStore(private val file: File) {
    fun load(): LastLocationState =
        try { LastLocationState.decode(file.readText(Charsets.UTF_8)) } catch (_: IOException) { LastLocationState() }

    fun save(state: LastLocationState) = writeAtomically(file, state.encode().toByteArray(Charsets.UTF_8))
}

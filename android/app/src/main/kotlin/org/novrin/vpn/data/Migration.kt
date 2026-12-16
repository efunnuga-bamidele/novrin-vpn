package org.novrin.vpn.data

import java.io.File
import java.io.IOException
import org.novrin.vpn.core.LastProfileState

/**
 * From 1.x (Surfshark) to 2.0 (the user's own profiles), once: the sealed Surfshark key, its
 * Keystore key ([deleteOldKey]) and the cached server list go; last-location.conf becomes
 * last-profile.conf with only reconnect_last kept. A marker file in [noBackup] records that it
 * ran. Every step can run again, so the marker comes last: a crash or a failed write (a full
 * disk) midway leaves it unwritten and the next run does it all again. A Keystore that throws on
 * deleting the old key leaves it unwritten too, for [MAX_KEY_ATTEMPTS] runs (counted in
 * [ATTEMPTS]); after that the marker is written anyway: the old key decrypts nothing once its
 * sealed file is gone. File I/O and Keystore work: call off the main thread.
 */
class Migration(private val noBackup: File, private val cache: File, private val deleteOldKey: () -> Unit) {
    companion object {
        const val MARKER = "migrated-2.0"
        const val ATTEMPTS = "migrated-2.0.attempts"
        const val MAX_KEY_ATTEMPTS = 5
        const val OLD_KEY_FILE = "surfshark-key.bin"
        const val OLD_KEY_ALIAS = "surfshark-key"
        const val OLD_SERVERS = "surfshark-servers.json"
        const val OLD_LAST_LOCATION = "last-location.conf"
    }

    fun run() {
        val marker = File(noBackup, MARKER)
        if (marker.exists()) return
        File(noBackup, OLD_KEY_FILE).delete()
        val keyGone = try {
            deleteOldKey()
            true
        } catch (_: Exception) {
            false
        }
        File(cache, OLD_SERVERS).delete()
        try {
            val old = File(noBackup, OLD_LAST_LOCATION)
            if (old.exists()) {
                val text = old.readText(Charsets.UTF_8)
                val last = File(noBackup, LastProfileStore.FILE)
                if (!last.exists()) LastProfileStore(last).save(LastProfileState.fromOldLastLocation(text))
                old.delete()
            }
            val attempts = File(noBackup, ATTEMPTS)
            if (!keyGone) {
                val tries = (attempts.takeIf { it.exists() }?.readText()?.trim()?.toIntOrNull() ?: 0) + 1
                if (tries < MAX_KEY_ATTEMPTS) return writeAtomically(attempts, tries.toString().toByteArray())
            }
            writeAtomically(marker, ByteArray(0))
            attempts.delete()
        } catch (_: IOException) {
            // No marker: the next run tries again.
        }
    }
}

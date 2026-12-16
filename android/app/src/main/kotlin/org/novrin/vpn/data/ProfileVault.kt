package org.novrin.vpn.data

import java.io.File
import org.novrin.vpn.core.ConfResult
import org.novrin.vpn.core.Profile
import org.novrin.vpn.core.WgConf

enum class AddResult { ADDED, DUPLICATE, FAILED }

/**
 * The imported server profiles, all of them in one [SealedFile] (version 2): each one a
 * "### profile NAME" line, then its wg-quick text ([Profile.encode]). The file holds the private
 * keys: nothing here logs or shows it. A file that cannot be opened reads as no profiles. Calls do
 * file I/O and Keystore work: keep them off the main thread.
 */
class ProfileVault(private val sealed: SealedFile) {
    constructor(file: File, keys: KeySource) : this(SealedFile(file, keys, VERSION))

    companion object {
        const val FILE = "profiles.bin"
        const val KEY_ALIAS = "profiles-key"
        const val VERSION: Byte = 2
        private const val MARK = "### profile "

        fun encode(profiles: List<Profile>): String = profiles.joinToString("") { "$MARK${it.name}\n${it.encode()}" }

        /** Every block that still reads as a profile; any other is left out. */
        fun decode(text: String): List<Profile> {
            val blocks = mutableListOf<Pair<String, StringBuilder>>()
            for (line in text.lines()) {
                if (line.startsWith(MARK)) blocks += line.removePrefix(MARK) to StringBuilder()
                else blocks.lastOrNull()?.second?.append(line)?.append('\n')
            }
            return blocks.mapNotNull { (name, conf) -> (WgConf.parse(name, conf.toString()) as? ConfResult.Imported)?.profile }
        }
    }

    fun list(): List<Profile> = sealed.open()?.let { decode(String(it, Charsets.UTF_8)) }.orEmpty()

    /** Adds [profile] after the others; a profile of the same name is refused, not replaced. */
    fun add(profile: Profile): AddResult {
        val profiles = list()
        if (profiles.any { it.name == profile.name }) return AddResult.DUPLICATE
        return if (write(profiles + profile)) AddResult.ADDED else AddResult.FAILED
    }

    /**
     * Removes the profile named [name]; true when it is no longer stored. The last one going
     * removes the file and its Keystore key too.
     */
    fun remove(name: String): Boolean {
        val profiles = list()
        val left = profiles.filterNot { it.name == name }
        if (left.size == profiles.size) return true
        if (left.isEmpty()) { sealed.remove(); return true }
        return write(left)
    }

    private fun write(profiles: List<Profile>) = sealed.seal(encode(profiles).toByteArray(Charsets.UTF_8))
}

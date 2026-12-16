package org.novrin.vpn.data

import java.io.File
import org.novrin.vpn.core.ConfResult
import org.novrin.vpn.core.Profile
import org.novrin.vpn.core.WgConf

sealed interface AddResult {
    data object ADDED : AddResult
    /** Stored, but under [name]: the one it came with was taken by a different profile. */
    data class AddedAs(val name: String) : AddResult
    /** The same profile is already stored. */
    data object DUPLICATE : AddResult
    data object FAILED : AddResult
    data object UNREADABLE : AddResult
}

/** REMOVED also when it was not there; UNREADABLE when the stored profiles cannot be opened now. */
enum class RemoveResult { REMOVED, FAILED, UNREADABLE }

/**
 * The imported server profiles, all of them in one [SealedFile] (version 2): each one a
 * "### profile NAME" line, then its wg-quick text ([Profile.encode]). The file holds the private
 * keys: nothing here logs or shows it. A file that is there but cannot be opened now (the
 * Keystore failing) is never taken for no profiles: [list] answers null and [add] and [remove]
 * refuse, so nothing seals over the profiles in it. Every read-modify-write in the process takes
 * one lock, the service's included. Calls do file I/O and Keystore work: keep them off the main
 * thread.
 */
class ProfileVault(private val sealed: SealedFile) {
    constructor(file: File, keys: KeySource) : this(SealedFile(file, keys, VERSION))

    companion object {
        const val FILE = "profiles.bin"
        const val KEY_ALIAS = "profiles-key"
        const val VERSION: Byte = 2
        private const val MARK = "### profile "
        /** One for the process: every vault is the same file. */
        private val lock = Any()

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

    /** The stored profiles, in import order; null when the file is there but cannot be opened now. */
    fun list(): List<Profile>? = synchronized(lock) { read() }

    /**
     * Adds [profile] after the others. The same profile again, under any name, is DUPLICATE; a different one under
     * a taken name is stored under the first free "NAME-2", "NAME-3", ... (NAME cut to keep the
     * name within [WgConf.MAX_NAME]) and answers [AddResult.AddedAs]. Nothing is replaced.
     */
    fun add(profile: Profile): AddResult = synchronized(lock) {
        val profiles = read() ?: return AddResult.UNREADABLE
        // The same server and keys under any name (e.g. an earlier "home-2") is already here.
        if (profiles.any { it.copy(name = profile.name) == profile }) return AddResult.DUPLICATE
        val taken = profiles.map { it.name }.toSet()
        if (profile.name !in taken) return if (write(profiles + profile)) AddResult.ADDED else AddResult.FAILED
        val free = freeName(profile.name, taken)
        if (write(profiles + profile.copy(name = free))) AddResult.AddedAs(free) else AddResult.FAILED
    }

    private fun freeName(name: String, taken: Set<String>): String =
        generateSequence(2) { it + 1 }.map { n -> "-$n".let { name.take(WgConf.MAX_NAME - it.length) + it } }.first { it !in taken }

    /**
     * Removes the profile named [name]; REMOVED when it is no longer stored. The last one going
     * removes the file and its Keystore key too.
     */
    fun remove(name: String): RemoveResult = synchronized(lock) {
        val profiles = read() ?: return RemoveResult.UNREADABLE
        val left = profiles.filterNot { it.name == name }
        when {
            left.size == profiles.size -> RemoveResult.REMOVED
            left.isEmpty() -> { sealed.remove(); RemoveResult.REMOVED }
            write(left) -> RemoveResult.REMOVED
            else -> RemoveResult.FAILED
        }
    }

    private fun read(): List<Profile>? = when (val opened = sealed.read()) {
        SealedFile.Opened.Missing -> emptyList()
        SealedFile.Opened.Unreadable -> null
        is SealedFile.Opened.Bytes -> decode(String(opened.bytes, Charsets.UTF_8))
    }

    private fun write(profiles: List<Profile>) = sealed.seal(encode(profiles).toByteArray(Charsets.UTF_8))
}

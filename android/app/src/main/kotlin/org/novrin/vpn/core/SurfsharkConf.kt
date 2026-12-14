package org.novrin.vpn.core

/**
 * The account's key material from one Surfshark WireGuard file: every Surfshark location shares
 * it, only the server's key and endpoint differ (they come from the server list). [toString]
 * never shows the private key; nothing here logs.
 */
data class SurfsharkKey(val privateKey: String, val addresses: List<String>, val dns: List<String>) {
    override fun toString() = "SurfsharkKey(privateKey=[hidden], addresses=$addresses, dns=$dns)"

    /** The stored form, as the desktop's surfshark-key.conf. */
    fun encode(): String = buildString {
        append("[Interface]\nPrivateKey = ").append(privateKey).append('\n')
        append("Address = ").append(addresses.joinToString(", ")).append('\n')
        if (dns.isNotEmpty()) append("DNS = ").append(dns.joinToString(", ")).append('\n')
    }

    companion object {
        /** Reads [encode]'s form back; null when it does not hold a valid key. */
        fun decode(text: String): SurfsharkKey? = (SurfsharkConf.interfaceOf(SurfsharkConf.lines(text)) as? ConfResult.Imported)?.key
    }
}

enum class ConfProblem { TOO_LARGE, NOT_WIREGUARD, ENDPOINT_NO_PORT, ENDPOINT_NOT_ADDRESS, BAD_PRIVATE_KEY, NO_ADDRESS, BAD_ADDRESS, BAD_DNS }

sealed interface ConfResult {
    data class Imported(val key: SurfsharkKey) : ConfResult
    data class Rejected(val problem: ConfProblem) : ConfResult
}

/**
 * Reads a Surfshark .conf the way linux/bin/novrin-vpn does (wg_endpoint, surfshark_import,
 * ss_save_key): CR stripped, lines trimmed of spaces and tabs, "#" and ";" lines skipped, a line
 * starting "[" names the section (lower-cased), names before "=" are case-insensitive and the
 * first non-empty value of each wins. A WireGuard file has a non-empty [Interface] PrivateKey and
 * a [Peer] Endpoint; the first Endpoint needs a 1-5 digit port and an IPv4, [IPv6] or host name.
 * Address is required. At most [MAX_BYTES] (UTF-8).
 * Stricter than the desktop (which leaves these to NetworkManager): the key must be 32 bytes of
 * canonical base64 and every Address / DNS entry an IP literal (Address with an optional prefix).
 * The endpoint is not looked up: the peer is replaced per location.
 */
object SurfsharkConf {
    const val MAX_BYTES = 65536

    private val KEY = Regex("[A-Za-z0-9+/]{42}[AEIMQUYcgkosw048]=")
    private val PORT = Regex("[0-9]{1,5}")
    private val V4ENDPOINT = Regex("""[0-9]{1,3}(\.[0-9]{1,3}){3}""")
    private val V6ENDPOINT = Regex("""\[[0-9A-Fa-f:]+]""")
    private val HOSTNAME = Regex("""[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?""")

    fun parse(text: String): ConfResult {
        if (text.toByteArray(Charsets.UTF_8).size > MAX_BYTES) return ConfResult.Rejected(ConfProblem.TOO_LARGE)
        val entries = lines(text)
        val hasKey = entries.any { it.section == "[interface]" && it.name == "privatekey" }
        val endpoint = entries.firstOrNull { it.section == "[peer]" && it.name == "endpoint" }?.value
        if (!hasKey || endpoint == null) return ConfResult.Rejected(ConfProblem.NOT_WIREGUARD)
        val host = endpoint.substringBeforeLast(':')
        if (host == endpoint || !PORT.matches(endpoint.substringAfterLast(':'))) return ConfResult.Rejected(ConfProblem.ENDPOINT_NO_PORT)
        if (!(V4ENDPOINT.matches(host) || V6ENDPOINT.matches(host) || HOSTNAME.matches(host))) {
            return ConfResult.Rejected(ConfProblem.ENDPOINT_NOT_ADDRESS)
        }
        return interfaceOf(entries)
    }

    internal class Entry(val section: String, val name: String, val value: String)

    internal fun lines(text: String): List<Entry> {
        val out = ArrayList<Entry>()
        var section = ""
        for (raw in text.split('\n')) {
            val line = raw.removeSuffix("\r").trim { it == ' ' || it == '\t' }
            when {
                line.startsWith("[") -> section = line.lowercase()
                line.isEmpty() || line.startsWith("#") || line.startsWith(";") || '=' !in line -> {}
                else -> {
                    val value = line.substringAfter('=').trimStart { it == ' ' || it == '\t' }
                    if (value.isNotEmpty()) out.add(Entry(section, line.substringBefore('=').trimEnd { it == ' ' || it == '\t' }.lowercase(), value))
                }
            }
        }
        return out
    }

    internal fun interfaceOf(entries: List<Entry>): ConfResult {
        fun first(name: String) = entries.firstOrNull { it.section == "[interface]" && it.name == name }?.value
        fun list(v: String?) = v?.split(',')?.map { it.trim { c -> c == ' ' || c == '\t' } }?.filter { it.isNotEmpty() } ?: emptyList()
        val key = first("privatekey") ?: return ConfResult.Rejected(ConfProblem.NOT_WIREGUARD)
        if (!KEY.matches(key)) return ConfResult.Rejected(ConfProblem.BAD_PRIVATE_KEY)
        val addresses = list(first("address"))
        if (addresses.isEmpty()) return ConfResult.Rejected(ConfProblem.NO_ADDRESS)
        if (!addresses.all(Ip::isNetwork)) return ConfResult.Rejected(ConfProblem.BAD_ADDRESS)
        val dns = list(first("dns"))
        if (!dns.all(Ip::isAddress)) return ConfResult.Rejected(ConfProblem.BAD_DNS)
        return ConfResult.Imported(SurfsharkKey(key, addresses, dns))
    }
}

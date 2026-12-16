package org.novrin.vpn.core

/** A stored profile as the UI knows it: its name and server, never a key. */
data class ProfileSummary(val name: String, val host: String, val port: Int)

/**
 * One WireGuard server profile the user imported (a .conf from their own Novrin Server): its
 * [Interface] and its one [Peer]. [toString] never shows the private or preshared key; nothing
 * here logs. [encode] gives the wg-quick text back (it holds the keys: store it sealed only).
 */
data class Profile(
    val name: String,
    val privateKey: String,
    val addresses: List<String>,
    val dns: List<String>,
    val mtu: Int?,
    val publicKey: String,
    val presharedKey: String?,
    val allowedIps: List<String>,
    val endpointHost: String,
    val endpointPort: Int,
    val keepalive: Int?,
) {
    override fun toString() =
        "Profile(name=$name, privateKey=[hidden], addresses=$addresses, dns=$dns, mtu=$mtu, publicKey=$publicKey, " +
            "presharedKey=${if (presharedKey == null) "none" else "[hidden]"}, allowedIps=$allowedIps, " +
            "endpoint=$endpoint, keepalive=$keepalive)"

    /** What the screens show of it: no key. */
    fun summary() = ProfileSummary(name, endpointHost, endpointPort)

    /** HOST:PORT, an IPv6 host in brackets. */
    val endpoint: String get() = "${bracketed(endpointHost)}:$endpointPort"

    fun encode(): String = buildString {
        append("[Interface]\nPrivateKey = ").append(privateKey).append('\n')
        append("Address = ").append(addresses.joinToString(", ")).append('\n')
        if (dns.isNotEmpty()) append("DNS = ").append(dns.joinToString(", ")).append('\n')
        if (mtu != null) append("MTU = ").append(mtu).append('\n')
        append("\n[Peer]\nPublicKey = ").append(publicKey).append('\n')
        if (presharedKey != null) append("PresharedKey = ").append(presharedKey).append('\n')
        append("AllowedIPs = ").append(allowedIps.joinToString(", ")).append('\n')
        append("Endpoint = ").append(endpoint).append('\n')
        if (keepalive != null) append("PersistentKeepalive = ").append(keepalive).append('\n')
    }

    companion object {
        internal fun bracketed(host: String) = if (':' in host) "[$host]" else host
    }
}

enum class ConfProblem {
    TOO_LARGE, NOT_WIREGUARD, BAD_KEY, NO_ADDRESS, BAD_ADDRESS, BAD_DNS, BAD_MTU,
    NO_PEER, MULTIPLE_PEERS, BAD_PUBLIC_KEY, BAD_PRESHARED_KEY, BAD_ALLOWED_IPS, BAD_ENDPOINT, BAD_KEEPALIVE, BAD_NAME,
}

sealed interface ConfResult {
    data class Imported(val profile: Profile) : ConfResult
    data class Rejected(val problem: ConfProblem) : ConfResult
}

/**
 * Reads one wg-quick profile with the desktop's line rules: a leading UTF-8 BOM dropped, CR
 * stripped, everything from a "#" on dropped (as wg-quick does), lines trimmed of spaces and
 * tabs, ";" lines skipped, a line starting "[" names the section (lower-cased), names before "="
 * are case-insensitive and the first non-empty value of each wins. Exactly one [Peer]: a
 * profile is one server. At most [MAX_BYTES] (UTF-8). Keys must be 32 bytes of canonical base64; Address
 * and AllowedIPs entries IP networks, DNS entries IP addresses; Endpoint HOST:PORT (an IPv4, a
 * host name or an [IPv6], port 1-65535). The endpoint is not looked up here.
 */
object WgConf {
    const val MAX_BYTES = 65536
    const val DEFAULT_NAME = "Home"
    private const val BOM = '\uFEFF'

    /** A file's bytes as text: UTF-8, a leading BOM dropped. */
    fun decode(bytes: ByteArray): String = String(bytes, Charsets.UTF_8).removePrefix(BOM.toString())

    private val KEY = Regex("[A-Za-z0-9+/]{42}[AEIMQUYcgkosw048]=")
    const val MAX_NAME = 48
    private val NAME = Regex("[A-Za-z0-9_.-]{1,$MAX_NAME}")
    private val NUMBER = Regex("0|[1-9][0-9]{0,4}")
    private val HOSTNAME = Regex("""[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?""")

    fun validName(name: String) = NAME.matches(name)

    /** A profile name from a file name: "home-server.conf" gives "home-server"; [DEFAULT_NAME] when nothing usable is left. */
    fun nameFrom(fileName: String?): String {
        val base = fileName.orEmpty().substringAfterLast('/').removeSuffix(".conf")
        val cleaned = base.replace(Regex("[^A-Za-z0-9_.-]+"), "-").trim('-', '.').take(MAX_NAME).trimEnd('-', '.')
        return cleaned.takeIf(::validName) ?: DEFAULT_NAME
    }

    fun parse(name: String, text: String): ConfResult {
        fun no(p: ConfProblem) = ConfResult.Rejected(p)
        if (text.toByteArray(Charsets.UTF_8).size > MAX_BYTES) return no(ConfProblem.TOO_LARGE)
        if (!validName(name)) return no(ConfProblem.BAD_NAME)
        val entries = lines(text.removePrefix(BOM.toString()))
        fun iface(n: String) = entries.firstOrNull { it.section == "[interface]" && it.name == n }?.value
        val firstPeer = entries.firstOrNull { it.section == "[peer]" }?.sectionNo
        fun peer(n: String) = entries.firstOrNull { it.sectionNo == firstPeer && it.name == n }?.value
        fun list(v: String?) = v?.split(',')?.map { it.trim { c -> c == ' ' || c == '\t' } }?.filter { it.isNotEmpty() } ?: emptyList()

        val key = iface("privatekey") ?: return no(ConfProblem.NOT_WIREGUARD)
        if (!KEY.matches(key)) return no(ConfProblem.BAD_KEY)
        val addresses = list(iface("address"))
        if (addresses.isEmpty()) return no(ConfProblem.NO_ADDRESS)
        if (!addresses.all(Ip::isNetwork)) return no(ConfProblem.BAD_ADDRESS)
        val dns = list(iface("dns"))
        if (!dns.all(Ip::isAddress)) return no(ConfProblem.BAD_DNS)
        val mtu = iface("mtu")?.let { v -> number(v)?.takeIf { it in 576..65535 } ?: return no(ConfProblem.BAD_MTU) }

        if (firstPeer == null) return no(ConfProblem.NO_PEER)
        if (entries.any { it.section == "[peer]" && it.sectionNo != firstPeer }) return no(ConfProblem.MULTIPLE_PEERS)
        val publicKey = peer("publickey")?.takeIf(KEY::matches) ?: return no(ConfProblem.BAD_PUBLIC_KEY)
        val psk = peer("presharedkey")?.let { it.takeIf(KEY::matches) ?: return no(ConfProblem.BAD_PRESHARED_KEY) }
        val allowed = list(peer("allowedips"))
        if (allowed.isEmpty() || !allowed.all(Ip::isNetwork)) return no(ConfProblem.BAD_ALLOWED_IPS)
        val (host, port) = endpoint(peer("endpoint")) ?: return no(ConfProblem.BAD_ENDPOINT)
        val keepalive = peer("persistentkeepalive")?.let { v -> number(v)?.takeIf { it <= 65535 } ?: return no(ConfProblem.BAD_KEEPALIVE) }
        return ConfResult.Imported(Profile(name, key, addresses, dns, mtu, publicKey, psk, allowed, host, port, keepalive))
    }

    private fun number(v: String) = v.takeIf(NUMBER::matches)?.toInt()

    /** HOST and PORT, or null: an [IPv6] in brackets, else an IPv4 or a host name, then a port 1-65535. */
    internal fun endpoint(v: String?): Pair<String, Int>? {
        if (v == null) return null
        val host = v.substringBeforeLast(':')
        val port = number(v.substringAfterLast(':'))?.takeIf { it in 1..65535 } ?: return null
        if (host == v || host.isEmpty()) return null
        if (host.startsWith("[")) {
            val inner = host.removePrefix("[").removeSuffix("]")
            return if (host.endsWith("]") && Ip.isV6(inner)) inner to port else null
        }
        val ok = Ip.isV4(host) || (HOSTNAME.matches(host) && !host.all { it.isDigit() || it == '.' })
        return if (ok) host to port else null
    }

    internal class Entry(val section: String, val sectionNo: Int, val name: String, val value: String)

    internal fun lines(text: String): List<Entry> {
        val out = ArrayList<Entry>()
        var section = ""
        var no = 0
        for (raw in text.split('\n')) {
            val line = raw.removeSuffix("\r").substringBefore('#').trim { it == ' ' || it == '\t' }
            when {
                line.startsWith("[") -> { section = line.lowercase(); no++ }
                line.isEmpty() || line.startsWith(";") || '=' !in line -> {}
                else -> {
                    val value = line.substringAfter('=').trimStart { it == ' ' || it == '\t' }
                    if (value.isNotEmpty()) out.add(Entry(section, no, line.substringBefore('=').trimEnd { it == ' ' || it == '\t' }.lowercase(), value))
                }
            }
        }
        return out
    }
}

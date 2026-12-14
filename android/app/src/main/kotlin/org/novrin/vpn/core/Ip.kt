package org.novrin.vpn.core

/** Literal IP addresses only: never a name lookup, the same answer on the JVM and on the phone. */
internal object Ip {
    private val V4 = Regex("""(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,2})""")
    private val GROUP = Regex("[0-9A-Fa-f]{1,4}")

    fun isV4(s: String) = V4.matchEntire(s)?.groupValues?.drop(1)?.all { it.toInt() <= 255 } == true

    fun isV6(s: String): Boolean {
        if (s.count { it == ':' } < 2 || s.split("::").size > 2) return false
        var groups = 0
        var body = s
        // An IPv4 tail (::ffff:10.0.0.1) counts as two groups.
        val tail = s.substringAfterLast(':')
        if ('.' in tail) {
            if (!isV4(tail)) return false
            groups += 2
            body = s.dropLast(tail.length) + "0"
            groups -= 1
        }
        val halves = body.split("::")
        val parts = halves.flatMap { h -> if (h.isEmpty()) emptyList() else h.split(':') }
        if (!parts.all { GROUP.matches(it) }) return false
        groups += parts.size
        return if (halves.size == 2) groups <= 7 else groups == 8
    }

    fun isAddress(s: String) = isV4(s) || isV6(s)

    /** ADDRESS or ADDRESS/PREFIX, as an Interface Address. */
    fun isNetwork(s: String): Boolean {
        val addr = s.substringBefore('/')
        if (s == addr) return isAddress(s)
        val prefix = s.substringAfter('/').takeIf { Regex("0|[1-9][0-9]{0,2}").matches(it) }?.toInt() ?: return false
        return (isV4(addr) && prefix <= 32) || (isV6(addr) && prefix <= 128)
    }
}

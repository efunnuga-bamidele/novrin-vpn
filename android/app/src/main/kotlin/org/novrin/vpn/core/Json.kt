package org.novrin.vpn.core

/**
 * A strict JSON reader (RFC 8259) for Surfshark's server list: arrays become List, objects Map
 * (a repeated name keeps its last value, as Python's json does), numbers Double, true/false
 * Boolean, null null. Anything else throws [IllegalArgumentException]. Kept here, not org.json,
 * so the JVM tests run the same code as the phone.
 */
internal class Json private constructor(private val s: String) {
    private var i = 0

    companion object {
        private const val MAX_DEPTH = 64
        fun parse(text: String): Any? = Json(text).run {
            val v = value(0)
            space()
            require(i == s.length) { "trailing data" }
            v
        }
    }

    private fun space() {
        while (i < s.length && (s[i] == ' ' || s[i] == '\t' || s[i] == '\n' || s[i] == '\r')) i++
    }

    private fun value(depth: Int): Any? {
        require(depth < MAX_DEPTH) { "too deep" }
        space()
        require(i < s.length) { "unexpected end" }
        return when (s[i]) {
            '[' -> array(depth)
            '{' -> obj(depth)
            '"' -> string()
            't' -> word("true", true)
            'f' -> word("false", false)
            'n' -> word("null", null)
            else -> number()
        }
    }

    private fun word(w: String, v: Any?): Any? {
        require(s.startsWith(w, i)) { "bad literal" }
        i += w.length
        return v
    }

    private fun array(depth: Int): List<Any?> {
        i++
        val out = ArrayList<Any?>()
        space()
        if (i < s.length && s[i] == ']') { i++; return out }
        while (true) {
            out.add(value(depth + 1))
            space()
            require(i < s.length) { "unexpected end" }
            when (s[i++]) {
                ',' -> continue
                ']' -> return out
                else -> throw IllegalArgumentException("bad array")
            }
        }
    }

    private fun obj(depth: Int): Map<String, Any?> {
        i++
        val out = LinkedHashMap<String, Any?>()
        space()
        if (i < s.length && s[i] == '}') { i++; return out }
        while (true) {
            space()
            require(i < s.length && s[i] == '"') { "bad name" }
            val name = string()
            space()
            require(i < s.length && s[i] == ':') { "missing colon" }
            i++
            out[name] = value(depth + 1)
            space()
            require(i < s.length) { "unexpected end" }
            when (s[i++]) {
                ',' -> continue
                '}' -> return out
                else -> throw IllegalArgumentException("bad object")
            }
        }
    }

    private fun string(): String {
        i++
        val sb = StringBuilder()
        while (true) {
            require(i < s.length) { "unterminated string" }
            val c = s[i++]
            when {
                c == '"' -> return sb.toString()
                c == '\\' -> {
                    require(i < s.length) { "bad escape" }
                    when (val e = s[i++]) {
                        '"', '\\', '/' -> sb.append(e)
                        'b' -> sb.append('\b')
                        'f' -> sb.append('\u000c')
                        'n' -> sb.append('\n')
                        'r' -> sb.append('\r')
                        't' -> sb.append('\t')
                        'u' -> {
                            // Exactly four hex digits: toInt(16) alone would take a sign (\u-001).
                            val hex = s.substring(i, minOf(i + 4, s.length))
                            require(hex.length == 4 && hex.all { it in '0'..'9' || it in 'a'..'f' || it in 'A'..'F' }) { "bad escape" }
                            sb.append(hex.toInt(16).toChar())
                            i += 4
                        }
                        else -> throw IllegalArgumentException("bad escape")
                    }
                }
                c < ' ' -> throw IllegalArgumentException("control character in string")
                else -> sb.append(c)
            }
        }
    }

    private fun number(): Double {
        val m = NUMBER.matchAt(s, i) ?: throw IllegalArgumentException("bad value")
        i += m.value.length
        return m.value.toDouble()
    }
}

private val NUMBER = Regex("""-?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?""")

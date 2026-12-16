package org.novrin.vpn.ui

import java.io.File
import javax.xml.parsers.DocumentBuilderFactory
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.w3c.dom.Element

/**
 * The app is a VPN client, never a guarantee: these words never appear in its text, not even as
 * an Android setting's name. Whole words, any case ("security" and "unsafely" are other words).
 * Since 2.0 it connects only to the user's own server, so no provider is named either ("NordVPN",
 * "Surfshark", any word starting with them), and no network is called "not private".
 */
class StringsWordingTest {
    private val banned = Regex("""\b(protected|protection|secure|safe|anonymous|untraceable|military-grade|nord\w*|surfshark\w*|not\s+private)\b""", RegexOption.IGNORE_CASE)

    @Test
    fun `strings xml never uses the banned words`() {
        val file = File(System.getProperty("novrin.stringsXml") ?: error("novrin.stringsXml is not set"))
        val doc = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(file)
        val texts = listOf("string", "item").flatMap { tag ->
            val nodes = doc.getElementsByTagName(tag)
            (0 until nodes.length).map { nodes.item(it) as Element }
        }.map { el ->
            val name = el.getAttribute("name").ifEmpty { (el.parentNode as Element).getAttribute("name") + "/" + el.getAttribute("quantity") }
            name to el.textContent
        }
        assertTrue(texts.size > 20, "expected the app's strings in $file, found ${texts.size}")
        val offending = texts.filter { (_, text) -> banned.containsMatchIn(text) }.map { (name, text) -> "$name: $text" }
        assertEquals(emptyList<String>(), offending)
    }
}

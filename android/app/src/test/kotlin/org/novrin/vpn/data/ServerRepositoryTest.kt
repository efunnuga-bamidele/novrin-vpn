package org.novrin.vpn.data

import java.io.File
import java.io.IOException
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.io.TempDir
import org.novrin.vpn.core.Fixtures

class ServerRepositoryTest {
    @TempDir lateinit var dir: File

    private val good = Fixtures.serversJson().toByteArray()
    private var now = 1_000_000_000L
    private var calls = 0

    private fun repo(body: () -> ByteArray) = ServerRepository(File(dir, "servers.json"), { calls++; body() }, { now })

    @Test
    fun `a good fetch is cached and returned`() {
        val r = repo { good }.refresh() as ServerListResult.Ok
        assertEquals(6, r.locations.size)
        assertEquals(false, r.fromCache)
        assertTrue(File(dir, "servers.json").readBytes().contentEquals(good))
    }

    @Test
    fun `a failed or unreadable fetch falls back to the last good list, which stays`() {
        repo { good }.refresh()
        for (body in listOf<() -> ByteArray>({ throw IOException("offline") }, { "{}".toByteArray() }, { "[]".toByteArray() })) {
            val r = repo(body).refresh() as ServerListResult.Ok
            assertEquals(true, r.fromCache)
            assertEquals(6, r.locations.size)
            assertTrue(File(dir, "servers.json").readBytes().contentEquals(good))
        }
        assertEquals(listOf("servers.json"), dir.list()!!.toList())
    }

    @Test
    fun `with no cache a failed fetch is unavailable, and keeps what failed`() {
        val offline = java.net.UnknownHostException("api.surfshark.com")
        assertEquals(ServerListResult.Unavailable(offline), repo { throw offline }.refresh())
        assertEquals(ServerListResult.Unavailable(null), repo { "[]".toByteArray() }.refresh())
    }

    @Test
    fun `load uses a cache younger than a day, else fetches`() {
        repo { good }.refresh()
        now = File(dir, "servers.json").lastModified()
        calls = 0
        val fresh = repo { error("no fetch expected") }.load() as ServerListResult.Ok
        assertEquals(true, fresh.fromCache)
        assertEquals(0, calls)
        now += ServerRepository.MAX_AGE_MS + 1
        val r = repo { good }.load() as ServerListResult.Ok
        assertEquals(false, r.fromCache)
        assertEquals(1, calls)
    }

    @Test
    fun `the download reader refuses a body over the cap`() {
        val cap = 1024
        assertEquals(cap, ServerRepository.readCapped(ByteArray(cap).inputStream(), cap).size)
        val thrown = runCatching { ServerRepository.readCapped(ByteArray(cap + 1).inputStream(), cap) }.exceptionOrNull()
        assertTrue(thrown is IOException, thrown.toString())
    }
}

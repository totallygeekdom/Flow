package facade

import com.sun.net.httpserver.HttpServer
import io.github.aedev.flow.data.repository.SponsorBlockRepository
import kotlinx.coroutines.runBlocking
import java.net.InetSocketAddress
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** Against a server on this machine only: the real one is public and keeps what it's sent. */
class SponsorSubmitTests {
    @Test
    fun submitsAndroidsParameters() = runBlocking {
        var sent = ""
        var status = 200
        val server = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0)
        server.createContext("/api/skipSegments") { exchange ->
            sent = "${exchange.requestMethod} ${exchange.requestURI}"
            exchange.sendResponseHeaders(status, -1)
            exchange.close()
        }
        server.start()
        try {
            val repository = SponsorBlockRepository("http://127.0.0.1:${server.address.port}")
            assertTrue(repository.submitSegment("vid", 1.5f, 11.5f, "sponsor", "user"))
            assertTrue(sent.startsWith("POST /api/skipSegments?videoID=vid&startTime=1.5&endTime=11.5&category=sponsor&userID=user&"), sent)
            assertEquals("10.0", sent.substringAfter("duration="))
            status = 403
            assertFalse(repository.submitSegment("vid", 1f, 2f, "sponsor", "user"))
        } finally {
            server.stop(0)
        }
    }
}

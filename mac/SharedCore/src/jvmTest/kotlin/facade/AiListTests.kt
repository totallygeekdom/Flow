package facade

import com.sun.net.httpserver.HttpServer
import io.github.aedev.flow.data.contentfilter.aislist.AiHideSink
import io.github.aedev.flow.data.contentfilter.aislist.AiListCrypto
import io.github.aedev.flow.data.contentfilter.aislist.AiListFetcher
import io.github.aedev.flow.data.contentfilter.aislist.AiListRepository
import io.github.aedev.flow.data.contentfilter.aislist.AiListResponse
import io.github.aedev.flow.data.contentfilter.aislist.AiListSettings
import io.github.aedev.flow.data.contentfilter.aislist.AiListSource
import io.github.aedev.flow.data.contentfilter.aislist.AiVerdict
import io.github.aedev.flow.data.contentfilter.aislist.AllowedAiChannel
import io.github.aedev.flow.shared.FlowAiReport
import io.github.aedev.flow.shared.SharedAiReportResult
import io.github.aedev.flow.shared.compat.File
import java.net.InetSocketAddress
import java.security.KeyFactory
import java.security.KeyPairGenerator
import java.security.MessageDigest
import java.security.Signature
import java.security.spec.X509EncodedKeySpec
import java.util.Base64
import kotlin.io.path.createTempDirectory
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout

private val SPKI = byteArrayOf(0x30, 0x2a, 0x30, 0x05, 0x06, 0x03, 0x2b, 0x65, 0x70, 0x03, 0x21, 0x00)

/** What the Mac does with CryptoKit, with the JDK. */
private object JdkCrypto : AiListCrypto {
    override fun verifyEd25519(publicKey: String, message: String, signature: String): Boolean {
        val decoder = Base64.getDecoder()
        val key = KeyFactory.getInstance("Ed25519").generatePublic(X509EncodedKeySpec(SPKI + decoder.decode(publicKey)))
        return Signature.getInstance("Ed25519").run {
            initVerify(key)
            update(decoder.decode(message))
            verify(decoder.decode(signature))
        }
    }

    override fun sha256Hex(data: String): String =
        MessageDigest.getInstance("SHA-256").digest(Base64.getDecoder().decode(data)).joinToString("") { "%02x".format(it) }
}

class AiListTests {
    private val blocked = "UCaaaaaaaaaaaaaaaaaaaaaa"
    private val warned = "UCbbbbbbbbbbbbbbbbbbbbbb"

    @Test
    fun downloadsAVerifiedListAndFiltersByIt() = runBlocking {
        AiListCrypto.current = JdkCrypto
        val pair = KeyPairGenerator.getInstance("Ed25519").generateKeyPair()
        val encoder = Base64.getEncoder()
        val publicKey = encoder.encodeToString(pair.public.encoded.copyOfRange(SPKI.size, SPKI.size + 32))
        val snapshot =
            """{"list":"aislist","version":3,"block":{"handles":["slop"],"ids":["$blocked"]},"warn":{"ids":["$warned"]}}"""
        val hash = JdkCrypto.sha256Hex(encoder.encodeToString(snapshot.toByteArray()))
        val manifest = """{"schema":1,"list":"aislist","version":3,"snapshot":{"path":"s.json","sha256":"$hash"}}""".toByteArray()
        val signature =
            Signature.getInstance("Ed25519").run {
                initSign(pair.private)
                update(manifest)
                sign()
            }
        val envelope =
            """{"key_id":"test","payload":"${encoder.encodeToString(manifest)}","sig":"${encoder.encodeToString(signature)}"}"""
        val fetcher =
            AiListFetcher { path, _ ->
                val body = if (path.endsWith("manifest.json")) envelope else snapshot
                AiListResponse(200, body.toByteArray(), "\"1\"")
            }
        val repository = AiListRepository()
        val directory = createTempDirectory("ailist").toString()
        repository.open(File(directory), AiHideSink.NONE) { fetcher }
        val source = AiListSource.from("https://list.example/", publicKey)
        repository.configure(AiListSettings(blockEnabled = true, warnEnabled = true, source = source))
        withTimeout(10_000) { while (!repository.currentMatcher().isActive) delay(20) }

        assertEquals(AiVerdict.BLOCK, repository.currentMatcher().verdict(blocked, null))
        assertEquals(AiVerdict.BLOCK, repository.currentMatcher().verdict("", "@Slop"))
        assertEquals(AiVerdict.WARN, repository.currentMatcher().verdict(warned, null))

        // A subscribed or allowed channel is never flagged; reporting still sees the list.
        repository.configure(
            AiListSettings(
                blockEnabled = true,
                warnEnabled = true,
                source = source,
                subscribed = setOf(blocked),
                allowed = listOf(AllowedAiChannel(warned, "B")),
            ),
        )
        assertEquals(AiVerdict.NONE, repository.currentMatcher().verdict(blocked, null))
        assertEquals(AiVerdict.NONE, repository.currentMatcher().verdict(warned, null))
        assertEquals(AiVerdict.BLOCK, repository.listing(blocked, null))

        repository.configure(AiListSettings(source = source))
        assertEquals(AiVerdict.NONE, repository.currentMatcher().verdict(blocked, null))
    }

    @Test
    fun reportGoesAsAndroidSendsIt() = runBlocking {
        var received = ""
        var status = 201
        val server = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0)
        server.createContext("/") { exchange ->
            received = exchange.requestBody.readBytes().decodeToString()
            exchange.sendResponseHeaders(status, -1)
            exchange.close()
        }
        server.start()
        val real = FlowAiReport.submitUrl
        try {
            FlowAiReport.submitUrl = "http://127.0.0.1:${server.address.port}/"
            assertEquals(SharedAiReportResult.SENT, FlowAiReport.submit("@Slop", "abc", " Tester "))
            assertEquals("""{"channel_handle":"@Slop","video_url":"https://youtu.be/abc","username":"Tester"}""", received)
            status = 429
            assertEquals(SharedAiReportResult.RATE_LIMITED, FlowAiReport.submit("@Slop", "abc", "Tester"))
        } finally {
            FlowAiReport.submitUrl = real
            server.stop(0)
        }
    }
}

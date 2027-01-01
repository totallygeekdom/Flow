package facade

import io.github.aedev.flow.shared.PairingScreen
import io.github.aedev.flow.shared.SharedLibrarySync
import io.github.aedev.flow.shared.SharedSync
import io.github.aedev.flow.shared.SharedSyncRun
import io.github.aedev.flow.shared.compat.File
import io.github.aedev.flow.shared.groupStore
import io.github.aedev.flow.sync.crypto.SyncBytes
import io.github.aedev.flow.sync2.emptyDb
import io.github.aedev.flow.sync2.engine.Session
import io.github.aedev.flow.sync2.heldStore
import io.github.aedev.flow.sync2.linking.Code
import io.github.aedev.flow.sync2.linking.DeviceMeta
import io.github.aedev.flow.sync2.linking.addScanned
import io.github.aedev.flow.sync2.linking.createGroup
import io.github.aedev.flow.sync2.linking.readCode
import io.github.aedev.flow.sync2.newMember
import io.github.aedev.flow.sync2.roster.Entry
import io.github.aedev.flow.sync2.roster.Role
import io.github.aedev.flow.sync2.roster.entryJson
import io.github.aedev.flow.sync2.roster.parseEntry
import io.github.aedev.flow.sync2.roster.replayRoster
import io.ktor.http.ContentType
import io.ktor.http.HttpStatusCode
import io.ktor.server.application.install
import io.ktor.server.cio.CIO
import io.ktor.server.engine.embeddedServer
import io.ktor.server.request.header
import io.ktor.server.request.httpMethod
import io.ktor.server.request.path
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.response.respondBytes
import io.ktor.server.response.respondText
import io.ktor.server.routing.route
import io.ktor.server.routing.routing
import io.ktor.server.websocket.WebSocketServerSession
import io.ktor.server.websocket.WebSockets
import io.ktor.server.websocket.webSocket
import io.ktor.websocket.Frame
import io.ktor.websocket.readBytes
import kotlin.random.Random
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

private const val LINK = "default-link"

/** A Flow sync server in memory: what Android's ServerStore asks of one. It trusts every signature. */
private class FlowServer {
    private val instance = "01".repeat(16)
    private var group = ""
    private val roster = ArrayList<Entry>()
    private val keys = HashMap<String, String>()
    private val objects = LinkedHashMap<String, ByteArray>()
    private val changes = ArrayList<String>()
    private var epoch = 0
    private val guard = Mutex()
    private val sockets = HashMap<String, WebSocketServerSession>()
    val connected = HashSet<String>()
    var envelopes = 0

    private val server =
        embeddedServer(CIO, port = 0, host = "127.0.0.1") {
            install(WebSockets)
            routing {
                webSocket("/v1/live", protocol = "flow-sync.v1") {
                    val did = call.request.header("Sec-WebSocket-Protocol").orEmpty().substringAfter("bearer.t-")
                    sockets[did] = this
                    connected += did
                    try {
                        send(Frame.Text("""{"type":"peers","online":[${(sockets.keys - did).joinToString { "\"$it\"" }}]}"""))
                        for (frame in incoming) {
                            if (frame !is Frame.Binary) continue
                            envelopes++
                            val bytes = frame.readBytes()
                            sockets.filterKeys { it != did }.values.forEach { runCatching { it.send(Frame.Binary(true, bytes)) } }
                        }
                    } finally {
                        sockets.remove(did)
                    }
                }
                route("{...}") {
                    handle {
                        val path = call.request.path().trim('/').removePrefix("v1/")
                        val method = call.request.httpMethod.value
                        val body = call.receive<ByteArray>()
                        val json = { Json.parseToJsonElement(body.decodeToString()).jsonObject }
                        val sender = call.request.header("Authorization").orEmpty().substringAfter("Bearer t-", "")
                        suspend fun answer(
                            text: String,
                            code: Int = 200,
                        ) = call.respondText(text, ContentType.Application.Json, HttpStatusCode.fromValue(code))
                        var stored = false
                        guard.withLock {
                            when {
                                path == "auth/challenge" -> {
                                    val did = json().getValue("did").jsonPrimitive.content
                                    answer("""{"instance":"$instance","group":"$group","challenge":"${SyncBytes.b64urlEncode(SyncBytes.fromHex(did))}","time":0}""")
                                }
                                path == "auth/token" -> {
                                    val did = json().getValue("did").jsonPrimitive.content
                                    if (roster.isEmpty() || did !in replayRoster(roster).members) return@withLock answer("""{"error":"not-a-member"}""", 401)
                                    answer("""{"token":"t-$did","expires":${Long.MAX_VALUE / 2}}""")
                                }
                                path == "claim" -> {
                                    val entry = parseEntry(json().getValue("entry"))
                                    roster += entry
                                    group = entry.group
                                    put(entry, json())
                                    answer("{}")
                                }
                                sender.isEmpty() -> answer("""{"error":"unauthorized"}""", 401)
                                path == "roster" && method == "GET" -> {
                                    val after = call.request.queryParameters["after"]?.toLong() ?: -1
                                    answer("""{"entries":${JsonArray(roster.filter { it.seq > after }.map(::entryJson))}}""")
                                }
                                path == "roster" -> {
                                    val head = replayRoster(roster).head
                                    if (call.request.header("If-Match") != "\"$head\"") return@withLock answer("""{"head":"$head"}""", 409)
                                    val entry = parseEntry(json().getValue("entry"))
                                    roster += entry
                                    put(entry, json())
                                    stored = true
                                    answer("{}")
                                }
                                path.startsWith("keys/") ->
                                    keys[path.removePrefix("keys/").removeSuffix(".k")]?.let { call.respondBytes(SyncBytes.b64urlDecode(it)) }
                                        ?: call.respond(HttpStatusCode.NotFound)
                                path.startsWith("objects/") -> {
                                    val name = path.removePrefix("objects/")
                                    when (method) {
                                        "PUT" -> {
                                            objects[name] = body
                                            changes += name
                                            stored = true
                                            answer("{}")
                                        }
                                        "DELETE" -> {
                                            objects.remove(name)
                                            answer("{}")
                                        }
                                        else -> objects[name]?.let { call.respondBytes(it) } ?: call.respond(HttpStatusCode.NotFound)
                                    }
                                }
                                path == "changes" -> {
                                    val after = call.request.queryParameters["after"]?.toInt() ?: 0
                                    val found =
                                        changes.drop(after).distinct().filter { it in objects }.joinToString {
                                            """{"path":"$it","size":${objects.getValue(it).size}}"""
                                        }
                                    answer("""{"objects":[$found],"cursor":"${changes.size}"}""")
                                }
                                path == "join" -> answer("""{"requests":[]}""")
                                else -> answer("""{"error":"unknown"}""", 404)
                            }
                        }
                        if (stored) {
                            sockets.filterKeys { it != sender }.values.forEach { runCatching { it.send(Frame.Text("""{"type":"changed"}""")) } }
                        }
                    }
                }
            }
        }

    private fun put(
        entry: Entry,
        body: JsonObject,
    ) {
        entry.epoch?.let { epoch = it.n }
        val name = epoch.toString(16).padStart(8, '0')
        body.getValue("wraps").jsonObject.forEach { (did, wrap) -> keys["$name/$did"] = wrap.jsonPrimitive.content }
        body["chain"]?.let { keys["$name/chain"] = it.jsonPrimitive.content }
    }

    suspend fun start(): String {
        server.start(wait = false)
        return "http://127.0.0.1:${server.engine.resolvedConnectors().first().port}/"
    }

    fun stop() = server.stop(0, 0)
}

class SharedServerTests {
    @Test
    fun a_mac_joins_a_server_group_syncs_across_networks_and_hears_of_changes() =
        runTest {
            val phoneDb = emptyDb()
            val phoneLocal = heldStore(phoneDb)
            val phoneKeys = newMember()
            val phoneLibrary = SharedSyncRunTests.Library().apply { watch("fromPhone", 1_000) }
            val macLibrary = SharedSyncRunTests.Library().apply { watch("fromMac", 2_000) }
            val directory = "build/test-libraries/${Random.nextLong()}".also { File(it).mkdirs() }
            val phone = SharedSyncRun(phoneDb, phoneLocal, phoneKeys, SharedLibrarySync(directory), phoneLibrary)

            // As Android's LinkedSync opens one: the server's roster and keys first.
            suspend fun phoneSession(): Session {
                val record = phoneDb.groups().group()!!
                val store = groupStore(record, phoneKeys, phoneLocal, null)
                store.download(SyncBytes.toHex(phoneKeys.did), record.serverCursor, objects = false)
                return Session.open(phoneDb, store, phoneKeys)
            }
            withContext(Dispatchers.Default) {
                val server = FlowServer()
                val url = server.start()
                val mac = SharedSync("build/test-libraries/${Random.nextLong()}", MemorySlot(), macLibrary, MemorySlot())
                try {
                    createGroup(phoneDb, url, "admin", phoneKeys, DeviceMeta("app", "Phone", "android"), LINK)
                    phoneDb.profiles().choose("phone", LINK, caughtUp = true)

                    val code = CompletableDeferred<String>()
                    val screen =
                        object : PairingScreen {
                            override fun showCode(qr: String) {
                                code.complete(qr)
                            }

                            override suspend fun confirm(digits: String) = true
                        }
                    coroutineScope {
                        val pairing = async { mac.pair("Mac", screen, listOf("127.0.0.1")) }
                        addScanned(phoneSession(), readCode(code.await()) as Code.New, phoneKeys, LINK) { true }
                        pairing.await()
                    }
                    assertEquals(url, mac.status().server)

                    // No discovery and nothing served on this network: all of it goes through the server.
                    phone.run()
                    mac.syncNow()
                    phone.run()
                    assertEquals(listOf("fromMac", "fromPhone"), macLibrary.ids())
                    assertEquals(listOf("fromMac", "fromPhone"), phoneLibrary.ids())
                    assertTrue(mac.status().lastSyncedMs > 0)
                    assertEquals(null, mac.status().problem)

                    // The live socket: the Mac says it is there, and takes in what the phone stores without being asked.
                    mac.start(0)
                    withTimeout(20_000) { while (server.envelopes == 0) delay(100) }
                    phoneLibrary.watch("later", 3_000)
                    phone.run()
                    withTimeout(20_000) { while ("later" !in macLibrary.ids()) delay(100) }

                    assertTrue(mac.leave())
                    assertEquals(1, phoneSession().state.members.values.count { it.role == Role.DEVICE })
                } finally {
                    mac.close()
                    server.stop()
                }
            }
        }
}

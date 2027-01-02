package facade

import io.github.aedev.flow.shared.PairingScreen
import io.github.aedev.flow.shared.SharedFolder
import io.github.aedev.flow.shared.SharedLibrarySync
import io.github.aedev.flow.shared.SharedSync
import io.github.aedev.flow.shared.SharedSyncRun
import io.github.aedev.flow.shared.groupStore
import io.github.aedev.flow.shared.compat.File
import io.github.aedev.flow.sync.crypto.SyncBytes
import io.github.aedev.flow.sync2.data.webDavUrl
import io.github.aedev.flow.sync2.device.SecretSlot
import io.github.aedev.flow.sync2.device.WebDavLogin
import io.github.aedev.flow.sync2.emptyDb
import io.github.aedev.flow.sync2.engine.Session
import io.github.aedev.flow.sync2.heldStore
import io.github.aedev.flow.sync2.linking.Code
import io.github.aedev.flow.sync2.linking.DeviceMeta
import io.github.aedev.flow.sync2.linking.addScanned
import io.github.aedev.flow.sync2.linking.createWebDavGroup
import io.github.aedev.flow.sync2.linking.readCode
import io.github.aedev.flow.sync2.newMember
import io.github.aedev.flow.sync2.roster.Role
import io.github.aedev.flow.sync2.store.StoreException
import io.github.aedev.flow.sync2.store.WebDavStore
import io.ktor.http.ContentType
import io.ktor.http.HttpStatusCode
import io.ktor.http.decodeURLPart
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
import kotlin.random.Random
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.withContext

private const val LINK = "default-link"

internal class MemorySlot : SecretSlot {
    var value: String? = null

    override suspend fun read() = value

    override suspend fun write(value: String) {
        this.value = value
    }
}

/** A WebDAV server in memory: what Android's WebDavStore asks of one. */
private class WebDavServer(
    var password: String = "secret",
) {
    private val files = HashMap<String, ByteArray>()
    private val folders = hashSetOf("", "dav")
    private val guard = Mutex()

    private val server =
        embeddedServer(CIO, port = 0, host = "127.0.0.1") {
            routing {
                route("{...}") {
                    handle {
                        val path = call.request.path().decodeURLPart().trim('/')
                        val expected = io.github.aedev.flow.shared.Credentials.basic("ryan", password)
                        if (call.request.header("Authorization") != expected) return@handle call.respond(HttpStatusCode.Unauthorized)
                        val body = call.receive<ByteArray>()
                        guard.withLock {
                            val parent = path.substringBeforeLast('/', "")
                            when (call.request.httpMethod.value) {
                                "GET" -> files[path]?.let { call.respondBytes(it) } ?: call.respond(HttpStatusCode.NotFound)
                                "PUT" ->
                                    when {
                                        parent !in folders -> call.respond(HttpStatusCode.Conflict)
                                        path in files && call.request.header("If-None-Match") == "*" -> call.respond(HttpStatusCode.PreconditionFailed)
                                        else -> {
                                            files[path] = body
                                            call.respond(HttpStatusCode.Created)
                                        }
                                    }
                                "MKCOL" ->
                                    when {
                                        path in folders -> call.respond(HttpStatusCode.MethodNotAllowed)
                                        parent !in folders -> call.respond(HttpStatusCode.Conflict)
                                        else -> {
                                            folders += path
                                            call.respond(HttpStatusCode.Created)
                                        }
                                    }
                                "DELETE" -> {
                                    files.keys.removeAll { it == path || it.startsWith("$path/") }
                                    folders.removeAll { it == path || it.startsWith("$path/") }
                                    call.respond(HttpStatusCode.NoContent)
                                }
                                "PROPFIND" -> {
                                    if (path !in folders) return@withLock call.respond(HttpStatusCode.NotFound)
                                    val deeper = call.request.header("Depth") == "1"
                                    val inside = if (deeper) (files.keys + folders).filter { it.isNotEmpty() && it.substringBeforeLast('/', "") == path } else emptyList()
                                    val answer =
                                        (listOf(path) + inside).joinToString("") {
                                            val slash = if (it in folders) "/" else ""
                                            "<d:response><d:href>/${it.replace(" ", "%20")}$slash</d:href></d:response>"
                                        }
                                    call.respondText("<d:multistatus xmlns:d=\"DAV:\">$answer</d:multistatus>", ContentType.Text.Xml, HttpStatusCode.MultiStatus)
                                }
                                else -> call.respond(HttpStatusCode.MethodNotAllowed)
                            }
                        }
                    }
                }
            }
        }

    suspend fun start(): String {
        server.start(wait = false)
        return "http://127.0.0.1:${server.engine.resolvedConnectors().first().port}/dav/Flow sync"
    }

    fun stop() = server.stop(0, 0)
}

class SharedFolderTests {
    @Test
    fun plain_http_is_only_taken_on_a_private_address() {
        assertFailsWith<StoreException.Insecure> { WebDavStore.connect("http://example.com/dav", "u", "p") }
        assertFailsWith<StoreException.Insecure> { WebDavStore.connect("ftp://192.168.1.2/dav", "u", "p") }
        assertEquals("https://example.com/My%20folder/", WebDavStore.connect("https://example.com/My folder", "u", "p").location)
    }

    @Test
    fun a_mac_joins_a_folder_group_and_syncs_through_the_folder_alone() =
        runTest {
            val phoneDb = emptyDb()
            val phoneLocal = heldStore(phoneDb)
            val phoneKeys = newMember()
            val phoneLogin = MemorySlot()
            val phoneLibrary = SharedSyncRunTests.Library().apply { watch("fromPhone", 1_000) }
            val macLibrary = SharedSyncRunTests.Library().apply { watch("fromMac", 2_000) }
            val directory = "build/test-libraries/${Random.nextLong()}".also { File(it).mkdirs() }
            val phone = SharedSyncRun(phoneDb, phoneLocal, phoneKeys, SharedLibrarySync(directory), phoneLibrary, phoneLogin)

            // As Android's LinkedSync opens one: the folder's roster and keys first.
            suspend fun phoneSession(): Session {
                val record = phoneDb.groups().group()!!
                val store = groupStore(record, phoneKeys, phoneLocal, SharedFolder(phoneLogin))
                store.download(SyncBytes.toHex(phoneKeys.did), record.serverCursor, objects = false)
                return Session.open(phoneDb, store, phoneKeys)
            }
            withContext(Dispatchers.Default) {
                val dav = WebDavServer()
                val url = dav.start()
                val macLogin = MemorySlot()
                val mac = SharedSync("build/test-libraries/${Random.nextLong()}", MemorySlot(), macLibrary, macLogin)
                try {
                    createWebDavGroup(phoneDb, WebDavStore.connect(url, "ryan", "secret"), phoneKeys, DeviceMeta("app", "Phone", "android"), LINK)
                    SharedFolder(phoneLogin).save(WebDavLogin("ryan", "secret"))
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
                        addScanned(phoneSession(), readCode(code.await()) as Code.New, phoneKeys, LINK, WebDavLogin("ryan", "secret")) { true }
                        pairing.await()
                    }
                    assertEquals(url.replace(" ", "%20") + "/", mac.status().folder)

                    // No discovery and nothing served: all of it goes through the folder.
                    phone.run()
                    mac.syncNow()
                    phone.run()
                    assertEquals(listOf("fromMac", "fromPhone"), macLibrary.ids())
                    assertEquals(listOf("fromMac", "fromPhone"), phoneLibrary.ids())
                    assertEquals(listOf("Phone"), mac.status().devices.map { it.name })
                    assertTrue(mac.status().lastSyncedMs > 0)

                    macLibrary.history -= "fromPhone"
                    mac.syncNow()
                    phone.run()
                    assertEquals(listOf("fromMac"), phoneLibrary.ids())

                    dav.password = "changed"
                    assertFailsWith<StoreException.LoginRefused> { mac.syncNow() }
                    assertEquals("login", mac.status().problem)
                    assertTrue(mac.updateLogin("ryan", "changed"))
                    mac.syncNow()
                    assertEquals(null, mac.status().problem)

                    assertTrue(mac.leave())
                    SharedFolder(phoneLogin).save(WebDavLogin("ryan", "changed"))
                    phone.run()
                    assertEquals(1, phoneSession().state.members.values.count { it.role == Role.DEVICE })
                } finally {
                    mac.close()
                    dav.stop()
                }
            }
        }
}

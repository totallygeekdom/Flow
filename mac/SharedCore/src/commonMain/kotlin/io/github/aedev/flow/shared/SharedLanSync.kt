package io.github.aedev.flow.shared

import io.github.aedev.flow.shared.compat.System
import io.github.aedev.flow.sync.crypto.SyncBytes
import io.github.aedev.flow.sync.crypto.SyncCrypto
import io.github.aedev.flow.sync.qr.LocalNetworkAddress
import io.github.aedev.flow.sync.transport.SyncConnection
import io.github.aedev.flow.sync.transport.WsClient
import io.github.aedev.flow.sync.transport.WsServer
import io.github.aedev.flow.sync2.crypto.MemberSecrets
import io.github.aedev.flow.sync2.crypto.Purpose
import io.github.aedev.flow.sync2.crypto.lanTag
import io.github.aedev.flow.sync2.crypto.purposeKey
import io.github.aedev.flow.sync2.data.LanAddressRow
import io.github.aedev.flow.sync2.data.LinkedDatabase
import io.github.aedev.flow.sync2.data.toEntries
import io.github.aedev.flow.sync2.engine.Session
import io.github.aedev.flow.sync2.lan.LanGreeter
import io.github.aedev.flow.sync2.lan.LanLink
import io.github.aedev.flow.sync2.lan.LanPeer
import io.github.aedev.flow.sync2.lan.MAX_LAN_FRAME
import io.github.aedev.flow.sync2.lan.connectLink
import io.github.aedev.flow.sync2.lan.dialLink
import io.github.aedev.flow.sync2.live.LiveTransport
import io.github.aedev.flow.sync2.live.startSessionLive
import io.github.aedev.flow.sync2.roster.replayRoster
import io.github.aedev.flow.sync2.store.GroupStore
import io.github.aedev.flow.sync2.store.LocalStore
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/** What this device advertises as `_flow._tcp`, with TXT records `v=2` and `t=`[tag]. */
data class LanService(
    val name: String,
    val port: Int,
    val tag: String,
)

/**
 * The Mac's twin of Android's LanSync: serves sessions, dials members that discovery finds or that were
 * met before, and syncs around each meeting. The app does the mDNS advertising and finding, and calls
 * [start] again each hour, as the tag changes, and after the network changes.
 */
class SharedLanSync(
    private val db: LinkedDatabase,
    private val local: LocalStore,
    private val device: MemberSecrets,
    private val sync: SharedSyncRun,
    private val scope: CoroutineScope,
    /** Whether a meeting merges now ("Sync automatically", or "Sync now" running); live messages travel either way. */
    private val merges: () -> Boolean = { true },
) {
    /** Set to carry "Play on"'s live messages on the sessions. */
    internal var live: PlayOnLink? = null
    private var carrying: Job? = null
    private var server: WsServer? = null
    private var name: String? = null
    private var tags = emptySet<String>()
    private var port = 0
    private val guard = Mutex()
    private val syncing = Mutex()
    private val open = HashSet<String>()
    private val dialed = HashMap<String, Long>()

    /** Listens on [lastPort] (0 for any) and says what to advertise; null when this device is in no group. */
    suspend fun start(lastPort: Int = 0): LanService? {
        stop()
        val session = session() ?: return null
        val lanKey = purposeKey(session.currentKey(), session.group, session.state.epoch, Purpose.LAN)
        val greeter = LanGreeter { session() }
        val server =
            WsServer("/flow-sync/2", MAX_LAN_FRAME) { connection ->
                if (greeter.takes(connection)) scope.launch { accept(connection, greeter) }
            }
        port = listen(server, lastPort)
        this.server = server
        val now = System.currentTimeMillis() / 1000
        tags = listOf(now - HOUR_S, now, now + HOUR_S).map { SyncBytes.toHex(lanTag(lanKey, it)) }.toSet()
        val advertised = "Flow-" + SyncBytes.toHex(SyncCrypto.randomBytes(2))
        name = advertised
        live?.let { link ->
            // A live message dials out to carry itself, as on Android; members met before hear this Mac at once.
            carrying = scope.launch { link.channel.envelopes.collect { carry(it) } }
            scope.launch { reach() }
        }
        return LanService(advertised, port, SyncBytes.toHex(lanTag(lanKey, now)))
    }

    /**
     * On [lastPort] again when it can be bound; any other will do, as discovery names it. It is simply
     * tried: a socket bound to check first is still closing when the server binds the same port.
     */
    private suspend fun listen(
        server: WsServer,
        lastPort: Int,
    ): Int {
        if (lastPort != 0) {
            try {
                return server.start(lastPort)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                platformLog("LAN port $lastPort couldn't be used: $e")
            }
        }
        return server.start(0)
    }

    fun stop() {
        carrying?.cancel()
        carrying = null
        server?.stop()
        server = null
        name = null
        tags = emptySet()
    }

    /** A `_flow._tcp` service discovery resolved. Only a member of this group, on a local address, is dialed. */
    suspend fun found(
        serviceName: String,
        host: String,
        peerPort: Int,
        tag: String?,
    ) {
        if (serviceName == name || tag !in tags || !LocalNetworkAddress.isLocal(host)) return
        val at = LocalNetworkAddress.urlHost(host)
        if (guard.withLock { dialed["$at:$peerPort"]?.let { System.currentTimeMillis() - it < REDIAL_MS } == true }) return
        dial(at, peerPort)
    }

    /** Dials every member met before, for networks that drop discovery and for changes made here. */
    suspend fun reach() =
        coroutineScope {
            for (row in db.lan().addresses()) launch { dial(row.host, row.port) }
        }

    private suspend fun session(): Session? {
        db.groups().group() ?: return null
        return Session.openForLan(db, GroupStore(local, null), device)
    }

    /** When a sync last ran with what another device brought, and why the last one failed. */
    var lastMetMs = 0L
        private set
    var failure: Exception? = null
        private set

    /** One sync on what this device holds, never two at once. */
    suspend fun syncHere(): SyncRunResult? =
        syncing.withLock {
            try {
                sync.run().also {
                    failure = null
                    if (it?.remote == true) lastMetMs = System.currentTimeMillis()
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                failure = e
                throw e
            }
        }

    /** Runs [block] while no sync is under way. */
    suspend fun <T> whileIdle(block: () -> T): T = syncing.withLock { block() }

    /**
     * Brings the members met before the `leave` this device just appended, before it forgets the group
     * (spec/live.md, LAN groups). [session] is from before the leave. True when one of them took it.
     */
    suspend fun farewell(session: Session): Boolean {
        var delivered = false
        withTimeoutOrNull(FAREWELL_MS) {
            coroutineScope {
                for (row in db.lan().addresses()) {
                    launch {
                        val connection = connect("${row.host}:${row.port}") ?: return@launch
                        try {
                            converse(connectLink(connection, session), session, serveOnly = true)
                            delivered = true
                        } catch (e: CancellationException) {
                            throw e
                        } catch (e: Exception) {
                            platformLog("LAN farewell failed: $e")
                        } finally {
                            connection.close()
                        }
                    }
                }
            }
        }
        return delivered
    }

    private suspend fun carry(envelope: ByteArray) =
        coroutineScope {
            val online = live?.devices?.online?.value.orEmpty()
            for (row in db.lan().addresses()) {
                val last = guard.withLock { dialed["${row.host}:${row.port}"] }
                if (row.did in online || last == null || System.currentTimeMillis() - last >= REDIAL_MS) {
                    scope.launch { dial(row.host, row.port, envelope) }
                }
            }
        }

    private suspend fun dial(
        host: String,
        peerPort: Int,
        envelope: ByteArray? = null,
    ) {
        val address = "$host:$peerPort"
        var link: LanLink? = null
        var claimed = false
        try {
            // What changed here is written first, so this meeting carries it. A live message doesn't wait
            // for that: a real library takes long enough to merge that the message would arrive too late.
            if (envelope == null) mergeHere()
            // What is sent from here on, while the session starts, goes along once it has.
            val mark = envelope ?: live?.channel?.lastSent()
            claimed = guard.withLock { open.add(address) }
            if (!claimed) return
            guard.withLock { dialed[address] = System.currentTimeMillis() }
            val session = session() ?: return
            link = dialLink(session, port) { connect(address) }
            if (link == null) {
                val gone = db.lan().at(host, peerPort).toSet()
                live?.devices?.lanPeers { it - gone }
                platformLog("LAN dial failed")
                return
            }
            platformLog("LAN session dialed" + if (envelope != null) " with a live message" else "")
            val left = converse(link, session, envelope = envelope, mark = mark)
            db.lan().save(LanAddressRow(link.peer, host, peerPort))
            met(link.peer)
            // Free again before the merge: a message that comes meanwhile needs its own session.
            guard.withLock { open.remove(address) }
            claimed = false
            // Sent too late for the session that just closed: it goes on a new one, with what followed.
            live?.channel?.firstSentAfter(left)?.let { scope.launch { dial(host, peerPort, it) } }
            afterMeeting()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            platformLog("LAN session failed: $e")
        } finally {
            link?.close()
            if (claimed) guard.withLock { open.remove(address) }
        }
    }

    private suspend fun connect(address: String): SyncConnection? =
        withTimeoutOrNull(CONNECT_TIMEOUT_MS) {
            runCatching { WsClient(MAX_LAN_FRAME).connect("ws://$address/flow-sync/2") }.getOrNull()
        }

    private suspend fun accept(
        connection: SyncConnection,
        greeter: LanGreeter,
    ) {
        try {
            // Nothing is merged first: the other device gives up on a greeting that waits for it.
            // What changed here follows from afterMeeting, as on Android.
            val (link, session) = greeter.greet(connection) ?: return
            platformLog("LAN session accepted")
            converse(link, session)
            // A device this one removed only takes the roster that says so.
            if (link.peerRemoved) return
            val host = connection.remoteHost
            val peerPort = link.peerPort
            if (host != null && peerPort != null) db.lan().save(LanAddressRow(link.peer, LocalNetworkAddress.urlHost(host), peerPort))
            met(link.peer)
            afterMeeting()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            platformLog("LAN session failed: $e")
        } finally {
            connection.close()
        }
    }

    /** Both pull; a removed member is only answered. Returns the channel's mark at the moment this session left it. */
    private suspend fun converse(
        link: LanLink,
        session: Session,
        serveOnly: Boolean = false,
        envelope: ByteArray? = null,
        mark: ByteArray? = null,
    ): ByteArray? = coroutineScope {
        // A removed device neither hears nor is heard.
        val channel = live?.channel?.takeUnless { link.peerRemoved }
        val peer = LanPeer(link, session, local) { channel?.receive(it) }
        val reader = peer.start(this)
        val transport =
            object : LiveTransport {
                override suspend fun send(envelope: ByteArray) = peer.sendLive(envelope)
            }
        // A session this Mac accepted has no mark: it carries only what is sent from now on.
        val from = mark ?: channel?.lastSent()
        channel?.let {
            startSessionLive(transport, waiting = envelope, attach = if (serveOnly) null else { joining -> it.attach(joining, from) })
        }
        var left: ByteArray? = null
        try {
            if (!serveOnly && !link.peerRemoved) peer.pull()
            peer.awaitQuiet(QUIET_MS)
        } finally {
            left = withContext(NonCancellable) { channel?.detach(transport) }
        }
        link.close()
        reader.join()
        left
    }

    private suspend fun mergeHere(): SyncRunResult? = if (merges()) syncHere() else null

    private fun met(did: String) {
        live?.nearby?.met(did, System.currentTimeMillis())
        live?.devices?.lanPeers { it + did }
    }

    /** Merges what arrived, and forgets the addresses of devices no longer in the group. */
    private suspend fun afterMeeting() {
        val result = mergeHere()
        if (result != null) lastMetMs = System.currentTimeMillis()
        db.lan().keepOnly(replayRoster(db.groups().roster().toEntries()).members.keys.toList())
        // Changes written only now need one more meeting to travel.
        if (result != null && result.sent > 0) scope.launch { reach() }
    }

    private companion object {
        const val HOUR_S = 3_600L
        const val QUIET_MS = 3_000L
        const val CONNECT_TIMEOUT_MS = 3_000L
        const val REDIAL_MS = 60_000L
        const val FAREWELL_MS = 10_000L
    }
}

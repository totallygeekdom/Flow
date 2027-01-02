package facade

import io.github.aedev.flow.sync.transport.WsServer
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import kotlin.test.Test
import kotlin.test.assertFails
import kotlin.test.assertTrue

/** On the Mac, a port that couldn't be bound used to end the app instead of failing [WsServer.start]. */
class WsServerTests {
    @Test
    fun takenPortFailsStartAndNothingElse() =
        runBlocking(Dispatchers.Default) {
            val first = WsServer("/flow-sync/2")
            val second = WsServer("/flow-sync/2")
            try {
                val port = first.start()
                assertFails { second.start(port) }
                assertTrue(second.start() != port)
            } finally {
                second.stop()
                first.stop()
            }
        }
}

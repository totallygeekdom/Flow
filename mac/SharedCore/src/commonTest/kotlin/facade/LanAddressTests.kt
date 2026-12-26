package facade

import io.github.aedev.flow.utils.LanAddress
import kotlin.test.Test
import kotlin.test.assertTrue

/** The addresses the pairing code tells the phone to try; on a Mac this reads its real interfaces. */
class LanAddressTests {
    @Test
    fun a_machine_on_a_network_has_an_address_another_device_can_dial() {
        val addresses = LanAddress.candidates().map { it.ip }
        assertTrue(addresses.isNotEmpty())
        assertTrue(addresses.none { it.startsWith("127.") || it == "0.0.0.0" }, "$addresses")
    }
}

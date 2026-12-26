package facade

import io.github.aedev.flow.shared.playerError
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class PlayerErrorTests {
    @Test
    fun aBotWallOffersTheSessionReset() {
        val error = playerError(listOf("VISIONOS: BOT_WALL, reason=Sign in to confirm you're not a bot"), false, "said")
        assertEquals("YouTube wants to confirm you're not a bot", error.title)
        assertTrue(error.offersSessionReset)
        assertFalse(error.lasting)
    }

    @Test
    fun aPrivateVideoIsNamed() {
        val error = playerError(listOf("IOS: status=LOGIN_REQUIRED, reason=This video is private"), false, "said")
        assertEquals("Private video", error.title)
        assertFalse(error.offersSessionReset)
    }
}

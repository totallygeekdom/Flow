package io.github.aedev.flow.shared

import io.github.aedev.flow.player.stream.PlaybackBlock
import io.github.aedev.flow.player.stream.PlayabilityVerdict
import io.github.aedev.flow.player.stream.RefusalKind
import io.github.aedev.flow.player.stream.YouTubeRefusal

/**
 * Why a video won't play, for the panel under the player. The wording and the order of the rules are
 * Android's VideoErrorMapper (player/error/), which needs Android's string resources.
 * [lasting] failures are the ones Android hides the video for.
 */
class SharedPlayerError(
    val title: String,
    val hint: String,
    val offersSessionReset: Boolean,
    val lasting: Boolean,
)

internal fun playerError(
    reasons: List<String>,
    freshVisitorWalled: Boolean,
    youTubeSaid: String,
): SharedPlayerError {
    val block = PlayabilityVerdict.block(reasons, freshVisitorWalled)
    val refusal = PlayabilityVerdict.refusalOf(reasons)
    val isGone = PlayabilityVerdict.isGone(reasons)
    val lasting = PlayabilityVerdict.isLasting(isGone, block)

    fun error(title: String, hint: String, reset: Boolean = false) = SharedPlayerError(title, hint, reset, lasting)

    val specific = refusal?.takeIf { block != null && it.kind != RefusalKind.UNAVAILABLE }
    if (specific != null) return named(specific).let { (title, hint) -> error(title, hint) }
    return when (block) {
        PlaybackBlock.BOT_WALL ->
            error("YouTube wants to confirm you're not a bot", "Reset the YouTube session, then try again.", reset = true)
        // Android words this by whether a VPN, Wi-Fi or mobile data is in use.
        PlaybackBlock.NETWORK_WALL ->
            error(
                "YouTube is blocking this network",
                "Try another network or turn off your VPN. You can also play through your own server, in Settings, Network.",
                reset = true,
            )
        PlaybackBlock.RATE_LIMITED ->
            error("YouTube is limiting this network", "Wait a while and try again, or switch networks.")
        PlaybackBlock.MEMBERS_OR_PAID ->
            error("Members-only or paid video", "This video needs a channel membership or a purchase on YouTube.")
        PlaybackBlock.REGION, PlaybackBlock.LOGIN_REQUIRED ->
            error("Sign-in required", "YouTube only plays this video for signed-in accounts.")
        null ->
            if (isGone || refusal != null) {
                named(refusal ?: YouTubeRefusal(RefusalKind.UNAVAILABLE)).let { (title, hint) -> error(title, hint) }
            } else {
                error("Failed to load video", youTubeSaid)
            }
    }
}

private fun named(refusal: YouTubeRefusal): Pair<String, String> =
    when (refusal.kind) {
        RefusalKind.PRIVATE -> "Private video" to "The owner of this video has set it to private."
        RefusalKind.AGE_RESTRICTED ->
            "Age-restricted content" to "This video is only available to signed-in users who have verified their age."
        RefusalKind.MEMBERS_ONLY -> "Members-only video" to "Join this channel on YouTube to watch it."
        RefusalKind.PAID -> "Paid / rental content" to "This video requires a purchase or rental on YouTube."
        RefusalKind.MUSIC_PREMIUM ->
            "YouTube Music Premium content" to "This track is only available to YouTube Music Premium subscribers."
        RefusalKind.ACCOUNT_TERMINATED -> "Channel has been terminated" to "This channel no longer exists on YouTube."
        RefusalKind.COPYRIGHT_REMOVED ->
            "Removed for copyright" to
                (refusal.claimant?.let { "$it asked YouTube to remove this video." }
                    ?: "A copyright owner asked YouTube to remove this video.")
        RefusalKind.UPLOADER_REMOVED -> "Removed by the uploader" to "The uploader deleted this video from YouTube."
        RefusalKind.POLICY_REMOVED -> "Removed by YouTube" to "YouTube removed this video for breaking its rules."
        RefusalKind.RECORDING_UNAVAILABLE ->
            "Recording not available" to "This live stream ended without a recording on YouTube."
        RefusalKind.UNAVAILABLE ->
            "Video not available" to "This video may have been deleted, made private, or removed by YouTube."
    }

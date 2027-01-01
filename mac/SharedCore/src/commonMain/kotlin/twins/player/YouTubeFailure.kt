package io.github.aedev.flow.player.stream.instance

/**
 * What YouTube's failure to give a video says about asking somebody else for it. The Mac has no
 * instance fallback yet; PlayabilityVerdict only needs the names.
 */
internal enum class YouTubeFailure {
    NETWORK,
    VIDEO,
    FINAL,
}

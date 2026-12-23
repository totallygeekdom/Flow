package io.github.aedev.flow.data.contentfilter.aislist

// Twin of AiListRepository for the reads the Shorts feed makes. The Mac app has no AI-channel
// lists yet, so nothing is blocked.
class AiListRepository {
    private val off =
        AiListMatcher(
            blockEnabled = false,
            warnEnabled = false,
            block = AiListSets.EMPTY,
            warn = AiListSets.EMPTY,
            exemptChannelIds = emptySet(),
            exemptHandles = emptySet(),
            index = null,
        )

    fun currentMatcher(): AiListMatcher = off
}

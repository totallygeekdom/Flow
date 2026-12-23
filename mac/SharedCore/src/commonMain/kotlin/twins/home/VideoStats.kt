package io.github.aedev.flow.data.stats

/** The Mac records no watch stats yet, so the Watched chip can't favour rewatched videos. */
class VideoStatsRecorder {
    class Month(val videoViews: Map<String, Int>)

    class Ledger(val months: Map<String, Month>)

    suspend fun snapshot(): Ledger = Ledger(emptyMap())
}

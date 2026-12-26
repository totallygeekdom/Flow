// Twin of the shape of app/.../data/recommendation/music/MusicStatsStorage.kt. Music mode isn't
// on the Mac yet, so a recap's music half is always empty.
package io.github.aedev.flow.data.recommendation.music

object MusicStatsStorage {
    data class SerializableMonth(
        val plays: Int = 0,
        val sessions: Int = 0,
        val listenedMs: Long = 0L,
        val artistPlays: Map<String, Int> = emptyMap(),
        val artistNames: Map<String, String> = emptyMap(),
        val trackPlays: Map<String, Int> = emptyMap(),
        val trackTitles: Map<String, String> = emptyMap(),
        val genrePlays: Map<String, Int> = emptyMap(),
        val discoveredArtists: List<String> = emptyList(),
        val dayPlays: Map<Int, Int> = emptyMap(),
        val hourPlays: Map<Int, Int> = emptyMap(),
        val dayMs: Map<Int, Long> = emptyMap(),
        val trackSkips: Map<String, Int> = emptyMap(),
        val artistSkips: Map<String, Int> = emptyMap(),
        val dislikedArtists: Map<String, Long> = emptyMap(),
        val blockedArtists: Map<String, Long> = emptyMap(),
        val trackArt: Map<String, String> = emptyMap(),
        val artistArt: Map<String, String> = emptyMap(),
    )

    data class SerializableStats(val months: Map<String, SerializableMonth> = emptyMap())
}

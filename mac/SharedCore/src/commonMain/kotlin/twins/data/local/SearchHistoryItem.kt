package io.github.aedev.flow.data.local

/**
 * The record types of data/local/SearchHistoryRepository.kt. The repository itself keeps its
 * list in Android's preferences; the Mac app keeps the same text in its own and runs the
 * shared rules over it (see FlowSearch).
 */
data class SearchHistoryItem(
    val id: String = "s" + kotlin.random.Random.nextLong().toULong().toString(16),
    val query: String,
    val timestamp: Long = 0L,
    val type: SearchType = SearchType.TEXT,
    val filters: SearchFilter? = null,
)

enum class SearchType {
    TEXT,
    VOICE,
    SUGGESTION,
}

package io.github.aedev.flow.utils

// Twin of formatDurationMillis in utils/FormatUtils.kt, which is otherwise Android's.
fun formatDurationMillis(
    millis: Long,
    padMinutes: Boolean = false,
): String {
    val total = (millis / 1000L).toInt()
    val hours = total / 3600
    val minutes = (total % 3600) / 60
    val secs = (total % 60).toString().padStart(2, '0')
    return when {
        hours > 0 -> "$hours:${minutes.toString().padStart(2, '0')}:$secs"
        padMinutes -> "${minutes.toString().padStart(2, '0')}:$secs"
        else -> "$minutes:$secs"
    }
}

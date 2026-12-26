package io.github.aedev.flow.shared.time

actual fun platformTimeZoneId(): String = java.time.ZoneId.systemDefault().id

actual fun platformUtcOffsetSeconds(id: String, epochMillis: Long): Int =
    java.time.ZoneId.of(id).rules.getOffset(java.time.Instant.ofEpochMilli(epochMillis)).totalSeconds

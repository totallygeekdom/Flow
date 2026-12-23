package io.github.aedev.flow.shared

/** The Mac's (or JVM's) preferred language as a BCP 47 tag, e.g. "en-US". */
internal expect fun platformLanguageTag(): String

/** The Mac's region, e.g. "US", or "" if unknown. */
internal expect fun platformCountry(): String

/** Writes to the system log, which keeps it even when the app isn't run from a terminal. */
internal expect fun platformLog(message: String)

package io.github.aedev.flow.shared

/** The Mac's (or JVM's) preferred language as a BCP 47 tag, e.g. "en-US". */
internal expect fun platformLanguageTag(): String

/** The Mac's region, e.g. "US", or "" if unknown. */
internal expect fun platformCountry(): String

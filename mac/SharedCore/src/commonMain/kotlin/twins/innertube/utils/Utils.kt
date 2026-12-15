// Mac twin of app/src/main/java/io/github/aedev/flow/innertube/utils/Utils.kt.
// Same code, with portable hex and SHA-1. Mirror upstream changes to that file here.
package io.github.aedev.flow.innertube.utils

import io.github.aedev.flow.shared.Sha1

// completed() for playlist and library pages is left out until YouTube.kt compiles for the Mac.

fun ByteArray.toHex(): String = joinToString(separator = "") { eachByte -> (eachByte.toInt() and 0xff).toString(16).padStart(2, '0') }

fun sha1(str: String): String = Sha1.digest(str.encodeToByteArray()).toHex()

fun parseCookieString(cookie: String): Map<String, String> =
    cookie
        .split("; ")
        .filter { it.isNotEmpty() }
        .mapNotNull { part ->
            val splitIndex = part.indexOf('=')
            if (splitIndex == -1) {
                null
            } else {
                part.substring(0, splitIndex) to part.substring(splitIndex + 1)
            }
        }.toMap()

fun String.parseTime(): Int? {
    try {
        val parts = split(":").map { it.toInt() }
        if (parts.size == 2) {
            return parts[0] * 60 + parts[1]
        }
        if (parts.size == 3) {
            return parts[0] * 3600 + parts[1] * 60 + parts[2]
        }
    } catch (e: Exception) {
        return null
    }
    return null
}

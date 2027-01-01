package io.github.aedev.flow.player.stream.instance

// InstanceUrls from Android's player/stream/instance/InstanceVideo.kt, on plain strings instead of
// OkHttp's HttpUrl, which leaves each url's own escaping as it was.

/** An instance's base address, as VideoInstance.normalizeUrl returns it. */
internal class InstanceBase(val url: String)

internal typealias HttpUrl = InstanceBase

/**
 * Keeps every stream on the instance. A googlevideo url is bound to the address that asked for it, which was the
 * instance's, so it would be refused here, and reaching googlevideo is what the user is avoiding.
 */
internal object InstanceUrls {
    private val Absolute = Regex("""^(https?)://([^/?#]*)([^#]*)""", RegexOption.IGNORE_CASE)

    private fun resolve(base: HttpUrl, url: String): String? {
        if (url.isBlank()) return null
        val found = Absolute.find(base.url) ?: return null
        val (scheme, authority, path) = found.destructured
        return when {
            Absolute.containsMatchIn(url) -> url
            url.startsWith("//") -> "$scheme:$url"
            url.startsWith("/") -> "$scheme://$authority$url"
            "://" in url -> null
            else -> "$scheme://$authority${path.substringBeforeLast('/', "")}/$url"
        }
    }

    private fun hostOf(url: String): String? =
        Absolute.find(url)?.groupValues?.get(2)?.substringAfterLast('@')?.substringBefore(':')?.lowercase()

    /**
     * [url] on the server at [base], as Invidious relays it: the same path and query, with the stream's own server in
     * `host`. Invidious writes the address its owner configured, which is not always the one that reaches it from here.
     */
    fun onInstance(base: HttpUrl, url: String): String? {
        val parsed = resolve(base, url) ?: return null
        val host = hostOf(parsed) ?: return null
        val tail = Absolute.find(parsed)?.groupValues?.get(3).orEmpty()
        val onBase = base.url + if (tail.startsWith("/")) tail else "/$tail"
        val query = tail.substringAfter('?', "")
        if (!isGoogleVideo(host) || query.split('&').any { it.startsWith("host=") }) return onBase
        return onBase + (if ('?' in onBase) "&" else "?") + "host=" + host
    }

    /** [url] unless it leaves the instance: Piped relays from a server of its own, named only in the url. */
    fun relayedOnly(base: HttpUrl, url: String): String? {
        val parsed = resolve(base, url) ?: return null
        val host = hostOf(parsed) ?: return null
        return parsed.takeUnless { isGoogleVideo(host) || host.endsWith("youtube.com") }
    }

    private fun isGoogleVideo(host: String) = host.endsWith(".googlevideo.com")
}

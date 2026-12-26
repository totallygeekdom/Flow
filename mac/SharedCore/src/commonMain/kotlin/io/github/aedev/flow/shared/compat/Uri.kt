package io.github.aedev.flow.shared.compat

/** The parts of java.net.URI the YouTube link parser reads. */
class URI(text: String) {
    val scheme: String?
    val rawAuthority: String?
    val host: String?
    val port: Int
    val userInfo: String?
    val rawPath: String?
    val rawQuery: String?
    val rawFragment: String?

    init {
        require(text.none { it.isWhitespace() || it in "<>\"{}|\\^`" }) { "Illegal character in URI: $text" }
        val match = requireNotNull(PARTS.matchEntire(text)) { "Not a URI: $text" }
        scheme = match.groups[2]?.value
        rawAuthority = match.groups[4]?.value
        val hostPort = rawAuthority?.substringAfterLast('@')
        userInfo = rawAuthority?.takeIf { '@' in it }?.substringBeforeLast('@')
        host = hostPort?.let { if (it.startsWith("[")) it.substringBefore(']') + "]" else it.substringBefore(':') }?.ifEmpty { null }
        port = hostPort?.takeIf { !it.startsWith("[") && ':' in it }?.substringAfter(':')?.toIntOrNull() ?: -1
        rawPath = match.groups[5]?.value
        rawQuery = match.groups[7]?.value
        rawFragment = match.groups[9]?.value
    }

    val path: String? get() = rawPath?.let(::percentDecode)
    val query: String? get() = rawQuery?.let(::percentDecode)
    val fragment: String? get() = rawFragment?.let(::percentDecode)

    private companion object {
        // RFC 3986, appendix B.
        val PARTS = Regex("""^(([^:/?#]+):)?(//([^/?#]*))?([^?#]*)(\?([^#]*))?(#(.*))?$""")

        fun percentDecode(text: String): String = URLDecoder.decode(text.replace("+", "%2B"))
    }
}

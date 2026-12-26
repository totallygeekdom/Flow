// A small stand-in for Android's XmlPullParser, enough for YouTube's RSS feeds: elements by their
// local name, attributes, text, CDATA and entities. It doesn't read DTDs.
package io.github.aedev.flow.shared.compat

class StringReader(val text: String)

interface XmlPullParser {
    val eventType: Int

    /** The element's name without its namespace prefix, or null between elements. */
    val name: String?

    fun next(): Int

    /** The text of a [TEXT] event. */
    val text: String

    /** The text inside the current element, leaving the parser on its end tag. */
    fun nextText(): String

    fun getAttributeValue(namespace: String?, name: String): String?

    fun setInput(reader: StringReader)

    companion object {
        const val START_DOCUMENT = 0
        const val END_DOCUMENT = 1
        const val START_TAG = 2
        const val END_TAG = 3
        const val TEXT = 4
    }
}

class XmlPullParserException(message: String) : Exception(message)

class XmlPullParserFactory private constructor() {
    var isNamespaceAware = false

    fun newPullParser(): XmlPullParser = SimpleXmlParser()

    companion object {
        fun newInstance() = XmlPullParserFactory()
    }
}

private class SimpleXmlParser : XmlPullParser {
    private var input = ""
    private var at = 0
    private var attributes = emptyMap<String, String>()
    private val open = ArrayList<String>()

    /** Set after a self-closing tag, whose end tag comes next. */
    private var closing = false
    override var text = ""
        private set

    override var eventType = XmlPullParser.START_DOCUMENT
        private set
    override var name: String? = null
        private set

    override fun setInput(reader: StringReader) {
        input = reader.text
        at = 0
    }

    override fun getAttributeValue(namespace: String?, name: String): String? = attributes[name]

    override fun next(): Int {
        attributes = emptyMap()
        if (closing) {
            closing = false
            return end(open.removeLast())
        }
        while (at < input.length) {
            if (input[at] != '<') {
                val stop = input.indexOf('<', at).let { if (it < 0) input.length else it }
                val raw = input.substring(at, stop)
                at = stop
                if (open.isEmpty() && raw.isBlank()) continue
                return text(decode(raw))
            }
            when {
                input.startsWith("<!--", at) -> skipPast("-->")
                input.startsWith("<![CDATA[", at) -> {
                    val start = at + 9
                    skipPast("]]>")
                    return text(input.substring(start, at - 3))
                }
                input.startsWith("<?", at) -> skipPast("?>")
                input.startsWith("<!", at) -> skipPast(">")
                input.startsWith("</", at) -> {
                    val start = at + 2
                    skipPast(">")
                    val closed = localName(input.substring(start, at - 1).trim())
                    val expected = open.removeLastOrNull()
                    if (expected != closed) throw XmlPullParserException("</$closed> doesn't close <$expected>")
                    return end(closed)
                }
                else -> return startTag()
            }
        }
        if (open.isNotEmpty()) throw XmlPullParserException("The document ends inside <${open.last()}>")
        name = null
        eventType = XmlPullParser.END_DOCUMENT
        return eventType
    }

    override fun nextText(): String {
        if (eventType != XmlPullParser.START_TAG) throw XmlPullParserException("Not on a start tag")
        val found = StringBuilder()
        while (next() == XmlPullParser.TEXT) found.append(text)
        if (eventType != XmlPullParser.END_TAG) throw XmlPullParserException("Expected only text")
        return found.toString()
    }

    private fun text(value: String): Int {
        text = value
        name = null
        eventType = XmlPullParser.TEXT
        return eventType
    }

    private fun end(tag: String): Int {
        name = tag
        eventType = XmlPullParser.END_TAG
        return eventType
    }

    private fun startTag(): Int {
        at++
        val start = at
        while (at < input.length && !input[at].isWhitespace() && input[at] != '/' && input[at] != '>') at++
        val tag = localName(input.substring(start, at))
        val found = HashMap<String, String>()
        while (true) {
            skipSpace()
            if (at >= input.length) throw XmlPullParserException("The document ends inside <$tag>")
            if (input[at] == '>') {
                at++
                break
            }
            if (input.startsWith("/>", at)) {
                at += 2
                closing = true
                break
            }
            val nameStart = at
            val equals = input.indexOf('=', at)
            if (equals < 0) throw XmlPullParserException("Bad attribute in <$tag>")
            at = equals + 1
            skipSpace()
            val quote = input.getOrNull(at)
            if (quote != '"' && quote != '\'') throw XmlPullParserException("Unquoted attribute in <$tag>")
            val close = input.indexOf(quote, at + 1)
            if (close < 0) throw XmlPullParserException("Unclosed attribute in <$tag>")
            found[localName(input.substring(nameStart, equals).trim())] = decode(input.substring(at + 1, close))
            at = close + 1
        }
        open.add(tag)
        attributes = found
        name = tag
        eventType = XmlPullParser.START_TAG
        return eventType
    }

    private fun localName(qualified: String): String = qualified.substringAfter(':')

    private fun skipSpace() {
        while (at < input.length && input[at].isWhitespace()) at++
    }

    private fun skipPast(marker: String) {
        val found = input.indexOf(marker, at)
        if (found < 0) throw XmlPullParserException("Missing $marker")
        at = found + marker.length
    }

    private fun decode(raw: String): String {
        if ('&' !in raw) return raw
        return ENTITY.replace(raw) { match ->
            val body = match.groupValues[1]
            when (body) {
                "amp" -> "&"
                "lt" -> "<"
                "gt" -> ">"
                "quot" -> "\""
                "apos" -> "'"
                else -> {
                    val code =
                        if (body.startsWith("#x")) body.drop(2).toIntOrNull(16) else body.drop(1).toIntOrNull()
                    code?.let(::codePoint) ?: match.value
                }
            }
        }
    }

    private fun codePoint(code: Int): String? =
        when {
            code in 0..0xFFFF -> code.toChar().toString()
            code <= 0x10FFFF -> {
                val offset = code - 0x10000
                charArrayOf((0xD800 + (offset shr 10)).toChar(), (0xDC00 + (offset and 0x3FF)).toChar()).concatToString()
            }
            else -> null
        }

    private companion object {
        val ENTITY = Regex("&(amp|lt|gt|quot|apos|#x[0-9a-fA-F]+|#[0-9]+);")
    }
}

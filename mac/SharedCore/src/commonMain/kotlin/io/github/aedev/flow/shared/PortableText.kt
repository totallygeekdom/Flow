package io.github.aedev.flow.shared

// Plain-Kotlin stand-ins for the java.lang / java.math pieces that patched Android files call.

/** Character.isSpaceChar. */
internal fun Char.isSpaceChar(): Boolean =
    category == CharCategory.SPACE_SEPARATOR || category == CharCategory.LINE_SEPARATOR ||
        category == CharCategory.PARAGRAPH_SEPARATOR

/** Character.UnicodeScript HAN or HANGUL, for the Basic Multilingual Plane. */
internal fun Char.isHanOrHangul(): Boolean =
    this in '⺀'..'⿟' || this == '々' || this == '〇' || this in '〡'..'〩' ||
        this in '〸'..'〻' || this in '㐀'..'䶿' || this in '一'..'鿿' ||
        this in '豈'..'﫿' || this in 'ᄀ'..'ᇿ' || this in 'ㄱ'..'ㆎ' ||
        this in 'ꥠ'..'꥿' || this in '가'..'퟿' || this in 'ﾠ'..'ￜ'

/** An exact decimal ("2.4") for count parsing: its digits and how many sit after the point. */
internal class Decimal(private val digits: Long, private val scale: Int) {
    /** The value times [multiplier], cut to a whole number like BigDecimal.toLong(); null on overflow. */
    fun times(multiplier: Long): Long? {
        if (scale > 18) return null
        var divisor = 1L
        repeat(scale) { divisor *= 10 }
        val whole = digits / divisor
        val fraction = digits % divisor
        if (multiplier != 0L && (whole > Long.MAX_VALUE / multiplier || fraction > Long.MAX_VALUE / multiplier)) return null
        return whole * multiplier + fraction * multiplier / divisor
    }

    companion object {
        fun parse(text: String): Decimal? {
            val point = text.indexOf('.')
            val digits = text.replace(".", "")
            if (digits.isEmpty() || digits.length > 18 || !digits.all(Char::isDigit)) return null
            return Decimal(digits.toLong(), if (point < 0) 0 else text.length - point - 1)
        }
    }
}

/** The parts of java.io.ByteArrayOutputStream that ProtobufWriter uses. */
internal class GrowableBytes(capacity: Int) {
    private var bytes = ByteArray(capacity)
    private var count = 0

    fun write(byte: Int) {
        ensure(1)
        bytes[count++] = byte.toByte()
    }

    fun write(data: ByteArray) {
        ensure(data.size)
        data.copyInto(bytes, count)
        count += data.size
    }

    fun toByteArray(): ByteArray = bytes.copyOf(count)

    private fun ensure(extra: Int) {
        if (count + extra > bytes.size) bytes = bytes.copyOf(maxOf(bytes.size * 2, count + extra))
    }
}

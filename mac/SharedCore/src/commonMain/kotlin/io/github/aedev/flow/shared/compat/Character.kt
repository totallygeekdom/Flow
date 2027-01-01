package io.github.aedev.flow.shared.compat

/**
 * `java.lang.Character`'s code point helpers. Categories come from Kotlin's own Unicode
 * tables (CharCategory uses Java's numbering), so BMP characters match the JVM exactly.
 * Supplementary code points (emoji, rare CJK) fall back to block ranges.
 */
object Character {
    fun isSurrogate(char: Char): Boolean = char in '\uD800'..'\uDFFF'

    const val UNASSIGNED: Byte = 0
    const val UPPERCASE_LETTER: Byte = 1
    const val LOWERCASE_LETTER: Byte = 2
    const val TITLECASE_LETTER: Byte = 3
    const val MODIFIER_LETTER: Byte = 4
    const val OTHER_LETTER: Byte = 5
    const val NON_SPACING_MARK: Byte = 6
    const val ENCLOSING_MARK: Byte = 7
    const val COMBINING_SPACING_MARK: Byte = 8
    const val DECIMAL_DIGIT_NUMBER: Byte = 9
    const val LETTER_NUMBER: Byte = 10
    const val OTHER_NUMBER: Byte = 11
    const val SPACE_SEPARATOR: Byte = 12
    const val LINE_SEPARATOR: Byte = 13
    const val PARAGRAPH_SEPARATOR: Byte = 14
    const val CONTROL: Byte = 15
    const val FORMAT: Byte = 16
    const val PRIVATE_USE: Byte = 18
    const val SURROGATE: Byte = 19
    const val DASH_PUNCTUATION: Byte = 20
    const val START_PUNCTUATION: Byte = 21
    const val END_PUNCTUATION: Byte = 22
    const val CONNECTOR_PUNCTUATION: Byte = 23
    const val OTHER_PUNCTUATION: Byte = 24
    const val MATH_SYMBOL: Byte = 25
    const val CURRENCY_SYMBOL: Byte = 26
    const val MODIFIER_SYMBOL: Byte = 27
    const val OTHER_SYMBOL: Byte = 28
    const val INITIAL_QUOTE_PUNCTUATION: Byte = 29
    const val FINAL_QUOTE_PUNCTUATION: Byte = 30

    fun getType(c: Char): Int = c.category.javaValue()

    fun getType(codePoint: Int): Int =
        if (codePoint < 0x10000) codePoint.toChar().category.javaValue() else supplementaryType(codePoint).toInt()

    // CharCategory.value is JVM-only. The common enum lists the categories in Java's order,
    // except that Java skips 17.
    private fun CharCategory.javaValue(): Int = if (ordinal >= 17) ordinal + 1 else ordinal

    fun isLetter(codePoint: Int): Boolean = getType(codePoint) in UPPERCASE_LETTER..OTHER_LETTER

    fun isUpperCase(codePoint: Int): Boolean = codePoint < 0x10000 && codePoint.toChar().isUpperCase()

    fun isLowerCase(codePoint: Int): Boolean = codePoint < 0x10000 && codePoint.toChar().isLowerCase()

    fun isTitleCase(codePoint: Int): Boolean = codePoint < 0x10000 && codePoint.toChar().isTitleCase()

    fun isLetterOrDigit(codePoint: Int): Boolean = isLetter(codePoint) || getType(codePoint) == DECIMAL_DIGIT_NUMBER.toInt()

    fun digit(c: Char, radix: Int): Int = c.digitToIntOrNull(radix) ?: -1

    fun charCount(codePoint: Int): Int = if (codePoint >= 0x10000) 2 else 1

    fun codePointAt(text: CharSequence, index: Int): Int {
        val high = text[index]
        if (high.isHighSurrogate() && index + 1 < text.length) {
            val low = text[index + 1]
            if (low.isLowSurrogate()) return toCodePoint(high, low)
        }
        return high.code
    }

    fun codePointBefore(text: CharSequence, index: Int): Int {
        val low = text[index - 1]
        if (low.isLowSurrogate() && index - 2 >= 0) {
            val high = text[index - 2]
            if (high.isHighSurrogate()) return toCodePoint(high, low)
        }
        return low.code
    }

    fun toCodePoint(high: Char, low: Char): Int = ((high.code - 0xD800) shl 10) + (low.code - 0xDC00) + 0x10000

    private fun supplementaryType(cp: Int): Byte =
        when (cp) {
            in 0x1F3FB..0x1F3FF -> MODIFIER_SYMBOL
            in 0x1F000..0x1FAFF -> OTHER_SYMBOL
            in 0x1D400..0x1D7FF -> UPPERCASE_LETTER
            in 0xE0000..0xE007F -> FORMAT
            in 0xE0100..0xE01EF -> NON_SPACING_MARK
            in 0xF0000..0x10FFFF -> PRIVATE_USE
            in 0x20000..0x3FFFF -> OTHER_LETTER
            in 0x10000..0x1FFFF -> OTHER_LETTER
            else -> UNASSIGNED
        }

    /**
     * The scripts FlowNeuro tells apart. Every other script reads as COMMON, so only these
     * names can be compared with the JVM's answer.
     */
    enum class UnicodeScript {
        COMMON, INHERITED, LATIN, GREEK, CYRILLIC, ARMENIAN, HEBREW, ARABIC, DEVANAGARI, BENGALI, TAMIL,
        THAI, LAO, TIBETAN, MYANMAR, GEORGIAN, HANGUL, KHMER, HIRAGANA, KATAKANA, HAN, UNKNOWN;

        companion object {
            fun of(cp: Int): UnicodeScript {
                if (cp !in 0..0x10FFFF) return UNKNOWN
                var low = 0
                var high = SCRIPT_RANGES.size / 3 - 1
                while (low <= high) {
                    val mid = (low + high) ushr 1
                    when {
                        cp < SCRIPT_RANGES[mid * 3] -> high = mid - 1
                        cp > SCRIPT_RANGES[mid * 3 + 1] -> low = mid + 1
                        else -> return entries[SCRIPT_RANGES[mid * 3 + 2] + 1]
                    }
                }
                return COMMON
            }
        }
    }

    /**
     * (first, last, script) runs, generated from the JDK 21 tables with mac/SharedCore's
     * jvmTest scriptsMatchJava as the check. The script is UnicodeScript's ordinal minus one.
     */
    private val SCRIPT_RANGES =
        intArrayOf(
            0x41, 0x5A, 1,
            0x61, 0x7A, 1,
            0xAA, 0xAA, 1,
            0xBA, 0xBA, 1,
            0xC0, 0xD6, 1,
            0xD8, 0xF6, 1,
            0xF8, 0x2B8, 1,
            0x2E0, 0x2E4, 1,
            0x300, 0x36F, 0,
            0x370, 0x373, 2,
            0x375, 0x377, 2,
            0x37A, 0x37D, 2,
            0x37F, 0x37F, 2,
            0x384, 0x384, 2,
            0x386, 0x386, 2,
            0x388, 0x38A, 2,
            0x38C, 0x38C, 2,
            0x38E, 0x3A1, 2,
            0x3A3, 0x3E1, 2,
            0x3F0, 0x3FF, 2,
            0x400, 0x484, 3,
            0x485, 0x486, 0,
            0x487, 0x52F, 3,
            0x531, 0x556, 4,
            0x559, 0x58A, 4,
            0x58D, 0x58F, 4,
            0x591, 0x5C7, 5,
            0x5D0, 0x5EA, 5,
            0x5EF, 0x5F4, 5,
            0x600, 0x604, 6,
            0x606, 0x60B, 6,
            0x60D, 0x61A, 6,
            0x61C, 0x61E, 6,
            0x620, 0x63F, 6,
            0x641, 0x64A, 6,
            0x64B, 0x655, 0,
            0x656, 0x66F, 6,
            0x670, 0x670, 0,
            0x671, 0x6DC, 6,
            0x6DE, 0x6FF, 6,
            0x750, 0x77F, 6,
            0x870, 0x88E, 6,
            0x890, 0x891, 6,
            0x898, 0x8E1, 6,
            0x8E3, 0x8FF, 6,
            0x900, 0x950, 7,
            0x951, 0x954, 0,
            0x955, 0x963, 7,
            0x966, 0x97F, 7,
            0x980, 0x983, 8,
            0x985, 0x98C, 8,
            0x98F, 0x990, 8,
            0x993, 0x9A8, 8,
            0x9AA, 0x9B0, 8,
            0x9B2, 0x9B2, 8,
            0x9B6, 0x9B9, 8,
            0x9BC, 0x9C4, 8,
            0x9C7, 0x9C8, 8,
            0x9CB, 0x9CE, 8,
            0x9D7, 0x9D7, 8,
            0x9DC, 0x9DD, 8,
            0x9DF, 0x9E3, 8,
            0x9E6, 0x9FE, 8,
            0xB82, 0xB83, 9,
            0xB85, 0xB8A, 9,
            0xB8E, 0xB90, 9,
            0xB92, 0xB95, 9,
            0xB99, 0xB9A, 9,
            0xB9C, 0xB9C, 9,
            0xB9E, 0xB9F, 9,
            0xBA3, 0xBA4, 9,
            0xBA8, 0xBAA, 9,
            0xBAE, 0xBB9, 9,
            0xBBE, 0xBC2, 9,
            0xBC6, 0xBC8, 9,
            0xBCA, 0xBCD, 9,
            0xBD0, 0xBD0, 9,
            0xBD7, 0xBD7, 9,
            0xBE6, 0xBFA, 9,
            0xE01, 0xE3A, 10,
            0xE40, 0xE5B, 10,
            0xE81, 0xE82, 11,
            0xE84, 0xE84, 11,
            0xE86, 0xE8A, 11,
            0xE8C, 0xEA3, 11,
            0xEA5, 0xEA5, 11,
            0xEA7, 0xEBD, 11,
            0xEC0, 0xEC4, 11,
            0xEC6, 0xEC6, 11,
            0xEC8, 0xECE, 11,
            0xED0, 0xED9, 11,
            0xEDC, 0xEDF, 11,
            0xF00, 0xF47, 12,
            0xF49, 0xF6C, 12,
            0xF71, 0xF97, 12,
            0xF99, 0xFBC, 12,
            0xFBE, 0xFCC, 12,
            0xFCE, 0xFD4, 12,
            0xFD9, 0xFDA, 12,
            0x1000, 0x109F, 13,
            0x10A0, 0x10C5, 14,
            0x10C7, 0x10C7, 14,
            0x10CD, 0x10CD, 14,
            0x10D0, 0x10FA, 14,
            0x10FC, 0x10FF, 14,
            0x1100, 0x11FF, 15,
            0x1780, 0x17DD, 16,
            0x17E0, 0x17E9, 16,
            0x17F0, 0x17F9, 16,
            0x19E0, 0x19FF, 16,
            0x1AB0, 0x1ACE, 0,
            0x1C80, 0x1C88, 3,
            0x1C90, 0x1CBA, 14,
            0x1CBD, 0x1CBF, 14,
            0x1CD0, 0x1CD2, 0,
            0x1CD4, 0x1CE0, 0,
            0x1CE2, 0x1CE8, 0,
            0x1CED, 0x1CED, 0,
            0x1CF4, 0x1CF4, 0,
            0x1CF8, 0x1CF9, 0,
            0x1D00, 0x1D25, 1,
            0x1D26, 0x1D2A, 2,
            0x1D2B, 0x1D2B, 3,
            0x1D2C, 0x1D5C, 1,
            0x1D5D, 0x1D61, 2,
            0x1D62, 0x1D65, 1,
            0x1D66, 0x1D6A, 2,
            0x1D6B, 0x1D77, 1,
            0x1D78, 0x1D78, 3,
            0x1D79, 0x1DBE, 1,
            0x1DBF, 0x1DBF, 2,
            0x1DC0, 0x1DFF, 0,
            0x1E00, 0x1EFF, 1,
            0x1F00, 0x1F15, 2,
            0x1F18, 0x1F1D, 2,
            0x1F20, 0x1F45, 2,
            0x1F48, 0x1F4D, 2,
            0x1F50, 0x1F57, 2,
            0x1F59, 0x1F59, 2,
            0x1F5B, 0x1F5B, 2,
            0x1F5D, 0x1F5D, 2,
            0x1F5F, 0x1F7D, 2,
            0x1F80, 0x1FB4, 2,
            0x1FB6, 0x1FC4, 2,
            0x1FC6, 0x1FD3, 2,
            0x1FD6, 0x1FDB, 2,
            0x1FDD, 0x1FEF, 2,
            0x1FF2, 0x1FF4, 2,
            0x1FF6, 0x1FFE, 2,
            0x200C, 0x200D, 0,
            0x2071, 0x2071, 1,
            0x207F, 0x207F, 1,
            0x2090, 0x209C, 1,
            0x20D0, 0x20F0, 0,
            0x2126, 0x2126, 2,
            0x212A, 0x212B, 1,
            0x2132, 0x2132, 1,
            0x214E, 0x214E, 1,
            0x2160, 0x2188, 1,
            0x2C60, 0x2C7F, 1,
            0x2D00, 0x2D25, 14,
            0x2D27, 0x2D27, 14,
            0x2D2D, 0x2D2D, 14,
            0x2DE0, 0x2DFF, 3,
            0x2E80, 0x2E99, 19,
            0x2E9B, 0x2EF3, 19,
            0x2F00, 0x2FD5, 19,
            0x3005, 0x3005, 19,
            0x3007, 0x3007, 19,
            0x3021, 0x3029, 19,
            0x302A, 0x302D, 0,
            0x302E, 0x302F, 15,
            0x3038, 0x303B, 19,
            0x3041, 0x3096, 17,
            0x3099, 0x309A, 0,
            0x309D, 0x309F, 17,
            0x30A1, 0x30FA, 18,
            0x30FD, 0x30FF, 18,
            0x3131, 0x318E, 15,
            0x31F0, 0x31FF, 18,
            0x3200, 0x321E, 15,
            0x3260, 0x327E, 15,
            0x32D0, 0x32FE, 18,
            0x3300, 0x3357, 18,
            0x3400, 0x4DBF, 19,
            0x4E00, 0x9FFF, 19,
            0xA640, 0xA69F, 3,
            0xA722, 0xA787, 1,
            0xA78B, 0xA7CA, 1,
            0xA7D0, 0xA7D1, 1,
            0xA7D3, 0xA7D3, 1,
            0xA7D5, 0xA7D9, 1,
            0xA7F2, 0xA7FF, 1,
            0xA8E0, 0xA8FF, 7,
            0xA960, 0xA97C, 15,
            0xA9E0, 0xA9FE, 13,
            0xAA60, 0xAA7F, 13,
            0xAB30, 0xAB5A, 1,
            0xAB5C, 0xAB64, 1,
            0xAB65, 0xAB65, 2,
            0xAB66, 0xAB69, 1,
            0xAC00, 0xD7A3, 15,
            0xD7B0, 0xD7C6, 15,
            0xD7CB, 0xD7FB, 15,
            0xF900, 0xFA6D, 19,
            0xFA70, 0xFAD9, 19,
            0xFB00, 0xFB06, 1,
            0xFB13, 0xFB17, 4,
            0xFB1D, 0xFB36, 5,
            0xFB38, 0xFB3C, 5,
            0xFB3E, 0xFB3E, 5,
            0xFB40, 0xFB41, 5,
            0xFB43, 0xFB44, 5,
            0xFB46, 0xFB4F, 5,
            0xFB50, 0xFBC2, 6,
            0xFBD3, 0xFD3D, 6,
            0xFD40, 0xFD8F, 6,
            0xFD92, 0xFDC7, 6,
            0xFDCF, 0xFDCF, 6,
            0xFDF0, 0xFDFF, 6,
            0xFE00, 0xFE0F, 0,
            0xFE20, 0xFE2D, 0,
            0xFE2E, 0xFE2F, 3,
            0xFE70, 0xFE74, 6,
            0xFE76, 0xFEFC, 6,
            0xFF21, 0xFF3A, 1,
            0xFF41, 0xFF5A, 1,
            0xFF66, 0xFF6F, 18,
            0xFF71, 0xFF9D, 18,
            0xFFA0, 0xFFBE, 15,
            0xFFC2, 0xFFC7, 15,
            0xFFCA, 0xFFCF, 15,
            0xFFD2, 0xFFD7, 15,
            0xFFDA, 0xFFDC, 15,
            0x10140, 0x1018E, 2,
            0x101A0, 0x101A0, 2,
            0x101FD, 0x101FD, 0,
            0x102E0, 0x102E0, 0,
            0x10780, 0x10785, 1,
            0x10787, 0x107B0, 1,
            0x107B2, 0x107BA, 1,
            0x10E60, 0x10E7E, 6,
            0x10EFD, 0x10EFF, 6,
            0x1133B, 0x1133B, 0,
            0x11B00, 0x11B09, 7,
            0x11FC0, 0x11FF1, 9,
            0x11FFF, 0x11FFF, 9,
            0x16FE2, 0x16FE3, 19,
            0x16FF0, 0x16FF1, 19,
            0x1AFF0, 0x1AFF3, 18,
            0x1AFF5, 0x1AFFB, 18,
            0x1AFFD, 0x1AFFE, 18,
            0x1B000, 0x1B000, 18,
            0x1B001, 0x1B11F, 17,
            0x1B120, 0x1B122, 18,
            0x1B132, 0x1B132, 17,
            0x1B150, 0x1B152, 17,
            0x1B155, 0x1B155, 18,
            0x1B164, 0x1B167, 18,
            0x1CF00, 0x1CF2D, 0,
            0x1CF30, 0x1CF46, 0,
            0x1D167, 0x1D169, 0,
            0x1D17B, 0x1D182, 0,
            0x1D185, 0x1D18B, 0,
            0x1D1AA, 0x1D1AD, 0,
            0x1D200, 0x1D245, 2,
            0x1DF00, 0x1DF1E, 1,
            0x1DF25, 0x1DF2A, 1,
            0x1E030, 0x1E06D, 3,
            0x1E08F, 0x1E08F, 3,
            0x1EE00, 0x1EE03, 6,
            0x1EE05, 0x1EE1F, 6,
            0x1EE21, 0x1EE22, 6,
            0x1EE24, 0x1EE24, 6,
            0x1EE27, 0x1EE27, 6,
            0x1EE29, 0x1EE32, 6,
            0x1EE34, 0x1EE37, 6,
            0x1EE39, 0x1EE39, 6,
            0x1EE3B, 0x1EE3B, 6,
            0x1EE42, 0x1EE42, 6,
            0x1EE47, 0x1EE47, 6,
            0x1EE49, 0x1EE49, 6,
            0x1EE4B, 0x1EE4B, 6,
            0x1EE4D, 0x1EE4F, 6,
            0x1EE51, 0x1EE52, 6,
            0x1EE54, 0x1EE54, 6,
            0x1EE57, 0x1EE57, 6,
            0x1EE59, 0x1EE59, 6,
            0x1EE5B, 0x1EE5B, 6,
            0x1EE5D, 0x1EE5D, 6,
            0x1EE5F, 0x1EE5F, 6,
            0x1EE61, 0x1EE62, 6,
            0x1EE64, 0x1EE64, 6,
            0x1EE67, 0x1EE6A, 6,
            0x1EE6C, 0x1EE72, 6,
            0x1EE74, 0x1EE77, 6,
            0x1EE79, 0x1EE7C, 6,
            0x1EE7E, 0x1EE7E, 6,
            0x1EE80, 0x1EE89, 6,
            0x1EE8B, 0x1EE9B, 6,
            0x1EEA1, 0x1EEA3, 6,
            0x1EEA5, 0x1EEA9, 6,
            0x1EEAB, 0x1EEBB, 6,
            0x1EEF0, 0x1EEF1, 6,
            0x1F200, 0x1F200, 17,
            0x20000, 0x2A6DF, 19,
            0x2A700, 0x2B739, 19,
            0x2B740, 0x2B81D, 19,
            0x2B820, 0x2CEA1, 19,
            0x2CEB0, 0x2EBE0, 19,
            0x2F800, 0x2FA1D, 19,
            0x30000, 0x3134A, 19,
            0x31350, 0x323AF, 19,
            0xE0100, 0xE01EF, 0,
        )
}

/** `String.codePointAt` and friends. */
fun CharSequence.codePointAt(index: Int): Int = Character.codePointAt(this, index)

fun CharSequence.codePointBefore(index: Int): Int = Character.codePointBefore(this, index)

fun CharSequence.codePointCount(beginIndex: Int, endIndex: Int): Int {
    var count = 0
    var i = beginIndex
    while (i < endIndex) {
        i += Character.charCount(codePointAt(i)).coerceAtMost(endIndex - i)
        count++
    }
    return count
}

fun StringBuilder.appendCodePoint(codePoint: Int): StringBuilder {
    if (codePoint < 0x10000) return append(codePoint.toChar())
    val offset = codePoint - 0x10000
    append((0xD800 + (offset shr 10)).toChar())
    return append((0xDC00 + (offset and 0x3FF)).toChar())
}

/** `String(int[] codePoints, offset, count)`. */
fun codePointString(codePoints: IntArray, offset: Int, count: Int): String {
    val out = StringBuilder(count)
    for (i in offset until offset + count) out.appendCodePoint(codePoints[i])
    return out.toString()
}

/** The code points of [text], for `text.codePoints()` in Java. */
fun codePointList(text: CharSequence): List<Int> {
    val out = ArrayList<Int>(text.length)
    var i = 0
    while (i < text.length) {
        val point = text.codePointAt(i)
        out += point
        i += Character.charCount(point)
    }
    return out
}

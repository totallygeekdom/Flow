package io.github.aedev.flow.shared.compat

/** `java.text.Normalizer`, backed by the platform (Foundation on the Mac). */
object Normalizer {
    enum class Form { NFC, NFD, NFKC, NFKD }

    fun normalize(text: CharSequence, form: Form): String = platformNormalize(text.toString(), form)
}

internal expect fun platformNormalize(text: String, form: Normalizer.Form): String

/** `java.text.BreakIterator.getWordInstance()`: word and gap boundaries from the platform. */
class BreakIterator private constructor() {
    private var boundaries = intArrayOf(0)
    private var position = 0

    fun setText(text: String) {
        boundaries = platformWordBoundaries(text)
        position = 0
    }

    fun first(): Int {
        position = 0
        return boundaries[0]
    }

    fun next(): Int {
        if (position + 1 >= boundaries.size) return DONE
        position++
        return boundaries[position]
    }

    companion object {
        const val DONE = -1

        @Suppress("UNUSED_PARAMETER")
        fun getWordInstance(locale: Locale): BreakIterator = BreakIterator()
    }
}

/** Every boundary in [text], 0 and text.length included, in order. */
internal expect fun platformWordBoundaries(text: String): IntArray

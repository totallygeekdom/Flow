package io.github.aedev.flow.shared.compat

internal actual fun platformNormalize(text: String, form: Normalizer.Form): String =
    java.text.Normalizer.normalize(text, java.text.Normalizer.Form.valueOf(form.name))

internal actual fun platformWordBoundaries(text: String): IntArray {
    val breaks = java.text.BreakIterator.getWordInstance(java.util.Locale.ROOT)
    breaks.setText(text)
    val out = ArrayList<Int>()
    var at = breaks.first()
    while (at != java.text.BreakIterator.DONE) {
        out += at
        at = breaks.next()
    }
    return out.toIntArray()
}

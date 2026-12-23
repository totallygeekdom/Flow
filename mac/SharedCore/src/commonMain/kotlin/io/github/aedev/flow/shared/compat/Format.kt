package io.github.aedev.flow.shared.compat

/**
 * The String.format patterns the YouTube code uses: %c, %d, %s, %x, %f with flags "0", "-", ","
 * and a width or precision, plus %%. Anything else is copied through as written.
 */
fun String.format(vararg args: Any?): String {
    val spec = Regex("""%([-0,]*)(\d+)?(?:\.(\d+))?([cdsxXf%])""")
    var next = 0
    return spec.replace(this) { match ->
        val (flags, width, precision, conversion) = match.destructured
        if (conversion == "%") return@replace "%"
        val arg = args.getOrNull(next++)
        var body = when (conversion) {
            "d" -> (arg as? Number)?.toLong()?.let { n ->
                if (',' in flags) n.toString().reversed().chunked(3).joinToString(",").reversed().replace("-,", "-") else n.toString()
            } ?: arg.toString()
            "x" -> (arg as? Number)?.toLong()?.toString(16) ?: arg.toString()
            "X" -> (arg as? Number)?.toLong()?.toString(16)?.uppercase() ?: arg.toString()
            "f" -> (arg as? Number)?.toDouble()?.let { fixed(it, precision.toIntOrNull() ?: 6) } ?: arg.toString()
            else -> arg.toString()
        }
        val w = width.toIntOrNull() ?: 0
        body = when {
            '-' in flags -> body.padEnd(w)
            '0' in flags && conversion != "s" ->
                if (body.startsWith("-")) "-" + body.drop(1).padStart(w - 1, '0') else body.padStart(w, '0')
            else -> body.padStart(w)
        }
        body
    }
}

/** `format(locale, args)`: every pattern here formats the same in any locale. */
fun String.format(locale: Locale, vararg args: Any?): String = format(*args)

private fun fixed(value: Double, digits: Int): String {
    if (value.isNaN() || value.isInfinite()) return value.toString()
    var scale = 1.0
    repeat(digits) { scale *= 10 }
    val rounded = kotlin.math.round(kotlin.math.abs(value) * scale).toLong()
    val whole = rounded / scale.toLong()
    val fraction = (rounded % scale.toLong()).toString().padStart(digits, '0')
    val sign = if (value < 0 && rounded != 0L) "-" else ""
    return if (digits == 0) "$sign$whole" else "$sign$whole.$fraction"
}

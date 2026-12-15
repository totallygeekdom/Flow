package io.github.aedev.flow.shared.compat

import kotlinx.cinterop.BetaInteropApi
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.useContents
import platform.Foundation.NSMakeRange
import platform.Foundation.NSString
import platform.Foundation.NSStringEnumerationByWords
import platform.Foundation.create
import platform.Foundation.decomposedStringWithCanonicalMapping
import platform.Foundation.decomposedStringWithCompatibilityMapping
import platform.Foundation.enumerateSubstringsInRange
import platform.Foundation.precomposedStringWithCanonicalMapping
import platform.Foundation.precomposedStringWithCompatibilityMapping

@OptIn(BetaInteropApi::class)
internal actual fun platformNormalize(text: String, form: Normalizer.Form): String {
    val ns = NSString.create(string = text)
    return when (form) {
        Normalizer.Form.NFC -> ns.precomposedStringWithCanonicalMapping
        Normalizer.Form.NFD -> ns.decomposedStringWithCanonicalMapping
        Normalizer.Form.NFKC -> ns.precomposedStringWithCompatibilityMapping
        Normalizer.Form.NFKD -> ns.decomposedStringWithCompatibilityMapping
    }
}

/**
 * Foundation only reports the words, so the gaps between them become segments of their
 * own, which is what java.text.BreakIterator returns too.
 */
@OptIn(BetaInteropApi::class, ExperimentalForeignApi::class)
internal actual fun platformWordBoundaries(text: String): IntArray {
    val ns = NSString.create(string = text)
    val out = sortedSetOf<Int>()
    out += 0
    out += text.length
    ns.enumerateSubstringsInRange(NSMakeRange(0u, ns.length), NSStringEnumerationByWords) { _, range, _, _ ->
        range.useContents {
            out += location.toInt()
            out += (location + length).toInt()
        }
    }
    return out.toIntArray()
}

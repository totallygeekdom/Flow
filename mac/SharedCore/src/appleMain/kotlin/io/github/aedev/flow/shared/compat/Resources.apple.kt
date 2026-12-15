package io.github.aedev.flow.shared.compat

import kotlinx.cinterop.BetaInteropApi
import kotlinx.cinterop.ExperimentalForeignApi
import platform.Foundation.NSBundle
import platform.Foundation.NSString
import platform.Foundation.NSUTF8StringEncoding
import platform.Foundation.stringWithContentsOfFile

/** The app bundles app/src/main/resources/neuro as a folder (see mac/project.yml). */
@OptIn(BetaInteropApi::class, ExperimentalForeignApi::class)
internal actual fun platformResourceText(path: String): String? {
    val root = NSBundle.mainBundle.resourcePath ?: return null
    return NSString.stringWithContentsOfFile("$root/$path", NSUTF8StringEncoding, null)
}

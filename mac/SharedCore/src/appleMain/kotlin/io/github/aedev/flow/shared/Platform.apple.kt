package io.github.aedev.flow.shared

import platform.Foundation.NSLocale
import platform.Foundation.NSLog
import platform.Foundation.countryCode
import platform.Foundation.currentLocale
import platform.Foundation.localeIdentifier
import platform.Foundation.preferredLanguages

internal actual fun platformLanguageTag(): String =
    (NSLocale.preferredLanguages.firstOrNull() as? String) ?: NSLocale.currentLocale.localeIdentifier.replace('_', '-')

internal actual fun platformCountry(): String = NSLocale.currentLocale.countryCode ?: ""

// NSLog reads its argument as a format string.
internal actual fun platformLog(message: String) = NSLog(message.replace("%", "%%"))

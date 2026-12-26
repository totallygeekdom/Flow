package io.github.aedev.flow.shared

import java.util.Locale

internal actual fun platformLanguageTag(): String = Locale.getDefault().toLanguageTag()

internal actual fun platformCountry(): String = Locale.getDefault().country

internal actual fun platformLanguageName(language: String): String =
    if (language.isEmpty()) "" else Locale.forLanguageTag(language).displayLanguage

internal actual fun platformLog(message: String) = System.err.println(message)

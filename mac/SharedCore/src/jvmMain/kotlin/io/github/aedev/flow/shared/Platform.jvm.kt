package io.github.aedev.flow.shared

import java.util.Locale

internal actual fun platformLanguageTag(): String = Locale.getDefault().toLanguageTag()

internal actual fun platformCountry(): String = Locale.getDefault().country

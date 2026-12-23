package io.github.aedev.flow.shared

import io.github.aedev.flow.innertube.YouTube
import io.github.aedev.flow.innertube.models.YouTubeContentLanguages
import io.github.aedev.flow.innertube.models.normalizeYouTubeHostLanguage

/** Android's "Content language": the language of titles, trending and recommendations. */
object FlowLanguage {
    /** The languages YouTube offers, as Android lists them. */
    val contentLanguages: List<String> get() = YouTubeContentLanguages

    /**
     * Sets the language every YouTube request carries from the "contentLanguage" setting, or the
     * Mac's language when it follows the app. Call at launch and when the setting changes.
     */
    fun apply() {
        val chosen = KeyValueStore.string("contentLanguage")
        val language = if (chosen in YouTubeContentLanguages) chosen else normalizeYouTubeHostLanguage("system")
        YouTube.locale = YouTube.locale.copy(hl = language)
    }
}

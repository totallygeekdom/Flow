package io.github.aedev.flow.shared

import io.ktor.client.engine.HttpClientEngineConfig
import io.ktor.client.engine.HttpClientEngineFactory

/** OkHttp on the JVM, Apple's URLSession (Darwin) on the Mac. */
internal expect fun platformHttpEngine(): HttpClientEngineFactory<HttpClientEngineConfig>

/** Settings that live in Android's preferences; the Mac app sets these from its own Settings. */
object SharedSettings {
    /** FlowNeuro's "search by watched titles" switch (Diagnostics on Android). */
    var neuroTitleSearches = false

    var returnYouTubeDislikeEnabled: Boolean = false
}

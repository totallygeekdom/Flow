package io.github.aedev.flow.shared

import io.ktor.client.engine.HttpClientEngineConfig
import io.ktor.client.engine.HttpClientEngineFactory
import io.ktor.client.engine.okhttp.OkHttp

internal actual fun platformHttpEngine(): HttpClientEngineFactory<HttpClientEngineConfig> = OkHttp

// The JVM only runs the tests.
internal actual fun folderHttpEngine(direct: Boolean): HttpClientEngineFactory<HttpClientEngineConfig> = OkHttp

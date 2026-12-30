package io.github.aedev.flow.shared

import io.ktor.client.engine.HttpClientEngine
import io.ktor.client.engine.HttpClientEngineConfig
import io.ktor.client.engine.HttpClientEngineFactory
import io.ktor.client.engine.darwin.Darwin

/**
 * Darwin keeps cookies and sends them back, which Android's OkHttp never does: YouTube's visitor
 * cookie would then follow every request, even after the visitor id it belongs to was dropped.
 */
internal actual fun platformHttpEngine(): HttpClientEngineFactory<HttpClientEngineConfig> = DarwinWithoutCookies

private object DarwinWithoutCookies : HttpClientEngineFactory<HttpClientEngineConfig> {
    override fun create(block: HttpClientEngineConfig.() -> Unit): HttpClientEngine =
        Darwin.create {
            block()
            configureSession {
                setHTTPCookieStorage(null)
                setHTTPShouldSetCookies(false)
            }
        }
}

internal actual fun folderHttpEngine(direct: Boolean): HttpClientEngineFactory<HttpClientEngineConfig> =
    object : HttpClientEngineFactory<HttpClientEngineConfig> {
        override fun create(block: HttpClientEngineConfig.() -> Unit): HttpClientEngine =
            Darwin.create {
                block()
                configureSession {
                    setHTTPCookieStorage(null)
                    setHTTPShouldSetCookies(false)
                    setURLCache(null)
                    if (direct) setConnectionProxyDictionary(emptyMap<Any?, Any>())
                }
            }
    }

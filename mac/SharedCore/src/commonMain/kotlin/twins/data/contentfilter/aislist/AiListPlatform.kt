// The two things the list client needs that Kotlin/Native lacks. The Mac app supplies them with
// CryptoKit; binary data crosses as base64, which Swift reads directly.
package io.github.aedev.flow.data.contentfilter.aislist

import kotlin.io.encoding.Base64
import kotlin.io.encoding.ExperimentalEncodingApi

interface AiListCrypto {
    fun verifyEd25519(publicKey: String, message: String, signature: String): Boolean

    /** The hex SHA-256 of the bytes [data] holds. */
    fun sha256Hex(data: String): String

    companion object {
        /** Refuses everything until the app sets one, so nothing unverified is ever used. */
        var current: AiListCrypto =
            object : AiListCrypto {
                override fun verifyEd25519(publicKey: String, message: String, signature: String) = false

                override fun sha256Hex(data: String) = ""
            }
    }
}

@OptIn(ExperimentalEncodingApi::class)
internal fun verify(publicKey: ByteArray, message: ByteArray, signature: ByteArray): Boolean =
    AiListCrypto.current.verifyEd25519(Base64.encode(publicKey), Base64.encode(message), Base64.encode(signature))

@OptIn(ExperimentalEncodingApi::class)
internal fun ByteArray.sha256Hex(): String = AiListCrypto.current.sha256Hex(Base64.encode(this))

// Stand-ins for java.security and javax.crypto, for Android's sync code. Each platform supplies the
// algorithms (Apple's CryptoKit and CommonCrypto on the Mac); nothing secret is computed in Kotlin.
package io.github.aedev.flow.shared.compat

internal expect class Sha256() {
    fun update(bytes: ByteArray)

    fun finish(): ByteArray
}

internal expect fun platformHmacSha256(key: ByteArray, data: ByteArray): ByteArray

internal expect fun platformRandomBytes(size: Int): ByteArray

/** AES-256-GCM with a 16-byte tag: `ciphertext ‖ tag`. */
internal expect fun platformAesGcmSeal(key: ByteArray, nonce: ByteArray, plaintext: ByteArray, aad: ByteArray): ByteArray

/** The plaintext, or null when the tag doesn't match. */
internal expect fun platformAesGcmOpen(key: ByteArray, nonce: ByteArray, sealed: ByteArray, aad: ByteArray): ByteArray?

open class GeneralSecurityException(message: String? = null) : Exception(message)

class AEADBadTagException(message: String? = null) : GeneralSecurityException(message)

/** `java.security.MessageDigest`, SHA-256 only. */
class MessageDigest private constructor() {
    private var state = Sha256()

    fun update(byte: Byte) = state.update(byteArrayOf(byte))

    fun update(bytes: ByteArray) = state.update(bytes)

    fun digest(): ByteArray = state.finish().also { state = Sha256() }

    fun digest(bytes: ByteArray): ByteArray {
        update(bytes)
        return digest()
    }

    companion object {
        fun getInstance(algorithm: String): MessageDigest {
            require(algorithm == "SHA-256") { "No $algorithm on the Mac" }
            return MessageDigest()
        }

        /** Looks at every byte whatever differs, so the time taken tells nothing. */
        fun isEqual(a: ByteArray?, b: ByteArray?): Boolean {
            if (a == null || b == null) return a === b
            if (a.size != b.size) return false
            var difference = 0
            for (i in a.indices) difference = difference or (a[i].toInt() xor b[i].toInt())
            return difference == 0
        }
    }
}

/** `java.security.SecureRandom`: the system's own generator. */
class SecureRandom {
    fun nextBytes(bytes: ByteArray) {
        platformRandomBytes(bytes.size).copyInto(bytes)
    }
}

/** `javax.crypto.spec.SecretKeySpec`. */
class SecretKeySpec(internal val key: ByteArray, @Suppress("UNUSED_PARAMETER") algorithm: String) {
    init {
        require(key.isNotEmpty()) { "Empty key" }
    }
}

/** `javax.crypto.spec.GCMParameterSpec`. */
class GCMParameterSpec(tagBits: Int, internal val nonce: ByteArray) {
    init {
        require(tagBits == 128) { "Only 128-bit tags" }
    }
}

/** `javax.crypto.Mac`, HMAC-SHA256 only. */
class Mac private constructor() {
    private var key = ByteArray(0)
    private val data = ByteArrayOutputStream()

    fun init(key: SecretKeySpec) {
        this.key = key.key
        data.reset()
    }

    fun reset() = data.reset()

    fun update(byte: Byte) = data.write(byte.toInt())

    fun update(bytes: ByteArray) = data.write(bytes)

    fun doFinal(): ByteArray {
        check(key.isNotEmpty()) { "Mac not initialized" }
        return platformHmacSha256(key, data.toByteArray()).also { data.reset() }
    }

    fun doFinal(bytes: ByteArray): ByteArray {
        update(bytes)
        return doFinal()
    }

    companion object {
        fun getInstance(algorithm: String): Mac {
            require(algorithm == "HmacSHA256") { "No $algorithm on the Mac" }
            return Mac()
        }
    }
}

/** `javax.crypto.Cipher`, one-shot AES-256-GCM only. */
class Cipher private constructor() {
    private var mode = 0
    private var key: SecretKeySpec? = null
    private var nonce = ByteArray(0)
    private var aad = ByteArray(0)

    fun init(mode: Int, key: SecretKeySpec, spec: GCMParameterSpec) {
        require(key.key.size == 32) { "Only 256-bit keys" }
        require(spec.nonce.size == 12) { "Only 12-byte nonces" }
        this.mode = mode
        this.key = key
        nonce = spec.nonce
        aad = ByteArray(0)
    }

    fun updateAAD(bytes: ByteArray) {
        aad += bytes
    }

    /** Each [init] is good for one message, so a nonce can't be used twice by accident. */
    fun doFinal(input: ByteArray): ByteArray {
        val key = checkNotNull(key) { "Cipher not initialized" }.key
        this.key = null
        if (mode == ENCRYPT_MODE) return platformAesGcmSeal(key, nonce, input, aad)
        if (input.size < TAG_SIZE) throw AEADBadTagException("Input too short")
        return platformAesGcmOpen(key, nonce, input, aad) ?: throw AEADBadTagException("Tag mismatch")
    }

    companion object {
        const val ENCRYPT_MODE = 1
        const val DECRYPT_MODE = 2
        private const val TAG_SIZE = 16

        fun getInstance(transformation: String): Cipher {
            require(transformation == "AES/GCM/NoPadding") { "No $transformation on the Mac" }
            return Cipher()
        }
    }
}

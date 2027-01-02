// Stand-ins for BouncyCastle's Ed25519, X25519 and HPKE, with the names and results Android's sync2/crypto expects.
package io.github.aedev.flow.shared.compat

internal expect fun platformEd25519PublicKey(seed: ByteArray): ByteArray

internal expect fun platformEd25519Sign(seed: ByteArray, message: ByteArray): ByteArray

internal expect fun platformEd25519Verify(publicKey: ByteArray, message: ByteArray, signature: ByteArray): Boolean

internal expect fun platformX25519PublicKey(secret: ByteArray): ByteArray

/** The shared secret, or null when the platform refuses the peer's key. */
internal expect fun platformX25519(secret: ByteArray, publicKey: ByteArray): ByteArray?

private const val KEY_SIZE = 32
private const val SIGNATURE_SIZE = 64

private fun ByteArray.part(offset: Int, size: Int): ByteArray = copyOfRange(offset, offset + size)

/** `org.bouncycastle.math.ec.rfc8032.Ed25519`. */
object Ed25519 {
    /** A canonical encoding of a point of order exactly L: no small-order point, and none with a small-order part. */
    fun validatePublicKeyFull(bytes: ByteArray, offset: Int): Boolean = Edwards25519.hasPrimeOrder(bytes.part(offset, KEY_SIZE))

    fun generatePublicKey(seed: ByteArray, seedOffset: Int, out: ByteArray, outOffset: Int) {
        platformEd25519PublicKey(seed.part(seedOffset, KEY_SIZE)).copyInto(out, outOffset)
    }

    fun sign(
        seed: ByteArray,
        seedOffset: Int,
        message: ByteArray,
        messageOffset: Int,
        messageSize: Int,
        signature: ByteArray,
        signatureOffset: Int,
    ) {
        platformEd25519Sign(seed.part(seedOffset, KEY_SIZE), message.part(messageOffset, messageSize)).copyInto(signature, signatureOffset)
    }

    fun verify(
        signature: ByteArray,
        signatureOffset: Int,
        publicKey: ByteArray,
        publicKeyOffset: Int,
        message: ByteArray,
        messageOffset: Int,
        messageSize: Int,
    ): Boolean {
        val whole = signature.part(signatureOffset, SIGNATURE_SIZE)
        // Checked here too, so a signature has one valid form whatever the platform's library lets through.
        if (!Edwards25519.isCanonicalScalar(whole.part(KEY_SIZE, KEY_SIZE))) return false
        return platformEd25519Verify(publicKey.part(publicKeyOffset, KEY_SIZE), message.part(messageOffset, messageSize), whole)
    }
}

/** `org.bouncycastle.math.ec.rfc7748.X25519`. */
object X25519 {
    fun scalarMultBase(secret: ByteArray, secretOffset: Int, out: ByteArray, outOffset: Int) {
        platformX25519PublicKey(secret.part(secretOffset, KEY_SIZE)).copyInto(out, outOffset)
    }

    /** False for the all-zero secret of a small-order peer key. */
    fun calculateAgreement(
        secret: ByteArray,
        secretOffset: Int,
        publicKey: ByteArray,
        publicKeyOffset: Int,
        out: ByteArray,
        outOffset: Int,
    ): Boolean {
        val shared = platformX25519(secret.part(secretOffset, KEY_SIZE), publicKey.part(publicKeyOffset, KEY_SIZE)) ?: return false
        shared.copyInto(out, outOffset)
        return shared.any { it != 0.toByte() }
    }
}

class X25519PublicKeyParameters(bytes: ByteArray, offset: Int) {
    internal val bytes = bytes.part(offset, KEY_SIZE)
}

class X25519PrivateKeyParameters(bytes: ByteArray, offset: Int) {
    internal val bytes = bytes.part(offset, KEY_SIZE)

    fun generatePublicKey() = X25519PublicKeyParameters(platformX25519PublicKey(bytes), 0)
}

class AsymmetricCipherKeyPair(internal val public: X25519PublicKeyParameters, internal val private: X25519PrivateKeyParameters)

class InvalidCipherTextException(message: String? = null) : Exception(message)

/** `org.bouncycastle.crypto.hpke.HPKE`: RFC 9180 base mode with X25519, HKDF-SHA256 and AES-256-GCM. */
class HPKE(mode: Byte, kem: Short, kdf: Short, aead: Short) {
    init {
        require(mode == mode_base && kem == kem_X25519_SHA256 && kdf == kdf_HKDF_SHA256 && aead == aead_AES_GCM256) { "Unsupported HPKE suite" }
    }

    fun setupBaseS(recipient: X25519PublicKeyParameters, info: ByteArray): HPKEContextWithEncapsulation {
        val secret = X25519PrivateKeyParameters(platformRandomBytes(KEY_SIZE), 0)
        return setupBaseS(recipient, info, AsymmetricCipherKeyPair(secret.generatePublicKey(), secret))
    }

    fun setupBaseS(
        recipient: X25519PublicKeyParameters,
        info: ByteArray,
        ephemeral: AsymmetricCipherKeyPair,
    ): HPKEContextWithEncapsulation {
        val enc = ephemeral.public.bytes
        val (key, nonce) = schedule(sharedSecret(ephemeral.private.bytes, recipient.bytes, enc + recipient.bytes), info)
        return HPKEContextWithEncapsulation(key, nonce, enc)
    }

    fun setupBaseR(enc: ByteArray, recipient: AsymmetricCipherKeyPair, info: ByteArray): HPKEContext {
        require(enc.size == KEY_SIZE)
        val (key, nonce) = schedule(sharedSecret(recipient.private.bytes, enc, enc + recipient.public.bytes), info)
        return HPKEContext(key, nonce)
    }

    /** RFC 9180 section 4.1, ExtractAndExpand over the agreement. */
    private fun sharedSecret(secret: ByteArray, public: ByteArray, context: ByteArray): ByteArray {
        val dh = ByteArray(KEY_SIZE)
        check(X25519.calculateAgreement(secret, 0, public, 0, dh, 0)) { "Invalid X25519 agreement" }
        val prk = labeledExtract(KEM_SUITE, ByteArray(0), "eae_prk", dh)
        return labeledExpand(KEM_SUITE, prk, "shared_secret", context, KEY_SIZE)
    }

    /** RFC 9180 section 5.1, with no PSK. */
    private fun schedule(shared: ByteArray, info: ByteArray): Pair<ByteArray, ByteArray> {
        val none = ByteArray(0)
        val context =
            byteArrayOf(mode_base) + labeledExtract(HPKE_SUITE, none, "psk_id_hash", none) + labeledExtract(HPKE_SUITE, none, "info_hash", info)
        val secret = labeledExtract(HPKE_SUITE, shared, "secret", none)
        return labeledExpand(HPKE_SUITE, secret, "key", context, KEY_SIZE) to labeledExpand(HPKE_SUITE, secret, "base_nonce", context, NONCE_SIZE)
    }

    @Suppress("ktlint:standard:property-naming")
    companion object {
        const val mode_base: Byte = 0
        const val kem_X25519_SHA256: Short = 0x20
        const val kdf_HKDF_SHA256: Short = 1
        const val aead_AES_GCM256: Short = 2

        private const val NONCE_SIZE = 12
        private val VERSION = "HPKE-v1".encodeToByteArray()
        private val KEM_SUITE = "KEM".encodeToByteArray() + byteArrayOf(0, 0x20)
        private val HPKE_SUITE = "HPKE".encodeToByteArray() + byteArrayOf(0, 0x20, 0, 1, 0, 2)

        private fun labeledExtract(suite: ByteArray, salt: ByteArray, label: String, ikm: ByteArray): ByteArray =
            platformHmacSha256(salt.ifEmpty { ByteArray(32) }, VERSION + suite + label.encodeToByteArray() + ikm)

        private fun ByteArray.ifEmpty(other: () -> ByteArray) = if (isEmpty()) other() else this

        /** Every output here fits one HMAC block, so HKDF-Expand is a single step. */
        private fun labeledExpand(suite: ByteArray, prk: ByteArray, label: String, info: ByteArray, size: Int): ByteArray {
            require(size in 1..32)
            val labeled = byteArrayOf(0, size.toByte()) + VERSION + suite + label.encodeToByteArray() + info
            return platformHmacSha256(prk, labeled + byteArrayOf(1)).copyOf(size)
        }
    }
}

open class HPKEContext internal constructor(private val key: ByteArray, private val baseNonce: ByteArray) {
    private var seq = 0L

    /** The base nonce xor the message count, which only moves once a message is done (RFC 9180, section 5.2). */
    private fun nonce(): ByteArray {
        val nonce = baseNonce.copyOf()
        for (i in 0 until 8) {
            val at = nonce.size - 1 - i
            nonce[at] = (nonce[at].toInt() xor (seq ushr (8 * i)).toInt()).toByte()
        }
        return nonce
    }

    fun seal(aad: ByteArray, plaintext: ByteArray): ByteArray = platformAesGcmSeal(key, nonce(), plaintext, aad).also { seq++ }

    fun open(aad: ByteArray, sealed: ByteArray): ByteArray {
        if (sealed.size < 16) throw InvalidCipherTextException("Input too short")
        val plaintext = platformAesGcmOpen(key, nonce(), sealed, aad) ?: throw InvalidCipherTextException("Tag mismatch")
        seq++
        return plaintext
    }
}

class HPKEContextWithEncapsulation internal constructor(key: ByteArray, baseNonce: ByteArray, val encapsulation: ByteArray) :
    HPKEContext(key, baseNonce)

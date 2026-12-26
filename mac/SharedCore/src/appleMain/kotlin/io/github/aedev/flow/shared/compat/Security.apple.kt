@file:OptIn(ExperimentalForeignApi::class)

package io.github.aedev.flow.shared.compat

import dev.whyoleg.cryptography.DelicateCryptographyApi
import dev.whyoleg.cryptography.algorithms.AES
import dev.whyoleg.cryptography.algorithms.EdDSA
import dev.whyoleg.cryptography.algorithms.XDH
import dev.whyoleg.cryptography.providers.cryptokit.CryptoKit
import dev.whyoleg.cryptography.CryptographyProvider
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.addressOf
import kotlinx.cinterop.alloc
import kotlinx.cinterop.convert
import kotlinx.cinterop.free
import kotlinx.cinterop.nativeHeap
import kotlinx.cinterop.ptr
import kotlinx.cinterop.refTo
import kotlinx.cinterop.usePinned
import platform.CoreCrypto.CCHmac
import platform.CoreCrypto.CCRandomGenerateBytes
import platform.CoreCrypto.CC_SHA256_CTX
import platform.CoreCrypto.CC_SHA256_Final
import platform.CoreCrypto.CC_SHA256_Init
import platform.CoreCrypto.CC_SHA256_Update
import platform.CoreCrypto.kCCHmacAlgSHA256
import platform.CoreCrypto.kCCSuccess

private const val HASH_SIZE = 32

internal actual class Sha256 {
    private val chunks = ByteArrayOutputStream()
    private val context = nativeHeap.alloc<CC_SHA256_CTX>().also { CC_SHA256_Init(it.ptr) }
    private var open = true

    actual fun update(bytes: ByteArray) {
        // Small writes are gathered, so hashing a library line by line doesn't cross into C for each one.
        chunks.write(bytes)
        if (chunks.size() >= CHUNK) flush()
    }

    private fun flush() {
        check(open) { "Already finished" }
        val bytes = chunks.toByteArray()
        chunks.reset()
        if (bytes.isNotEmpty()) bytes.usePinned { CC_SHA256_Update(context.ptr, it.addressOf(0), bytes.size.convert()) }
    }

    actual fun finish(): ByteArray {
        flush()
        val out = UByteArray(HASH_SIZE)
        out.usePinned { CC_SHA256_Final(it.addressOf(0), context.ptr) }
        open = false
        nativeHeap.free(context)
        return out.toByteArray()
    }

    private companion object {
        const val CHUNK = 64 * 1024
    }
}

internal actual fun platformHmacSha256(key: ByteArray, data: ByteArray): ByteArray {
    val out = ByteArray(HASH_SIZE)
    // An empty array has no first element to point at; the length still says it is empty.
    val content = if (data.isEmpty()) ByteArray(1) else data
    CCHmac(kCCHmacAlgSHA256, key.refTo(0), key.size.convert(), content.refTo(0), data.size.convert(), out.refTo(0))
    return out
}

internal actual fun platformRandomBytes(size: Int): ByteArray {
    val out = ByteArray(size)
    if (size > 0) check(CCRandomGenerateBytes(out.refTo(0), size.convert()) == kCCSuccess) { "The system has no random bytes" }
    return out
}

private val gcm = CryptographyProvider.CryptoKit.get(AES.GCM)
private val eddsa = CryptographyProvider.CryptoKit.get(EdDSA)
private val xdh = CryptographyProvider.CryptoKit.get(XDH)

@OptIn(DelicateCryptographyApi::class)
internal actual fun platformAesGcmSeal(key: ByteArray, nonce: ByteArray, plaintext: ByteArray, aad: ByteArray): ByteArray =
    gcm.keyDecoder().decodeFromByteArrayBlocking(AES.Key.Format.RAW, key).cipher().encryptWithIvBlocking(nonce, plaintext, aad)

@OptIn(DelicateCryptographyApi::class)
internal actual fun platformAesGcmOpen(key: ByteArray, nonce: ByteArray, sealed: ByteArray, aad: ByteArray): ByteArray? {
    val cipher = gcm.keyDecoder().decodeFromByteArrayBlocking(AES.Key.Format.RAW, key).cipher()
    // The library throws a plain exception when CryptoKit refuses the tag; key and nonce sizes were checked before.
    return runCatching { cipher.decryptWithIvBlocking(nonce, sealed, aad) }.getOrNull()
}

private fun signingKey(seed: ByteArray) =
    eddsa.privateKeyDecoder(EdDSA.Curve.Ed25519).decodeFromByteArrayBlocking(EdDSA.PrivateKey.Format.RAW, seed)

internal actual fun platformEd25519PublicKey(seed: ByteArray): ByteArray =
    signingKey(seed).getPublicKeyBlocking().encodeToByteArrayBlocking(EdDSA.PublicKey.Format.RAW)

internal actual fun platformEd25519Sign(seed: ByteArray, message: ByteArray): ByteArray =
    signingKey(seed).signatureGenerator().generateSignatureBlocking(message)

internal actual fun platformEd25519Verify(publicKey: ByteArray, message: ByteArray, signature: ByteArray): Boolean =
    runCatching {
        eddsa
            .publicKeyDecoder(EdDSA.Curve.Ed25519)
            .decodeFromByteArrayBlocking(EdDSA.PublicKey.Format.RAW, publicKey)
            .signatureVerifier()
            .tryVerifySignatureBlocking(message, signature)
    }.getOrDefault(false)

private fun agreementKey(secret: ByteArray) =
    xdh.privateKeyDecoder(XDH.Curve.X25519).decodeFromByteArrayBlocking(XDH.PrivateKey.Format.RAW, secret)

internal actual fun platformX25519PublicKey(secret: ByteArray): ByteArray =
    agreementKey(secret).getPublicKeyBlocking().encodeToByteArrayBlocking(XDH.PublicKey.Format.RAW)

/** CryptoKit throws on a key whose shared secret would be all zeros. */
internal actual fun platformX25519(secret: ByteArray, publicKey: ByteArray): ByteArray? =
    runCatching {
        val peer = xdh.publicKeyDecoder(XDH.Curve.X25519).decodeFromByteArrayBlocking(XDH.PublicKey.Format.RAW, publicKey)
        agreementKey(secret).sharedSecretGenerator().generateSharedSecretToByteArrayBlocking(peer)
    }.getOrNull()

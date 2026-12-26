package io.github.aedev.flow.shared.compat

import java.security.SecureRandom as JavaRandom
import javax.crypto.AEADBadTagException as JavaBadTag
import javax.crypto.Cipher as JavaCipher
import javax.crypto.Mac as JavaMac
import javax.crypto.spec.GCMParameterSpec as JavaGcmSpec
import javax.crypto.spec.SecretKeySpec as JavaKey
import org.bouncycastle.math.ec.rfc7748.X25519 as BcX25519
import org.bouncycastle.math.ec.rfc8032.Ed25519 as BcEd25519

internal actual class Sha256 {
    private val digest = java.security.MessageDigest.getInstance("SHA-256")

    actual fun update(bytes: ByteArray) = digest.update(bytes)

    actual fun finish(): ByteArray = digest.digest()
}

internal actual fun platformHmacSha256(key: ByteArray, data: ByteArray): ByteArray =
    JavaMac.getInstance("HmacSHA256").run {
        init(JavaKey(key, "HmacSHA256"))
        doFinal(data)
    }

private val random = JavaRandom()

internal actual fun platformRandomBytes(size: Int): ByteArray = ByteArray(size).also(random::nextBytes)

private fun aesGcm(mode: Int, key: ByteArray, nonce: ByteArray, input: ByteArray, aad: ByteArray): ByteArray =
    JavaCipher.getInstance("AES/GCM/NoPadding").run {
        init(mode, JavaKey(key, "AES"), JavaGcmSpec(128, nonce))
        updateAAD(aad)
        doFinal(input)
    }

internal actual fun platformAesGcmSeal(key: ByteArray, nonce: ByteArray, plaintext: ByteArray, aad: ByteArray): ByteArray =
    aesGcm(JavaCipher.ENCRYPT_MODE, key, nonce, plaintext, aad)

internal actual fun platformAesGcmOpen(key: ByteArray, nonce: ByteArray, sealed: ByteArray, aad: ByteArray): ByteArray? =
    try {
        aesGcm(JavaCipher.DECRYPT_MODE, key, nonce, sealed, aad)
    } catch (_: JavaBadTag) {
        null
    }

internal actual fun platformEd25519PublicKey(seed: ByteArray): ByteArray =
    ByteArray(32).also { BcEd25519.generatePublicKey(seed, 0, it, 0) }

internal actual fun platformEd25519Sign(seed: ByteArray, message: ByteArray): ByteArray =
    ByteArray(64).also { BcEd25519.sign(seed, 0, message, 0, message.size, it, 0) }

internal actual fun platformEd25519Verify(publicKey: ByteArray, message: ByteArray, signature: ByteArray): Boolean =
    BcEd25519.verify(signature, 0, publicKey, 0, message, 0, message.size)

internal actual fun platformX25519PublicKey(secret: ByteArray): ByteArray =
    ByteArray(32).also { BcX25519.scalarMultBase(secret, 0, it, 0) }

internal actual fun platformX25519(secret: ByteArray, publicKey: ByteArray): ByteArray? =
    ByteArray(32).takeIf { BcX25519.calculateAgreement(secret, 0, publicKey, 0, it, 0) }

package io.github.aedev.flow.shared

import io.github.aedev.flow.shared.compat.HPKE
import io.github.aedev.flow.shared.compat.Mnemonics
import io.github.aedev.flow.shared.compat.X25519PrivateKeyParameters
import io.github.aedev.flow.shared.compat.X25519PublicKeyParameters
import java.security.SecureRandom
import java.util.Random
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import org.bouncycastle.crypto.AsymmetricCipherKeyPair
import org.bouncycastle.crypto.hpke.HPKE as BcHpke
import org.bouncycastle.crypto.params.X25519PrivateKeyParameters as BcPrivate
import org.bouncycastle.crypto.params.X25519PublicKeyParameters as BcPublic
import org.bouncycastle.math.ec.rfc8032.Ed25519 as BcEd25519
import io.github.aedev.flow.shared.compat.AsymmetricCipherKeyPair as CompatKeyPair
import io.github.aedev.flow.shared.compat.Ed25519 as CompatEd25519

/** The stand-ins written for the Mac, against the BouncyCastle Android uses. */
class CompatCryptoTest {
    private fun bytes(hex: String) = ByteArray(hex.length / 2) { hex.substring(2 * it, 2 * it + 2).toInt(16).toByte() }

    private fun agree(encoded: ByteArray) =
        assertEquals(
            BcEd25519.validatePublicKeyFull(encoded, 0),
            CompatEd25519.validatePublicKeyFull(encoded, 0),
            encoded.joinToString("") { "%02x".format(it) },
        )

    @Test
    fun publicKeyCheckMatches() {
        val random = Random(1)
        // Random strings: not on the curve, small-order parts, and non-canonical forms.
        repeat(4000) { agree(ByteArray(32).also(random::nextBytes)) }
        repeat(500) {
            val key = ByteArray(32)
            BcEd25519.generatePublicKey(ByteArray(32).also(random::nextBytes), 0, key, 0)
            agree(key)
            agree(key.copyOf().also { it[31] = (it[31].toInt() xor 0x80).toByte() })
        }
        // The points of order 1, 2, 4 and 8, and values around the field prime, with either sign.
        val special =
            listOf(
                "0100000000000000000000000000000000000000000000000000000000000000",
                "ecffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f",
                "0000000000000000000000000000000000000000000000000000000000000000",
                "26e8958fc2b227b045c3f489f2ef98f0d5dfac05d3c63339b13802886d53fc05",
                "c7176a703d4dd84fba3c0b760d10670f2a2053fa2c39ccc64ec7fd7792ac037a",
                "edffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f",
                "eeffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f",
            )
        for (hex in special) {
            agree(bytes(hex))
            agree(bytes(hex).also { it[31] = (it[31].toInt() xor 0x80).toByte() })
        }
    }

    @Test
    fun hpkeOpensBothWays() {
        val bc = BcHpke(BcHpke.mode_base, BcHpke.kem_X25519_SHA256, BcHpke.kdf_HKDF_SHA256, BcHpke.aead_AES_GCM256)
        val ours = HPKE(HPKE.mode_base, HPKE.kem_X25519_SHA256, HPKE.kdf_HKDF_SHA256, HPKE.aead_AES_GCM256)
        val secret = ByteArray(32).also { SecureRandom().nextBytes(it) }
        val bcSecret = BcPrivate(secret, 0)
        val bcPublic: BcPublic = bcSecret.generatePublicKey()
        val public = bcPublic.encoded
        val info = "info".encodeToByteArray()
        val aad = "aad".encodeToByteArray()

        val mine = ours.setupBaseS(X25519PublicKeyParameters(public, 0), info)
        val opener = bc.setupBaseR(mine.encapsulation, AsymmetricCipherKeyPair(bcPublic, bcSecret), info)
        for (message in listOf("first", "second")) {
            assertEquals(message, opener.open(aad, mine.seal(aad, message.encodeToByteArray())).decodeToString())
        }

        val theirs = bc.setupBaseS(bcPublic, info)
        val pair = CompatKeyPair(X25519PublicKeyParameters(public, 0), X25519PrivateKeyParameters(secret, 0))
        val mineOpens = ours.setupBaseR(theirs.encapsulation, pair, info)
        for (message in listOf("first", "second")) {
            assertContentEquals(message.encodeToByteArray(), mineOpens.open(aad, theirs.seal(aad, message.encodeToByteArray())))
        }
    }

    @Test
    fun recoveryWordsMatchTheBip39Vectors() {
        fun words(entropy: ByteArray) = Mnemonics.MnemonicCode(entropy).joinToString(" ")
        assertEquals("abandon ".repeat(23) + "art", words(ByteArray(32)))
        assertEquals("zoo ".repeat(23) + "vote", words(ByteArray(32) { -1 }))
        val entropy = bytes("7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f")
        assertContentEquals(entropy, Mnemonics.MnemonicCode(words(entropy)).toEntropy())
    }
}

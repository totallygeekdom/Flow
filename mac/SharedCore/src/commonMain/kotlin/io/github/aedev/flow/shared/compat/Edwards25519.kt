package io.github.aedev.flow.shared.compat

/**
 * The one Ed25519 check Apple's CryptoKit doesn't offer: whether 32 bytes are the canonical encoding of a
 * point of order exactly L. The protocol refuses every other key and signature point (spec/crypto.md, Ed25519
 * checks). It only ever sees public values, so it needn't run in constant time. The field arithmetic follows
 * TweetNaCl: 16 limbs of 16 bits.
 */
internal object Edwards25519 {
    private class Point(val x: LongArray, val y: LongArray, val z: LongArray, val t: LongArray)

    /** L = 2^252 + 27742317777372353535851937790883648493, little-endian. */
    private val ORDER =
        intArrayOf(
            0xed, 0xd3, 0xf5, 0x5c, 0x1a, 0x63, 0x12, 0x58, 0xd6, 0x9c, 0xf7, 0xa2, 0xde, 0xf9, 0xde, 0x14,
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x10,
        )

    /** 2^255 - 19, little-endian. */
    private val PRIME = IntArray(32) { if (it == 0) 0xed else if (it == 31) 0x7f else 0xff }

    private val ONE = LongArray(16).also { it[0] = 1 }
    private val D = field(0x78a3, 0x1359, 0x4dca, 0x75eb, 0xd8ab, 0x4141, 0x0a4d, 0x0070, 0xe898, 0x7779, 0x4079, 0x8cc7, 0xfe73, 0x2b6f, 0x6cee, 0x5203)
    private val D2 = field(0xf159, 0x26b2, 0x9b94, 0xebd6, 0xb156, 0x8283, 0x149a, 0x00e0, 0xd130, 0xeef3, 0x80f2, 0x198e, 0xfce7, 0x56df, 0xd9dc, 0x2406)

    /** The square root of -1. */
    private val I = field(0xa0b0, 0x4a0e, 0x1b27, 0xc4ee, 0xe478, 0xad2f, 0x1806, 0x2f43, 0xd7a7, 0x3dfb, 0x0099, 0x2b4d, 0xdf0b, 0x4fc1, 0x2480, 0x2b83)

    private fun field(vararg limbs: Int) = LongArray(16) { limbs[it].toLong() }

    private fun lessThan(bytes: ByteArray, limit: IntArray, topMask: Int = 0xff): Boolean {
        for (i in 31 downTo 0) {
            val value = bytes[i].toInt() and if (i == 31) topMask else 0xff
            if (value != limit[i]) return value < limit[i]
        }
        return false
    }

    /** S below L, so a signature can't be rewritten into a second valid one. */
    fun isCanonicalScalar(bytes: ByteArray): Boolean = lessThan(bytes, ORDER)

    fun hasPrimeOrder(encoded: ByteArray): Boolean {
        if (encoded.size != 32 || !lessThan(encoded, PRIME, topMask = 0x7f)) return false
        val point = decode(encoded) ?: return false
        if (isIdentity(point)) return false
        var sum = Point(LongArray(16), ONE, ONE, LongArray(16))
        for (bit in 252 downTo 0) {
            sum = add(sum, sum)
            if ((ORDER[bit / 8] shr (bit % 8)) and 1 == 1) sum = add(sum, point)
        }
        return isIdentity(sum)
    }

    private fun isIdentity(p: Point): Boolean = isZero(p.x) && isZero(subtract(p.y, p.z))

    /** RFC 8032, section 5.1.3: x from y and the sign bit, or null when y is on no point. */
    private fun decode(encoded: ByteArray): Point? {
        val y = LongArray(16) { (encoded[2 * it].toLong() and 0xff) or ((encoded[2 * it + 1].toLong() and 0xff) shl 8) }
        y[15] = y[15] and 0x7fff
        val ySquared = multiply(y, y)
        val u = subtract(ySquared, ONE)
        val v = add(multiply(D, ySquared), ONE)
        val v3 = multiply(multiply(v, v), v)
        val v7 = multiply(multiply(v3, v3), v)
        var x = multiply(multiply(u, v3), powP58(multiply(u, v7)))
        if (!isZero(subtract(multiply(v, multiply(x, x)), u))) x = multiply(x, I)
        if (!isZero(subtract(multiply(v, multiply(x, x)), u))) return null
        val sign = (encoded[31].toInt() and 0xff) shr 7
        if (isZero(x) && sign == 1) return null
        if (pack(x)[0].toInt() and 1 != sign) x = subtract(LongArray(16), x)
        return Point(x, y, ONE, multiply(x, y))
    }

    /** The complete addition law in extended coordinates; it doubles too. */
    private fun add(p: Point, q: Point): Point {
        val a = multiply(subtract(p.y, p.x), subtract(q.y, q.x))
        val b = multiply(add(p.y, p.x), add(q.y, q.x))
        val c = multiply(multiply(p.t, D2), q.t)
        val d = multiply(p.z, q.z).let { add(it, it) }
        val e = subtract(b, a)
        val f = subtract(d, c)
        val g = add(d, c)
        val h = add(b, a)
        return Point(multiply(e, f), multiply(h, g), multiply(g, f), multiply(e, h))
    }

    private fun add(a: LongArray, b: LongArray) = LongArray(16) { a[it] + b[it] }

    private fun subtract(a: LongArray, b: LongArray) = LongArray(16) { a[it] - b[it] }

    private fun carry(o: LongArray) {
        for (i in 0 until 16) {
            o[i] += 1L shl 16
            val c = o[i] shr 16
            if (i < 15) o[i + 1] += c - 1 else o[0] += 38 * (c - 1)
            o[i] -= c shl 16
        }
    }

    private fun multiply(a: LongArray, b: LongArray): LongArray {
        val wide = LongArray(31)
        for (i in 0 until 16) for (j in 0 until 16) wide[i + j] += a[i] * b[j]
        for (i in 0 until 15) wide[i] += 38 * wide[i + 16]
        return wide.copyOf(16).also { carry(it); carry(it) }
    }

    /** a^((p-5)/8) = a^(2^252 - 3). */
    private fun powP58(a: LongArray): LongArray {
        var c = a
        for (bit in 250 downTo 0) {
            c = multiply(c, c)
            if (bit != 1) c = multiply(c, a)
        }
        return c
    }

    /** The reduced value, little-endian. */
    private fun pack(a: LongArray): ByteArray {
        val t = a.copyOf()
        repeat(3) { carry(t) }
        repeat(2) {
            val m = LongArray(16)
            m[0] = t[0] - 0xffed
            for (i in 1 until 15) {
                m[i] = t[i] - 0xffff - ((m[i - 1] shr 16) and 1)
                m[i - 1] = m[i - 1] and 0xffff
            }
            m[15] = t[15] - 0x7fff - ((m[14] shr 16) and 1)
            m[14] = m[14] and 0xffff
            if ((m[15] shr 16) and 1 == 0L) m.copyInto(t)
        }
        return ByteArray(32) { (t[it / 2] shr (8 * (it % 2))).toByte() }
    }

    private fun isZero(a: LongArray): Boolean = pack(a).all { it == 0.toByte() }
}

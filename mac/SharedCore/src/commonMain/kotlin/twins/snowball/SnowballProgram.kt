// Kotlin version of app/src/main/java/org/tartarus/snowball/{Among,SnowballProgram,SnowballStemmer}.java
// (Snowball's Java runtime, BSD licence: see the copyright notice in that folder's
// package-info.java). The stemmers in ext/ are translated from Java by
// mac/SharedCore/scripts/snowball_to_kotlin.py and run on this.
@file:Suppress("FunctionName", "PropertyName")

package org.tartarus.snowball

/** One entry of a Snowball `among` table. The Android stemmers use no `among` routines. */
class Among(s: String, val substring_i: Int, val result: Int) {
    val s: CharArray = s.toCharArray()
}

abstract class SnowballStemmer : SnowballProgram() {
    abstract fun stem(): Boolean
}

open class SnowballProgram protected constructor() {
    private var buffer = CharArray(0)

    protected var cursor = 0
    protected var length = 0
    protected var limit = 0
    protected var limit_backward = 0
    protected var bra = 0
    protected var ket = 0

    /** The word being stemmed: set it, call stem(), then read it back. */
    var current: String
        get() = buffer.concatToString(0, length)
        set(value) {
            buffer = value.toCharArray()
            cursor = 0
            length = value.length
            limit = value.length
            limit_backward = 0
            bra = cursor
            ket = limit
        }

    private fun inSet(s: IntArray, min: Int, max: Int, ch: Int): Boolean {
        if (ch > max || ch < min) return false
        val bit = ch - min
        return (s[bit shr 3] and (1 shl (bit and 7))) != 0
    }

    protected fun in_grouping(s: IntArray, min: Int, max: Int): Boolean {
        if (cursor >= limit) return false
        if (!inSet(s, min, max, buffer[cursor].code)) return false
        cursor++
        return true
    }

    protected fun go_in_grouping(s: IntArray, min: Int, max: Int): Boolean {
        while (cursor < limit) {
            if (!inSet(s, min, max, buffer[cursor].code)) return true
            cursor++
        }
        return false
    }

    protected fun in_grouping_b(s: IntArray, min: Int, max: Int): Boolean {
        if (cursor <= limit_backward) return false
        if (!inSet(s, min, max, buffer[cursor - 1].code)) return false
        cursor--
        return true
    }

    protected fun go_in_grouping_b(s: IntArray, min: Int, max: Int): Boolean {
        while (cursor > limit_backward) {
            if (!inSet(s, min, max, buffer[cursor - 1].code)) return true
            cursor--
        }
        return false
    }

    protected fun out_grouping(s: IntArray, min: Int, max: Int): Boolean {
        if (cursor >= limit) return false
        if (inSet(s, min, max, buffer[cursor].code)) return false
        cursor++
        return true
    }

    protected fun go_out_grouping(s: IntArray, min: Int, max: Int): Boolean {
        while (cursor < limit) {
            if (inSet(s, min, max, buffer[cursor].code)) return true
            cursor++
        }
        return false
    }

    protected fun out_grouping_b(s: IntArray, min: Int, max: Int): Boolean {
        if (cursor <= limit_backward) return false
        if (inSet(s, min, max, buffer[cursor - 1].code)) return false
        cursor--
        return true
    }

    protected fun go_out_grouping_b(s: IntArray, min: Int, max: Int): Boolean {
        while (cursor > limit_backward) {
            if (inSet(s, min, max, buffer[cursor - 1].code)) return true
            cursor--
        }
        return false
    }

    protected fun eq_s(s: CharSequence): Boolean {
        if (limit - cursor < s.length) return false
        for (i in s.indices) if (buffer[cursor + i] != s[i]) return false
        cursor += s.length
        return true
    }

    protected fun eq_s_b(s: CharSequence): Boolean {
        if (cursor - limit_backward < s.length) return false
        for (i in s.indices) if (buffer[cursor - s.length + i] != s[i]) return false
        cursor -= s.length
        return true
    }

    protected fun find_among(v: Array<Among>): Int {
        var i = 0
        var j = v.size
        val c = cursor
        val l = limit
        var commonI = 0
        var commonJ = 0
        var firstKeyInspected = false
        while (true) {
            val k = i + ((j - i) shr 1)
            var diff = 0
            var common = if (commonI < commonJ) commonI else commonJ
            val w = v[k]
            var i2 = common
            while (i2 < w.s.size) {
                if (c + common == l) {
                    diff = -1
                    break
                }
                diff = buffer[c + common].code - w.s[i2].code
                if (diff != 0) break
                common++
                i2++
            }
            if (diff < 0) {
                j = k
                commonJ = common
            } else {
                i = k
                commonI = common
            }
            if (j - i <= 1) {
                if (i > 0) break
                if (j == i) break
                if (firstKeyInspected) break
                firstKeyInspected = true
            }
        }
        while (true) {
            val w = v[i]
            if (commonI >= w.s.size) {
                cursor = c + w.s.size
                return w.result
            }
            i = w.substring_i
            if (i < 0) return 0
        }
    }

    protected fun find_among_b(v: Array<Among>): Int {
        var i = 0
        var j = v.size
        val c = cursor
        val lb = limit_backward
        var commonI = 0
        var commonJ = 0
        var firstKeyInspected = false
        while (true) {
            val k = i + ((j - i) shr 1)
            var diff = 0
            var common = if (commonI < commonJ) commonI else commonJ
            val w = v[k]
            var i2 = w.s.size - 1 - common
            while (i2 >= 0) {
                if (c - common == lb) {
                    diff = -1
                    break
                }
                diff = buffer[c - 1 - common].code - w.s[i2].code
                if (diff != 0) break
                common++
                i2--
            }
            if (diff < 0) {
                j = k
                commonJ = common
            } else {
                i = k
                commonI = common
            }
            if (j - i <= 1) {
                if (i > 0) break
                if (j == i) break
                if (firstKeyInspected) break
                firstKeyInspected = true
            }
        }
        while (true) {
            val w = v[i]
            if (commonI >= w.s.size) {
                cursor = c - w.s.size
                return w.result
            }
            i = w.substring_i
            if (i < 0) return 0
        }
    }

    /** Replaces the characters between [cBra] and [cKet] with [s]; returns the change in length. */
    protected fun replace_s(cBra: Int, cKet: Int, s: CharSequence): Int {
        val adjustment = s.length - (cKet - cBra)
        val newLength = length + adjustment
        if (newLength > buffer.size) buffer = buffer.copyOf(newLength)
        if (adjustment != 0 && cKet < length) buffer.copyInto(buffer, cBra + s.length, cKet, length)
        for (i in s.indices) buffer[cBra + i] = s[i]
        length += adjustment
        limit += adjustment
        if (cursor >= cKet) cursor += adjustment else if (cursor > cBra) cursor = cBra
        return adjustment
    }

    protected fun slice_from(s: CharSequence) {
        check(bra in 0..ket && ket <= limit && limit <= length) { "bra=$bra ket=$ket limit=$limit length=$length" }
        replace_s(bra, ket, s)
        ket = bra + s.length
    }

    protected fun slice_del() = slice_from("")

    protected fun insert(cBra: Int, cKet: Int, s: CharSequence) {
        val adjustment = replace_s(cBra, cKet, s)
        if (cBra <= bra) bra += adjustment
        if (cBra <= ket) ket += adjustment
    }
}

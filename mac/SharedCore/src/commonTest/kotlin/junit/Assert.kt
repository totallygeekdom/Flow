package junit

import kotlin.math.abs
import kotlin.reflect.KClass
import kotlin.test.assertContentEquals
import kotlin.test.assertFailsWith

/** JUnit 4's asserts, message first, for Android's tests. They have to run where there's no JUnit. */
object Assert {
    fun assertTrue(condition: Boolean) = kotlin.test.assertTrue(condition)

    fun assertTrue(message: String, condition: Boolean) = kotlin.test.assertTrue(condition, message)

    fun assertFalse(condition: Boolean) = kotlin.test.assertFalse(condition)

    fun assertFalse(message: String, condition: Boolean) = kotlin.test.assertFalse(condition, message)

    fun assertEquals(expected: Any?, actual: Any?) = kotlin.test.assertEquals(expected, actual)

    fun assertEquals(message: String, expected: Any?, actual: Any?) = kotlin.test.assertEquals(expected, actual, message)

    fun assertEquals(expected: Double, actual: Double, delta: Double) = close(null, expected, actual, delta)

    fun assertEquals(message: String, expected: Double, actual: Double, delta: Double) = close(message, expected, actual, delta)

    fun assertEquals(expected: Float, actual: Float, delta: Float) = close(null, expected.toDouble(), actual.toDouble(), delta.toDouble())

    private fun close(message: String?, expected: Double, actual: Double, delta: Double) =
        kotlin.test.assertTrue(abs(expected - actual) <= delta, "${message.orEmpty()} expected $expected, was $actual")

    fun assertNotEquals(unexpected: Any?, actual: Any?) = kotlin.test.assertNotEquals(unexpected, actual)

    fun assertNotEquals(message: String, unexpected: Any?, actual: Any?) = kotlin.test.assertNotEquals(unexpected, actual, message)

    fun assertNull(value: Any?) = kotlin.test.assertNull(value)

    fun assertNull(message: String, value: Any?) = kotlin.test.assertNull(value, message)

    fun assertNotNull(value: Any?) {
        kotlin.test.assertNotNull(value)
    }

    fun assertNotNull(message: String, value: Any?) {
        kotlin.test.assertNotNull(value, message)
    }

    fun assertSame(expected: Any?, actual: Any?) = kotlin.test.assertSame(expected, actual)

    fun assertArrayEquals(expected: ByteArray?, actual: ByteArray?) = assertContentEquals(expected, actual)

    fun assertArrayEquals(message: String, expected: ByteArray?, actual: ByteArray?) = assertContentEquals(expected, actual, message)

    fun fail(message: String): Nothing = kotlin.test.fail(message)

    fun <T : Throwable> assertThrows(type: KClass<T>, block: () -> Unit): T = assertFailsWith(type, block)
}

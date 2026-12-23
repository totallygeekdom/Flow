package io.github.aedev.flow.shared.compat

/** `java.util.Map.merge`: puts [value], or combines it with what's there. */
fun <K, V : Any> MutableMap<K, V>.merge(key: K, value: V, remapping: (V, V) -> V?): V? {
    val old = this[key]
    val new = if (old == null) value else remapping(old, value)
    if (new == null) remove(key) else this[key] = new
    return new
}

/** `java.util.Map.putIfAbsent`. */
fun <K, V> MutableMap<K, V>.putIfAbsent(key: K, value: V): V? {
    val old = this[key]
    if (old == null) this[key] = value
    return old
}

/** `java.util.Collection.removeIf`. */
fun <T> MutableIterable<T>.removeIf(predicate: (T) -> Boolean): Boolean {
    var removed = false
    val iterator = iterator()
    while (iterator.hasNext()) {
        if (predicate(iterator.next())) {
            iterator.remove()
            removed = true
        }
    }
    return removed
}

/** Kotlin/JVM's `toSortedMap`: a copy iterated in key order (no live TreeMap behaviour). */
fun <K : Comparable<K>, V> Map<out K, V>.toSortedMap(): Map<K, V> =
    entries.sortedBy { it.key }.associateTo(LinkedHashMap()) { it.key to it.value }

/** Kotlin/JVM's `sortedSetOf`, for callers that fill the set and then read it in order. */
fun <T : Comparable<T>> sortedSetOf(): SortedSet<T> = SortedSet()

class SortedSet<T : Comparable<T>> : AbstractMutableSet<T>() {
    private val items = ArrayList<T>()

    override val size: Int get() = items.size

    override fun add(element: T): Boolean {
        val at = items.binarySearch(element)
        if (at >= 0) return false
        items.add(-(at + 1), element)
        return true
    }

    override fun iterator(): MutableIterator<T> = items.iterator()
}

/** `java.lang.ThreadLocal`: one value per thread, for objects such as stemmers that keep state. */
class ThreadLocal<T> private constructor(private val initial: () -> T) {
    @Suppress("UNCHECKED_CAST")
    fun get(): T = threadValues().getOrPut(this) { initial() } as T

    companion object {
        fun <T> withInitial(initial: () -> T): ThreadLocal<T> = ThreadLocal(initial)
    }
}

/** The calling thread's own values, keyed by [ThreadLocal]. */
internal expect fun threadValues(): MutableMap<Any, Any?>

/** `java.util.Map.getOrDefault`. */
fun <K, V> Map<out K, V>.getOrDefault(key: K, defaultValue: V): V = this[key] ?: defaultValue

/** The `java.lang.Integer` bit helpers. */
object Integer {
    fun numberOfTrailingZeros(i: Int): Int = i.countTrailingZeroBits()

    fun numberOfLeadingZeros(i: Int): Int = i.countLeadingZeroBits()

    fun bitCount(i: Int): Int = i.countOneBits()

    const val MAX_VALUE: Int = Int.MAX_VALUE
    const val MIN_VALUE: Int = Int.MIN_VALUE
}

/** `java.util.TreeSet`. */
typealias TreeSet<T> = SortedSet<T>

/** `java.util.TreeMap`: iterates in key order. */
class TreeMap<K : Comparable<K>, V> : AbstractMutableMap<K, V>() {
    private class Entry<K, V>(override val key: K, override var value: V) : MutableMap.MutableEntry<K, V> {
        override fun setValue(newValue: V): V = value.also { value = newValue }

        override fun equals(other: Any?): Boolean = other is Map.Entry<*, *> && other.key == key && other.value == value

        override fun hashCode(): Int = key.hashCode() xor value.hashCode()
    }

    private val sorted = ArrayList<Entry<K, V>>()

    private fun find(key: K): Int = sorted.binarySearchBy(key) { it.key }

    override val size: Int get() = sorted.size

    override fun containsKey(key: K): Boolean = find(key) >= 0

    override fun get(key: K): V? = find(key).let { if (it >= 0) sorted[it].value else null }

    override fun put(key: K, value: V): V? {
        val at = find(key)
        if (at >= 0) return sorted[at].setValue(value)
        sorted.add(-(at + 1), Entry(key, value))
        return null
    }

    override fun remove(key: K): V? = find(key).let { if (it >= 0) sorted.removeAt(it).value else null }

    fun firstEntry(): Map.Entry<K, V>? = sorted.firstOrNull()

    override val entries: MutableSet<MutableMap.MutableEntry<K, V>> =
        object : AbstractMutableSet<MutableMap.MutableEntry<K, V>>() {
            override val size: Int get() = sorted.size

            override fun add(element: MutableMap.MutableEntry<K, V>): Boolean = throw UnsupportedOperationException()

            @Suppress("UNCHECKED_CAST")
            override fun iterator() = sorted.iterator() as MutableIterator<MutableMap.MutableEntry<K, V>>
        }
}

package io.github.aedev.flow.shared.compat

/**
 * `java.util.LinkedHashMap`, for files that subclass it as an LRU cache (access order plus
 * removeEldestEntry), which Kotlin's own LinkedHashMap is final for outside the JVM. The
 * build imports this in place of Kotlin's only in files that mention removeEldestEntry.
 */
open class LinkedHashMap<K, V>(
    @Suppress("UNUSED_PARAMETER") initialCapacity: Int = 16,
    @Suppress("UNUSED_PARAMETER") loadFactor: Float = 0.75f,
    private val accessOrder: Boolean = false,
) : AbstractMutableMap<K, V>() {
    constructor(other: Map<out K, V>) : this() {
        putAll(other)
    }

    private val map = kotlin.collections.LinkedHashMap<K, V>()

    protected open fun removeEldestEntry(eldest: MutableMap.MutableEntry<K, V>?): Boolean = false

    override val entries: MutableSet<MutableMap.MutableEntry<K, V>> get() = map.entries

    override val size: Int get() = map.size

    override fun containsKey(key: K): Boolean = map.containsKey(key)

    override fun get(key: K): V? {
        if (!accessOrder || !map.containsKey(key)) return map[key]
        @Suppress("UNCHECKED_CAST")
        val value = map.remove(key) as V
        map[key] = value
        return value
    }

    override fun put(key: K, value: V): V? {
        val previous = if (accessOrder) map.remove(key) else null
        val old = map.put(key, value) ?: previous
        map.entries.firstOrNull()?.let { eldest -> if (removeEldestEntry(eldest)) map.remove(eldest.key) }
        return old
    }

    override fun remove(key: K): V? = map.remove(key)

    override fun clear() = map.clear()
}

/** `java.util.Map.replaceAll`. */
fun <K, V> MutableMap<K, V>.replaceAll(function: (K, V) -> V) {
    for (entry in entries) entry.setValue(function(entry.key, entry.value))
}

/** `java.util.Random`, for jitter: kotlin.random underneath, seeded when asked. */
class Random(seed: Long? = null) {
    private val random = if (seed == null) kotlin.random.Random.Default else kotlin.random.Random(seed)

    fun nextDouble(): Double = random.nextDouble()

    fun nextInt(bound: Int): Int = random.nextInt(bound)

    fun nextInt(): Int = random.nextInt()

    fun nextLong(): Long = random.nextLong()

    fun nextBoolean(): Boolean = random.nextBoolean()

    fun nextFloat(): Float = random.nextFloat()
}

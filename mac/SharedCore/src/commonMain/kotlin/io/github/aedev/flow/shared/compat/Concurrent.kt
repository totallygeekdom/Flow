// Stand-ins for java.util.concurrent, guarded by the compat synchronized().
package io.github.aedev.flow.shared.compat

class AtomicInteger(initial: Int = 0) {
    private var value = initial

    fun get(): Int = synchronized(this) { value }

    fun set(newValue: Int) = synchronized(this) { value = newValue }

    fun getAndSet(newValue: Int): Int = synchronized(this) { value.also { value = newValue } }

    fun incrementAndGet(): Int = addAndGet(1)

    fun decrementAndGet(): Int = addAndGet(-1)

    fun getAndIncrement(): Int = getAndAdd(1)

    fun getAndDecrement(): Int = getAndAdd(-1)

    fun addAndGet(delta: Int): Int = synchronized(this) { value += delta; value }

    fun getAndAdd(delta: Int): Int = synchronized(this) { value.also { value += delta } }

    fun compareAndSet(expected: Int, newValue: Int): Boolean =
        synchronized(this) { if (value == expected) { value = newValue; true } else false }

    fun updateAndGet(update: (Int) -> Int): Int = synchronized(this) { value = update(value); value }

    override fun toString(): String = get().toString()
}

class AtomicLong(initial: Long = 0) {
    private var value = initial

    fun get(): Long = synchronized(this) { value }

    fun set(newValue: Long) = synchronized(this) { value = newValue }

    fun getAndSet(newValue: Long): Long = synchronized(this) { value.also { value = newValue } }

    fun incrementAndGet(): Long = addAndGet(1)

    fun getAndIncrement(): Long = synchronized(this) { value.also { value += 1 } }

    fun addAndGet(delta: Long): Long = synchronized(this) { value += delta; value }

    fun compareAndSet(expected: Long, newValue: Long): Boolean =
        synchronized(this) { if (value == expected) { value = newValue; true } else false }

    fun updateAndGet(update: (Long) -> Long): Long = synchronized(this) { value = update(value); value }

    override fun toString(): String = get().toString()
}

class AtomicBoolean(initial: Boolean = false) {
    private var value = initial

    fun get(): Boolean = synchronized(this) { value }

    fun set(newValue: Boolean) = synchronized(this) { value = newValue }

    fun getAndSet(newValue: Boolean): Boolean = synchronized(this) { value.also { value = newValue } }

    fun compareAndSet(expected: Boolean, newValue: Boolean): Boolean =
        synchronized(this) { if (value == expected) { value = newValue; true } else false }
}

/** A HashMap whose every call takes the compat lock. */
class ConcurrentHashMap<K, V> : MutableMap<K, V> {
    private val map = HashMap<K, V>()

    companion object {
        /** A set view in Java; here a plain set behind the same global lock. */
        fun <T> newKeySet(): MutableSet<T> = SynchronizedSet()
    }

    override val size: Int get() = synchronized(this) { map.size }
    override val keys: MutableSet<K> get() = synchronized(this) { map.keys.toMutableSet() }
    override val values: MutableCollection<V> get() = synchronized(this) { map.values.toMutableList() }
    override val entries: MutableSet<MutableMap.MutableEntry<K, V>> get() = synchronized(this) { HashMap(map).entries }

    override fun isEmpty(): Boolean = synchronized(this) { map.isEmpty() }

    override fun containsKey(key: K): Boolean = synchronized(this) { map.containsKey(key) }

    override fun containsValue(value: V): Boolean = synchronized(this) { map.containsValue(value) }

    override fun get(key: K): V? = synchronized(this) { map[key] }

    override fun put(key: K, value: V): V? = synchronized(this) { map.put(key, value) }

    override fun remove(key: K): V? = synchronized(this) { map.remove(key) }

    /** Swaps [key]'s value only while it is still [old]. */
    fun replace(key: K, old: V, new: V): Boolean = synchronized(this) {
        if (map[key] != old) return@synchronized false
        map[key] = new
        true
    }

    /** Removes [key] only while it still maps to [value]. */
    fun remove(key: K, value: V): Boolean = synchronized(this) {
        if (map[key] != value) return@synchronized false
        map.remove(key)
        true
    }

    override fun putAll(from: Map<out K, V>) = synchronized(this) { map.putAll(from) }

    override fun clear() = synchronized(this) { map.clear() }

    fun putIfAbsent(key: K, value: V): V? = synchronized(this) { map[key] ?: run { map[key] = value; null } }

    fun computeIfAbsent(key: K, compute: (K) -> V): V = synchronized(this) { map.getOrPut(key) { compute(key) } }

    fun getOrDefault(key: K, default: V): V = synchronized(this) { map[key] ?: default }
}

private class SynchronizedSet<T> : AbstractMutableSet<T>() {
    private val set = HashSet<T>()

    override val size: Int get() = synchronized(this) { set.size }

    override fun add(element: T): Boolean = synchronized(this) { set.add(element) }

    override fun contains(element: T): Boolean = synchronized(this) { element in set }

    override fun iterator(): MutableIterator<T> = synchronized(this) { set.toMutableList().iterator() }

    override fun remove(element: T): Boolean = synchronized(this) { set.remove(element) }
}

/** java.util.concurrent.ConcurrentLinkedQueue, as far as collecting results from several coroutines. */
class ConcurrentLinkedQueue<E> private constructor(private val items: MutableList<E>) : Collection<E> {
    constructor() : this(mutableListOf())

    private fun copy(): List<E> = synchronized(this) { items.toList() }

    override val size: Int get() = synchronized(this) { items.size }

    override fun isEmpty(): Boolean = size == 0

    override fun contains(element: E): Boolean = element in copy()

    override fun containsAll(elements: Collection<E>): Boolean = copy().containsAll(elements)

    override fun iterator(): Iterator<E> = copy().iterator()

    fun add(element: E): Boolean = synchronized(this) { items.add(element) }

    operator fun plusAssign(more: Iterable<E>) {
        synchronized(this) { items.addAll(more) }
    }
}

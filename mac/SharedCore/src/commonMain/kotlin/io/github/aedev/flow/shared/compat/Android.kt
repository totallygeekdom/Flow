// Stand-ins for the few androidx and java.net types the YouTube code names.
package io.github.aedev.flow.shared.compat

/** androidx.annotation.VisibleForTesting: documentation only. */
annotation class VisibleForTesting(val otherwise: Int = 2)

/** java.net.Proxy: the Mac doesn't route YouTube through a proxy yet, so this only carries the setting. */
class Proxy(val type: Type = Type.DIRECT, val address: Any? = null) {
    enum class Type { DIRECT, HTTP, SOCKS }

    companion object {
        val NO_PROXY = Proxy()
    }
}

/** Kotlin/JVM's assert(), which is off unless the JVM runs with -ea; so a no-op. */
@Suppress("UNUSED_PARAMETER")
fun assert(value: Boolean) = Unit

@Suppress("UNUSED_PARAMETER")
inline fun assert(value: Boolean, lazyMessage: () -> Any) = Unit

/** androidx.collection.LruCache: least recently used entries go first once [maxSize] is passed. */
open class LruCache<K : Any, V : Any>(private var maxSize: Int) {
    private val map = LinkedHashMap<K, V>()
    private var size = 0

    operator fun get(key: K): V? = synchronized(this) {
        map.remove(key)?.also { map[key] = it } // move to most recent
    }

    fun put(key: K, value: V): V? {
        val previous = synchronized(this) {
            size += safeSizeOf(key, value)
            map.remove(key)?.also { size -= safeSizeOf(key, it) }.also { map[key] = value }
        }
        if (previous != null) entryRemoved(false, key, previous, value)
        trimToSize(maxSize)
        return previous
    }

    operator fun set(key: K, value: V) {
        put(key, value)
    }

    fun remove(key: K): V? {
        val previous = synchronized(this) { map.remove(key)?.also { size -= safeSizeOf(key, it) } }
        if (previous != null) entryRemoved(false, key, previous, null)
        return previous
    }

    fun evictAll() = trimToSize(-1)

    fun size(): Int = synchronized(this) { size }

    fun maxSize(): Int = synchronized(this) { maxSize }

    fun resize(maxSize: Int) {
        synchronized(this) { this.maxSize = maxSize }
        trimToSize(maxSize)
    }

    /** Oldest first, like the Android version. */
    fun snapshot(): Map<K, V> = synchronized(this) { LinkedHashMap(map) }

    fun trimToSize(maxSize: Int) {
        while (true) {
            val evicted = synchronized(this) {
                if (size <= maxSize || map.isEmpty()) return
                // Read the entry before removing it: Kotlin/Native's entry throws once its map changes.
                val eldest = map.entries.first().let { it.key to it.value }
                map.remove(eldest.first)
                size -= safeSizeOf(eldest.first, eldest.second)
                eldest
            }
            entryRemoved(true, evicted.first, evicted.second, null)
        }
    }

    protected open fun sizeOf(key: K, value: V): Int = 1

    protected open fun entryRemoved(evicted: Boolean, key: K, oldValue: V, newValue: V?) = Unit

    private fun safeSizeOf(key: K, value: V): Int = sizeOf(key, value).also { check(it >= 0) { "Negative size: $key=$value" } }
}

/**
 * Stands in for `@Synchronized`, which Kotlin/Native doesn't support. It doesn't lock:
 * the Mac calls FlowNeuro from one coroutine at a time (see FlowNeuro.kt).
 */
@Target(AnnotationTarget.FUNCTION, AnnotationTarget.PROPERTY_GETTER, AnnotationTarget.PROPERTY_SETTER)
annotation class Synchronized

/** Hilt and javax.inject annotations: the Mac builds its objects by hand. */
@Target(AnnotationTarget.CLASS)
annotation class Singleton

@Target(AnnotationTarget.CONSTRUCTOR, AnnotationTarget.FIELD, AnnotationTarget.FUNCTION)
annotation class Inject

@Target(AnnotationTarget.VALUE_PARAMETER, AnnotationTarget.FIELD)
annotation class ApplicationContext

/** Gson's field name annotation; the Mac reads JSON with kotlinx instead. */
@Target(AnnotationTarget.FIELD, AnnotationTarget.PROPERTY, AnnotationTarget.VALUE_PARAMETER)
annotation class SerializedName(val value: String)

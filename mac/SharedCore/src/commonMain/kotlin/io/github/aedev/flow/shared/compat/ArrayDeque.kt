package io.github.aedev.flow.shared.compat

/** The few java.util.ArrayDeque calls Android's Home mixer makes, over Kotlin's deque. */
class ArrayDeque<E> private constructor(private val items: kotlin.collections.ArrayDeque<E>) : MutableList<E> by items {
    constructor() : this(kotlin.collections.ArrayDeque<E>())

    constructor(initial: Collection<E>) : this(kotlin.collections.ArrayDeque(initial))

    fun pollFirst(): E? = items.removeFirstOrNull()

    fun addLast(element: E) = items.addLast(element)
}

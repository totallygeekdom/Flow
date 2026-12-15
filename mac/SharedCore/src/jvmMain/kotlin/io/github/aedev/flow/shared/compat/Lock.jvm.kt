package io.github.aedev.flow.shared.compat

import java.util.concurrent.locks.ReentrantLock

private val lock = ReentrantLock()

@PublishedApi internal actual fun globalLock() = lock.lock()

@PublishedApi internal actual fun globalUnlock() = lock.unlock()

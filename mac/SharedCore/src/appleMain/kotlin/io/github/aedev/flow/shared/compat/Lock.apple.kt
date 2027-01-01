package io.github.aedev.flow.shared.compat

import platform.Foundation.NSRecursiveLock

private val lock = NSRecursiveLock()

@PublishedApi internal actual fun globalLock() = lock.lock()

@PublishedApi internal actual fun globalUnlock() = lock.unlock()

package io.github.aedev.flow.platform.memory

/** Twin of platform/memory/DeviceTier.kt: a Mac is never a small-heap device. */
class DeviceTier {
    val isSmallHeap: Boolean get() = false
}

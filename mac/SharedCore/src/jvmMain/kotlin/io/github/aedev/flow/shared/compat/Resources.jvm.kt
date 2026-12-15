package io.github.aedev.flow.shared.compat

private object ResourceAnchor

// `ResourceAnchor::class.java` would pick up the compat `java` extension in this package.
internal actual fun platformResourceBytes(path: String): ByteArray? =
    ResourceAnchor.javaClass.classLoader.getResourceAsStream(path)?.use { it.readBytes() }

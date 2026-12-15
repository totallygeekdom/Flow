package io.github.aedev.flow.shared.compat

private object ResourceAnchor

// `ResourceAnchor::class.java` would pick up the compat `java` extension in this package.
internal actual fun platformResourceText(path: String): String? =
    ResourceAnchor.javaClass.classLoader.getResourceAsStream(path)?.use { it.readBytes().decodeToString() }

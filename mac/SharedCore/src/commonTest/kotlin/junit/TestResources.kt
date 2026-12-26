package junit

import io.github.aedev.flow.shared.compat.InputStream
import io.github.aedev.flow.shared.compat.platformReadFile

/** A file from Android's app/src/test/resources. Gradle runs tests from mac/SharedCore on every platform. */
fun testResource(path: String): InputStream? =
    platformReadFile("../../app/src/test/resources" + path)?.let { InputStream(it.encodeToByteArray()) }

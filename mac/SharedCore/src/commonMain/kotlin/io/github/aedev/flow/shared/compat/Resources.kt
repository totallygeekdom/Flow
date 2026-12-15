package io.github.aedev.flow.shared.compat

import kotlin.reflect.KClass

/** `SomeClass::class.java`, for its one use here: reading a bundled resource file. */
class JavaClass internal constructor() {
    /** [path] is absolute within the resources folder, e.g. "/neuro/stop/en.txt". */
    fun getResourceAsStream(path: String): InputStream? = platformResourceText(path.removePrefix("/"))?.let(::InputStream)
}

val KClass<*>.java: JavaClass get() = JavaClass()

/** A resource's contents; only ever read as UTF-8 text. */
class InputStream internal constructor(internal val text: String)

class BufferedReader internal constructor(private val text: String) {
    fun <T> useLines(block: (Sequence<String>) -> T): T = block(text.lineSequence())

    fun readText(): String = text

    fun readLines(): List<String> = text.lines()
}

@Suppress("UNUSED_PARAMETER")
fun InputStream.bufferedReader(charset: Charset = Charsets.UTF_8): BufferedReader = BufferedReader(text)

/** A file from app/src/main/resources by relative path, or null when there's none. */
internal expect fun platformResourceText(path: String): String?

/** `androidx.annotation.StringRes`. */
@Target(AnnotationTarget.VALUE_PARAMETER, AnnotationTarget.PROPERTY, AnnotationTarget.FIELD, AnnotationTarget.FUNCTION)
annotation class StringRes

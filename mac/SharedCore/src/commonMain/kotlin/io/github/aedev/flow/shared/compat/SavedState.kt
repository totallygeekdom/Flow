package io.github.aedev.flow.shared.compat

/** Android keeps this across process death; on the Mac it lasts as long as its owner. */
class SavedStateHandle {
    private val values = HashMap<String, Any?>()

    @Suppress("UNCHECKED_CAST")
    operator fun <T> get(key: String): T? = values[key] as T?

    operator fun <T> set(key: String, value: T?) {
        values[key] = value
    }
}

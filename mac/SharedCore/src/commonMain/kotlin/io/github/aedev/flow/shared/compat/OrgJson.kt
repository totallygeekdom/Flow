package io.github.aedev.flow.shared.compat

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray as KJsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject as KJsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull

/**
 * `org.json.JSONObject`, read-only, over kotlinx.serialization. FlowNeuro only uses it to read
 * brains saved by old app versions.
 */
class JSONObject private constructor(private val obj: KJsonObject) {
    constructor(json: String) : this(Json.parseToJsonElement(json) as? KJsonObject ?: throw JSONException("not an object"))

    fun keys(): Iterator<String> = obj.keys.iterator()

    fun length(): Int = obj.size

    fun has(key: String): Boolean = key in obj

    fun optJSONObject(key: String): JSONObject? = (obj[key] as? KJsonObject)?.let(::JSONObject)

    fun optJSONArray(key: String): JSONArray? = (obj[key] as? KJsonArray)?.let(::JSONArray)

    fun getDouble(key: String): Double = primitive(key).doubleOrNull ?: throw JSONException("$key is not a number")

    fun getInt(key: String): Int = primitive(key).let { it.intOrNull ?: it.doubleOrNull?.toInt() } ?: throw JSONException("$key is not a number")

    fun getString(key: String): String = primitive(key).content

    fun optDouble(key: String, fallback: Double = Double.NaN): Double = (obj[key] as? JsonPrimitive)?.doubleOrNull ?: fallback

    fun optInt(key: String, fallback: Int = 0): Int = (obj[key] as? JsonPrimitive)?.let { it.intOrNull ?: it.doubleOrNull?.toInt() } ?: fallback

    fun optBoolean(key: String, fallback: Boolean = false): Boolean = (obj[key] as? JsonPrimitive)?.booleanOrNull ?: fallback

    fun optString(key: String, fallback: String = ""): String = (obj[key] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content ?: fallback

    private fun primitive(key: String): JsonPrimitive = obj[key] as? JsonPrimitive ?: throw JSONException("no value for $key")
}

/** `org.json.JSONArray`, read-only. */
class JSONArray internal constructor(private val array: KJsonArray) {
    fun length(): Int = array.size

    fun getString(index: Int): String = (array[index] as? JsonPrimitive)?.content ?: throw JSONException("no string at $index")

    fun optString(index: Int, fallback: String = ""): String = (array.getOrNull(index) as? JsonPrimitive)?.content ?: fallback

    fun getDouble(index: Int): Double = (array[index] as? JsonPrimitive)?.doubleOrNull ?: throw JSONException("no number at $index")

    fun optJSONObject(index: Int): JSONObject? = (array.getOrNull(index) as? KJsonObject)?.let { JSONObject(it.toString()) }

    fun get(index: Int): JsonElement = array[index]
}

class JSONException(message: String) : RuntimeException(message)

/** kotlinx's JVM-only `Json.encodeToStream`, for the stores' export. */
inline fun <reified T> Json.encodeToStream(value: T, stream: OutputStream) = stream.write(encodeToString(value).encodeToByteArray())

package io.github.aedev.flow.shared

import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.doubleOrNull

/** Folds the retired Swift engine's brain.json into a brain in Android's export format. */
internal object SwiftBrain {
    /** Null when [old] doesn't look like the Swift engine's brain. */
    fun merge(current: JsonObject, old: JsonObject, now: Long): JsonObject? {
        if ("globalVector" !in old || "channelScores" !in old) return null
        val merged = current.toMutableMap()
        merged["global"] = vector(current["global"], old["globalVector"])
        merged["recentVector"] = vector(current["recentVector"], old["recentVector"])
        merged["channelScores"] = gaps(current["channelScores"], old["channelScores"])
        merged["interactions"] = larger(current["interactions"], old["totalInteractions"])
        merged["idfTotalDocuments"] = larger(current["idfTotalDocuments"], old["idfTotalDocuments"])
        merged["idfWordFrequency"] = largerValues(current["idfWordFrequency"], old["idfWordFrequency"])
        merged["watchHistoryMap"] = largerValues(current["watchHistoryMap"], old["watchHistoryMap"])
        val suppressed = (old["suppressedVideoIds"] as? kotlinx.serialization.json.JsonArray).orEmpty()
        merged["suppressedVideoIds"] =
            JsonObject(
                suppressed.filterIsInstance<JsonPrimitive>().associate { it.content to JsonPrimitive(now) } +
                    entries(current["suppressedVideoIds"]),
            )
        return JsonObject(merged)
    }

    private fun entries(element: JsonElement?): Map<String, JsonElement> = (element as? JsonObject).orEmpty()

    private fun gaps(current: JsonElement?, old: JsonElement?) = JsonObject(entries(old) + entries(current))

    private fun number(element: JsonElement?): Double? = (element as? JsonPrimitive)?.doubleOrNull

    private fun larger(current: JsonElement?, old: JsonElement?): JsonElement =
        if ((number(old) ?: 0.0) > (number(current) ?: 0.0)) old!! else current ?: JsonPrimitive(0)

    private fun largerValues(current: JsonElement?, old: JsonElement?): JsonObject {
        val result = entries(current).toMutableMap()
        entries(old).forEach { (key, value) -> result[key] = larger(result[key], value) }
        return JsonObject(result)
    }

    private fun vector(current: JsonElement?, old: JsonElement?): JsonElement {
        val topics = entries(entries(current)["topics"])
        // With no topics here yet, the old vector's length and pacing say more than the defaults.
        val base = if (topics.isEmpty()) entries(current) + entries(old) else entries(current)
        return JsonObject(base + ("topics" to gaps(entries(current)["topics"], entries(old)["topics"])))
    }
}

package io.github.aedev.flow.data.repository

import io.github.aedev.flow.data.model.SponsorBlockCategories
import io.github.aedev.flow.data.model.SponsorBlockSegment
import io.github.aedev.flow.shared.Sha256
import io.github.aedev.flow.shared.platformHttpEngine
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.parameter
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonPrimitive
import kotlin.random.Random

@Serializable
private class HashedSegment(
    val category: String,
    val segment: List<Float> = emptyList(),
    @SerialName("UUID") val uuid: String = "",
    val actionType: String = "",
)

@Serializable
private class HashedVideo(
    @SerialName("videoID") val videoId: String,
    val segments: List<HashedSegment> = emptyList(),
)

/** Twin of Android's repository (OkHttp and Gson there): the same lookup, by hash prefix. */
class SponsorBlockRepository(private val server: String = "https://sponsor.ajay.app") {
    private val client by lazy { HttpClient(platformHttpEngine()) }

    /** Segments for [videoId]. Only a hash prefix of the id is sent; the match is picked here. */
    suspend fun getSegments(videoId: String): List<SponsorBlockSegment> =
        try {
            val prefix = Sha256.digest(videoId.encodeToByteArray())
                .joinToString("") { (it.toInt() and 0xff).toString(16).padStart(2, '0') }
                .take(4)
            val response = client.get("$server/api/skipSegments/$prefix") {
                parameter("categories", SponsorBlockCategories.all.toJsonArray())
                parameter("actionTypes", SponsorBlockCategories.actionTypes.toJsonArray())
            }
            if (response.status.value in 200..299) parse(response.bodyAsText(), videoId) else emptyList()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            emptyList()
        }

    /** Sends a new segment, with Android's parameters. True when the server takes it. */
    suspend fun submitSegment(videoId: String, startTime: Float, endTime: Float, category: String, userId: String): Boolean =
        try {
            client.post("$server/api/skipSegments") {
                parameter("videoID", videoId)
                parameter("startTime", startTime.toString())
                parameter("endTime", endTime.toString())
                parameter("category", category)
                parameter("userID", userId)
                parameter("userAgent", "FlowYouTube/1.0")
                parameter("UUID", List(32) { Random.nextInt(16).toString(16) }.joinToString(""))
                parameter("duration", (endTime - startTime).toString())
                setBody("")
            }.status.value in 200..299
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            false
        }

    internal fun parse(body: String, videoId: String): List<SponsorBlockSegment> =
        json.decodeFromString(ListSerializer(HashedVideo.serializer()), body)
            .firstOrNull { it.videoId == videoId }
            ?.segments
            .orEmpty()
            .map { SponsorBlockSegment(it.category, it.segment, it.uuid, it.actionType) }

    private fun List<String>.toJsonArray(): String = JsonArray(map { JsonPrimitive(it) }).toString()

    private companion object {
        val json = Json { ignoreUnknownKeys = true }
    }
}

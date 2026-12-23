package io.github.aedev.flow.data.repository

import io.github.aedev.flow.data.model.SponsorBlockCategories
import io.github.aedev.flow.data.model.SponsorBlockSegment
import io.github.aedev.flow.shared.Sha256
import io.github.aedev.flow.shared.platformHttpEngine
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.parameter
import io.ktor.client.statement.bodyAsText
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonPrimitive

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
class SponsorBlockRepository {
    private val client by lazy { HttpClient(platformHttpEngine()) }

    /** Segments for [videoId]. Only a hash prefix of the id is sent; the match is picked here. */
    suspend fun getSegments(videoId: String): List<SponsorBlockSegment> =
        try {
            val prefix = Sha256.digest(videoId.encodeToByteArray())
                .joinToString("") { (it.toInt() and 0xff).toString(16).padStart(2, '0') }
                .take(4)
            val response = client.get("https://sponsor.ajay.app/api/skipSegments/$prefix") {
                parameter("categories", SponsorBlockCategories.all.toJsonArray())
                parameter("actionTypes", SponsorBlockCategories.actionTypes.toJsonArray())
            }
            if (response.status.value in 200..299) parse(response.bodyAsText(), videoId) else emptyList()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            emptyList()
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

package io.github.aedev.flow.player.dlna

import io.ktor.client.HttpClient
import io.ktor.client.request.header
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.http.content.ByteArrayContent
import io.ktor.http.ContentType
import io.ktor.http.isSuccess
import kotlin.coroutines.cancellation.CancellationException

/** Twin of Android's DlnaTransport: a renderer's AVTransport actions over SOAP. */
internal class DlnaTransport(
    private val http: HttpClient,
) {
    suspend fun setUri(
        device: DlnaDevice,
        uri: String,
        metadata: String,
    ) {
        send(
            device,
            "SetAVTransportURI",
            "<InstanceID>0</InstanceID>" +
                "<CurrentURI>${CastXml.escape(uri)}</CurrentURI>" +
                "<CurrentURIMetaData>${CastXml.escape(metadata)}</CurrentURIMetaData>",
        )
    }

    suspend fun play(device: DlnaDevice) = send(device, "Play", "<InstanceID>0</InstanceID><Speed>1</Speed>")

    suspend fun stop(device: DlnaDevice) = send(device, "Stop", "<InstanceID>0</InstanceID>")

    /** The renderer's transport state (PLAYING, PAUSED_PLAYBACK, STOPPED, …), or null when it didn't answer. */
    suspend fun state(device: DlnaDevice): String? =
        try {
            val response = request(device, "GetTransportInfo", "<InstanceID>0</InstanceID>").bodyAsText()
            Regex("<CurrentTransportState>([^<]+)</CurrentTransportState>").find(response)?.groupValues?.get(1)
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            null
        }

    private suspend fun send(
        device: DlnaDevice,
        action: String,
        args: String,
    ) {
        if (device.avTransportUrl.isBlank()) return
        val response = request(device, action, args)
        if (!response.status.isSuccess()) {
            throw IllegalStateException("SOAP $AV_TRANSPORT#$action failed (${response.status.value}): ${response.bodyAsText()}")
        }
    }

    private suspend fun request(
        device: DlnaDevice,
        action: String,
        args: String,
    ) = http.post(device.avTransportUrl) {
        header("SOAPAction", "\"$AV_TRANSPORT#$action\"")
        setBody(
            ByteArrayContent(
                CastXml.soapEnvelope(action, AV_TRANSPORT, args).encodeToByteArray(),
                ContentType.parse("text/xml; charset=\"utf-8\""),
            ),
        )
    }

    private companion object {
        const val AV_TRANSPORT = "urn:schemas-upnp-org:service:AVTransport:1"
    }
}

package io.github.aedev.flow.shared

import io.github.aedev.flow.data.video.DownloadStreamPolicy
import io.github.aedev.flow.data.video.storage.DownloadNaming
import io.github.aedev.flow.data.video.downloader.work.DownloadQueuePlan
import io.github.aedev.flow.data.local.dao.QueuedDownload
import io.github.aedev.flow.data.local.entity.DownloadItemStatus
import io.github.aedev.flow.innertube.models.response.PlayerResponse.StreamingData.Format
import io.github.aedev.flow.player.stream.VideoCodecUtils
import io.github.aedev.flow.ui.components.shared.DownloadSheetChoices

/** One resolution of the download sheet. [badge] is "4K", "2K", "HD" or null. */
class SharedDownloadVideo(
    val itag: Int,
    val url: String,
    val height: Int,
    val label: String,
    val badge: String?,
    /** 0 when YouTube didn't say. */
    val bytes: Long,
)

/** One sound stream: [trackId] tells dubbed tracks with the same itag apart. */
class SharedDownloadAudio(
    val itag: Int,
    val url: String,
    val trackId: String?,
    /** "M4A 128". */
    val format: String,
    val kbps: Int,
    val language: String?,
    val isOriginal: Boolean,
    val bytes: Long,
)

/**
 * Android's download sheet choices for one video. Only H.264 pictures are offered: AVFoundation,
 * which joins the picture and the sound, can't put VP9 or AV1 in an MP4 on every Mac.
 */
class SharedDownloadOptions internal constructor(formats: List<Format>) {
    private val videoFormats =
        DownloadStreamPolicy.buildDownloadVideoFormats(formats)
            .filter { DownloadStreamPolicy.videoCodecKey(it) == "h264" }
    private val audioFormats = DownloadStreamPolicy.buildDownloadAudioFormats(formats)
    private val qualities = DownloadSheetChoices.qualities(videoFormats)

    /** Highest first. */
    val videos: List<SharedDownloadVideo> =
        qualities.mapNotNull { quality ->
            val option = DownloadSheetChoices.option(quality, null, "h264") ?: return@mapNotNull null
            val format = quality.format(option) ?: return@mapNotNull null
            SharedDownloadVideo(
                itag = format.itag,
                url = format.url.orEmpty(),
                height = quality.height,
                label = VideoCodecUtils.qualityLabelWithFrameRate(quality.height, quality.fps),
                badge =
                    when {
                        quality.height >= 2160 -> "4K"
                        quality.height >= 1440 -> "2K"
                        quality.height >= 1080 -> "HD"
                        else -> null
                    },
                bytes = format.contentLength ?: 0,
            )
        }

    val audios: List<SharedDownloadAudio> = audioFormats.map(::audio)

    /** One stream per language, the best of each. */
    val audioTracks: List<SharedDownloadAudio> = DownloadStreamPolicy.audioTrackChoices(audioFormats).map(::audio)

    /** The sound Android takes with a video: the preferred language, or the original. */
    fun defaultAudio(preferredLanguage: String?): SharedDownloadAudio? =
        DownloadStreamPolicy.pickAacAudio(audioFormats, preferredLanguage)?.let(::audio)

    /** The audio-only tiles shown before "all languages". */
    fun primaryAudios(preferredLanguage: String?): List<SharedDownloadAudio> =
        DownloadSheetChoices
            .primaryAudio(audioFormats, DownloadStreamPolicy.pickAacAudio(audioFormats, preferredLanguage)?.audioTrack?.id)
            .map(::audio)

    /** The height the sheet opens on; 0 asks for the best. */
    fun preselectedHeight(preferredHeight: Int): Int = DownloadSheetChoices.preselect(qualities, preferredHeight)?.height ?: 0

    private fun audio(format: Format) =
        SharedDownloadAudio(
            itag = format.itag,
            url = format.url.orEmpty(),
            trackId = format.audioTrack?.id,
            format = DownloadStreamPolicy.audioFormatLabel(format, "Audio"),
            kbps = DownloadStreamPolicy.audioBitrateKbps(format),
            language = DownloadStreamPolicy.audioLanguageLabel(format),
            isOriginal = format.isOriginal,
            bytes = format.contentLength ?: 0,
        )
}

/** Android's queue plan: which downloads to start and which to stop. */
object SharedDownloadQueue {
    /** [ids], [states] line up, in queue order; states are Android's DownloadItemStatus names. */
    fun toStart(ids: List<String>, states: List<String>, running: Set<String>, limit: Int, held: Set<String>): List<String> =
        DownloadQueuePlan.of(
            ids.zip(states) { id, state -> QueuedDownload(id, DownloadItemStatus.valueOf(state)) },
            running,
            limit,
            held,
        ).toStart
}

/** Android's names for downloaded files. */
object SharedDownloadFiles {
    /** "Title.mp4", or "Title (2).mp4" when a file in [taken] already has that name. */
    fun fileName(title: String, fallback: String, extension: String, taken: List<String>): String {
        val used = taken.toHashSet()
        return DownloadNaming.unique(DownloadNaming.fileName(title, fallback, extension)) { it in used }
    }
}

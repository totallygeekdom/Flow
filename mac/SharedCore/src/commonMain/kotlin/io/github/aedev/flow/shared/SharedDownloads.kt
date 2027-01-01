package io.github.aedev.flow.shared

import io.github.aedev.flow.data.video.DownloadStreamPolicy
import io.github.aedev.flow.data.video.storage.DownloadNaming
import io.github.aedev.flow.data.video.downloader.work.DownloadQueuePlan
import io.github.aedev.flow.data.local.dao.QueuedDownload
import io.github.aedev.flow.data.local.entity.DownloadItemStatus
import io.github.aedev.flow.innertube.models.response.PlayerResponse.StreamingData.Format
import io.github.aedev.flow.player.stream.VideoCodecUtils
import io.github.aedev.flow.ui.components.shared.DownloadSheetChoices

/** One picture stream of the download sheet. [badge] is "4K", "2K", "HD" or null. */
class SharedDownloadVideo(
    val itag: Int,
    val url: String,
    val height: Int,
    val label: String,
    val badge: String?,
    /** 0 when YouTube didn't say. */
    val bytes: Long,
    /** Android's codec key: "h264", "av1" or "vp9". */
    val codec: String,
    /** "H264", "AV1". */
    val codecLabel: String,
    val hdr: Boolean,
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
 * Android's download sheet choices for one video. AVFoundation joins the picture and the sound, so
 * only what it can read is offered: H.264, and AV1 on a Mac that decodes it. YouTube's VP9 comes in
 * WebM files, which macOS can't read.
 */
class SharedDownloadOptions internal constructor(formats: List<Format>) {
    private val ladder = DownloadStreamPolicy.buildDownloadVideoFormats(formats)
    private val audioFormats = DownloadStreamPolicy.buildDownloadAudioFormats(formats)

    private fun qualities(av1: Boolean) =
        DownloadSheetChoices.qualities(
            ladder.filter {
                val codec = DownloadStreamPolicy.videoCodecKey(it)
                codec == "h264" || (av1 && codec == "av1")
            },
        )

    /** Every codec and range of every resolution, highest resolution first. */
    fun videoFormats(av1: Boolean): List<SharedDownloadVideo> =
        qualities(av1).flatMap { quality ->
            quality.options.mapNotNull { option -> quality.format(option)?.let { video(quality.height, it) } }
        }

    /**
     * One per resolution, highest first: the one Android opens on, which is [preferredCodec]
     * ("h264", "av1" or null for Auto) when that resolution has it.
     */
    fun videos(av1: Boolean, preferredCodec: String?): List<SharedDownloadVideo> =
        qualities(av1).mapNotNull { quality ->
            val option = DownloadSheetChoices.option(quality, null, preferredCodec) ?: return@mapNotNull null
            quality.format(option)?.let { video(quality.height, it) }
        }

    /** Resolutions YouTube has that this Mac can't save, each with the codec that would be best. */
    fun unsaveable(av1: Boolean): List<SharedDownloadVideo> {
        val offered = qualities(av1).map { it.height }.toSet()
        return DownloadSheetChoices
            .qualities(ladder)
            .filter { it.height !in offered }
            .mapNotNull { quality ->
                val format =
                    quality.formats.firstOrNull { DownloadStreamPolicy.videoCodecKey(it) == "av1" }
                        ?: quality.formats.firstOrNull()
                format?.let { video(quality.height, it) }
            }
    }

    private fun video(height: Int, format: Format): SharedDownloadVideo {
        val codec = DownloadStreamPolicy.videoCodecKey(format)
        return SharedDownloadVideo(
            itag = format.itag,
            url = format.url.orEmpty(),
            height = height,
            label = VideoCodecUtils.qualityLabelWithFrameRate(height, format.fps ?: 0),
            badge =
                when {
                    height >= 2160 -> "4K"
                    height >= 1440 -> "2K"
                    height >= 1080 -> "HD"
                    else -> null
                },
            bytes = format.contentLength ?: 0,
            codec = codec,
            codecLabel = VideoCodecUtils.codecLabelFromKey(codec),
            hdr = DownloadStreamPolicy.isHdr(format),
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

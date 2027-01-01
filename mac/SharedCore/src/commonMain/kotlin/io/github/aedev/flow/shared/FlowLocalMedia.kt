package io.github.aedev.flow.shared

import io.github.aedev.flow.data.localmedia.LocalMediaItem
import io.github.aedev.flow.data.localmedia.LocalMediaSettings
import io.github.aedev.flow.data.localmedia.hiddenReason
import io.github.aedev.flow.ui.screens.library.LengthFilter
import io.github.aedev.flow.ui.screens.library.LocalFilters
import io.github.aedev.flow.ui.screens.library.LocalPlayback
import io.github.aedev.flow.ui.screens.library.LocalSort
import io.github.aedev.flow.ui.screens.library.QualityFilter
import io.github.aedev.flow.ui.screens.library.WatchState
import io.github.aedev.flow.ui.screens.library.applyLocalFilters
import io.github.aedev.flow.ui.screens.library.continueWatching
import io.github.aedev.flow.ui.screens.library.folders
import io.github.aedev.flow.ui.screens.library.watchState

/** A video file as the Mac found it. [id] is the number its `local_` id is made from. */
data class SharedLocalFile(
    val id: Long,
    val title: String,
    val fileName: String,
    val durationMs: Long,
    val sizeBytes: Long,
    val dateAddedMs: Long,
    val width: Int,
    val height: Int,
    val folderId: String,
    val folderName: String,
    val artist: String,
)

/** What you chose to see. [sort], [length] and [quality] are Android's enum names. */
data class SharedLocalChoice(
    val query: String,
    val sort: String,
    val length: String,
    val quality: String,
    val portraitOnly: Boolean,
    val unwatchedOnly: Boolean,
    val foldersView: Boolean,
    val openFolderId: String?,
    val hiddenFolderIds: List<String>,
)

/** How far a file was played (0 to 1) and when. */
data class SharedLocalPlayed(val mediaId: String, val fraction: Float, val lastPlayedMs: Long)

data class SharedLocalFolder(val id: String, val name: String, val count: Int, val sizeBytes: Long, val coverId: Long)

data class SharedLocalState(
    /** The files shown, in order, by [SharedLocalFile.id]. */
    val items: List<Long>,
    val totalCount: Int,
    val folders: List<SharedLocalFolder>,
    /** Folder rows instead of files: the Folders view with no folder open and nothing searched. */
    val listsFolders: Boolean,
    val continueWatching: List<Long>,
    val hiddenCount: Int,
    val newIds: List<Long>,
    val isFiltering: Boolean,
)

/** Android's local media screen (LocalMediaViewModel.buildState), for videos. */
object FlowLocalMedia {
    fun state(
        files: List<SharedLocalFile>,
        choice: SharedLocalChoice,
        played: List<SharedLocalPlayed>,
        nowMs: Long,
    ): SharedLocalState {
        val settings = LocalMediaSettings(hiddenFolderIds = choice.hiddenFolderIds.toSet())
        val playback = LocalPlayback(
            fraction = played.associate { it.mediaId to it.fraction },
            lastPlayedMs = played.associate { it.mediaId to it.lastPlayedMs },
        )
        val filters = LocalFilters(
            query = choice.query,
            sort = LocalSort.entries.firstOrNull { it.name == choice.sort } ?: LocalSort.DATE_ADDED,
            length = LengthFilter.entries.firstOrNull { it.name == choice.length } ?: LengthFilter.ANY,
            quality = QualityFilter.entries.firstOrNull { it.name == choice.quality } ?: QualityFilter.ANY,
            portraitOnly = choice.portraitOnly,
            unwatchedOnly = choice.unwatchedOnly,
        )
        val (hidden, shown) = files.map(::item).partition { it.hiddenReason(settings) != null }
        val folders = shown.folders()
        val open = choice.openFolderId?.let { id -> folders.firstOrNull { it.id == id } }
        return SharedLocalState(
            items = (open?.items ?: shown).applyLocalFilters(filters, playback, nowMs).map { it.id },
            totalCount = shown.size,
            folders = folders.map {
                SharedLocalFolder(it.id, it.name, it.items.size, it.sizeBytes, it.items.first().id)
            },
            listsFolders = choice.foldersView && open == null && filters.query.isBlank(),
            continueWatching = shown.continueWatching(playback, nowMs).map { it.id },
            hiddenCount = hidden.size,
            newIds = shown.filter { it.watchState(playback, nowMs) == WatchState.NEW }.map { it.id },
            isFiltering = filters.isFiltering,
        )
    }

    private fun item(file: SharedLocalFile) =
        LocalMediaItem(
            id = file.id,
            isVideo = true,
            contentUri = "",
            title = file.title,
            fileName = file.fileName,
            durationMs = file.durationMs,
            sizeBytes = file.sizeBytes,
            dateAddedMs = file.dateAddedMs,
            width = file.width,
            height = file.height,
            folderId = file.folderId,
            folderName = file.folderName,
            artist = file.artist,
        )
}

package io.github.aedev.flow.shared

import io.github.aedev.flow.data.model.LiveChatMessage
import io.github.aedev.flow.data.model.LiveChatMessageType
import io.github.aedev.flow.data.repository.LiveChatRepository
import io.github.aedev.flow.ui.screens.player.ChatReplayController
import io.github.aedev.flow.ui.screens.player.ChatReplayPlayback
import io.github.aedev.flow.ui.screens.player.LiveChatController
import io.github.aedev.flow.ui.screens.player.LiveChatSurface
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch

/** A run of a message: text, or a custom emoji's picture with its shortcut as [text]. */
class SharedChatSegment(val text: String, val emojiImageUrl: String?)

class SharedChatMessage(
    val id: String,
    val author: String,
    val authorPhotoUrl: String?,
    val segments: List<SharedChatSegment>,
    val timestamp: String?,
    val isSuperChat: Boolean,
    val isMembership: Boolean,
    val isOwner: Boolean,
    val isModerator: Boolean,
    val isVerified: Boolean,
    val isMember: Boolean,
    val memberBadgeUrl: String?,
    val superChatAmount: String?,
    /** Packed ARGB, or 0 when YouTube sends none. */
    val superChatArgb: Long,
    val superChatHeaderArgb: Long,
)

/**
 * Android's live chat and chat replay. Messages arrive on [onChange]; nothing is requested
 * while the panel is hidden. The app reports where a replayed video is with [setPlayback].
 */
class SharedLiveChat internal constructor(dispatcher: CoroutineDispatcher) {
    constructor() : this(Dispatchers.Main)

    private val scope = engineScope("LiveChat", dispatcher)
    private val seeds = mutableMapOf<String, String>()
    private val playing = MutableStateFlow<String?>(null)
    private var positionMs = 0L
    private val repository = LiveChatRepository { seeds[it] }
    private val controller =
        LiveChatController(
            repository = repository,
            scope = scope,
            dispatcher = dispatcher,
            replay =
                ChatReplayController(
                    repository = repository,
                    playback =
                        object : ChatReplayPlayback {
                            override fun isPlaying(videoId: String): Flow<Boolean> =
                                playing.map { it == videoId }.distinctUntilChanged()

                            override suspend fun positionMs(): Long = this@SharedLiveChat.positionMs
                        },
                    seed = { seeds[it] },
                ),
        )

    fun observe(onChange: (messages: List<SharedChatMessage>, isLoading: Boolean) -> Unit) {
        scope.launch {
            combine(controller.messages, controller.isLoading) { messages, loading -> messages to loading }
                .collect { (messages, loading) -> onChange(messages.distinctBy { it.id }.map(::shared), loading) }
        }
    }

    /** The chat of [videoId], starting at [token]: the live one, or a finished stream's replay. */
    fun start(videoId: String, token: String, isReplay: Boolean) {
        seeds[videoId] = token
        if (isReplay) controller.startReplay(videoId) else controller.start(videoId)
    }

    fun setPanelVisible(visible: Boolean) =
        controller.setSurface(LiveChatSurface(panelVisible = visible, inFront = visible))

    fun setPlayback(videoId: String, isPlaying: Boolean, positionMs: Long) {
        this.positionMs = positionMs
        playing.value = videoId.takeIf { isPlaying }
    }

    fun close() {
        controller.stop()
        scope.cancel()
    }

    private fun shared(message: LiveChatMessage) =
        SharedChatMessage(
            id = message.id,
            author = message.author,
            authorPhotoUrl = message.authorPhotoUrl,
            segments =
                message.segments
                    .map { SharedChatSegment(it.text, it.emojiImageUrl) }
                    .ifEmpty { listOf(SharedChatSegment(message.message, null)) },
            timestamp = message.timestamp,
            isSuperChat = message.type == LiveChatMessageType.SUPER_CHAT,
            isMembership = message.type == LiveChatMessageType.MEMBERSHIP,
            isOwner = message.isOwner,
            isModerator = message.isModerator,
            isVerified = message.isVerified,
            isMember = message.isMember,
            memberBadgeUrl = message.memberBadgeUrl,
            superChatAmount = message.superChatAmount,
            superChatArgb = message.superChatArgb?.toUInt()?.toLong() ?: 0L,
            superChatHeaderArgb = message.superChatHeaderArgb?.toUInt()?.toLong() ?: 0L,
        )
}

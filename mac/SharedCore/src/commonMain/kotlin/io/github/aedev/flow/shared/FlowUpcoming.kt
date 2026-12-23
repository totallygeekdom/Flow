package io.github.aedev.flow.shared

import io.github.aedev.flow.player.stream.UpcomingPremiereProbe
import kotlin.coroutines.cancellation.CancellationException

/** A premiere or scheduled stream still to come; [startMillis] is 0 when YouTube gives no time. */
class SharedPremiere(val startMillis: Long, val title: String, val channelName: String)

/** Android's UpcomingPremiereProbe: whether a video that wouldn't play just hasn't started yet. */
object FlowUpcoming {
    private val probe = UpcomingPremiereProbe()

    @Throws(CancellationException::class)
    suspend fun premiere(videoId: String): SharedPremiere? {
        val found = probe.probe(videoId)
        if (!found.isUpcoming) return null
        return SharedPremiere(found.scheduledStartMs ?: 0, found.details?.title.orEmpty(), found.details?.channelName.orEmpty())
    }
}

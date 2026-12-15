package io.github.aedev.flow.data.contentfilter.aislist

// Twin of the AiHideSink interface in data/contentfilter/aislist/AiHideTally.kt. The rest of that
// file is a Hilt-injected tally kept with AtomicFile; the Mac doesn't count hides yet.
interface AiHideSink {
    fun recordChannel(
        id: String,
        name: String,
    )

    fun recordArtist(
        id: String,
        name: String,
    )

    companion object {
        val NONE =
            object : AiHideSink {
                override fun recordChannel(
                    id: String,
                    name: String,
                ) = Unit

                override fun recordArtist(
                    id: String,
                    name: String,
                ) = Unit
            }
    }
}

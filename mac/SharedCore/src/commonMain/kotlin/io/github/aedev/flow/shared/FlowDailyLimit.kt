package io.github.aedev.flow.shared

import io.github.aedev.flow.data.wellbeing.DailyLimitPolicy
import io.github.aedev.flow.data.wellbeing.DailyTally

/**
 * Android's daily limit: today's playing time against the limit set in Wellbeing, on
 * DailyLimitPolicy's rules. The app reports what was played; [today] is the local day's number.
 */
object FlowDailyLimit {
    /** Books [playedMs] of playing. "WARN" once at five minutes left, "REACHED" while the time is up, else null. */
    fun played(playedMs: Long, today: Long): String? {
        if (!enabled()) return null
        var tally = DailyLimitPolicy.add(current(today), playedMs)
        val result =
            when {
                DailyLimitPolicy.remainingMs(minutes(), tally) == 0L -> "REACHED".also { tally = tally.copy(reached = true) }
                DailyLimitPolicy.shouldWarn(minutes(), tally) -> "WARN".also { tally = tally.copy(warned = true) }
                else -> null
            }
        save(tally)
        return result
    }

    fun playedTodayMs(today: Long): Long = current(today).playedMs

    /** "Keep watching": fifteen more minutes from now. */
    fun keepWatching(today: Long) = save(DailyLimitPolicy.extend(minutes(), current(today)))

    /** Whether turning the limit off or lowering it has to wait, because it already ran out today. */
    fun changeNeedsWait(nextEnabled: Boolean, nextMinutes: Int, today: Long): Boolean =
        enabled() && current(today).let { it.reached } && (!nextEnabled || nextMinutes < minutes())

    /** Android's choices, and its pause before loosening a used-up limit or keeping on watching. */
    val minuteChoices: List<Int> get() = DailyLimitPolicy.minuteChoices
    val waitSeconds: Int get() = (DailyLimitPolicy.WAIT_MS / 1000).toInt()

    private fun enabled() = KeyValueStore.boolean("dailyLimit")

    private fun minutes() =
        DailyLimitPolicy.validMinutes(
            if (KeyValueStore.has("dailyLimitMinutes")) KeyValueStore.long("dailyLimitMinutes").toInt() else null,
        )

    private fun current(today: Long): DailyTally {
        val stored =
            if (KeyValueStore.has("dailyTallyDay")) {
                DailyTally(
                    day = KeyValueStore.long("dailyTallyDay"),
                    playedMs = KeyValueStore.long("dailyTallyPlayedMs"),
                    extraMs = KeyValueStore.long("dailyTallyExtraMs"),
                    warned = KeyValueStore.boolean("dailyTallyWarned"),
                    reached = KeyValueStore.boolean("dailyTallyReached"),
                )
            } else {
                null
            }
        return DailyLimitPolicy.rollover(stored, today)
    }

    private fun save(tally: DailyTally) {
        KeyValueStore.set("dailyTallyDay", tally.day)
        KeyValueStore.set("dailyTallyPlayedMs", tally.playedMs)
        KeyValueStore.set("dailyTallyExtraMs", tally.extraMs)
        KeyValueStore.set("dailyTallyWarned", tally.warned)
        KeyValueStore.set("dailyTallyReached", tally.reached)
    }
}

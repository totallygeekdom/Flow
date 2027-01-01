package io.github.aedev.flow.shared.compat

/** Media3's caption cue, as far as Android's caption text code reads it. */
class Cue(val text: CharSequence?)

/** Media3's stretch of time and the cues showing through it. */
class CuesWithTiming(val cues: List<Cue>, val startTimeUs: Long, val endTimeUs: Long)

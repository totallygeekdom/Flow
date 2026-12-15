package io.github.aedev.flow.data.contentfilter

import io.github.aedev.flow.data.model.Video

// Twin of the parts of data/contentfilter/MembersOnlyFilter.kt that FlowNeuro uses; the rest
// is a Hilt-injected flow over PlayerPreferences.
val Video.isMembersOnly: Boolean get() = membersOnlyText != null

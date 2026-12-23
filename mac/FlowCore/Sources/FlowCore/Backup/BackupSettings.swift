import Foundation

/// Translates Android's settings into the Mac app's.
///
/// **Adding a setting to the Mac app?** Add a line to `rules` if Android has it too, so that
/// importing a backup sets it. If Android doesn't, add the key to `macOnly` and say why.
/// `BackupSettingsCoverageTests` fails until the key is in one of the two.
public enum BackupSettings {
    /// A value ready for `UserDefaults`.
    public enum Value: Equatable, Sendable {
        case bool(Bool)
        case int(Int)
        case double(Double)
        case string(String)
        /// Playback speed by channel id.
        case speeds([String: Double])
        case list([String])

        public var object: Any {
            switch self {
            case .bool(let value): value
            case .int(let value): value
            case .double(let value): value
            case .string(let value): value
            case .speeds(let value): value
            case .list(let value): value
            }
        }
    }

    struct Rule: Sendable {
        /// The Mac's `UserDefaults` / `@AppStorage` key.
        var mac: String
        /// Reads the matching Android setting, or nil to leave the Mac's as it is.
        var read: @Sendable (AndroidBackup.Settings) -> Value?

        static func toggle(_ mac: String, _ android: String) -> Rule {
            Rule(mac: mac) { $0.booleans?[android].map(Value.bool) }
        }

        static func int(_ mac: String, _ android: String) -> Rule {
            Rule(mac: mac) { $0.ints?[android].map(Value.int) }
        }

        static func number(_ mac: String, _ android: String) -> Rule {
            Rule(mac: mac) { $0.floats?[android].map(Value.double) }
        }

        /// Text, including Android's enum names, which the Mac app stores unchanged.
        static func text(_ mac: String, _ android: String) -> Rule {
            Rule(mac: mac) { $0.strings?[android].map(Value.string) }
        }

        /// One of a few choices. Anything the Mac doesn't offer leaves its setting alone.
        static func choice(_ mac: String, _ android: String, _ choices: [String]) -> Rule {
            Rule(mac: mac) { settings in
                settings.strings?[android].flatMap { choices.contains($0) ? .string($0) : nil }
            }
        }

        /// Android writes colours as signed 32-bit ARGB numbers; the Mac keeps them unsigned.
        static func colour(_ mac: String, _ android: String) -> Rule {
            Rule(mac: mac) { settings in
                settings.ints?[android].map { .int(Int(UInt32(truncatingIfNeeded: $0))) }
            }
        }

        /// A video quality such as "720p", as a height. Android's "Auto" leaves the Mac's choice.
        static func height(of label: String?) -> Int? {
            guard let label, label.hasSuffix("p"), let height = Int(label.dropLast()) else { return nil }
            return closest(to: height, in: [2160, 1440, 1080, 720, 480, 360])
        }
    }

    /// Keys the Mac app saves that have nothing to import.
    static let macOnly: Set<String> = [
        // The AI list server is a per-device setting on Android, so backups don't carry it.
        "aiListSourceUrl", "aiListSourceKey",
        "deepFlowActive", "deepFlowActivatedAt", // whether it is on right now belongs to this device
        "lastBatchDownloadQuality",      // device-only on Android, never in its backups
        "lastDownloadSubtitleLanguage",  // device-only on Android, never in its backups
        "exploreCategory",   // the Explore tab you were last on
        "miniPlayerCorner",  // where you last dragged the mini player
        "settingsPage",      // the Settings page you were last on
        // Device-only on Android, never in its backups.
        "stream_client", "app_lock_enabled", "app_lock_delay_minutes",
        "translation_use_server", "translation_server_type", "translation_server_url",
        "translation_api_key", "translation_target",
        "lastSubscriptionCheck", // when new uploads were last looked for
        "searchHistory",     // past searches, which the import doesn't bring over yet
        "playlistSort.\\(playlistId)", // one per playlist: `values(from:)` sets these
        "videoQueueOpen",    // whether the queue beside a video is folded
        "downloadsSort",     // the Downloads page's sort order, which Android doesn't save
        // Local media: Android keeps these in a per-device store its backup leaves out.
        "localSort", "localFoldersView", "localLengthFilter", "localQualityFilter",
        "localPortraitOnly", "localUnwatchedOnly", "localVideosAsGrid",
        "localHiddenFolders", // and these name folders, which differ from one device to the next
    ]

    static let rules: [Rule] = [
        .toggle("sponsorBlockEnabled", "sponsor_block_enabled"),
        .toggle("commentsEnabled", "comments_enabled"),
        .toggle("liveChatEnabled", "live_chat_enabled"),
        .toggle("commentsPreviewEnabled", "comments_preview_enabled"),
        .int("deepFlowExpireHours", "deep_flow_expire_hours"),
        .toggle("deepFlowSaveToHistory", "deep_flow_save_history"),
        .toggle("deepFlowOnSearch", "deep_flow_on_search"),
        .toggle("dearrowEnabled", "dearrow_enabled"),
        .toggle("dearrowRandomFrame", "dearrow_random_frame"),
        .toggle("dearrowThumbnailsOnly", "dearrow_thumbnails_only"),
        .toggle("dearrowBadge", "dearrow_badge_enabled"),
        .toggle("returnYouTubeDislike", "rytd_enabled"),
        .toggle("aiListBlockEnabled", "ai_list_block_enabled"),
        .toggle("aiListWarnEnabled", "ai_list_warn_enabled"),
        .text("aiListAllowed", "ai_list_allowed"),
        .toggle("aiListReportEnabled", "ai_list_report_enabled"),
        .text("aiListReportName", "ai_list_report_name"),
        .toggle("autoplay", "autoplay_enabled"),
        .toggle("showRelatedVideos", "show_related_videos"),
        .toggle("hideWatchedSubscriptions", "hide_watched_subscriptions"),
        .toggle("hideUnplayableSubscriptions", "hide_unplayable_subscriptions"),
        .toggle("refreshSubscriptionsOnLaunch", "subs_refresh_on_startup"),
        .toggle("miniPlayerShowSkipControls", "mini_player_show_skip_controls"),
        .toggle("loopVideos", "video_loop_enabled"),
        .toggle("frameStepButtons", "frame_step_buttons_enabled"),
        .toggle("queueAutoplayEnabled", "queue_autoplay_enabled"),
        .toggle("overlayNextPrevEnabled", "overlay_next_prev_enabled"),
        .toggle("videoCardActionsEnabled", "video_card_actions_enabled"),
        .toggle("videoCardMarkWatchedEnabled", "video_card_mark_watched_enabled"),
        .toggle("notesEnabled", "notes_enabled"),
        .toggle("videoNotesEnabled", "video_notes_enabled"),
        .toggle("libraryShelfPreviews", "library_shelf_previews_enabled"),
        Rule(mac: "hiddenLibrarySections") {
            $0.stringSets?["hidden_library_sections"].map { .string($0.sorted().joined(separator: ",")) }
        },
        .toggle("playlistsCompactLayout", "playlists_compact_layout"),
        .toggle("playlistCompactCards", "playlists_compact_cards"),
        .toggle("removeWatchedFromWatchLater", "remove_watched_from_watch_later"),
        .toggle("combineShareActions", "combine_share_actions"),
        .toggle("watchActionsIconOnly", "watch_actions_icon_only"),
        .text("homeFeedColumns", "home_feed_columns"),
        .text("watchActionOrder", "watch_action_order"),
        // A set of names on Android, a comma-separated list on the Mac.
        Rule(mac: "hiddenWatchActions") { settings in
            settings.stringSets?["hidden_watch_actions"].map { .string($0.sorted().joined(separator: ",")) }
        },

        // Home
        .toggle("homeSubscriptionsEnabled", "home_subscriptions_enabled"),
        .toggle("homeShortsShelfEnabled", "home_shorts_shelf_enabled"),
        .choice("sharedLinkAction", "shared_link_action", ["PLAY", "ASK_WHILE_PLAYING", "ALWAYS_ASK"]),
        .choice("feedAutoplay", "feed_autoplay", ["OFF", "WIFI_ONLY", "ALWAYS"]),
        .toggle("refreshHomeOnReselect", "refresh_home_on_reselect"),
        .text("trendingRegion", "trending_region"),
        .toggle("homeChipsEnabled", "home_chips_enabled"),
        .toggle("homeNewVideosButtonEnabled", "home_new_videos_button_enabled"),
        .toggle("continueWatchingEnabled", "continue_watching_enabled"),
        .choice("watchedThreshold", "watched_threshold", ["PERCENT_90", "PERCENT_95", "PERCENT_99", "ALMOST_FINISHED"]),
        // Android once had one "hide watched" switch, and still falls back to it.
        Rule(mac: "hideWatchedVideosFromHome") { settings in
            (settings.booleans?["hide_watched_home_feed"] ?? settings.booleans?["hide_watched_videos"]).map(Value.bool)
        },

        // Shorts
        .toggle("hideWatchedShorts", "hide_watched_shorts"),
        .toggle("shortsQueueContinuesIntoFeed", "shorts_queue_continue_into_feed"),
        .toggle("shortsBackgroundPlay", "shorts_background_play"),
        .toggle("shortsPipEnabled", "shorts_pip_enabled"),
        .toggle("hideWatchedSuggestions", "hide_watched_suggestions"),
        .choice("shortsPlaybackMode", "shorts_playback_mode", ["loop", "auto_next", "auto_interval"]),
        Rule(mac: "shortsAutoScrollSeconds") { settings in
            settings.ints?["shorts_auto_scroll_seconds"].map { .int(min(max($0, 5), 20)) }
        },
        Rule(mac: "shortsPlaybackSpeed") { settings in
            settings.floats?["shorts_playback_speed"].flatMap { closest(to: $0, in: [0.5, 0.75, 1, 1.25, 1.5, 2]) }.map(Value.double)
        },
        Rule(mac: "shortsMaxHeight") { Rule.height(of: $0.strings?["shorts_quality_wifi"]).map(Value.int) },

        // Player
        .toggle("autoPipEnabled", "auto_pip_enabled"),
        .toggle("videoAmbientModeEnabled", "video_ambient_mode_enabled"),
        .toggle("videoAmbientGlowEnabled", "video_ambient_glow_enabled"),
        .toggle("videoAmbientResponsive", "video_ambient_responsive"),
        .toggle("breakReminder", "break_reminder"),
        .int("breakFrequency", "break_frequency"),
        Rule(mac: "doubleTapSeekSeconds") { settings in
            settings.ints?["double_tap_seek_seconds"].flatMap { closest(to: $0, in: [0, 5, 10, 15, 20, 30]) }.map(Value.int)
        },
        // Android also has EDGE_TO_EDGE, which the Mac doesn't offer.
        .choice("doubleTapSeekZone", "double_tap_seek_zone", ["NORMAL", "NARROW"]),
        .choice("seekIndicatorStyle", "seek_indicator_style", ["DOME", "PILL"]),

        // SponsorBlock
        .toggle("sbSkipNotice", "sb_skip_notice_enabled"),
        .toggle("sbStartOff", "sb_start_off"),
        .toggle("sbSubmitEnabled", "sb_submit_enabled"),
        .text("sbUserId", "sb_user_id"),
        .choice("sbSkipButtonStyle", "sb_skip_button_style", ["FULL", "COMPACT", "ICON_ONLY"]),
        .toggle("overlaySponsorBlockEnabled", "overlay_sponsorblock_enabled"),

        // Home layout
        .toggle("homeFeedEnabled", "home_feed_enabled"),
        .choice("homeViewMode", "home_view_mode", ["GRID", "LIST"]),

        // Player buttons and playback
        .toggle("startVideosPaused", "start_videos_paused"),
        .toggle("openVideosFullscreen", "open_videos_fullscreen"),
        .toggle("rememberPlaybackSpeed", "remember_playback_speed"),
        .toggle("speedPerChannel", "speed_per_channel"),
        .toggle("customSpeedsEnabled", "custom_speeds_enabled"),
        .toggle("speedSliderEnabled", "speed_slider_enabled"),
        .choice("scrubPreviewStyle", "scrub_preview_style", ["STRIP", "FRAME"]),
        .toggle("sleepTimerCloseAppOnExpiry", "sleep_timer_close_app_on_expiry"),
        .toggle("pauseVideoWhenMuted", "pause_video_when_muted"),
        .toggle("overlayCastEnabled", "overlay_cast_enabled"),
        .toggle("overlayCcEnabled", "overlay_cc_enabled"),
        .toggle("overlayPipEnabled", "overlay_pip_enabled"),
        .toggle("overlayAudioOnlyEnabled", "overlay_audio_only_enabled"),
        .toggle("rememberVideoQuality", "remember_video_quality"),
        .toggle("lowerQualityWhenSmall", "lower_quality_when_small"),
        .toggle("videoVolumeNormalization", "video_volume_normalization"),
        .toggle("videoStableVolume", "video_stable_volume"),
        .toggle("skipSilenceEnabled", "skip_silence_enabled"),
        .text("eqStateJson", "eq_state_json"),
        .text("preferredAudioLanguage", "preferred_audio_language"),
        .int("videoTitleMaxLines", "video_title_max_lines"),
        .toggle("hashtagsAboveTitle", "video_hashtags_above_title"),
        .toggle("showRelatedCollections", "show_related_collections"),
        .toggle("commentGifsEnabled", "comment_gifs_enabled"),
        .toggle("fullscreenZoomToFill", "fullscreen_zoom_to_fill"),
        .choice("portraitIdleProgressBar", "portrait_idle_progress_bar", ["ON_VIDEO", "BELOW_VIDEO", "OFF"]),
        .toggle("overlayAutoplayEnabled", "overlay_autoplay_enabled"),
        .toggle("overlaySleepTimerEnabled", "overlay_sleeptimer_enabled"),
        .toggle("overlaySpeedIndicatorEnabled", "overlay_speed_indicator_enabled"),
        .toggle("overlayCommentsEnabled", "overlay_comments_enabled"),
        .int("autoplayCountdownSeconds", "autoplay_countdown_seconds"),
        .int("resumeRewindSeconds", "resume_rewind_seconds"),
        .int("resumeRewindMinPauseSeconds", "resume_rewind_min_pause_seconds"),
        .number("playbackSpeed", "playback_speed"),
        .number("longPressPlaybackSpeed", "long_press_playback_speed"),
        .text("customSpeedPresets", "custom_speed_presets"),
        // Android keeps a set of "channel id, separator, speed"; the Mac a dictionary.
        Rule(mac: "channelPlaybackSpeeds") { settings in
            guard let entries = settings.stringSets?["channel_playback_speeds"] else { return nil }
            var speeds: [String: Double] = [:]
            for entry in entries.sorted() {
                let parts = entry.split(separator: "|")
                if parts.count == 2, let speed = Double(parts[1]) { speeds[String(parts[0])] = speed }
            }
            return .speeds(speeds)
        },

        // Channel downloads, the Subscriptions shelf and the Notes page.
        .toggle("channelAutoDownloadEnabled", "channel_auto_download_enabled"),
        Rule(mac: "autoDownloadChannels") { $0.stringSets?["auto_download_channels"].map { .list($0.sorted()) } },
        .toggle("subsShortsShelf", "shorts_shelf_enabled"),
        // The Mac saves this choice by its title.
        Rule(mac: "notesSort") { settings in
            let titles = ["Recent": "Recently edited", "Oldest": "Oldest first", "Title": "Title", "Custom": "Custom order"]
            return settings.strings?["notes_sort"].flatMap { titles[$0] }.map(Value.string)
        },

        // Captions
        .toggle("autoEnableSubtitles", "auto_enable_subtitles"),
        .text("preferredSubtitleLanguage", "preferred_subtitle_language"),
        .text("transcriptLanguage", "transcript_language"),
        .number("subtitleFontSize", "subtitle_font_size"),
        .toggle("subtitleBold", "subtitle_bold"),
        .colour("subtitleTextColor", "subtitle_text_color"),
        .colour("subtitleBackgroundColor", "subtitle_background_color"),
        .colour("subtitleWindowColor", "subtitle_window_color"),
        .choice("subtitleEdgeType", "subtitle_edge_type", ["NONE", "OUTLINE", "DROP_SHADOW", "RAISED", "DEPRESSED"]),
        .colour("subtitleEdgeColor", "subtitle_edge_color"),
        .number("subtitleBottomPadding", "subtitle_bottom_padding"),
        .number("subtitleFullscreenBottomPadding", "subtitle_fullscreen_bottom_padding"),
        .choice("subtitleBoxShape", "subtitle_box_shape", ["LINES", "BOX"]),
        .number("subtitleCornerRadius", "subtitle_corner_radius"),
        .number("subtitleBorderWidth", "subtitle_border_width"),
        .colour("subtitleBorderColor", "subtitle_border_color"),

        // Search (Android keeps the history ones beside its search history).
        .toggle("watchHistoryPaused", "watch_history_paused"),
        .toggle("searchHistoryEnabled", "search_history_enabled"),
        .toggle("searchSuggestionsEnabled", "search_suggestions_enabled"),
        .toggle("searchHistoryAutoDelete", "auto_delete_history"),
        Rule(mac: "searchHistoryMaxSize") { $0.ints?["max_history_size"].map(Value.int) },
        Rule(mac: "searchHistoryRetentionDays") { $0.ints?["history_retention_days"].map(Value.int) },
        .toggle("searchIsGridMode", "search_is_grid_mode"),
        .toggle("shortsContentEnabled", "shorts_content_enabled"),
        .toggle("searchShortsWhenHidden", "search_shorts_when_hidden"),
        // Channel pages.
        .toggle("channelIsGridView", "channel_is_grid_view"),
        .toggle("channelOpensOnVideos", "channel_opens_on_videos"),
        .toggle("channelShortsTabWhenHidden", "channel_shorts_tab_when_hidden"),
        Rule(mac: "channelWatchFilter") { $0.strings?["channel_watch_filter"].map(Value.string) },
        .toggle("hideMembersOnly", "hide_members_only"),
        .toggle("shareWithoutText", "share_without_text"),
        .text("exploreStartCategory", "explore_start_category"),
        // Android's theme is a palette plus a light or dark variant; the Mac keeps them apart.
        Rule(mac: "appThemeMode") { settings in
            settings.strings?["theme_mode"].map { mode in
                if mode == "SYSTEM" || mode == "MATERIAL_YOU" { return .string("SYSTEM") }
                let light = mode == "LIGHT" || mode == "CREAM_LIGHT" || settings.strings?["theme_variant"] == "LIGHT"
                return .string(light ? "LIGHT" : "DARK")
            }
        },
        Rule(mac: "appPalette") { settings in
            settings.strings?["theme_mode"].map { mode in
                switch mode {
                case "SYSTEM", "MATERIAL_YOU": .string("SYSTEM")
                case "LIGHT", "OLED", "CUSTOM": .string("DARK")
                default: .string(mode)
                }
            }
        },
        .toggle("showWatchProgress", "show_watch_progress"),
        .choice("dateDisplayMode", "date_display_mode", ["RELATIVE", "EXACT", "BOTH"]),
        .choice("dateFormatStyle", "date_format_style",
                ["SYSTEM", "MMM_D_YYYY", "D_MMM_YYYY", "ISO", "DMY_SLASH", "MDY_SLASH"]),
        .choice("dateModeLists", "date_mode_lists", ["DEFAULT", "RELATIVE", "EXACT", "BOTH"]),
        .choice("dateModeWatch", "date_mode_watch", ["DEFAULT", "RELATIVE", "EXACT", "BOTH"]),
        .choice("dateModeDescription", "date_mode_description", ["DEFAULT", "RELATIVE", "EXACT", "BOTH"]),
        .text("contentLanguage", "content_language"),
        .toggle("originalTitles", "original_titles"),
        .toggle("bedtimeReminder", "bedtime_reminder"),
        .int("bedtimeStartHour", "bedtime_start_hour"),
        .int("bedtimeStartMinute", "bedtime_start_minute"),
        .int("bedtimeEndHour", "bedtime_end_hour"),
        .int("bedtimeEndMinute", "bedtime_end_minute"),
        .toggle("dailyLimit", "daily_limit"),
        .int("dailyLimitMinutes", "daily_limit_minutes"),
        .toggle("notificationsEnabled", "notifications_enabled"),
        .toggle("notifNewVideosEnabled", "notif_new_videos_enabled"),
        .toggle("notifShortsEnabled", "notif_shorts_enabled"),
        .toggle("subsShowVideos", "subscription_show_videos"),
        .toggle("subsShowShorts", "subscription_show_shorts"),
        .toggle("subsShowLive", "subscription_show_live"),
        .toggle("subsShowUpcoming", "subscription_show_upcoming"),
        .toggle("subsCollaborations", "subscription_collaborations_enabled"),
        .toggle("subsPostsChip", "subs_posts_chip"),
        .toggle("subsAllChip", "subs_all_chip"),
        .toggle("subsUngrouped", "subs_ungrouped_enabled"),
        .toggle("showChannelGroupBadges", "show_channel_group_badges"),
        .toggle("subsRefreshWhenOpened", "subs_refresh_when_opened"),
        .toggle("subsShowCheckedVideoCount", "subs_show_checked_video_count"),
        .toggle("subsSearchOpensGlobal", "subs_search_opens_global"),
        .toggle("subsFullWidthView", "subs_full_width_view"),
        .toggle("countImportedAsWatched", "count_imported_as_watched"),
        .toggle("channelNotesEnabled", "channel_notes_enabled"),
        Rule(mac: "inboxSource") { $0.strings?["inbox_source"].map(Value.string) },
        Rule(mac: "subsSortMode") { $0.strings?["subs_sort_mode"].map(Value.string) },
        Rule(mac: "subscriptionCheckIntervalMinutes") { $0.ints?["subscription_check_interval_minutes"].map(Value.int) },
        // Small, Normal or Large in both apps.
        Rule(mac: "miniPlayerScale") { settings in
            settings.floats?["mini_player_scale"].flatMap { closest(to: $0, in: [0.35, 0.45, 0.55]) }.map(Value.double)
        },
        // The Mac's picker offers only these lengths, so use the closest.
        Rule(mac: "skipSeconds") { settings in
            settings.ints?["double_tap_seek_seconds"].flatMap { closest(to: $0, in: [5, 10, 15, 30]) }.map(Value.int)
        },
        // The Mac has one quality setting; Android's Wi-Fi one is the match.
        Rule(mac: "preferredQuality") { settings in
            Rule.height(of: settings.strings?["default_quality_wifi"]).map { .string("\($0)p") }
        },
        // Downloads. The download folder is a place on the phone, so it isn't imported.
        .toggle("downloadAskEveryTime", "download_ask_every_time"),
        .toggle("downloadOverWifiOnly", "download_over_wifi_only"),
        .toggle("downloadSubtitleFile", "download_subtitle_file"),
        .toggle("downloadsStorageCard", "downloads_storage_card"),
        .toggle("downloadsConfirmDelete", "downloads_confirm_delete"),
        .toggle("notifDownloadsEnabled", "notif_downloads_enabled"),
        .toggle("autoDownloadPlaylistAdditions", "auto_download_playlist_additions"),
        .toggle("channelAutoDownloadShorts", "channel_auto_download_shorts"),
        .toggle("channelAutoDownloadWifiOnly", "channel_auto_download_wifi_only"),
        Rule(mac: "channelAutoDownloadQuality") { $0.strings?["channel_auto_download_quality"].map(Value.string) },
        Rule(mac: "autoDownloadOpenedVideos") { $0.strings?["auto_download_opened_videos"].map(Value.string) },
        Rule(mac: "concurrentDownloads") { $0.ints?["concurrent_downloads"].map(Value.int) },
        Rule(mac: "downloadThreads") { $0.ints?["download_threads"].map(Value.int) },
        Rule(mac: "playlistListOrder") { $0.strings?["playlist_list_order"].map(Value.string) },
        Rule(mac: "defaultDownloadCodec") { $0.strings?["default_download_codec"].map(Value.string) },
        Rule(mac: "defaultDownloadQuality") { settings in
            guard let label = settings.strings?["default_download_quality"], label.hasSuffix("p"), let height = Int(label.dropLast()) else { return nil }
            return closest(to: height, in: [2160, 1440, 1080, 720, 480, 360, 240, 144]).map { .string("\($0)p") }
        },
        // A caption language on the Mac also turns captions on, so only when Android does that too.
        Rule(mac: "captionLanguage") { settings in
            guard settings.booleans?["auto_enable_subtitles"] == true,
                  let language = settings.strings?["preferred_subtitle_language"], !language.isEmpty, language != "none" else { return nil }
            return .string(language)
        },
    ] + sponsorCategories.flatMap(categoryRules)

    /// SponsorBlock's segment kinds. Each has an action and a colour, saved under its own keys.
    static let sponsorCategories = [
        "sponsor", "intro", "outro", "selfpromo", "interaction", "poi_highlight",
        "music_offtopic", "filler", "preview", "hook", "exclusive_access",
    ]

    private static func categoryRules(_ category: String) -> [Rule] {
        [
            .choice("sbAction_\(category)", "sb_action_\(category)",
                    ["SKIP", "SKIP_ONCE", "SKIP_BUTTON", "SHOW_TOAST", "MUTE", "IGNORE", "DISABLED"]),
            // The Mac keeps these colours without the see-through part.
            Rule(mac: "sbColor_\(category)") { $0.ints?["sb_color_\(category)"].map { .int($0 & 0xFF_FFFF) } },
        ]
    }

    public static let playlistSortPrefix = "playlistSort."

    /// Every `UserDefaults` key an import can change, so they can be saved first and put back.
    public static var macKeys: [String] { rules.map(\.mac) }

    public static func values(from settings: AndroidBackup.Settings?) -> [String: Value] {
        guard let settings else { return [:] }
        var values: [String: Value] = [:]
        for rule in rules { values[rule.mac] = rule.read(settings) }
        // Each playlist's sort order has its own key. Android keeps "playlist id|order".
        for entry in settings.stringSets?["playlist_sort_orders"] ?? [] {
            let parts = entry.split(separator: "|")
            if parts.count == 2 { values[playlistSortPrefix + parts[0]] = .string(String(parts[1])) }
        }
        return values
    }

    fileprivate static func closest<Number: SignedNumeric & Comparable>(to value: Number, in options: [Number]) -> Number? {
        options.min { abs($0 - value) < abs($1 - value) }
    }
}

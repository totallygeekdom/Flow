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
        /// Puts the Mac's saved value back in Android's form, for an export. Nil where another
        /// rule writes that Android setting, or a backup never carries it.
        var write: (@Sendable (Any, inout AndroidBackup.Settings) -> Void)? = nil

        static func toggle(_ mac: String, _ android: String) -> Rule {
            Rule(mac: mac, read: { $0.booleans?[android].map(Value.bool) },
                 write: { value, settings in (value as? Bool).map { settings.booleans?[android] = $0 } })
        }

        static func int(_ mac: String, _ android: String) -> Rule {
            Rule(mac: mac, read: { $0.ints?[android].map(Value.int) },
                 write: { value, settings in (value as? Int).map { settings.ints?[android] = $0 } })
        }

        static func number(_ mac: String, _ android: String) -> Rule {
            Rule(mac: mac, read: { $0.floats?[android].map(Value.double) },
                 write: { value, settings in (value as? Double).map { settings.floats?[android] = $0 } })
        }

        /// Text, including Android's enum names, which the Mac app stores unchanged.
        static func text(_ mac: String, _ android: String) -> Rule {
            Rule(mac: mac, read: { $0.strings?[android].map(Value.string) },
                 write: { value, settings in (value as? String).map { settings.strings?[android] = $0 } })
        }

        /// A set of names on Android, a list on the Mac.
        static func set(_ mac: String, _ android: String) -> Rule {
            Rule(mac: mac, read: { $0.stringSets?[android].map { .list($0.sorted()) } },
                 write: { value, settings in (value as? [String]).map { settings.stringSets?[android] = $0 } })
        }

        /// A set of names on Android, a comma-separated list on the Mac.
        static func joined(_ mac: String, _ android: String) -> Rule {
            Rule(mac: mac, read: { $0.stringSets?[android].map { .string($0.sorted().joined(separator: ",")) } },
                 write: { value, settings in
                     (value as? String).map { settings.stringSets?[android] = $0.split(separator: ",").map(String.init) }
                 })
        }

        /// One of a few choices. Anything the Mac doesn't offer leaves its setting alone.
        static func choice(_ mac: String, _ android: String, _ choices: [String]) -> Rule {
            Rule(mac: mac, read: { settings in
                settings.strings?[android].flatMap { choices.contains($0) ? .string($0) : nil }
            }, write: { value, settings in (value as? String).map { settings.strings?[android] = $0 } })
        }

        /// Android writes colours as signed 32-bit ARGB numbers; the Mac keeps them unsigned.
        static func colour(_ mac: String, _ android: String) -> Rule {
            Rule(mac: mac, read: { settings in
                settings.ints?[android].map { .int(Int(UInt32(truncatingIfNeeded: $0))) }
            }, write: { value, settings in
                (value as? Int).map { settings.ints?[android] = Int(Int32(truncatingIfNeeded: $0)) }
            })
        }

        /// A video quality such as "720p", as a height. Android's "Auto" leaves the Mac's choice.
        static func height(of label: String?) -> Int? {
            guard let label, label.hasSuffix("p"), let height = Int(label.dropLast()) else { return nil }
            return closest(to: height, in: [2160, 1440, 1080, 720, 480, 360])
        }
    }

    /// Keys the Mac app saves that have nothing to import.
    static let macOnly: Set<String> = [
        "airPlayButtonEnabled", // AirPlay is Apple's; Android's "Cast button" is the Cast to TV one
        // The AI list server is a per-device setting on Android, so backups don't carry it.
        "aiListSourceUrl", "aiListSourceKey",
        "deepFlowActive", "deepFlowActivatedAt", // whether it is on right now belongs to this device
        "lastBatchDownloadQuality",      // device-only on Android, never in its backups
        "lastDownloadSubtitleLanguage",  // device-only on Android, never in its backups
        "lastDownloadType",              // device-only on Android, never in its backups
        "lastDownloadHeight",            // device-only on Android, never in its backups
        "lastDownloadCodec",             // device-only on Android, never in its backups
        "lastDownloadAudioLabel",        // device-only on Android, never in its backups
        "shortsCaptions", // device-only on Android, never in its backups
        "syncAutomatically", // Android keeps its auto-sync switch per device, out of backups
        "syncLastPort", "syncMustLeave", // this Mac's own sync state
        "chatWindowOnTop",   // the popped-out chat window's pin; Android has no such window
        "exploreCategory",   // the Explore tab you were last on
        "miniPlayerCorner",  // where you last dragged the mini player
        "listeningWindowOnTop", "listeningWindowShowsQueue", // the Mac's own floating listening window
        "listeningWindowLarge", "listeningWindowWidth", "listeningWindowDrawerHeight", "listeningWindowLastDrawer", // and the size you left it
        "videoPageResize",   // a Mac-only switch for comparing how the video page resizes
        "videoPageSlide", "shortsPanelSlide", // launch arguments for comparing slides, not settings to import
        "settingsPage",      // the Settings page you were last on
        // Device-only on Android, never in its backups.
        "stream_client", "videoAudioQuality", "video_instance_url", "video_instance_kind", "video_instance_use", "app_lock_enabled", "app_lock_delay_minutes",
        "translation_use_server", "translation_server_type", "translation_server_url",
        "translation_api_key", "translation_target",
        "lastSubscriptionCheck", // when new uploads were last looked for
        "autoBackupFolder",  // a bookmark to a folder on this Mac
        "autoBackupLastRun", // when this Mac last backed up
        "onboardingStarted", // first-run setup was opened on this Mac and not finished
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
        .toggle("paidPromotionLabel", "paid_promotion_label"),
        .text("sidebarOrder", "nav_tab_order"),
        .int("sidebarDefaultTab", "default_nav_tab_index"),
        .toggle("sidebarShows.home", "home_navigation_enabled"),
        .toggle("sidebarShows.shorts", "shorts_navigation_enabled"),
        .toggle("sidebarShows.explore", "categories_nav_tab_enabled"),
        .toggle("sidebarShows.downloads", "downloads_nav_tab_enabled"),
        .toggle("sidebarShows.localMedia", "local_media_nav_tab_enabled"),
        .toggle("queueAutoplayEnabled", "queue_autoplay_enabled"),
        .toggle("overlayNextPrevEnabled", "overlay_next_prev_enabled"),
        .toggle("videoCardActionsEnabled", "video_card_actions_enabled"),
        .toggle("videoCardMarkWatchedEnabled", "video_card_mark_watched_enabled"),
        .toggle("notesEnabled", "notes_enabled"),
        .toggle("videoNotesEnabled", "video_notes_enabled"),
        .toggle("libraryShelfPreviews", "library_shelf_previews_enabled"),
        .joined("hiddenLibrarySections", "hidden_library_sections"),
        .toggle("playlistsCompactLayout", "playlists_compact_layout"),
        .toggle("playlistCompactCards", "playlists_compact_cards"),
        .toggle("showNotificationsInTopBar", "show_notifications_in_top_bar"),
        .toggle("showProfileInTopBar", "show_profile_in_top_bar"),
        .toggle("settingsInProfileMenu", "settings_in_profile_menu"),
        .toggle("removeWatchedFromWatchLater", "remove_watched_from_watch_later"),
        .toggle("combineShareActions", "combine_share_actions"),
        .toggle("watchActionsIconOnly", "watch_actions_icon_only"),
        .text("homeFeedColumns", "home_feed_columns"),
        .text("watchActionOrder", "watch_action_order"),
        .joined("hiddenWatchActions", "hidden_watch_actions"),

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
        .choice("watchedThreshold", "watched_threshold", ["PERCENT_70", "PERCENT_75", "PERCENT_80", "PERCENT_85", "PERCENT_90", "PERCENT_95",
                                                 "PERCENT_99", "ALMOST_FINISHED"]),
        // Android once had one "hide watched" switch, and still falls back to it.
        Rule(mac: "hideWatchedVideosFromHome", read: { settings in
            (settings.booleans?["hide_watched_home_feed"] ?? settings.booleans?["hide_watched_videos"]).map(Value.bool)
        }, write: { value, settings in (value as? Bool).map { settings.booleans?["hide_watched_home_feed"] = $0 } }),

        // Shorts
        .toggle("hideWatchedShorts", "hide_watched_shorts"),
        .toggle("shortsQueueContinuesIntoFeed", "shorts_queue_continue_into_feed"),
        .toggle("shortsBackgroundPlay", "shorts_background_play"),
        .toggle("shortsPipEnabled", "shorts_pip_enabled"),
        .choice("shortsPlayerUiMode", "shorts_player_ui_mode", ["DEFAULT", "SIMPLE"]),
        .toggle("disableShortsPlayer", "disable_shorts_player"),
        .toggle("shortsPlayerPrompt", "show_shorts_player_prompt"),
        .toggle("hideWatchedSuggestions", "hide_watched_suggestions"),
        .choice("shortsPlaybackMode", "shorts_playback_mode", ["loop", "auto_next", "auto_interval"]),
        Rule(mac: "shortsAutoScrollSeconds", read: { settings in
            settings.ints?["shorts_auto_scroll_seconds"].map { .int(min(max($0, 5), 20)) }
        }, write: { value, settings in (value as? Int).map { settings.ints?["shorts_auto_scroll_seconds"] = $0 } }),
        Rule(mac: "shortsPlaybackSpeed", read: { settings in
            settings.floats?["shorts_playback_speed"].flatMap { closest(to: $0, in: [0.5, 0.75, 1, 1.25, 1.5, 2]) }.map(Value.double)
        }, write: { value, settings in (value as? Double).map { settings.floats?["shorts_playback_speed"] = $0 } }),
        Rule(mac: "shortsMaxHeight", read: { Rule.height(of: $0.strings?["shorts_quality_wifi"]).map(Value.int) },
             write: { value, settings in (value as? Int).map { settings.strings?["shorts_quality_wifi"] = "\($0)p" } }),

        // Player
        .toggle("autoPipEnabled", "auto_pip_enabled"),
        .toggle("videoAmbientModeEnabled", "video_ambient_mode_enabled"),
        .toggle("videoAmbientGlowEnabled", "video_ambient_glow_enabled"),
        .toggle("videoAmbientResponsive", "video_ambient_responsive"),
        .toggle("breakReminder", "break_reminder"),
        .int("breakFrequency", "break_frequency"),
        Rule(mac: "doubleTapSeekSeconds", read: { settings in
            settings.ints?["double_tap_seek_seconds"].flatMap { closest(to: $0, in: [0, 5, 10, 15, 20, 30]) }.map(Value.int)
        }, write: { value, settings in (value as? Int).map { settings.ints?["double_tap_seek_seconds"] = $0 } }),
        // Android also has EDGE_TO_EDGE, which the Mac doesn't offer.
        .choice("doubleTapSeekZone", "double_tap_seek_zone", ["NORMAL", "NARROW"]),
        .choice("seekIndicatorStyle", "seek_indicator_style", ["DOME", "PILL"]),

        // SponsorBlock
        .toggle("sbSkipNotice", "sb_skip_notice_enabled"),
        .toggle("sbStartOff", "sb_start_off"),
        .toggle("sbSubmitEnabled", "sb_submit_enabled"),
        // A private identity, which Android never puts in a backup.
        Rule(mac: "sbUserId", read: { $0.strings?["sb_user_id"].map(Value.string) }),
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
        // The Mac has no such button (Background under the video does it), but keeps the value
        // so an export gives the phone its own setting back.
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
        .toggle("commentGifsWifiOnly", "comment_gifs_wifi_only"),
        .toggle("timedCommentsFollow", "timed_comments_follow"),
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
        Rule(mac: "channelPlaybackSpeeds", read: { settings in
            guard let entries = settings.stringSets?["channel_playback_speeds"] else { return nil }
            var speeds: [String: Double] = [:]
            for entry in entries.sorted() {
                let parts = entry.split(separator: "|")
                if parts.count == 2, let speed = Double(parts[1]) { speeds[String(parts[0])] = speed }
            }
            return .speeds(speeds)
        }, write: { value, settings in
            guard let speeds = value as? [String: Double] else { return }
            settings.stringSets?["channel_playback_speeds"] = speeds.map { "\($0.key)|\($0.value)" }.sorted()
        }),

        // Channel downloads, the Subscriptions shelf and the Notes page.
        .toggle("channelAutoDownloadEnabled", "channel_auto_download_enabled"),
        .set("autoDownloadChannels", "auto_download_channels"),
        .toggle("subsShortsShelf", "shorts_shelf_enabled"),
        // Groups and pins, which the shared Subscriptions screen keeps under these keys.
        .set("subsHiddenGroups", "subs_hidden_groups"),
        .set("subsGroupsOutOfAll", "subs_groups_out_of_all"),
        .text("subsPinnedChannels", "subs_pinned_channels"),
        .int("subsUngroupedPosition", "subs_ungrouped_position"),
        // Automatic backups. The folder is a place on this device, so it stays behind.
        .text("autoBackupFrequency", "auto_backup_frequency"),
        .text("autoBackupType", "auto_backup_type"),
        .toggle("onboardingDone", "onboarding_done"),
        // The Mac saves this choice by its title.
        Rule(mac: "notesSort", read: { settings in
            settings.strings?["notes_sort"].flatMap { noteSortTitles[$0] }.map(Value.string)
        }, write: { value, settings in
            noteSortTitles.first { $0.value == value as? String }.map { settings.strings?["notes_sort"] = $0.key }
        }),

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
        .int("searchHistoryMaxSize", "max_history_size"),
        .int("searchHistoryRetentionDays", "history_retention_days"),
        .toggle("searchIsGridMode", "search_is_grid_mode"),
        .toggle("shortsContentEnabled", "shorts_content_enabled"),
        .toggle("searchShortsWhenHidden", "search_shorts_when_hidden"),
        // Channel pages.
        .toggle("channelIsGridView", "channel_is_grid_view"),
        .toggle("channelOpensOnVideos", "channel_opens_on_videos"),
        .toggle("channelShortsTabWhenHidden", "channel_shorts_tab_when_hidden"),
        .text("channelWatchFilter", "channel_watch_filter"),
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
        .choice("appIcon", "app_icon_suffix", [
            ".IconFlowRed", ".IconFlowLight", ".IconFlowPlay", ".IconAmoled", ".IconMonochrome", ".IconGhost",
            ".IconDynamic", ".IconMaterialSky", ".IconMaterialMint", ".IconExpressiveScallop",
            ".IconExpressiveSegmented", ".IconExpressivePlay", ".IconExpressiveSky", ".IconExpressiveMint",
            ".IconExpressiveCookie", ".IconExpressiveOval", ".IconExpressivePill",
        ]),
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
        .toggle("notifScheduledEnabled", "notif_scheduled_enabled"),
        .toggle("homeNarrowTaste", "home_narrow_taste"),
        .set("notifMutedShorts", "notif_muted_shorts_channels"),
        .set("notifMutedLive", "notif_muted_live_channels"),
        .toggle("subsShowVideos", "subscription_show_videos"),
        .toggle("subsShowShorts", "subscription_show_shorts"),
        .toggle("subsShowLive", "subscription_show_live"),
        .toggle("subsShowUpcoming", "subscription_show_upcoming"),
        .toggle("subsCollaborations", "subscription_collaborations_enabled"),
        .toggle("subsPostsChip", "subs_posts_chip"),
        .toggle("subsAllChip", "subs_all_chip"),
        .toggle("subsGroupsEnabled", "subs_groups_enabled"),
        .toggle("subsUngrouped", "subs_ungrouped_enabled"),
        .toggle("showChannelGroupBadges", "show_channel_group_badges"),
        .toggle("subsRefreshWhenOpened", "subs_refresh_when_opened"),
        .toggle("subsShowCheckedVideoCount", "subs_show_checked_video_count"),
        .toggle("subsSearchOpensGlobal", "subs_search_opens_global"),
        .toggle("subsFullWidthView", "subs_full_width_view"),
        .toggle("countImportedAsWatched", "count_imported_as_watched"),
        .toggle("channelNotesEnabled", "channel_notes_enabled"),
        .text("inboxSource", "inbox_source"),
        .text("subsSortMode", "subs_sort_mode"),
        .int("subscriptionCheckIntervalMinutes", "subscription_check_interval_minutes"),
        // Small, Normal or Large in both apps.
        Rule(mac: "miniPlayerScale", read: { settings in
            settings.floats?["mini_player_scale"].flatMap { closest(to: $0, in: [0.35, 0.45, 0.55]) }.map(Value.double)
        }, write: { value, settings in (value as? Double).map { settings.floats?["mini_player_scale"] = $0 } }),
        // The Mac's picker offers only these lengths, so use the closest.
        Rule(mac: "skipSeconds") { settings in
            settings.ints?["double_tap_seek_seconds"].flatMap { closest(to: $0, in: [5, 10, 15, 30]) }.map(Value.int)
        },
        // The Mac has one quality setting; Android's Wi-Fi one is the match.
        Rule(mac: "preferredQuality", read: { settings in
            Rule.height(of: settings.strings?["default_quality_wifi"]).map { .string("\($0)p") }
        }, write: { value, settings in
            (value as? String).flatMap { $0.hasSuffix("p") ? $0 : nil }.map { settings.strings?["default_quality_wifi"] = $0 }
        }),
        // Downloads. The download folder is a place on the phone, so it isn't imported.
        .toggle("downloadAskEveryTime", "download_ask_every_time"),
        .text("downloadDialogStyle", "download_dialog_style"),
        .toggle("downloadOverWifiOnly", "download_over_wifi_only"),
        .toggle("downloadSubtitleFile", "download_subtitle_file"),
        .toggle("downloadsStorageCard", "downloads_storage_card"),
        .int("artworkCacheSizeMb", "artwork_cache_size_mb"),
        .toggle("downloadsConfirmDelete", "downloads_confirm_delete"),
        .toggle("notifDownloadsEnabled", "notif_downloads_enabled"),
        .toggle("autoDownloadPlaylistAdditions", "auto_download_playlist_additions"),
        .toggle("channelAutoDownloadShorts", "channel_auto_download_shorts"),
        .toggle("channelAutoDownloadWifiOnly", "channel_auto_download_wifi_only"),
        .text("channelAutoDownloadQuality", "channel_auto_download_quality"),
        .text("autoDownloadOpenedVideos", "auto_download_opened_videos"),
        .int("concurrentDownloads", "concurrent_downloads"),
        .int("downloadThreads", "download_threads"),
        .text("playlistListOrder", "playlist_list_order"),
        .text("defaultDownloadCodec", "default_download_codec"),
        Rule(mac: "defaultDownloadQuality", read: { settings in
            guard let label = settings.strings?["default_download_quality"], label.hasSuffix("p"), let height = Int(label.dropLast()) else { return nil }
            return closest(to: height, in: [2160, 1440, 1080, 720, 480, 360, 240, 144]).map { .string("\($0)p") }
        }, write: { value, settings in (value as? String).map { settings.strings?["default_download_quality"] = $0 } }),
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
            Rule(mac: "sbColor_\(category)", read: { $0.ints?["sb_color_\(category)"].map { .int($0 & 0xFF_FFFF) } },
                 write: { value, settings in
                     (value as? Int).map { settings.ints?["sb_color_\(category)"] = Int(Int32(truncatingIfNeeded: 0xFF00_0000 | $0)) }
                 }),
        ]
    }

    private static let noteSortTitles = ["Recent": "Recently edited", "Oldest": "Oldest first", "Title": "Title", "Custom": "Custom order"]

    public static let playlistSortPrefix = "playlistSort."

    /// The Mac's saved settings in Android's form. `saved` is what `UserDefaults` holds; a setting
    /// you never changed isn't in it, so the phone keeps its own.
    public static func export(_ saved: [String: Any]) -> AndroidBackup.Settings {
        var settings = AndroidBackup.Settings(strings: [:], booleans: [:], ints: [:], floats: [:], stringSets: [:])
        for rule in rules {
            if let value = saved[rule.mac] { rule.write?(value, &settings) }
        }
        // Android's theme is a palette and a light or dark variant.
        let mode = saved["appThemeMode"] as? String
        let palette = saved["appPalette"] as? String
        if mode != nil || palette != nil {
            if (mode ?? "SYSTEM") == "SYSTEM", (palette ?? "SYSTEM") == "SYSTEM" {
                settings.strings?["theme_mode"] = "SYSTEM"
            } else {
                settings.strings?["theme_mode"] = palette.flatMap { $0 == "SYSTEM" ? nil : $0 } ?? "DARK"
                if let mode, mode != "SYSTEM" { settings.strings?["theme_variant"] = mode }
            }
        }
        let sorts = saved.compactMap { key, value -> String? in
            guard key.hasPrefix(playlistSortPrefix), let order = value as? String else { return nil }
            return "\(key.dropFirst(playlistSortPrefix.count))|\(order)"
        }
        if !sorts.isEmpty { settings.stringSets?["playlist_sort_orders"] = sorts.sorted() }
        return settings
    }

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

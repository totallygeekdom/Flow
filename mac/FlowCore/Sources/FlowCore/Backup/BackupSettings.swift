import Foundation

/// Translates Android's settings into the Mac app's.
///
/// **Adding a setting to the Mac app?** If Android has it too, add a line to `rules`, and
/// importing a backup will set it.
public enum BackupSettings {
    /// A value ready for `UserDefaults`.
    public enum Value: Equatable, Sendable {
        case bool(Bool)
        case int(Int)
        case double(Double)
        case string(String)

        public var object: Any {
            switch self {
            case .bool(let value): value
            case .int(let value): value
            case .double(let value): value
            case .string(let value): value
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
    }

    static let rules: [Rule] = [
        .toggle("sponsorBlockEnabled", "sponsor_block_enabled"),
        .toggle("commentsEnabled", "comments_enabled"),
        .toggle("commentsPreviewEnabled", "comments_preview_enabled"),
        .toggle("dearrowEnabled", "dearrow_enabled"),
        .toggle("dearrowThumbnailsOnly", "dearrow_thumbnails_only"),
        .toggle("returnYouTubeDislike", "rytd_enabled"),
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
        .toggle("combineShareActions", "combine_share_actions"),
        .toggle("watchActionsIconOnly", "watch_actions_icon_only"),
        .toggle("homeSubscriptionsEnabled", "home_subscriptions_enabled"),
        .toggle("homeShortsShelfEnabled", "home_shorts_shelf_enabled"),
        .toggle("homeFeedEnabled", "home_feed_enabled"),
        Rule(mac: "homeViewMode") { $0.strings?["home_view_mode"].map(Value.string) },
        .toggle("homeChipsEnabled", "home_chips_enabled"),
        .toggle("continueWatchingEnabled", "continue_watching_enabled"),
        .toggle("homeNewVideosButtonEnabled", "home_new_videos_button_enabled"),
        .toggle("hideWatchedVideosFromHome", "hide_watched_home_feed"),
        .toggle("hideWatchedShorts", "hide_watched_shorts"),
        // Search (Android keeps the history ones beside its search history).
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
        Rule(mac: "watchedThreshold") { $0.strings?["watched_threshold"].map(Value.string) },
        Rule(mac: "homeFeedColumns") { $0.strings?["home_feed_columns"].map(Value.string) },
        Rule(mac: "watchActionOrder") { $0.strings?["watch_action_order"].map(Value.string) },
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
        // Android's "Auto" has no Mac equivalent; the Mac keeps its own choice.
        Rule(mac: "preferredQuality") { settings in
            guard let label = settings.strings?["default_quality_wifi"], label.hasSuffix("p"), let height = Int(label.dropLast()) else { return nil }
            return closest(to: height, in: [2160, 1440, 1080, 720, 480, 360]).map { .string("\($0)p") }
        },
        // Downloads. The download folder is a place on the phone, so it isn't imported.
        .toggle("downloadAskEveryTime", "download_ask_every_time"),
        .toggle("downloadOverWifiOnly", "download_over_wifi_only"),
        .toggle("downloadSubtitleFile", "download_subtitle_file"),
        .toggle("downloadsStorageCard", "downloads_storage_card"),
        .toggle("downloadsConfirmDelete", "downloads_confirm_delete"),
        .toggle("notifDownloadsEnabled", "notif_downloads_enabled"),
        .toggle("autoDownloadPlaylistAdditions", "auto_download_playlist_additions"),
        .toggle("channelAutoDownloadEnabled", "channel_auto_download_enabled"),
        .toggle("channelAutoDownloadShorts", "channel_auto_download_shorts"),
        .toggle("channelAutoDownloadWifiOnly", "channel_auto_download_wifi_only"),
        Rule(mac: "channelAutoDownloadQuality") { $0.strings?["channel_auto_download_quality"].map(Value.string) },
        Rule(mac: "autoDownloadOpenedVideos") { $0.strings?["auto_download_opened_videos"].map(Value.string) },
        Rule(mac: "concurrentDownloads") { $0.ints?["concurrent_downloads"].map(Value.int) },
        Rule(mac: "downloadThreads") { $0.ints?["download_threads"].map(Value.int) },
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
    ]

    /// Every `UserDefaults` key an import can change, so they can be saved first and put back.
    public static var macKeys: [String] { rules.map(\.mac) }

    public static func values(from settings: AndroidBackup.Settings?) -> [String: Value] {
        guard let settings else { return [:] }
        var values: [String: Value] = [:]
        for rule in rules { values[rule.mac] = rule.read(settings) }
        return values
    }

    private static func closest<Number: SignedNumeric & Comparable>(to value: Number, in options: [Number]) -> Number? {
        options.min { abs($0 - value) < abs($1 - value) }
    }
}

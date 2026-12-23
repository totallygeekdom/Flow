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
        "exploreCategory",   // the Explore tab you were last on
        "miniPlayerCorner",  // where you last dragged the mini player
        "settingsPage",      // the Settings page you were last on
    ]

    static let rules: [Rule] = [
        .toggle("sponsorBlockEnabled", "sponsor_block_enabled"),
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
        .toggle("videoNotesEnabled", "video_notes_enabled"),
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
        .toggle("commentsEnabled", "comments_enabled"),
        .toggle("commentsPreviewEnabled", "comments_preview_enabled"),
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

        // Captions
        .toggle("autoEnableSubtitles", "auto_enable_subtitles"),
        .text("preferredSubtitleLanguage", "preferred_subtitle_language"),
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

    fileprivate static func closest<Number: SignedNumeric & Comparable>(to value: Number, in options: [Number]) -> Number? {
        options.min { abs($0 - value) < abs($1 - value) }
    }
}

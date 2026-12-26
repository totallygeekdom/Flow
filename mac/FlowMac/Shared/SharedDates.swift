import Foundation
import FlowCore
import FlowShared

/// Where a date is shown; each can override Settings' "Time display", as on Android.
enum DateContext: String {
    case lists = "dateModeLists"
    case watch = "dateModeWatch"
    case description = "dateModeDescription"

    /// "RELATIVE", "EXACT" or "BOTH".
    var mode: String {
        let defaults = UserDefaults.standard
        let override = defaults.string(forKey: rawValue) ?? "DEFAULT"
        return override == "DEFAULT" ? defaults.string(forKey: "dateDisplayMode") ?? "RELATIVE" : override
    }
}

/// Android's "2 weeks ago": the largest whole unit, with a month as 30 days and a year as 365.
enum RelativeAge {
    static func text(seconds: Int) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        let days = seconds / 86_400
        var age = DateComponents()
        if days >= 365 { age.year = -(days / 365) }
        else if days >= 30 { age.month = -(days / 30) }
        else if days >= 7 { age.weekOfMonth = -(days / 7) }
        else if days > 0 { age.day = -days }
        else if seconds >= 3600 { age.hour = -(seconds / 3600) }
        else if seconds >= 60 { age.minute = -(seconds / 60) }
        else {
            formatter.dateTimeStyle = .named
            age.second = 0
        }
        return formatter.localizedString(from: age)
    }
}

/// Android's exact date formats.
enum DateFormatChoice: String, CaseIterable {
    case system = "SYSTEM"
    case monthDayYear = "MMM_D_YYYY"
    case dayMonthYear = "D_MMM_YYYY"
    case iso = "ISO"
    case dmySlash = "DMY_SLASH"
    case mdySlash = "MDY_SLASH"

    func format(_ date: Date) -> String {
        let formatter = DateFormatter()
        switch self {
        case .system: formatter.setLocalizedDateFormatFromTemplate("yMMMd")
        case .monthDayYear: formatter.dateFormat = "MMM d, yyyy"
        case .dayMonthYear: formatter.dateFormat = "d MMM yyyy"
        case .iso: formatter.dateFormat = "yyyy-MM-dd"
        case .dmySlash: formatter.dateFormat = "dd/MM/yyyy"
        case .mdySlash: formatter.dateFormat = "MM/dd/yyyy"
        }
        return formatter.string(from: date)
    }

    static var chosen: DateFormatChoice {
        UserDefaults.standard.string(forKey: "dateFormatStyle").flatMap(DateFormatChoice.init) ?? .system
    }
}

extension FlowCore.Video {
    /// When it was published, worded as Android words it: "2 weeks ago", or "Streamed 2 days ago"
    /// for a past live stream. YouTube sends some ages short ("2w ago"), so they are rewritten.
    func publishedText(relative: Bool) -> String? {
        guard relative else { return publishedText }
        let millis = FlowDates.shared.displayMillis(
            publishedText: publishedText,
            publishedAtMillis: publishedAt.map { Int64($0.timeIntervalSince1970 * 1000) } ?? 0)
        let seconds = Int(Date().timeIntervalSince1970 - Double(millis) / 1000)
        // A date still ahead, or text the engine can't read, stays as YouTube wrote it.
        guard millis > 0, seconds >= 0 else { return publishedText }
        let ago = RelativeAge.text(seconds: seconds)
        let prefix = ["Streamed", "Premiered"].first { publishedText?.hasPrefix($0 + " ") == true }
        return prefix.map { "\($0) \(ago)" } ?? ago
    }

    /// The upload date as Settings > Appearance > Date & Time Display asks for it.
    func dateText(_ context: DateContext) -> String? {
        let relative = publishedText(relative: true)
        let mode = context.mode
        guard mode != "RELATIVE" else { return relative }
        let millis = FlowDates.shared.exactMillis(
            publishedText: publishedText,
            publishedAtMillis: publishedAt.map { Int64($0.timeIntervalSince1970 * 1000) } ?? 0)
        guard millis > 0 else { return relative }
        let exact = DateFormatChoice.chosen.format(Date(timeIntervalSince1970: Double(millis) / 1000))
        if mode == "BOTH", let relative { return "\(relative) • \(exact)" }
        if let prefix = ["Streamed", "Premiered"].first(where: { publishedText?.hasPrefix($0 + " ") == true }) {
            return "\(prefix) \(exact)"
        }
        return exact
    }
}

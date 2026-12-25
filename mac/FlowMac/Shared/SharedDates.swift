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

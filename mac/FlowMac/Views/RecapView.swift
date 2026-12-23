import Charts
import SwiftUI
import FlowCore
import SharedCore

struct RecapPage: Hashable {}

/// Android's Flow Recap as on a tablet: cards for one month, one year or all time. The numbers
/// come from Android's own ledger and aggregates. Music isn't on the Mac yet.
struct RecapView: View {
    private enum Span: String, CaseIterable {
        case month = "Month", year = "Year", all = "All time"
    }

    @Environment(LibraryModel.self) private var library
    @State private var months: [String] = []
    @State private var span = Span.month
    @State private var month = ""
    @State private var year = ""
    @State private var recap: SharedRecap?
    @State private var loading = true

    /// "2026-12", "2026" or "" for all time.
    private var period: String {
        switch span {
        case .month: month
        case .year: year
        case .all: ""
        }
    }

    private var years: [String] {
        months.map { String($0.prefix(4)) }.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if loading {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 320)
                } else if months.isEmpty {
                    ContentUnavailableView(
                        "Your recap starts now", systemImage: "chart.bar.xaxis",
                        description: Text("Flow keeps these stats on this device only. Watch for a while and they fill in."))
                } else {
                    controls
                    if let recap, !recap.isEmpty {
                        cards(recap)
                    } else {
                        ContentUnavailableView("Nothing recorded for this period", systemImage: "chart.bar.xaxis")
                    }
                }
            }
            .padding()
        }
        .navigationTitle("Flow Recap")
        .task {
            months = await Recap.months()
            month = months.first ?? ""
            year = years.first ?? ""
            loading = false
        }
        .task(id: "\(loading) \(period)") {
            guard !loading, !months.isEmpty else { return }
            recap = await Recap.summary(period)
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Period", selection: $span) {
                ForEach(Span.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            if span != .all {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(span == .month ? months : years, id: \.self) { key in
                            Button(span == .month ? monthName(key) : key) {
                                if span == .month { month = key } else { year = key }
                            }
                            .buttonStyle(.bordered)
                            .tint(key == period ? Color.accentColor : nil)
                            .clickable()
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func cards(_ recap: SharedRecap) -> some View {
        overview(recap)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 360), spacing: 12, alignment: .top)], alignment: .leading,
                  spacing: 12) {
            if !recap.insights.isEmpty { insights(recap.insights) }
            timeCard(recap)
            clockCard(recap)
            if span == .month { calendarCard(recap) }
            weekdayCard(recap)
            ranked("Top channels", Array(recap.topChannels.prefix(5)), unit: "view")
            ranked("Most watched videos", Array(recap.topVideos.prefix(5)), unit: "time")
            if !recap.topTopics.isEmpty { topics(recap) }
            formats(recap)
            if !recap.discoveredChannels.isEmpty { discoveries(recap) }
            if recap.dislikes > 0 || recap.notInterested > 0 || recap.blocked > 0 || !recap.skippedVideos.isEmpty {
                passedOn(recap)
            }
            libraryCard(recap)
            if recap.sponsorSavedMs > 0 {
                card("Time SponsorBlock saved you") {
                    number(spent(recap.sponsorSavedMs), "Skipped for you")
                    ForEach(recap.sponsorByCategory, id: \.id) { category in
                        HStack {
                            Text(SponsorCategory.title(category.id))
                            Spacer()
                            Text(spent(category.durationMs)).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if span == .all { historyCard }
        }
    }

    private func card<Content: View>(_ title: String, subtitle: String? = nil,
                                   @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary) }
            }
            content()
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 16))
    }

    private func number(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading) {
            Text(value).font(.title2.bold()).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func overview(_ recap: SharedRecap) -> some View {
        card("Time in Flow", subtitle: delta(recap)) {
            Text(spent(recap.totalMs)).font(.system(size: 40, weight: .bold))
            HStack(spacing: 32) {
                number("\(recap.views)", "Videos watched")
                number("\(recap.activeDays)", "Days active")
                number(counted(Int(recap.longestStreak), "day"), "Longest streak")
            }
        }
    }

    private func delta(_ recap: SharedRecap) -> String? {
        let previous = recap.previousTotalMs
        guard previous > 0 else { return nil }
        let difference = recap.totalMs - previous
        // Android calls anything within a twentieth "about the same".
        if abs(difference) <= previous / 20 { return "About the same as the time before" }
        return "\(spent(abs(difference))) \(difference > 0 ? "more" : "less") than the time before"
    }

    private func insights(_ names: [String]) -> some View {
        card("What stood out") {
            ForEach(names, id: \.self) { name in
                let text = Self.insightText[name] ?? (name, "")
                VStack(alignment: .leading) {
                    Text(text.0).font(.body.bold()).foregroundStyle(.tint)
                    Text(text.1).foregroundStyle(.secondary)
                }
            }
        }
    }

    private static let insightText: [String: (String, String)] = [
        "NIGHT_OWL": ("Night owl", "A big share of your time was late at night"),
        "EARLY_BIRD": ("Early bird", "You like to start early in the day"),
        "WEEKEND_WATCHER": ("Weekend regular", "Weekends are when you settle in"),
        "LOYAL": ("Loyal viewer", "One channel got a big part of your time"),
        "EXPLORER": ("Explorer", "You found lots of new channels and artists"),
        "MARATHON": ("Marathoner", "At least one day went past three hours"),
        "TIME_SAVER": ("Time saver", "SponsorBlock gave you real time back"),
    ]

    private struct Bar: Identifiable {
        let id: Int
        let label: String
        let value: Double
    }

    private func chart(_ bars: [Bar], unit: String) -> some View {
        Chart(bars) { bar in
            BarMark(x: .value("When", bar.label), y: .value(unit, bar.value))
        }
        .frame(height: 140)
    }

    /// Minutes per day for a month, hours per month for a year or for all time.
    private func timeCard(_ recap: SharedRecap) -> some View {
        var bars: [Bar] = []
        if span == .month {
            let byDay = Dictionary(recap.days.map { (Int($0.date.suffix(2)) ?? 0, $0.watchedMs) }, uniquingKeysWith: +)
            bars = (1...daysInMonth(month)).map { Bar(id: $0, label: "\($0)", value: Double(byDay[$0] ?? 0) / 60_000) }
        } else {
            let byMonth = Dictionary(recap.days.map { (String($0.date.prefix(7)), $0.watchedMs) }, uniquingKeysWith: +)
            let keys = span == .year ? (1...12).map { "\(year)-\(String(format: "%02d", $0))" }
                                     : lastTwelveMonths(to: byMonth.keys.max() ?? month)
            bars = keys.enumerated().map { Bar(id: $0.offset, label: monthName($0.element, year: span == .all),
                                               value: Double(byMonth[$0.element] ?? 0) / 3_600_000) }
        }
        return card(span == .month ? "Time per day" : "Time per month",
                    subtitle: span == .month ? "Minutes" : "Hours") {
            chart(bars, unit: span == .month ? "Minutes" : "Hours")
            if let busiest = recap.days.max(by: { $0.watchedMs < $1.watchedMs }), let date = day(busiest.date) {
                Text("Busiest day: \(date.formatted(date: .abbreviated, time: .omitted)), \(spent(busiest.watchedMs))")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func clockCard(_ recap: SharedRecap) -> some View {
        card("Your clock", subtitle: "When you watch, by hour of the day") {
            chart(recap.hourCounts.enumerated().map {
                Bar(id: $0.offset, label: String(format: "%02d", $0.offset), value: $0.element.doubleValue)
            }, unit: "Views")
        }
    }

    private func weekdayCard(_ recap: SharedRecap) -> some View {
        // Monday first, like the ledger's counts.
        let names = Calendar.current.shortStandaloneWeekdaySymbols
        return card("By day of the week") {
            chart(recap.weekdayCounts.enumerated().map {
                Bar(id: $0.offset, label: names[($0.offset + 1) % 7], value: $0.element.doubleValue)
            }, unit: "Views")
        }
    }

    private func calendarCard(_ recap: SharedRecap) -> some View {
        let byDay = Dictionary(recap.days.map { (Int($0.date.suffix(2)) ?? 0, $0.watchedMs) }, uniquingKeysWith: +)
        let most = Double(max(byDay.values.max() ?? 1, 1))
        // How many blank squares come before the 1st, in a week that starts on Monday.
        let lead = day(month + "-01").map { (Calendar.current.component(.weekday, from: $0) + 5) % 7 } ?? 0
        return card("Your calendar", subtitle: counted(byDay.values.filter { $0 > 0 }.count, "day")) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(0..<(lead + daysInMonth(month)), id: \.self) { index in
                    let number = index - lead + 1
                    if number > 0 {
                        let time = byDay[number] ?? 0
                        RoundedRectangle(cornerRadius: 5)
                            .fill(time > 0 ? Color.accentColor.opacity(0.25 + 0.75 * Double(time) / most)
                                           : Color.secondary.opacity(0.12))
                            .frame(height: 30)
                            .overlay(Text("\(number)").font(.caption2))
                            .help(spent(time))
                    } else {
                        Color.clear.frame(height: 30)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func ranked(_ title: String, _ rows: [SharedRecapRow], unit: String) -> some View {
        if !rows.isEmpty {
            card(title) { rankedRows(rows, unit: unit) }
        }
    }

    private func rankedRows(_ rows: [SharedRecapRow], unit: String) -> some View {
        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
            if row.kind == "CHANNEL" {
                NavigationLink(value: Channel(id: row.id, name: row.name, thumbnailURL: URL(string: row.imageUrl))) {
                    rankedRow(index, row, unit: unit)
                }
                .buttonStyle(.plain)
                .clickable()
            } else {
                NavigationLink(value: Video(id: row.id, title: row.name, channelName: row.detail,
                                            thumbnailURL: URL(string: row.imageUrl))) {
                    rankedRow(index, row, unit: unit)
                }
                .buttonStyle(.plain)
                .clickable()
            }
        }
    }

    private func rankedRow(_ index: Int, _ row: SharedRecapRow, unit: String) -> some View {
        HStack(spacing: 8) {
            Text("\(index + 1)").foregroundStyle(.secondary).frame(width: 22)
            AsyncImage(url: URL(string: row.imageUrl)) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Color.secondary.opacity(0.2)
            }
            .frame(width: row.kind == "CHANNEL" ? 36 : 64, height: 36)
            .clipShape(RoundedRectangle(cornerRadius: row.kind == "CHANNEL" ? 18 : 6))
            VStack(alignment: .leading) {
                Text(row.name.isEmpty ? "Something you played" : row.name).lineLimit(1)
                if !row.detail.isEmpty { Text(row.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 8)
            Text(counted(Int(row.count), unit)).font(.caption).foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
    }

    private func topics(_ recap: SharedRecap) -> some View {
        card("Topics you explored") {
            ForEach(recap.topTopics, id: \.id) { topic in
                HStack {
                    Text(topicName(topic.name))
                    Spacer()
                    Text("\(topic.count)").foregroundStyle(.secondary).monospacedDigit()
                }
            }
            if !recap.newTopics.isEmpty {
                Text("New to you: \(recap.newTopics.map(topicName).joined(separator: ", "))")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func topicName(_ raw: String) -> String {
        let spaced = raw.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
        return spaced.prefix(1).uppercased() + spaced.dropFirst()
    }

    private func formats(_ recap: SharedRecap) -> some View {
        let shares = [Bar(id: 0, label: "Videos", value: Double(recap.longMs)),
                      Bar(id: 1, label: "Shorts", value: Double(recap.shortMs)),
                      Bar(id: 2, label: "Live", value: Double(recap.liveMs))].filter { $0.value > 0 }
        return card("How you watch") {
            HStack(spacing: 16) {
                Chart(shares) { share in
                    SectorMark(angle: .value("Time", share.value), innerRadius: .ratio(0.6))
                        .foregroundStyle(by: .value("Kind", share.label))
                }
                .chartLegend(.hidden)
                .frame(width: 100, height: 100)
                VStack(alignment: .leading) {
                    ForEach(shares) { share in
                        Text("\(share.label) · \(spent(Int64(share.value)))")
                    }
                }
            }
        }
    }

    private func discoveries(_ recap: SharedRecap) -> some View {
        card("New to you") {
            Text(counted(recap.discoveredChannels.count, "new channel")).font(.subheadline.bold())
            Text(recap.discoveredChannels.prefix(8).map(\.name).joined(separator: ", ")).foregroundStyle(.secondary)
        }
    }

    private func passedOn(_ recap: SharedRecap) -> some View {
        card("What you passed on", subtitle: "Skipped early, disliked or hidden") {
            HStack(spacing: 32) {
                number("\(recap.dislikes)", "Dislikes")
                number("\(recap.notInterested)", "Not interested")
                number("\(recap.blocked)", "Blocked")
            }
            if !recap.skippedVideos.isEmpty {
                Text("Videos you skipped").font(.subheadline.bold())
                rankedRows(Array(recap.skippedVideos.prefix(3)), unit: "time")
            }
        }
    }

    private func libraryCard(_ recap: SharedRecap) -> some View {
        card("Your library") {
            HStack(spacing: 32) {
                number("\(recap.likes)", "Likes")
                number("\(recap.saves)", "Saved")
                number("\(recap.downloads)", "Downloads")
                number("\(recap.searches)", "Searches")
            }
            if !recap.topQueries.isEmpty {
                Text("Top searches").font(.subheadline.bold())
                ForEach(Array(recap.topQueries.prefix(3)), id: \.id) { query in
                    HStack {
                        Text(query.name)
                        Spacer()
                        Text("\(query.count)").foregroundStyle(.secondary).monospacedDigit()
                    }
                }
            }
        }
    }

    /// Android's "From your watch history": videos per channel, for the time before the ledger.
    @ViewBuilder
    private var historyCard: some View {
        let counts = Dictionary(grouping: library.data.history.map(\.video).filter { !$0.channelName.isEmpty },
                                by: \.channelName)
            .map { (name: $0.key, count: $0.value.count) }
            .sorted { ($0.count, $1.name) > ($1.count, $0.name) }
            .prefix(5)
        if !counts.isEmpty {
            card("From your watch history",
                 subtitle: "Approximate: videos per channel in your history from before the recap started counting") {
                ForEach(Array(counts), id: \.name) { entry in
                    HStack {
                        Text(entry.name)
                        Spacer()
                        Text(counted(entry.count, "video")).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func counted(_ count: Int, _ noun: String) -> String {
        "\(count) \(noun)\(count == 1 ? "" : "s")"
    }

    private func spent(_ milliseconds: Int64) -> String {
        let minutes = Int(milliseconds / 60_000)
        return minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) min" : "\(minutes) min"
    }

    /// The day "2026-12-23" names.
    private func day(_ text: String) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    private func lastTwelveMonths(to key: String) -> [String] {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2 else { return [key] }
        return (0..<12).reversed().map { back in
            let total = parts[0] * 12 + parts[1] - 1 - back
            return "\(total / 12)-\(String(format: "%02d", total % 12 + 1))"
        }
    }

    private func daysInMonth(_ key: String) -> Int {
        day(key + "-01").flatMap { Calendar.current.range(of: .day, in: .month, for: $0)?.count } ?? 31
    }

    private func monthName(_ key: String) -> String { monthName(key, year: true) }

    private func monthName(_ key: String, year: Bool) -> String {
        guard let date = day(key + "-01") else { return key }
        return date.formatted(year ? .dateTime.month(.abbreviated).year() : .dateTime.month(.abbreviated))
    }
}

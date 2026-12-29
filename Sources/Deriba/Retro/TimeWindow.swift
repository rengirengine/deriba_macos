import Foundation

/// The time window of the measurements. All graphs of the app show the same window.
enum TimeWindow: Hashable, Sendable {
    /// A window that ends now.
    case last(Span)
    /// A window with two fixed ends, for example after a selection in a graph.
    case between(Date, Date)

    /// The raw value is the argument of `--last`.
    enum Span: String, CaseIterable, Identifiable, Sendable {
        case oneHour = "1h"
        case threeHours = "3h"
        case oneDay = "24h"
        case sevenDays = "7d"
        case thirtyDays = "30d"

        var id: String { rawValue }

        var seconds: TimeInterval {
            switch self {
            case .oneHour: 3_600
            case .threeHours: 10_800
            case .oneDay: 86_400
            case .sevenDays: 604_800
            case .thirtyDays: 2_592_000
            }
        }

        var title: String {
            switch self {
            case .oneHour: "Last hour"
            case .threeHours: "Last 3 hours"
            case .oneDay: "Last 24 hours"
            case .sevenDays: "Last 7 days"
            case .thirtyDays: "Last 30 days"
            }
        }
    }

    static let standard = TimeWindow.last(.oneDay)

    /// The options that select this window in most commands. `--since` and `--until` accept Unix seconds.
    var arguments: [String] {
        switch self {
        case .last(let span):
            return ["--last", span.rawValue]
        case .between(let start, let end):
            return [
                "--since", String(Int(start.timeIntervalSince1970)),
                "--until", String(Int(end.timeIntervalSince1970)),
            ]
        }
    }

    /// The options for `deriba events`, which supports only `--last`. For a window with fixed ends, the
    /// command also returns the events after its end. `contains` excludes them.
    var spanArguments: [String] {
        switch self {
        case .last(let span):
            return ["--last", span.rawValue]
        case .between(let start, _):
            let minutes = max(1, Int((Date.now.timeIntervalSince(start) / 60).rounded(.up)))
            return ["--last", "\(minutes)m"]
        }
    }

    var seconds: TimeInterval {
        switch self {
        case .last(let span):
            return span.seconds
        case .between(let start, let end):
            return end.timeIntervalSince(start)
        }
    }

    /// True if the window begins more than 24 hours ago. Windows with fixed ends have a tolerance of one
    /// hour, because the 30 minutes around a moment of the last day can begin slightly earlier.
    func isLongerThanLastDay() -> Bool {
        switch self {
        case .last(let span):
            return span.seconds > Span.oneDay.seconds
        case .between(let start, _):
            return Date.now.timeIntervalSince(start) > Span.oneDay.seconds + Span.oneHour.seconds
        }
    }

    /// The length of a row in a graph of this window. As in deriba, the window has at most 1000 rows. The
    /// length of a row divides a day evenly or is a multiple of a day.
    var rowSeconds: TimeInterval {
        let minutes = seconds / 1_000 / 60
        let possibleMinutes: [Double] = [1, 2, 3, 4, 5, 6, 10, 12, 15, 20, 30, 60, 120, 180, 240, 360, 480, 720]
        return (possibleMinutes.first { possible in possible >= minutes } ?? (minutes / 1_440).rounded(.up) * 1_440) * 60
    }

    /// The end of the latest row that is completely measured. When this value changes, the graphs load their
    /// documents again. For a window in the past, it remains at the end of the window.
    func endOfNewestRow(measuredUntil: Date) -> Date {
        if case .between(_, let end) = self, measuredUntil >= end {
            return end
        }
        let rowCount = (measuredUntil.timeIntervalSince1970 / rowSeconds).rounded(.down)
        return Date(timeIntervalSince1970: rowCount * rowSeconds)
    }

    func contains(_ moment: Date) -> Bool {
        switch self {
        case .last:
            return true
        case .between(let start, let end):
            return moment >= start && moment <= end
        }
    }

    var title: String {
        switch self {
        case .last(let span):
            return span.title
        case .between(let start, let end):
            return (start..<end).formatted(date: .abbreviated, time: .shortened)
        }
    }

    /// A shorter title for the toolbar of a narrow window. It contains the days of a period, such as "20 – 23
    /// Dec", or the times within one day.
    var shortTitle: String {
        guard case .between(let start, let end) = self else {
            return title
        }
        if Calendar.current.isDate(start, inSameDayAs: end) {
            return (start..<end).formatted(.interval.month(.abbreviated).day().hour().minute())
        }
        return (start..<end).formatted(.interval.month(.abbreviated).day())
    }

    /// The window within a sentence, such as "the last 24 hours".
    var phrase: String {
        switch self {
        case .last(let span):
            return "the " + span.title.prefix(1).lowercased() + span.title.dropFirst()
        case .between(let start, let end):
            return Format.periodInSentence(start, end)
        }
    }

    var span: Span? {
        if case .last(let span) = self {
            return span
        }
        return nil
    }
}

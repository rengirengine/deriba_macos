import SwiftUI

/// A custom period. The user selects its days with two clicks in a calendar and can change the time of both
/// ends.
struct Period: Equatable {
    /// The graphs of a shorter period would have fewer than ten columns.
    static let shortestSeconds: TimeInterval = 600

    var start: Date
    /// For a whole day, this is the start of the next day. With 23:59, the last minute would be missing,
    /// because Deriba omits incomplete minutes.
    private(set) var end: Date
    /// True if `end` is the end of a whole day and not a time that the user has entered as 00:00.
    private var endsWithDay = false
    /// The day of the first click, or nil after the second click.
    private(set) var firstDay: Date?

    /// Starts with the ends of the current time window.
    init(window: TimeWindow, now: Date = .now) {
        switch window {
        case .last(let span): (start, end) = (now.addingTimeInterval(-span.seconds), now)
        case .between(let start, let end): (self.start, self.end) = (start, end)
        }
        endsWithDay = Calendar.current.startOfDay(for: end) == end
    }

    /// The first click selects one whole day. The second click selects all days between the two clicks. The
    /// period cannot end in the future.
    mutating func choose(day: Date, now: Date = .now, calendar: Calendar = .current) {
        let days = [firstDay ?? day, day].map { day in calendar.startOfDay(for: day) }.sorted()
        firstDay = firstDay == nil ? days[0] : nil
        start = days[0]
        let nextDay = calendar.date(byAdding: .day, value: 1, to: days[1]) ?? now
        end = min(nextDay, now)
        endsWithDay = nextDay <= now
    }

    /// The end as the user sees it. A period until the end of a day ends at 23:59 of this day.
    var shownEnd: Date {
        get {
            endsWithDay ? end.addingTimeInterval(-60) : end
        }
        set {
            let next = newValue.addingTimeInterval(60)
            endsWithDay = !Calendar.current.isDate(next, inSameDayAs: newValue)
            end = endsWithDay ? Calendar.current.startOfDay(for: next) : newValue
        }
    }

    func contains(day: Date, calendar: Calendar = .current) -> Bool {
        let day = calendar.startOfDay(for: day)
        return calendar.startOfDay(for: start) <= day && day <= calendar.startOfDay(for: shownEnd)
    }

    var isLongEnough: Bool {
        end.timeIntervalSince(start) >= Self.shortestSeconds
    }
}

/// The popover for a custom period: a calendar for the days, and a field for the time of each end.
struct PeriodPicker: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var period: Period

    init(window: TimeWindow) {
        _period = State(initialValue: Period(window: window))
    }

    var body: some View {
        VStack(spacing: 12) {
            PeriodCalendar(period: $period)
            Divider()
            VStack(spacing: 8) {
                line("From", timeTitle: "Start time", moment: $period.start)
                line("To", timeTitle: "End time", moment: $period.shownEnd)
            }
            Button {
                app.navigation.show(.between(period.start, period.end))
                dismiss()
            } label: {
                Text("Show Period")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(!period.isLongEnough)
            .help("The end of the period must be at least 10 minutes after its start")
            if !app.navigation.hasHistory {
                Text(LockedFunction.history.sentence)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        // Otherwise, the popover would inherit the control size of the toolbar button.
        .controlSize(.regular)
        .frame(width: PeriodCalendar.width)
        .padding(16)
    }

    private func line(_ title: String, timeTitle: String, moment: Binding<Date>) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .foregroundStyle(.secondary)
                .frame(width: 36, alignment: .leading)
            Text(moment.wrappedValue, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
            Spacer()
            DatePicker(timeTitle, selection: moment, in: ...Date.now, displayedComponents: .hourAndMinute)
                .datePickerStyle(.field)
                .labelsHidden()
                .fixedSize()
        }
    }
}

/// One month in which the days of the period are highlighted.
///
/// The app draws its own calendar, because the calendar of macOS selects single days and remains open until a
/// click outside it.
private struct PeriodCalendar: View {
    static let width: CGFloat = 7 * dayWidth
    private static let dayWidth: CGFloat = 36
    private static let dayHeight: CGFloat = 28

    @Binding var period: Period
    /// A time in the visible month.
    @State private var month: Date
    private let calendar = Calendar.current

    init(period: Binding<Period>) {
        _period = period
        _month = State(initialValue: period.wrappedValue.shownEnd)
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 14) {
                Text(month, format: .dateTime.month(.wide).year())
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Previous Month", systemImage: "chevron.left") {
                    showMonth(after: -1)
                }
                Button("Next Month", systemImage: "chevron.right") {
                    showMonth(after: 1)
                }
                .disabled(calendar.isDate(month, equalTo: .now, toGranularity: .month))
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .padding(.horizontal, 8)
            HStack(spacing: 0) {
                ForEach(Array(weekdays.enumerated()), id: \.offset) { _, weekday in
                    Text(weekday)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: Self.dayWidth)
                }
            }
            .accessibilityHidden(true)
            VStack(spacing: 2) {
                ForEach(weeks, id: \.self) { week in
                    HStack(spacing: 0) {
                        ForEach(week, id: \.self) { day in
                            cell(of: day)
                        }
                    }
                }
            }
        }
    }

    /// The initials of the weekdays, starting with the first day of the week in the current calendar.
    private var weekdays: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    /// Always six weeks, so the popover has the same height for each month.
    private var weeks: [[Date]] {
        guard let start = calendar.dateInterval(of: .month, for: month)?.start,
              let firstDay = calendar.dateInterval(of: .weekOfMonth, for: start)?.start else {
            return []
        }
        return (0..<6).map { week in
            (0..<7).compactMap { day in
                // In some time zones, the day on which daylight saving time begins starts at 01:00.
                calendar.date(byAdding: .day, value: 7 * week + day, to: firstDay).map(calendar.startOfDay)
            }
        }
    }

    private func showMonth(after count: Int) {
        month = min(calendar.date(byAdding: .month, value: count, to: month) ?? month, .now)
    }

    @ViewBuilder
    private func cell(of day: Date) -> some View {
        if calendar.isDate(day, equalTo: month, toGranularity: .month) {
            let isStart = calendar.isDate(day, inSameDayAs: period.start)
            let isEnd = calendar.isDate(day, inSameDayAs: period.shownEnd)
            let isInside = period.contains(day: day, calendar: calendar)
            Button {
                period.choose(day: day)
            } label: {
                Text(day, format: .dateTime.day())
                    .monospacedDigit()
                    .fontWeight(calendar.isDateInToday(day) ? .bold : .regular)
                    .foregroundStyle(isStart || isEnd ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                    .frame(width: Self.dayWidth, height: Self.dayHeight)
                    .background {
                        if isStart || isEnd {
                            Circle().fill(.tint)
                        }
                    }
                    .background {
                        if isInside {
                            // The highlight extends from the center of the first day to the center of the
                            // last day.
                            Rectangle()
                                .fill(.tint.opacity(0.25))
                                .padding(.leading, isStart ? Self.dayWidth / 2 : 0)
                                .padding(.trailing, isEnd ? Self.dayWidth / 2 : 0)
                        }
                    }
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(day > .now)
            .opacity(day > .now ? 0.35 : 1)
            .accessibilityLabel(Text(day, format: .dateTime.weekday(.wide).day().month(.wide).year()))
            .accessibilityAddTraits(isInside ? .isSelected : [])
        } else {
            Color.clear
                .frame(width: Self.dayWidth, height: Self.dayHeight)
        }
    }
}

import SwiftUI

/// Computes the ticks and labels of a time axis.
///
/// Ticks are at whole steps of the clock, such as 14:00 and 14:15. A tick at midnight shows the day. The step
/// is the smallest one at which the widest possible labels fit. It depends on the width of the axis and the
/// length of the time window, but not on the start of the window.
///
/// Labels are centered below their ticks. At an end of the axis, a label is shifted inward to stay within
/// `PlotFrame.timeLabelsRoom`. Labels that would overlap others are omitted.
///
/// The ticks of a live graph can be closer than five minutes. Their labels include seconds if the step is
/// shorter than a minute.
enum TimeTicks {
    struct Tick {
        let moment: Date
        let text: String
        /// The x-coordinate of the tick.
        let x: CGFloat
        /// The x-coordinate of the center of the label. It differs from `x` if the label was shifted inward
        /// at an end of the axis.
        let labelX: CGFloat
    }

    private static let stepsSeconds: [Double] = [
        300, 600, 900, 1_800, 3_600, 7_200, 10_800, 21_600, 43_200, 86_400, 172_800, 259_200, 604_800, 1_209_600,
    ]
    private static let liveStepsSeconds: [Double] = [5, 10, 15, 30, 60, 120] + stepsSeconds
    /// The minimum distance between two labels in points.
    static let gap: CGFloat = 16
    /// The minimum distance for a time window that contains few ticks. With `gap`, some of these windows
    /// would have a single label.
    static let narrowGap: CGFloat = 8

    /// The calendar also determines the locale and the time zone of the labels.
    static func ticks(in frame: PlotFrame, calendar: Calendar = .current) -> [Tick] {
        let step = step(in: frame, calendar: calendar)
        return placed(
            moments(every: step.seconds, in: frame.span, calendar: calendar), showsSeconds: step.seconds < 60, gap: step.gap,
            in: frame, calendar: calendar
        )
    }

    /// Returns the seconds between two ticks and the minimum distance between their labels.
    ///
    /// This is the smallest step at which the widest labels fit with `gap`. However, a window shorter than
    /// two steps can contain a single tick. In this case, the next smaller step is used if its labels fit
    /// with `narrowGap`.
    static func step(in frame: PlotFrame, calendar: Calendar = .current) -> (seconds: TimeInterval, gap: CGFloat) {
        let seconds = max(frame.span.upperBound.timeIntervalSince(frame.span.lowerBound), 1)
        let stepsSeconds = frame.livePixel == nil ? stepsSeconds : liveStepsSeconds
        let widest = widest(calendar: calendar)
        func fits(_ step: Double, gap: CGFloat) -> Bool {
            // Within a day, a time is next to another time or next to the day at midnight. Steps of whole
            // hours need only the width of whole hours. Steps of days must also fit on the day that is an
            // hour shorter when daylight saving time begins.
            let time = step < 60 ? widest.second : step.truncatingRemainder(dividingBy: 3_600) == 0 ? widest.hour : widest.time
            let labels = step < 86_400 ? max(time, (time + widest.day) / 2) : widest.day
            let shortest = step < 86_400 ? step : step - 3_600
            // Ticks are rounded to whole points, so two ticks can be up to one point closer than their times.
            // Rounding up the required distance prevents this. The 0.01 compensates for floating-point
            // errors, which could otherwise cost a whole point.
            return frame.area.width * shortest / seconds >= (labels + gap).rounded(.up) + 0.01
        }
        guard let index = stepsSeconds.firstIndex(where: { step in fits(step, gap: gap) }) else {
            // The window is too long for all predefined steps. Use the smallest whole number of days at which
            // the labels fit. The extra point compensates for the day that is an hour shorter.
            let mostTicks = max(Int(frame.area.width / (widest.day + gap + 1)), 1)
            return (max((seconds / 86_400 / Double(mostTicks)).rounded(.up), 1) * 86_400, gap)
        }
        if index > 0, seconds < 2 * stepsSeconds[index], fits(stepsSeconds[index - 1], gap: narrowGap) {
            return (stepsSeconds[index - 1], narrowGap)
        }
        // A window shorter than two of the next larger steps also contains few ticks. With `narrowGap` here
        // too, a wider graph never shows fewer labels than a narrower one.
        if index + 1 < stepsSeconds.count, seconds < 2 * stepsSeconds[index + 1] {
            return (stepsSeconds[index], narrowGap)
        }
        return (stepsSeconds[index], gap)
    }

    /// The times of the ticks: each midnight, and the times that are a whole number of steps after midnight.
    /// A time that daylight saving time skips has no tick, and a time that occurs twice has two. Steps of one
    /// or more days are counted from the midnight before the start of the window.
    static func moments(
        every step: Double, in span: ClosedRange<Date>, calendar: Calendar
    ) -> [(moment: Date, isMidnight: Bool)] {
        // The Gregorian calendar computes the times, because a lunisolar calendar can give two consecutive
        // days the same number. `calendar` still determines the texts of the days.
        var clock = Calendar(identifier: .gregorian)
        clock.timeZone = calendar.timeZone
        let days = max(Int(step / 86_400), 1)
        var moments: [(moment: Date, isMidnight: Bool)] = []
        var day = clock.startOfDay(for: span.lowerBound)
        while day <= span.upperBound {
            // If daylight saving time skips midnight, `day` starts at the first existing time. `startOfDay`
            // then returns midnight for the next day again.
            let next = clock.startOfDay(
                for: clock.date(byAdding: .day, value: days, to: day) ?? day.addingTimeInterval(86_400 * Double(days))
            )
            if span.contains(day) {
                moments.append((day, true))
            }
            if step < 86_400 {
                // The seconds by which the clocks are set back on this day. The times in this period occur
                // twice, `repeated` seconds apart.
                let repeated = max(clock.timeZone.secondsFromGMT(for: day) - clock.timeZone.secondsFromGMT(for: next), 0)
                // Start `repeated` seconds before the window, because these times can occur again within the
                // window.
                let seconds = Int(step)
                let start = clock.dateComponents([.hour, .minute, .second], from: max(span.lowerBound, day))
                let first = ((start.hour ?? 0) * 3_600 + (start.minute ?? 0) * 60 + (start.second ?? 0) - repeated) / seconds
                var time = clock.dateComponents([.era, .year, .month, .day], from: day)
                // `day` was added above. Index 0 is still necessary, because midnight can occur twice when
                // the clocks are set back.
                for index in max(first, 0)..<(86_400 / seconds) {
                    time.hour = index * seconds / 3_600
                    time.minute = index * seconds % 3_600 / 60
                    time.second = index * seconds % 60
                    // For a time that occurs twice, this is the first occurrence.
                    guard let moment = clock.date(from: time) else {
                        continue
                    }
                    // `date(from:)` returns a later time for a time that is skipped.
                    let shown = clock.dateComponents([.hour, .minute], from: moment)
                    guard shown.hour == time.hour, shown.minute == time.minute else {
                        continue
                    }
                    if moment > span.upperBound {
                        break
                    }
                    let again = moment.addingTimeInterval(Double(repeated))
                    let shownAgain = clock.dateComponents([.hour, .minute], from: again)
                    // Add the second occurrence only if the step is not longer than the repeated period.
                    // Otherwise, two ticks would be closer than a step.
                    let isRepeated = repeated >= seconds && shownAgain.hour == time.hour && shownAgain.minute == time.minute
                    // The start of the day already has a tick, even if it is not midnight.
                    for moment in isRepeated ? [moment, again] : [moment] where moment > day && span.contains(moment) {
                        moments.append((moment, false))
                    }
                }
            }
            day = next
        }
        // Second occurrences were added before times that precede them.
        return moments.sorted { first, second in first.moment < second.moment }
    }

    /// Places the labels and omits those that would be closer than `gap` to another one. Days have priority
    /// over times, then centered labels over shifted ones, then earlier labels over later ones. Labels can
    /// only be too close at the ends of the axis and on days on which the clocks change.
    private static func placed(
        _ moments: [(moment: Date, isMidnight: Bool)], showsSeconds: Bool, gap: CGFloat, in frame: PlotFrame, calendar: Calendar
    ) -> [Tick] {
        let room = frame.timeLabelsRoom
        let labels = moments.map { moment, isMidnight in
            let text = isMidnight
                ? dayText(moment, calendar: calendar)
                : timeText(moment, showsSeconds: showsSeconds, calendar: calendar)
            // Labels with seconds are not cached, because a running axis constantly creates new ones.
            let width = showsSeconds ? GraphText.width(of: text).rounded(.up) : width(of: text)
            let x = frame.notchX(moment)
            // The left end of the label if it is centered below the tick.
            let asked = x - width / 2
            let left = min(max(asked, room.lowerBound), room.upperBound - width)
            let rank = (isMidnight ? 0 : 2) + (left == asked ? 0 : 1)
            return (tick: Tick(moment: moment, text: text, x: x, labelX: left + width / 2), ends: left...(left + width), rank: rank)
        }
        var kept: [(tick: Tick, ends: ClosedRange<CGFloat>, rank: Int)] = []
        // A label wider than `room` is omitted.
        for label in labels.sorted(by: { first, second in (first.rank, first.tick.x) < (second.rank, second.tick.x) })
        where label.ends.lowerBound >= room.lowerBound {
            let isFree = kept.allSatisfy { other in
                label.ends.lowerBound >= other.ends.upperBound + gap || label.ends.upperBound + gap <= other.ends.lowerBound
            }
            if isFree {
                kept.append(label)
            }
        }
        return kept.map(\.tick).sorted { first, second in first.x < second.x }
    }

    /// The cache of label widths. The axis is drawn again in each frame of an animation, and the same few
    /// labels recur. The lock also protects `widestLabels`.
    private static let widthsLock = NSLock()
    nonisolated(unsafe) private static var widths: [String: CGFloat] = [:]

    /// The widths of the widest labels in one clock format: whole hours, times in steps of five minutes,
    /// times with seconds, and days.
    private struct Widest {
        let hour: CGFloat
        let time: CGFloat
        let second: CGFloat
        let day: CGFloat
    }

    /// The key contains sample labels that identify the clock format (`widest(calendar:)`).
    nonisolated(unsafe) private static var widestLabels: [String: Widest] = [:]

    /// Measures all times in steps of five minutes, and all days of two years, in which each day of the month
    /// occurs on each weekday. The digits of some scripts differ in width, and some clock formats name the
    /// part of the day.
    private static func widest(calendar: Calendar) -> Widest {
        // The hours of Monday, 22 January 2001, and the days of its week. Their texts identify the clock
        // format in the cache.
        let monday = Date(timeIntervalSinceReferenceDate: 21.5 * 86_400)
        let midnight = calendar.startOfDay(for: monday)
        let hours = (0..<24).map { hour in timeText(midnight.addingTimeInterval(Double(hour) * 3_600), calendar: calendar) }
        let week = (0..<7).map { day in dayText(monday.addingTimeInterval(Double(day) * 86_400), calendar: calendar) }
        let clock = (hours + week).joined(separator: " ")
        if let widest = widthsLock.withLock({ widestLabels[clock] }) {
            return widest
        }
        let times = (0..<288).map { index in timeText(midnight.addingTimeInterval(Double(index) * 300), calendar: calendar) }
        let days = (0..<731).map { day in dayText(monday.addingTimeInterval(Double(day) * 86_400), calendar: calendar) }
        // The width of the seconds is measured at midnight and added to the widest time.
        let midnights = stride(from: 0.0, to: 60, by: 5).map { second in
            timeText(midnight.addingTimeInterval(second), showsSeconds: true, calendar: calendar)
        }
        let time = times.map(width(of:)).max() ?? 0
        let widest = Widest(
            hour: hours.map(width(of:)).max() ?? 0, time: time,
            second: time + (midnights.map(width(of:)).max() ?? 0) - width(of: hours[0]), day: days.map(width(of:)).max() ?? 0
        )
        widthsLock.withLock { widestLabels[clock] = widest }
        return widest
    }

    /// The width rounded up to whole points.
    private static func width(of text: String) -> CGFloat {
        if let width = widthsLock.withLock({ widths[text] }) {
            return width
        }
        let width = GraphText.width(of: text).rounded(.up)
        widthsLock.withLock { widths[text] = width }
        return width
    }

    /// Such as "7:00" or "7:00 AM", depending on the locale. With seconds, it is "7:00:00".
    private static func timeText(_ moment: Date, showsSeconds: Bool = false, calendar: Calendar) -> String {
        moment.formatted(Date.FormatStyle(
            date: .omitted, time: showsSeconds ? .standard : .shortened, locale: calendar.locale ?? .current,
            calendar: calendar, timeZone: calendar.timeZone
        ))
    }

    /// Such as "Mon 21".
    private static func dayText(_ day: Date, calendar: Calendar) -> String {
        day.formatted(Date.FormatStyle(locale: calendar.locale ?? .current, calendar: calendar, timeZone: calendar.timeZone)
            .weekday(.abbreviated).day())
    }
}

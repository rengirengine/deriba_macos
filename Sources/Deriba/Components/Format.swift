import Foundation

/// Formats numbers and times as text. Quantities have the units and the three significant digits of the
/// deriba program, such as 85.0 ms, 310 kbit/s and -52 dBm.
enum Format {
    static let unknown = "–"

    static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.significantDigits(3)))
    }

    /// A number beside an axis, without trailing zeros: 75 instead of 75.0.
    static func axis(_ value: Double) -> String {
        value.formatted(.number.precision(.significantDigits(1...3)))
    }

    static func milliseconds(_ value: Double?) -> String {
        guard let value else {
            return unknown
        }
        return number(value) + " ms"
    }

    /// A duration for a narrow column, with at most two decimals and in seconds from 1000 ms. Values from
    /// 999.5 would be rounded to 1000, so they are also written in seconds.
    static func shortMilliseconds(_ value: Double?) -> String {
        guard let value else {
            return unknown
        }
        if value >= 999.5 {
            return (value / 1_000).formatted(.number.precision(.significantDigits(2))) + " s"
        }
        return value < 1 ? value.formatted(.number.precision(.fractionLength(2))) + " ms" : milliseconds(value)
    }

    static func percent(_ value: Double?) -> String {
        guard let value else {
            return unknown
        }
        return (value / 100).formatted(.percent.precision(.fractionLength(1)))
    }

    static func decibelMilliwatts(_ value: Double?) -> String {
        guard let value else {
            return unknown
        }
        return value.formatted(.number.precision(.fractionLength(0))) + " dBm"
    }

    static func bitsPerSecond(_ value: Double?) -> String {
        guard let value else {
            return unknown
        }
        let rate = bitRate(value)
        // Bits have no fractions.
        let text = rate.unit == "bit/s" ? rate.value.formatted(.number.precision(.fractionLength(0))) : number(rate.value)
        return "\(text) \(rate.unit)"
    }

    /// A rate beside an axis, without trailing zeros: "6 Mbit/s" instead of "6.00 Mbit/s".
    static func bitsPerSecondBesideAxis(_ value: Double) -> String {
        let rate = bitRate(value)
        return "\(axis(rate.value)) \(rate.unit)"
    }

    /// Values from 999.5 would be rounded to 1000, so they are written in the next unit.
    private static func bitRate(_ value: Double) -> (value: Double, unit: String) {
        var value = value
        for unit in ["bit/s", "kbit/s", "Mbit/s"] {
            if value < 999.5 {
                return (value, unit)
            }
            value /= 1_000
        }
        return (value, "Gbit/s")
    }

    static func megabitsPerSecond(_ value: Double?) -> String {
        guard let value else {
            return unknown
        }
        return bitsPerSecond(value * 1_000_000)
    }

    /// A duration in words, such as "25 minutes".
    static func duration(seconds: Double) -> String {
        words(ofSeconds: seconds, width: .wide)
    }

    /// An abbreviated duration for a narrow column, such as "1 hr, 23 min". With the width `.narrow`, the
    /// result is "1h 23m".
    static func shortDuration(seconds: Double, width: Duration.UnitsFormatStyle.UnitWidth = .abbreviated) -> String {
        words(ofSeconds: seconds, width: width)
    }

    /// Uses at most two units. The duration is first rounded to seconds below an hour, to minutes below a day
    /// and to hours above. Otherwise, a result could be "7 days, 0 hours".
    private static func words(ofSeconds seconds: Double, width: Duration.UnitsFormatStyle.UnitWidth) -> String {
        let seconds = seconds.rounded()
        let unit: Double = seconds >= 86_400 ? 3_600 : seconds >= 3_600 ? 60 : 1
        return Duration.seconds((seconds / unit).rounded() * unit)
            .formatted(.units(allowed: [.days, .hours, .minutes, .seconds], width: width, maximumUnitCount: 2))
    }

    /// Completes the phrase "a ping every …" with "second" or "2.5 seconds", for example.
    static func interval(seconds: Double) -> String {
        seconds == 1 ? "second" : "\(seconds.formatted()) seconds"
    }

    static func time(_ moment: Date) -> String {
        moment.formatted(date: .omitted, time: .shortened)
    }

    static func timeWithSeconds(_ moment: Date) -> String {
        moment.formatted(date: .omitted, time: .standard)
    }

    /// The time in the format of `dayAndTime`, so that both ends of a period look alike.
    private static let shortTime: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter
    }()

    /// "Today at 23:23", "Yesterday at 08:10" or "18 Dec 2026 at 10:00".
    static func dayAndTime(_ moment: Date) -> String {
        relativeDayAndTime.string(from: moment)
    }

    /// `dayAndTime` inside a sentence: "today at 23:23", "yesterday at 08:10",
    /// "tomorrow at 09:00" or "18 Dec 2026 at 10:00".
    static func dayAndTimeInSentence(_ moment: Date) -> String {
        let text = dayAndTime(moment)
        let calendar = Calendar.current
        guard calendar.isDateInToday(moment) || calendar.isDateInYesterday(moment) || calendar.isDateInTomorrow(moment) else {
            return text
        }
        return text.prefix(1).lowercased() + text.dropFirst()
    }

    /// `dayAndTime` for a narrow column. It omits the year of dates in the last eleven months, as in "18 Dec
    /// at 10:00".
    static func shortDayAndTime(_ moment: Date) -> String {
        let calendar = Calendar.current
        let age = Date.now.timeIntervalSince(moment)
        if calendar.isDateInToday(moment) || calendar.isDateInYesterday(moment) || age < 0 || age > 330 * 86_400 {
            return dayAndTime(moment)
        }
        return dayMonthAndTime.string(from: moment)
    }

    private static let dayMonthAndTime: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("dMMMjjmm")
        return formatter
    }()

    private static let relativeDayAndTime: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()

    /// "Today at 08:25 to 08:50", or two dates if the period crosses midnight. A period within one minute has
    /// a single time: "Today at 08:25".
    static func period(_ start: Date, _ end: Date) -> String {
        if Calendar.current.isDate(start, equalTo: end, toGranularity: .minute) {
            return dayAndTime(start)
        }
        if Calendar.current.isDate(start, inSameDayAs: end) {
            return "\(dayAndTime(start)) to \(shortTime.string(from: end))"
        }
        return "\(dayAndTime(start)) to \(dayAndTimeInSentence(end))"
    }

    /// `period` inside a sentence, such as "the period from today at 08:25 to 08:50".
    static func periodInSentence(_ start: Date, _ end: Date) -> String {
        "the period from \(dayAndTimeInSentence(start))\(period(start, end).dropFirst(dayAndTime(start).count))"
    }

    /// "A, B and C".
    static func list(_ items: [String]) -> String {
        items.formatted(.list(type: .and))
    }

    /// "1 outage" or "3 outages".
    static func count(_ count: Int, _ singular: String, _ plural: String) -> String {
        "\(count) \(count == 1 ? singular : plural)"
    }

    /// "once" or "3 times".
    static func times(_ count: Int) -> String {
        count == 1 ? "once" : "\(count) times"
    }
}

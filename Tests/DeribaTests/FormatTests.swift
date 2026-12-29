import Foundation
import Testing
@testable import Deriba

/// The expected texts depend on the language of this Mac, so the tests create them with the formatters of
/// macOS.
@Suite("The words for spans of time")
struct FormatTests {
    @Test("A span has seconds under an hour, minutes under a day and hours from a day on", arguments: [
        (0.2, 0), (15.4, 15), (95.2, 95), (1_500, 1_500), (3_599.6, 3_600),
        (3_630, 3_660), (77_400, 77_400), (86_399, 86_400), (603_800, 604_800),
    ])
    func duration(seconds: Double, written: Double) {
        let words = Duration.seconds(written).formatted(.units(allowed: [.days, .hours, .minutes, .seconds], width: .wide))
        #expect(Format.duration(seconds: seconds) == words)
    }

    @Test("A period has the times of its two ends, and one time within one minute")
    func period() throws {
        let start = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 10, minute: 5, second: 20)))
        #expect(Format.period(start, start + 15) == Format.dayAndTime(start))
        let nextMinute = Format.period(start, start + 40)
        #expect(nextMinute.hasPrefix("\(Format.dayAndTime(start)) to "))
        #expect(nextMinute != Format.period(start, start + 15))
        #expect(Format.period(start, start + 86_400) == "\(Format.dayAndTime(start)) to \(Format.dayAndTime(start + 86_400))")
    }

    @Test("A bit rate has the unit and the digits of the deriba program", arguments: [
        (0.0, "0 bit/s"), (5.4, "5 bit/s"), (999.4, "999 bit/s"), (999.6, "1.00 kbit/s"), (310_000, "310 kbit/s"),
        (999_600, "1.00 Mbit/s"), (12_340_000, "12.3 Mbit/s"), (999_960_000, "1.00 Gbit/s"),
    ])
    func bitRate(value: Double, written: String) {
        let separator = Locale.current.decimalSeparator ?? "."
        #expect(Format.bitsPerSecond(value) == written.replacingOccurrences(of: ".", with: separator))
    }

    @Test("A round-trip time without room has the unit in which its number is short", arguments: [
        (0.44, "0.44 ms"), (12.3, "12.3 ms"), (999.4, "999 ms"), (999.6, "1.0 s"), (1_260, "1.3 s"),
    ])
    func shortRoundTripTime(value: Double, written: String) {
        let separator = Locale.current.decimalSeparator ?? "."
        #expect(Format.shortMilliseconds(value) == written.replacingOccurrences(of: ".", with: separator))
    }

    @Test("Today, yesterday and tomorrow begin with a lowercase letter inside a sentence")
    func dayInSentence() throws {
        let written = Format.dayAndTime(.now)
        #expect(Format.dayAndTimeInSentence(.now) == written.prefix(1).lowercased() + written.dropFirst())
        let earlier = try #require(Calendar.current.date(from: DateComponents(year: 2025, month: 12, day: 18, hour: 10)))
        #expect(Format.dayAndTimeInSentence(earlier) == Format.dayAndTime(earlier))
        let tomorrow = Date.now.addingTimeInterval(86_400), writtenOfTomorrow = Format.dayAndTime(tomorrow)
        #expect(Format.dayAndTimeInSentence(tomorrow) == writtenOfTomorrow.prefix(1).lowercased() + writtenOfTomorrow.dropFirst())
    }

    @Test("One time is written as once", arguments: [(1, "once"), (2, "2 times")])
    func times(count: Int, words: String) {
        #expect(Format.times(count) == words)
    }
}

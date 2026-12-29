import Foundation
import Testing
@testable import Deriba

@Suite("The time window and the commands")
struct TimeWindowTests {
    @Test("A span is the --last option of deriba", arguments: zip(TimeWindow.Span.allCases, ["1h", "3h", "24h", "7d", "30d"]))
    func spans(span: TimeWindow.Span, option: String) {
        #expect(TimeWindow.last(span).arguments == ["--last", option])
        #expect(TimeWindow.last(span).spanArguments == ["--last", option])
    }

    @Test("A window with two ends is --since and --until in Unix seconds")
    func fixedEnds() {
        let start = Date(timeIntervalSince1970: 1_797_776_400)
        let end = Date(timeIntervalSince1970: 1_797_780_000)
        let window = TimeWindow.between(start, end)
        #expect(window.arguments == ["--since", "1797776400", "--until", "1797780000"])
        #expect(window.span == nil)
        #expect(window.contains(start.addingTimeInterval(60)))
        #expect(!window.contains(end.addingTimeInterval(60)))
    }

    @Test("The commands spell the command lines of deriba")
    func commandLines() {
        let window = TimeWindow.last(.sevenDays)
        #expect(RetroCommand.status.arguments == ["status", "--json"])
        #expect(RetroCommand.outages(window).arguments == ["outages", "--json", "--last", "7d"])
        #expect(RetroCommand.hops(targetIdentifier: "Internet.Cloudflare", window).arguments
            == ["hops", "Internet.Cloudflare", "--json", "--last", "7d"])
        #expect(RetroCommand.export(targetIdentifier: "Internet.Cloudflare", hopNumber: 3, window, format: .csv).arguments
            == ["export", "Internet.Cloudflare", "--format", "csv", "--hop", "3", "--last", "7d"])
        #expect(RetroCommand.diagnose(window).arguments == ["diagnose", "--json", "--last", "7d"])
        #expect(RetroCommand.load(window, busyAbove: .megabits10).arguments
            == ["load", "--json", "--busy-above", "10M", "--last", "7d"])
        #expect(RetroCommand.start(metricsAddress: nil).arguments == ["start"])
        #expect(RetroCommand.start(metricsAddress: "127.0.0.1:9375").arguments
            == ["start", "--metrics-address", "127.0.0.1:9375"])
        #expect(RetroCommand.live(hosts: ["1.1.1.1", "example.org"], probeType: "TCPPing", settings: ["port=443"], intervalSeconds: 0.5).arguments
            == ["live", "--json", "--probe", "TCPPing", "--interval", "0.5", "--set", "port=443", "--", "1.1.1.1", "example.org"])
        #expect(RetroCommand.live(targetIdentifiers: ["Internet.Cloudflare", "Web.Apple"]).arguments
            == ["live", "--json", "--last", "31m", "--target", "Internet.Cloudflare", "--target", "Web.Apple"])
        #expect(RetroCommand.sendTestAlert(named: nil).arguments == ["alerts", "send-test", "--json"])
        #expect(RetroCommand.sendTestAlert(named: "latency").arguments == ["alerts", "send-test", "--json", "--", "latency"])
        // The two hyphens before the note prevent deriba from interpreting it as an option.
        #expect(RetroCommand.note("-- restarted").arguments == ["note", "--json", "--", "-- restarted"])
    }

    @Test("The graphs of a window load again after each of its rows", arguments: zip(TimeWindow.Span.allCases, [1, 1, 2, 12, 60]))
    func rows(span: TimeWindow.Span, minutes: Int) {
        let window = TimeWindow.last(span)
        #expect(window.rowSeconds == Double(minutes * 60))
        // The recorder measures for a day, and the status contains the end of each minute.
        let start = Date(timeIntervalSince1970: 1_797_780_000)
        let ends = (0...1_440).map { minute in
            window.endOfNewestRow(measuredUntil: start.addingTimeInterval(Double(minute) * 60))
        }
        let changes = zip(ends, ends.dropFirst()).filter { first, second in first != second }
        #expect(changes.allSatisfy { first, second in second.timeIntervalSince(first) == window.rowSeconds })
        #expect(abs(changes.count - 1_440 / minutes) <= 1)
    }

    @Test("The rows of a long period have a length that deriba supports", arguments: [(30, 60), (60, 120), (365, 720), (501, 1_440), (1_001, 2_880)])
    func rowsOfLongPeriod(days: Int, minutes: Int) {
        let end = Date(timeIntervalSince1970: 1_797_780_000)
        #expect(TimeWindow.between(end.addingTimeInterval(Double(-days) * 86_400), end).rowSeconds == Double(minutes * 60))
    }

    @Test("The graphs of a window in the past load again until its end is measured, and then never")
    func rowsOfThePast() {
        let end = Date(timeIntervalSince1970: 1_797_780_030)
        let window = TimeWindow.between(end.addingTimeInterval(-7 * 86_400), end)
        #expect(window.rowSeconds == 12 * 60)
        #expect(window.endOfNewestRow(measuredUntil: end.addingTimeInterval(-30)) < end)
        for seconds in [30, 3_600, 86_400] {
            #expect(window.endOfNewestRow(measuredUntil: end.addingTimeInterval(Double(seconds))) == end)
        }
    }

    @Test("The phrase of a time window stands in the middle of a sentence")
    func phrases() throws {
        #expect(TimeWindow.last(.oneDay).phrase == "the last 24 hours")
        #expect(TimeWindow.last(.oneHour).phrase == "the last hour")
        let start = try #require(Calendar.current.date(bySettingHour: 8, minute: 25, second: 0, of: .now))
        let end = start.addingTimeInterval(3_600)
        let title = Format.period(start, end)
        #expect(TimeWindow.between(start, end).phrase == "the period from \(title.prefix(1).lowercased())\(title.dropFirst())")
        let days = TimeWindow.between(start.addingTimeInterval(-3 * 86_400), start).phrase
        #expect(days.hasPrefix("the period from ") && days.hasSuffix(" to \(Format.dayAndTimeInSentence(start))"))
    }

    @Test("A period has a short title for the toolbar")
    func shortTitle() throws {
        #expect(TimeWindow.standard.shortTitle == TimeWindow.standard.title)
        let calendar = Calendar.current
        let morning = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 8)))
        let days = TimeWindow.between(morning, morning.addingTimeInterval(3 * 86_400))
        #expect(days.shortTitle.count < days.title.count / 2)
        let hours = TimeWindow.between(morning, morning.addingTimeInterval(3_600))
        #expect(hours.shortTitle.count < hours.title.count)
        #expect(hours.shortTitle != days.shortTitle)
    }
}

import CoreGraphics
import Foundation
import Testing
@testable import Deriba

/// Tests the labels of a time axis. Each label must stay in the area for the labels and below its tick, and
/// the labels must not overlap.
@Suite("The labels of the time axes")
@MainActor
struct TimeAxisTests {
    /// The margins of a Smoke graph and of the Outages graph, which has no vertical axis.
    private static let margins = [
        PlotMargins(leading: 66, trailing: 122, foot: 24),
        PlotMargins(leading: 12, trailing: 28, depth: 16),
    ]
    /// The margins of a Traffic graph. They leave the least space for the time axis.
    private static let traffic = PlotMargins(leading: 78, trailing: 137, depth: 12, foot: 36)
    /// A drawing is 48 points narrower than its page.
    private static let widths: [CGFloat] = [420, 620, 900, 1_300].map { page in page - 48 }
    private static let windows: [TimeInterval] = [3_600, 10_800, 86_400, 604_800, 2_592_000]
    /// Every third width from 300 to 1300 points, and four widths at which the labels of a step just fit.
    private static let sweep: [CGFloat] = Array(stride(from: CGFloat(300), through: 1_300, by: 3)) + [412, 452, 804, 992]

    /// By default, the calendar uses the time zone of Berlin, where the clocks change in March and October.
    private static func calendar(_ locale: String, zone: String = "Europe/Berlin") -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: locale)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    private static func moment(
        _ calendar: Calendar, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, _ second: Int = 0
    ) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute, second: second))!
    }

    private func frame(
        width: CGFloat, margins: PlotMargins = margins[0], span: ClosedRange<Date>, livePixel: CGFloat? = nil
    ) -> PlotFrame {
        PlotFrame(size: CGSize(width: width, height: 220), margins: margins, span: span, livePixel: livePixel)
    }

    /// The left and the right edge of the label of a tick.
    private func ends(of tick: TimeTicks.Tick) -> ClosedRange<CGFloat> {
        let width = GraphText.width(of: tick.text).rounded(.up)
        return (tick.labelX - width / 2)...(tick.labelX + width / 2)
    }

    /// Checks the rules for the labels of one axis.
    private func check(_ ticks: [TimeTicks.Tick], in frame: PlotFrame, calendar: Calendar, _ name: String) {
        let room = frame.timeLabelsRoom
        let gap = TimeTicks.step(in: frame, calendar: calendar).gap
        for tick in ticks {
            let ends = ends(of: tick)
            #expect(frame.span.contains(tick.moment), "\(name): \(tick.text) is outside the window")
            #expect(ends.lowerBound >= room.lowerBound - 0.001, "\(name): \(tick.text) starts at \(ends.lowerBound), before \(room)")
            #expect(ends.upperBound <= room.upperBound + 0.001, "\(name): \(tick.text) ends at \(ends.upperBound), after \(room)")
            #expect(ends.contains(tick.x), "\(name): \(tick.text) is not under its notch")
        }
        for (first, second) in zip(ticks, ticks.dropFirst()) {
            let space = ends(of: second).lowerBound - ends(of: first).upperBound
            #expect(space >= gap - 0.001, "\(name): \(first.text) and \(second.text) are \(space) apart")
        }
    }

    @Test("Each label stands in its room, under its notch, a gap from the next", arguments: ["en_US@rg=dezzzz", "en_US"])
    func labelsInTheirRoom(locale: String) {
        let calendar = Self.calendar(locale)
        // The windows end at many different times, also on the two days on which the clocks change.
        let days = [(12, 21), (3, 29), (10, 25)]
        for (month, day) in days {
            for minutes in stride(from: 0, to: 1_440, by: 85) {
                let end = Self.moment(calendar, month, day, minutes / 60, minutes % 60)
                for seconds in Self.windows {
                    for width in Self.widths {
                        for margins in Self.margins {
                            let frame = frame(width: width, margins: margins, span: end.addingTimeInterval(-seconds)...end)
                            let ticks = TimeTicks.ticks(in: frame, calendar: calendar)
                            let name = "\(locale), \(Int(seconds / 3_600)) h to \(end), \(Int(width)) wide"
                            check(ticks, in: frame, calendar: calendar, name)
                            #expect(!ticks.isEmpty, "\(name): no label")
                        }
                    }
                }
            }
        }
    }

    @Test("The room of the labels reaches from the ruler to the block of this second, inside the drawing")
    func room() {
        let calendar = Self.calendar("en_US@rg=dezzzz")
        let span = Self.moment(calendar, 12, 21, 9)...Self.moment(calendar, 12, 21, 10)
        let smoke = frame(width: 572, span: span)
        #expect(smoke.timeLabelsRoom == smoke.rulerX...(smoke.area.maxX + LiveBlock.gap))
        let outages = frame(width: 572, margins: Self.margins[1], span: span)
        #expect(outages.timeLabelsRoom.lowerBound >= 0)
        #expect(outages.timeLabelsRoom.upperBound <= 572)
    }

    @Test("A label at an end of the axis moves into the room and stays under its notch")
    func endsOfTheAxis() throws {
        let calendar = Self.calendar("en_US@rg=dezzzz")
        // Both ends of the window are full hours, so there is a tick at each end.
        let frame = frame(width: 1_252, span: Self.moment(calendar, 12, 21, 10)...Self.moment(calendar, 12, 21, 11))
        let ticks = TimeTicks.ticks(in: frame, calendar: calendar)
        check(ticks, in: frame, calendar: calendar, "one hour")
        let first = try #require(ticks.first)
        let last = try #require(ticks.last)
        #expect(first.moment == frame.span.lowerBound)
        #expect(abs(ends(of: first).lowerBound - frame.timeLabelsRoom.lowerBound) < 0.001)
        #expect(last.moment == frame.span.upperBound)
        #expect(abs(ends(of: last).upperBound - frame.timeLabelsRoom.upperBound) < 0.001)
    }

    @Test("Between the ends of the axis, each tick of the step keeps its label", arguments: ["en_US@rg=dezzzz", "en_US"])
    func noLabelLeftOut(locale: String) {
        let calendar = Self.calendar(locale)
        // The first windows end on a Wednesday, because this day has the widest label. Their ends place the
        // ticks both on whole points and halfway between them.
        //
        // The other windows include a night on which the clocks change, so one of their days is an hour
        // shorter or longer.
        let wednesdays = [(9, 10, 0), (16, 35, 0), (0, 37, 30)].map { hour, minute, second in
            Self.moment(calendar, 12, 23, hour, minute, second)
        }
        let changes = [Self.moment(calendar, 3, 31, 9, 10), Self.moment(calendar, 10, 27, 9, 10)]
        let nights = [(3, 29, 4, 10_800), (3, 29, 12, 86_400), (10, 25, 3, 10_800), (10, 25, 12, 86_400)].map { month, day, hour, seconds in
            (Self.moment(calendar, month, day, hour, 10), TimeInterval(seconds))
        }
        let windows: [TimeInterval] = [3_600, 10_800, 86_400, 604_800]
        let axes = wednesdays.flatMap { end in windows.map { seconds in (end, seconds) } }
            + changes.flatMap { end in [604_800, 2_592_000].map { seconds in (end, seconds) } }
            + nights
        for (end, seconds) in axes {
            for width in Self.sweep {
                for label in leftOut(frame(width: width, span: end.addingTimeInterval(-seconds)...end), calendar: calendar) {
                    Issue.record("\(locale), \(Int(seconds / 3_600)) h to \(end), \(Int(width)) wide: tick \(label.tick) of \(label.of) left out")
                }
            }
        }
    }

    @Test("In a clock whose digits differ in width, each tick of the step keeps its label", arguments: ["mni_Mtei", "my_MM"])
    func unevenDigits(locale: String) {
        // In the script Meetei Mayek, some times are wider than the whole hours. In Burmese, not every week
        // contains the day with the widest label.
        let calendar = Self.calendar(locale)
        let end = Self.moment(calendar, 12, 23, 0, 10)
        for seconds in Self.windows {
            for width in Self.sweep {
                for margins in Self.margins {
                    for label in leftOut(frame(width: width, margins: margins, span: end.addingTimeInterval(-seconds)...end), calendar: calendar) {
                        Issue.record("\(locale), \(Int(seconds / 3_600)) h to \(end), \(Int(width)) wide: tick \(label.tick) of \(label.of) left out")
                    }
                }
            }
        }
    }

    /// The ticks without a label, except for those whose label the axis may omit.
    private func leftOut(_ frame: PlotFrame, calendar: Calendar) -> [(tick: Int, of: Int)] {
        let step = TimeTicks.step(in: frame, calendar: calendar).seconds
        let moments = TimeTicks.moments(every: step, in: frame.span, calendar: calendar).map(\.moment)
        let ticks = TimeTicks.ticks(in: frame, calendar: calendar)
        let kept = Set(ticks.map(\.moment))
        // Only a label at an end of the axis is shifted inward. The axis may omit this label or the one
        // beside it.
        let hasMovedFirst = ticks.first.map { tick in tick.moment == moments.first && tick.labelX != tick.x } ?? false
        let hasMovedLast = ticks.last.map { tick in tick.moment == moments.last && tick.labelX != tick.x } ?? false
        return moments.indices.filter { index in
            // On a night on which the clocks change, two ticks can be closer than a step. The axis may omit
            // the label of the later tick.
            let isCloserThanAStep = step < 86_400 && index > 0 && moments[index].timeIntervalSince(moments[index - 1]) < step
            let mayGiveWay = index == 0 || index == moments.count - 1
                || (index == 1 && hasMovedFirst) || (index == moments.count - 2 && hasMovedLast) || isCloserThanAStep
            return !kept.contains(moments[index]) && !mayGiveWay
        }.map { index in (index, moments.count) }
    }

    @Test("A narrow axis that its step would leave with one label in some windows has two, a narrow gap apart")
    func narrowAxis() {
        // The 12-hour clock has the widest times. In this narrow Traffic graph, the usual gap would allow a
        // label every two hours, so some windows of three hours would have a single label.
        let calendar = Self.calendar("en_US")
        let day = Self.moment(calendar, 12, 23)
        for minutes in stride(from: 0, to: 1_440, by: 5) {
            let end = day.addingTimeInterval(Double(minutes) * 60)
            let frame = frame(width: 412, margins: Self.traffic, span: end.addingTimeInterval(-10_800)...end)
            let step = TimeTicks.step(in: frame, calendar: calendar)
            #expect(step.seconds == 3_600 && step.gap == TimeTicks.narrowGap)
            let ticks = TimeTicks.ticks(in: frame, calendar: calendar)
            check(ticks, in: frame, calendar: calendar, "3 h to \(end)")
            #expect(ticks.count >= 2, "3 h to \(end): \(ticks.map(\.text))")
        }
        // A wider graph has at least as many labels.
        for minutes in stride(from: 0, to: 1_440, by: 35) {
            let end = day.addingTimeInterval(Double(minutes) * 60)
            var count = 0
            for width in stride(from: CGFloat(412), through: 620, by: 1) {
                let ticks = TimeTicks.ticks(in: frame(width: width, margins: Self.traffic, span: end.addingTimeInterval(-10_800)...end), calendar: calendar)
                #expect(ticks.count >= count, "3 h to \(end), \(Int(width)) wide: \(ticks.map(\.text))")
                count = ticks.count
            }
        }
        // At all of these widths, a window of one hour, three hours or one day has at least two labels in
        // both clock formats.
        for locale in ["en_US@rg=dezzzz", "en_US"] {
            let calendar = Self.calendar(locale)
            for width in stride(from: CGFloat(412), through: 1_252, by: 20) {
                for margins in Self.margins + [Self.traffic] {
                    for seconds in [3_600, 10_800, 86_400] as [TimeInterval] {
                        for minutes in stride(from: 0, to: 1_440, by: 95) {
                            let end = day.addingTimeInterval(Double(minutes) * 60)
                            let ticks = TimeTicks.ticks(in: frame(width: width, margins: margins, span: end.addingTimeInterval(-seconds)...end), calendar: calendar)
                            #expect(ticks.count >= 2, "\(locale), \(Int(seconds / 3_600)) h to \(end), \(Int(width)) wide: \(ticks.map(\.text))")
                        }
                    }
                }
            }
        }
    }

    @Test("The axis of a live graph has two labels or more while it moves, and each tick keeps its label", arguments: ["en_US@rg=dezzzz", "en_US"])
    func liveAxis(locale: String) {
        let calendar = Self.calendar(locale)
        let midnight = Self.moment(calendar, 12, 23)
        for length in LiveRows.AxisLength.allCases {
            for seconds in stride(from: -600, to: 600, by: 7) {
                let end = midnight.addingTimeInterval(Double(seconds) + 0.204)
                for width in [582, 701, 852, 1_252] as [CGFloat] {
                    let frame = frame(width: width, span: end.addingTimeInterval(-length.seconds)...end, livePixel: 0.5)
                    let ticks = TimeTicks.ticks(in: frame, calendar: calendar)
                    let name = "\(locale), \(Int(length.seconds)) s to \(end), \(Int(width)) wide"
                    check(ticks, in: frame, calendar: calendar, name)
                    #expect(ticks.count >= 2, "\(name): \(ticks.map(\.text))")
                    #expect(leftOut(frame, calendar: calendar).isEmpty, "\(name): \(ticks.map(\.text))")
                    #expect(Set(ticks.map(\.text)).count == ticks.count, "\(name): \(ticks.map(\.text))")
                }
            }
        }
    }

    @Test("A lunisolar calendar has the times of each of its days")
    func lunisolarCalendar() throws {
        // In the Vikram calendar, 10 February 2026 has the same number as the day before.
        var calendar = Calendar(identifier: .vikram)
        calendar.locale = Locale(identifier: "en_IN")
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Kolkata"))
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let end = try #require(gregorian.date(from: DateComponents(year: 2026, month: 2, day: 10, hour: 11)))
        let ticks = TimeTicks.ticks(in: frame(width: 412, span: end.addingTimeInterval(-3_600)...end), calendar: calendar)
        #expect(ticks.count >= 2, "\(ticks.map(\.text))")
        let day = TimeTicks.ticks(in: frame(width: 1_252, span: end.addingTimeInterval(-86_400)...end), calendar: calendar)
        #expect(day.count >= 6, "\(day.map(\.text))")
    }

    @Test("A wide graph of an hour has a label every five minutes, a narrow one of a week every few days")
    func steps() {
        let calendar = Self.calendar("en_US@rg=dezzzz")
        let end = Self.moment(calendar, 12, 21, 10, 2)
        let hour = TimeTicks.ticks(in: frame(width: 1_252, span: end.addingTimeInterval(-3_600)...end), calendar: calendar)
        #expect(hour.count == 12)
        #expect(zip(hour, hour.dropFirst()).allSatisfy { first, second in second.moment.timeIntervalSince(first.moment) == 300 })
        // In this narrow graph, the labels do not fit with a step of one day, and a step of one week would
        // result in too few labels.
        let week = TimeTicks.ticks(in: frame(width: 412, span: end.addingTimeInterval(-604_800)...end), calendar: calendar)
        let days = zip(week, week.dropFirst()).map { first, second in
            calendar.dateComponents([.day], from: first.moment, to: second.moment).day ?? 0
        }
        #expect(week.count >= 3)
        #expect(Set(days).count == 1)
        #expect(days.allSatisfy { days in days > 1 && days < 7 })
    }

    @Test("A window longer than every step has as many labels as fit, a whole number of days apart")
    func longWindow() {
        let calendar = Self.calendar("en_US@rg=dezzzz")
        let end = Self.moment(calendar, 12, 21, 10)
        let frame = frame(width: 600, span: end.addingTimeInterval(-365 * 86_400)...end)
        let ticks = TimeTicks.ticks(in: frame, calendar: calendar)
        check(ticks, in: frame, calendar: calendar, "a year")
        #expect(ticks.count >= 4)
        let days = Set(zip(ticks, ticks.dropFirst()).map { first, second in
            calendar.dateComponents([.day], from: first.moment, to: second.moment).day ?? 0
        })
        #expect(days.count == 1)
        #expect(days.allSatisfy { days in days > 14 })
    }

    @Test("On the nights on which the clocks change, the day keeps its label")
    func clocksChangeAtNight() throws {
        let calendar = Self.calendar("en_US@rg=dezzzz")
        // These narrow graphs have a label every six hours. 25 October has 25 hours, but its ticks are still
        // at 12:00 and 18:00.
        //
        // On 29 March, the clocks reach 6:00 after five hours. In the narrower graph, the label of this time
        // does not fit beside the label of the day.
        for (month, day, width) in [(10, 26, 572), (3, 29, 572), (3, 29, 412)] as [(Int, Int, CGFloat)] {
            let midnight = Self.moment(calendar, month, day)
            let frame = frame(width: width, span: midnight.addingTimeInterval(-43_200)...midnight.addingTimeInterval(43_200))
            let ticks = TimeTicks.ticks(in: frame, calendar: calendar)
            check(ticks, in: frame, calendar: calendar, "the night before the \(day). of \(month), \(Int(width)) wide")
            let label = try #require(ticks.first { tick in tick.moment == midnight })
            #expect(label.text == midnight.formatted(Date.FormatStyle(locale: calendar.locale!, calendar: calendar, timeZone: calendar.timeZone)
                .weekday(.abbreviated).day()))
        }
    }

    @Test("On the days on which the clocks change, the ticks stand at the whole steps of the clock")
    func clocksChange() {
        // In Berlin, the clocks skip the time from 2:00 to 3:00 on 29 March, and they show it twice on 25
        // October. In Santiago, the clocks skip the first hour of 6 September, so this day starts at 1:00.
        let days: [(zone: String, month: Int, day: Int, start: Int, skipped: Range<Int>, repeated: Range<Int>)] = [
            ("Europe/Berlin", 3, 29, 0, 7_200..<10_800, 0..<0),
            ("Europe/Berlin", 10, 25, 0, 0..<0, 7_200..<10_800),
            ("America/Santiago", 9, 6, 3_600, 0..<3_600, 0..<0),
        ]
        for (zone, month, day, start, skipped, repeated) in days {
            let calendar = Self.calendar("en_US@rg=dezzzz", zone: zone)
            let first = calendar.startOfDay(for: Self.moment(calendar, month, day, 12))
            let span = first...calendar.dateInterval(of: .day, for: first)!.end.addingTimeInterval(-1)
            for step in [300, 600, 900, 1_800, 3_600, 7_200, 10_800, 21_600, 43_200] {
                let moments = TimeTicks.moments(every: Double(step), in: span, calendar: calendar)
                let times = moments.map { moment in
                    let clock = calendar.dateComponents([.hour, .minute, .second], from: moment.moment)
                    return clock.hour! * 3_600 + clock.minute! * 60 + clock.second!
                }
                // There is a tick at the start of the day and at each multiple of the step that the clock
                // shows. The multiples in the repeated hour have a second tick if the step is not longer than
                // this hour.
                let shown = stride(from: step, to: 86_400, by: step).filter { time in time > start && !skipped.contains(time) }
                let again = step <= repeated.count ? shown.filter(repeated.contains) : []
                let expected = [start] + shown.filter { time in time < repeated.upperBound } + again
                    + shown.filter { time in time >= repeated.upperBound }
                #expect(times == expected, "\(zone), \(day). of \(month), every \(step) s: \(times)")
                #expect(moments.map(\.isMidnight) == [true] + Array(repeating: false, count: max(moments.count - 1, 0)))
                #expect(zip(moments, moments.dropFirst()).allSatisfy { first, second in first.moment < second.moment })
                // A window that starts or ends at a tick of the first four hours, in which the clocks change,
                // has the same ticks as the whole day.
                for (index, moment) in moments.enumerated() where times[index] < 14_400 {
                    let ending = TimeTicks.moments(every: Double(step), in: first...moment.moment, calendar: calendar).map(\.moment)
                    #expect(ending == moments[...index].map(\.moment), "\(zone), \(day). of \(month), every \(step) s, to \(times[index])")
                    let starting = TimeTicks.moments(every: Double(step), in: moment.moment...span.upperBound, calendar: calendar).map(\.moment)
                    #expect(starting == moments[index...].map(\.moment), "\(zone), \(day). of \(month), every \(step) s, from \(times[index])")
                }
            }
        }
    }

    @Test("A midnight that the clocks repeat has a tick each time the clock shows it")
    func repeatedMidnight() throws {
        // In Havana, the clocks were set back from 1:00 to 0:00 on 2 November 2025.
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US@rg=dezzzz")
        calendar.timeZone = try #require(TimeZone(identifier: "America/Havana"))
        let noon = try #require(calendar.date(from: DateComponents(year: 2025, month: 11, day: 2, hour: 12)))
        let first = calendar.startOfDay(for: noon)
        let span = first...calendar.dateInterval(of: .day, for: first)!.end.addingTimeInterval(-1)
        guard calendar.timeZone.secondsFromGMT(for: first) - calendar.timeZone.secondsFromGMT(for: span.upperBound) == 3_600 else {
            return
        }
        for step in [900, 1_800, 3_600] {
            let moments = TimeTicks.moments(every: Double(step), in: span, calendar: calendar).map(\.moment)
            let midnights = moments.filter { moment in
                let clock = calendar.dateComponents([.hour, .minute], from: moment)
                return clock.hour == 0 && clock.minute == 0
            }
            #expect(midnights.count == 2, "every \(step) s: \(moments)")
            #expect(moments.first == first)
            #expect(zip(moments, moments.dropFirst()).allSatisfy { first, second in second.timeIntervalSince(first) == Double(step) },
                    "every \(step) s: \(moments)")
        }
        // With a step of two hours, each time has a single tick.
        let moments = TimeTicks.moments(every: 7_200, in: span, calendar: calendar).map(\.moment)
        #expect(zip(moments, moments.dropFirst()).allSatisfy { first, second in second.timeIntervalSince(first) >= 7_200 })
    }

    @Test("After a night on which the clocks change, the day stands at midnight and each hour has labels")
    func afterTheChange() throws {
        // In Santiago, the clocks skip midnight on 6 September, but the next day starts at midnight again.
        let santiago = Self.calendar("en_US@rg=dezzzz", zone: "America/Santiago")
        let seventh = Self.moment(santiago, 9, 7)
        let day = seventh.formatted(Date.FormatStyle(locale: santiago.locale!, calendar: santiago, timeZone: santiago.timeZone)
            .weekday(.abbreviated).day())
        for (before, after) in [(1_800, 1_800), (7_200, 3_600), (43_200, 43_200)] as [(TimeInterval, TimeInterval)] {
            for width in [412, 652, 1_252] as [CGFloat] {
                let frame = frame(width: width, span: seventh.addingTimeInterval(-before)...seventh.addingTimeInterval(after))
                let ticks = TimeTicks.ticks(in: frame, calendar: santiago)
                let name = "Santiago, \(Int(before + after) / 60) min over the 7. of September, \(Int(width)) wide"
                check(ticks, in: frame, calendar: santiago, name)
                let label = try #require(ticks.first { tick in tick.moment == seventh }, "\(name): \(ticks.map(\.text))")
                #expect(label.text == day)
                #expect(ticks.contains { tick in tick.moment > seventh }, "\(name): \(ticks.map(\.text))")
            }
        }
        // In Berlin, the clocks show the time from 2:00 to 3:00 twice on 25 October. Windows that end in or
        // after the second of these hours must have labels at all widths.
        for locale in ["en_US@rg=dezzzz", "en_US"] {
            let berlin = Self.calendar(locale)
            let three = Self.moment(berlin, 10, 25, 3)
            for minutes in stride(from: -60, through: 60, by: 5) {
                let end = three.addingTimeInterval(Double(minutes) * 60)
                for seconds in [3_600, 10_800] as [TimeInterval] {
                    for width in [412, 452, 572, 852, 1_252] as [CGFloat] {
                        for margins in Self.margins + [Self.traffic] {
                            let frame = frame(width: width, margins: margins, span: end.addingTimeInterval(-seconds)...end)
                            let ticks = TimeTicks.ticks(in: frame, calendar: berlin)
                            let name = "\(locale), \(Int(seconds / 3_600)) h to \(end), \(Int(width)) wide"
                            check(ticks, in: frame, calendar: berlin, name)
                            #expect(ticks.count >= 2, "\(name): \(ticks.map(\.text))")
                        }
                    }
                }
            }
        }
    }

    @Test("The labels follow the clock of the calendar")
    func clocks() {
        let end = Date(timeIntervalSince1970: 1_797_780_000)
        for (locale, hasDayPeriod) in [("en_US", true), ("en_US@rg=dezzzz", false)] {
            let calendar = Self.calendar(locale)
            let ticks = TimeTicks.ticks(in: frame(width: 852, span: end.addingTimeInterval(-10_800)...end), calendar: calendar)
            let times = ticks.filter { tick in calendar.startOfDay(for: tick.moment) != tick.moment }
            #expect(!times.isEmpty)
            #expect(times.allSatisfy { tick in (tick.text.contains("AM") || tick.text.contains("PM")) == hasDayPeriod })
        }
        // With the calendar of this Mac, the axis formats the times like the rest of the app.
        let ticks = TimeTicks.ticks(in: frame(width: 852, span: end.addingTimeInterval(-10_800)...end))
        for tick in ticks where Calendar.current.startOfDay(for: tick.moment) != tick.moment {
            #expect(tick.text == Format.time(tick.moment))
        }
    }
}

import Foundation
import Testing
@testable import Deriba

@Suite("The period of the calendar")
struct PeriodTests {
    private let calendar = Calendar.current
    private let now: Date
    private var period: Period

    init() throws {
        now = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 18, minute: 30)))
        period = Period(window: .last(.oneDay), now: now)
    }

    private func day(_ day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day)) ?? .distantPast
    }

    @Test("The calendar begins with the present time window")
    func beginsWithWindow() {
        #expect(period.start == now.addingTimeInterval(-86_400))
        #expect(period.end == now)
        let window = TimeWindow.between(day(3), day(5))
        #expect(Period(window: window, now: now).start == day(3))
        #expect(Period(window: window, now: now).end == day(5))
    }

    @Test("The first click chooses a whole day, and the second one the days up to it", arguments: [(10, 14), (14, 10)])
    mutating func twoClicks(first: Int, second: Int) {
        period.choose(day: day(first), now: now)
        #expect(period.start == day(first))
        #expect(period.end == day(first + 1))
        period.choose(day: day(second), now: now)
        #expect(period.start == day(10))
        #expect(period.end == day(15))
        #expect((9...15).filter { number in period.contains(day: day(number)) } == Array(10...14))
        // The third click begins a new period.
        period.choose(day: day(20), now: now)
        #expect(period.start == day(20))
        #expect(period.end == day(21))
    }

    @Test("A period with today ends now")
    mutating func today() {
        period.choose(day: day(24), now: now)
        #expect(period.start == day(24))
        #expect(period.end == now)
    }

    @Test("A period until midnight ends at 23:59 for a person")
    mutating func midnight() {
        period.choose(day: day(10), now: now)
        #expect(period.shownEnd == day(11).addingTimeInterval(-60))
        period.shownEnd = day(10).addingTimeInterval(3_600)
        #expect(period.end == day(10).addingTimeInterval(3_600))
        period.shownEnd = day(11).addingTimeInterval(-60)
        #expect(period.end == day(11))
    }

    @Test("A period that ends at 00:00 of a day keeps that day while a person types the time")
    mutating func startOfDay() {
        period.shownEnd = day(24)
        #expect(period.shownEnd == day(24))
        #expect(period.end == day(24))
        period.shownEnd = day(24).addingTimeInterval(1_800)
        #expect(period.end == day(24).addingTimeInterval(1_800))
    }

    @Test("The calendar marks a day that does not start at midnight")
    func dayOfTimeChange() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Beirut"))
        let first = try #require(calendar.date(from: DateComponents(year: 2026, month: 4, day: 10)))
        var period = period
        period.choose(day: first, now: now, calendar: calendar)
        #expect(period.contains(day: first.addingTimeInterval(3_600), calendar: calendar))
    }

    @Test("A period needs ten minutes, and its end after its start")
    mutating func shortest() {
        period.start = now.addingTimeInterval(-600)
        #expect(period.isLongEnough)
        period.start = now.addingTimeInterval(-599)
        #expect(!period.isLongEnough)
        period.start = now.addingTimeInterval(60)
        #expect(!period.isLongEnough)
    }
}

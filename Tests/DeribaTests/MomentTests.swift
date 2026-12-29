import Foundation
import Testing
@testable import Deriba

@MainActor
@Suite("A click on a moment")
struct MomentTests {
    private let now = Date(timeIntervalSince1970: 1_797_780_030)
    private let navigation = Navigation()

    @Test("A click shows the 30 minutes around the moment, and the way back leads to the same window")
    func aroundMoment() {
        navigation.show(.last(.sevenDays))
        #expect(navigation.choiceBeforeMoment == nil)
        navigation.showMoment(Date(timeIntervalSince1970: 1_797_700_045), now: now)
        // Both ends are full minutes.
        #expect(navigation.timeWindow == .between(
            Date(timeIntervalSince1970: 1_797_699_120), Date(timeIntervalSince1970: 1_797_700_920)
        ))
        #expect(navigation.choiceBeforeMoment == .window(.last(.sevenDays)))
        // The time window already has the length of a window around a moment, so another click has no effect.
        #expect(!navigation.canShowMoment)
        navigation.showMoment(Date(timeIntervalSince1970: 1_797_700_100), now: now)
        #expect(navigation.choiceBeforeMoment == .window(.last(.sevenDays)))
        navigation.leaveMoment()
        #expect(navigation.timeWindow == .last(.sevenDays))
        #expect(navigation.choiceBeforeMoment == nil)
    }

    @Test("A moment near the present shows the latest 30 minutes")
    func nearPresent() {
        navigation.showMoment(now.addingTimeInterval(-60), now: now)
        #expect(navigation.timeWindow == .between(
            Date(timeIntervalSince1970: 1_797_778_200), Date(timeIntervalSince1970: 1_797_780_000)
        ))
    }

    @Test("The way back leads to the live graphs")
    func live() {
        navigation.showLive()
        navigation.showMoment(now.addingTimeInterval(-1_800), now: now)
        #expect(!navigation.isLive)
        navigation.leaveMoment()
        #expect(navigation.isLive)
    }

    @Test("Another choice in the toolbar ends the way back")
    func anotherChoice() {
        navigation.showMoment(now.addingTimeInterval(-3_600), now: now)
        navigation.show(.last(.oneDay))
        #expect(navigation.choiceBeforeMoment == nil)
    }

    @Test("The time graphs show the moment under the pointer, and an incident keeps its own action")
    func plots() {
        let start = now.addingTimeInterval(-86_400)
        func click(isLive: Bool = false, style: GraphStyle = .solid, activate: ((Int) -> Void)? = nil) -> Navigation {
            let playhead = Playhead()
            playhead.moment = start.addingTimeInterval(7_200)
            let context = GraphContext.atRest(playhead: playhead, isLive: isLive, style: style)
            let plot = TimePlot(
                context: context, span: start...now, stops: [start...now], stopsTitle: "Measurements",
                reading: { _ in nil }, activate: activate, marks: { _, _ in }
            )
            plot.activateStopAtPlayhead()
            return context.navigation
        }
        #expect(click().timeWindow.seconds == 1_800)
        #expect(click(style: .flat).timeWindow.seconds == 1_800)
        #expect(click(isLive: true).choiceBeforeMoment == nil)
        #expect(click(style: .tile).choiceBeforeMoment == nil)
        var activated: Int?
        #expect(click(activate: { index in activated = index }).choiceBeforeMoment == nil)
        #expect(activated == 0)
    }
}

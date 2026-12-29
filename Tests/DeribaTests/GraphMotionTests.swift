import Foundation
import SwiftUI
import Testing
@testable import Deriba

@MainActor
@Suite("The motion and the keyboard of the graphs")
struct GraphMotionTests {
    @Test("A change moves in each frame, goes a twentieth too far and ends at rest")
    func settle() {
        #expect(Clay.settle(0) == 0)
        // The frames of a display with 120 Hz.
        let frames = (0...40).map { frame in Clay.settle(Double(frame) / 120) }
        for (part, next) in zip(frames, frames.dropFirst()) {
            #expect(part != next)
            #expect(abs(next - part) < 0.11)
        }
        #expect(abs((frames.max() ?? 0) - 1.05) < 0.005)
        #expect(Clay.settle(Clay.settleSeconds) == 1)
        #expect(Clay.entranceSeconds <= 0.6)
    }

    @Test("An entrance starts in the order of its parts and ends whole")
    func entrance() {
        let early = GraphClock(sinceEntrance: 0.001, sinceArrival: Clay.arrivalSeconds)
        #expect(early.entrance(ofPart: 0) > 0)
        #expect(early.entrance(ofPart: 1) == 0)
        #expect(!early.hasEntered(part: 1))
        let late = GraphClock(sinceEntrance: Clay.entranceSeconds, sinceArrival: Clay.arrivalSeconds)
        #expect(late.entrance(ofPart: 1) == 1)
    }

    @Test("Reduce Motion draws the clock at rest: each mark is whole, and nothing travels")
    func atRest() {
        let clock = GraphClock.atRest
        for part in [0, 0.3, 1] {
            #expect(clock.entrance(ofPart: part) == 1)
            #expect(clock.hasEntered(part: part))
        }
        #expect(clock.arrival == 1)
        #expect(clock.arrivingSeconds == nil)
        #expect(clock.entranceHasEnded)
    }

    @Test("The figures act while new measurements arrive, and the tags wait for the entrance")
    func acts() {
        let arriving = GraphClock(sinceEntrance: Clay.entranceSeconds, sinceArrival: 0.5)
        #expect(arriving.arrivingSeconds == 0.5)
        let arrived = GraphClock(sinceEntrance: Clay.entranceSeconds, sinceArrival: Clay.arrivalSeconds)
        #expect(arrived.arrivingSeconds == nil)
        let entering = GraphClock(sinceEntrance: Clay.entranceSeconds / 2, sinceArrival: Clay.arrivalSeconds)
        #expect(!entering.entranceHasEnded)
    }

    @Test("The arrow keys move the playhead from stop to stop, and they start at the newest stop")
    func stops() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        func moment(_ seconds: Double) -> Date {
            start.addingTimeInterval(seconds)
        }
        let playhead = Playhead()
        let plot = TimePlot(
            context: .atRest(playhead: playhead),
            span: moment(0)...moment(400),
            // Nothing was measured between the second and the third stop.
            stops: [moment(0)...moment(100), moment(100)...moment(200), moment(300)...moment(400)],
            stopsTitle: "Measurements",
            reading: { _ in nil },
            marks: { _, _ in }
        )
        var stop: Int? {
            playhead.moment.flatMap(plot.stopIndex)
        }
        #expect(plot.stopIndex(at: moment(150)) == 1)
        #expect(plot.stopIndex(at: moment(250)) == nil)

        plot.step(by: -1)
        #expect(stop == 2)
        plot.step(by: -1)
        #expect(stop == 1)
        plot.step(by: -1)
        plot.step(by: -1)
        #expect(stop == 0)
        plot.step(by: 5)
        #expect(stop == 2)

        // From a time without measurements, the arrow keys go to the next stop in their direction.
        playhead.moment = moment(250)
        plot.step(by: 1)
        #expect(stop == 2)
        playhead.moment = moment(250)
        plot.step(by: -1)
        #expect(stop == 1)
    }
}

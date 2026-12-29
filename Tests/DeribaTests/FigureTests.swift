import Foundation
import SwiftUI
import Testing
@testable import Deriba

@MainActor
@Suite("The figures and their acts")
struct FigureTests {
    // MARK: The measures

    @Test(
        "A figure stays inside the measures with which the graphs place it",
        arguments: [Figure.computer, .router, .globe, .tortoise]
    )
    func measures(figure: Figure) throws {
        let inks = Inks(scheme: .light, increasesContrast: false)
        let ink = try #require(try FigureInk.bounds(of: figure, inks: inks))
        // `ink` is the drawn area in points relative to the center of the base of the figure. `edge` is a
        // tolerance for the outline, which the size of the figure does not include.
        let edge = inks.edgeWidth + 0.25
        let reach = figure.size.width / 2 + Stage.lean.width * figure.middleDepth
        let rise = -Stage.lean.height * figure.middleDepth
        #expect(ink.minX >= -reach - edge)
        #expect(ink.maxX <= reach + edge)
        #expect(-ink.minY <= figure.size.height - rise + edge)
        #expect(ink.maxY <= rise + edge)
        // The size must not be much larger than the drawing, because the graphs would reserve space that
        // remains empty.
        #expect(ink.width >= 1.45 * reach)
        #expect(-ink.minY >= 0.85 * figure.size.height - rise)
    }

    // MARK: The acts

    @Test("An act has nine beats, as long as the animation of new measurements, and then the figure rests")
    func beats() {
        #expect(abs(Double(Clay.beatsPerAct) * Clay.secondsPerBeat - Clay.arrivalSeconds) < 0.001)
        #expect(Clay.beat(at: nil) == nil)
        let loop = (0..<24).map { beat in Clay.beat(at: (Double(beat) + 0.5) * Clay.secondsPerBeat).map { beat in Int(beat) } }
        let act = (0..<9).map(Optional.some), rest = [Int?](repeating: nil, count: 3)
        #expect(loop == act + rest + act + rest)
    }

    @Test("A part glides through the values of its beats, without a jump and never beyond them")
    func glide() {
        let beats = [76.0, 142, 200, 249, 289, 320, 342, 356, 360]
        func value(_ beat: Double) -> Double {
            Clay.glide(from: 0, through: beats, to: 360, at: beat)
        }
        #expect(value(0) == 0)
        #expect(value(9) == 360)
        for (index, beat) in beats.enumerated() {
            #expect(abs(value(Double(index) + 0.5) - beat) < 0.001)
        }
        // The globe turns in one direction only, without visible jumps between frames.
        let frames = (0...180).map { frame in value(Double(frame) / 20) }
        for (before, after) in zip(frames, frames.dropFirst()) {
            #expect(after >= before - 0.001)
            #expect(after - before < 12)
        }
        let antenna = (0...180).map { frame in Clay.glide(from: 0, through: [1, -1, 1, 0], to: 0, at: Double(frame) / 45) }
        #expect(antenna.allSatisfy { value in abs(value) <= 1 })
    }

    @Test("A globe turns to its rest while it is set down, and then it stands still")
    func globeIsSetDown() throws {
        func turn(at seconds: Double) -> Double? {
            GraphClock(sinceEntrance: seconds, sinceArrival: Clay.arrivalSeconds).turnOfGlobe(ofPart: 0.5)
        }
        let start = 0.5 * Clay.entranceSpreadSeconds
        #expect(turn(at: start) == nil)
        let places = try [0.01, 0.1, 0.2, 0.3].map { seconds in try #require(Clay.beat(at: turn(at: start + seconds))) }
        #expect(places == places.sorted())
        #expect(try #require(places.first) > 2)
        #expect(turn(at: start + Clay.settleSeconds) == nil)
        #expect(turn(at: Clay.entranceSeconds) == nil)
    }

    @Test("A figure that already acts for new measurements goes on when the pointer reaches it")
    func actGoesOn() throws {
        let now = Date(timeIntervalSinceReferenceDate: 0)
        var acts = Acts<String>()
        acts.start("a", at: now, arrivingSeconds: 0.7)
        #expect(abs(try #require(acts.seconds(of: "a", at: now)) - 0.7) < 0.001)
    }

    @Test("A figure that has acted for the pointer does not join the others in the middle of their act")
    func actEndsDuringArrival() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let end = start.addingTimeInterval(Double(Clay.beatsPerAct) * Clay.secondsPerBeat)
        var acts = Acts<String>()
        acts.start("a", at: start)
        acts.finish("a", at: start.addingTimeInterval(0.1))
        #expect(acts.seconds(of: "a", at: end, arrivingSeconds: 0.5) == nil)
        acts.clear(at: end)
        #expect(acts.isEmpty)
        #expect(acts.seconds(of: "a", at: end, arrivingSeconds: 0.5) == nil)
        #expect(acts.seconds(of: "b", at: end, arrivingSeconds: 0.5) == 0.5)
        // The next arrival of measurements animates all figures again.
        acts.arrivalHasEnded()
        #expect(acts.seconds(of: "a", at: end, arrivingSeconds: 0) == 0)
    }

    @Test("Measurements that arrive during an animation do not start another one")
    func arrivalDuringAnimation() {
        let subject = SlotClocks.Subject(name: "Path", window: .standard)
        let start = Date(timeIntervalSinceReferenceDate: 0)
        var clocks = SlotClocks()
        clocks.start(forDocument: 1, subject: subject, at: start)
        let entered = start.addingTimeInterval(Clay.entranceSeconds + 1)
        clocks.start(forDocument: 2, subject: subject, at: entered)
        let run = clocks.arrival
        #expect(run.end - run.start == Clay.arrivalSeconds)
        let soon = entered.addingTimeInterval(1)
        #expect(clocks.drawn(forDocument: 3, subject: subject, at: soon).arrival == run)
        clocks.start(forDocument: 3, subject: subject, at: soon)
        #expect(clocks.arrival == run)
        let later = entered.addingTimeInterval(Clay.arrivalSeconds)
        #expect(clocks.drawn(forDocument: 4, subject: subject, at: later).arrival.start == run.end)
        clocks.start(forDocument: 4, subject: subject, at: later)
        #expect(clocks.arrival.start == run.end)
    }

    @Test("A figure that floats swings less and less and ends at rest")
    func swing() {
        #expect(Clay.swing(at: nil) == 0)
        #expect(Clay.swing(at: 0) == 0)
        let ways = (0..<Clay.beatsPerAct).map { beat in Clay.swing(at: (Double(beat) + 0.5) * Clay.secondsPerBeat) }
        #expect(abs((ways.first ?? 0) - 1) < 0.001)
        #expect(ways.allSatisfy { way in abs(way) <= 1 })
        #expect(abs(ways.last ?? 1) < 0.001)
        // Each swing is smaller than the previous one to the same side.
        for (way, later) in zip(ways, ways.dropFirst(2)) where abs(way) > 0.001 {
            #expect(abs(later) < abs(way))
        }
    }

    @Test("A figure acts again while the pointer stays, and ends the act that it began when the pointer leaves")
    func actsEnd() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        func moment(_ beats: Double) -> Date {
            start.addingTimeInterval(beats * Clay.secondsPerBeat)
        }
        func beat(of acts: Acts<String>, at beats: Double) -> Int? {
            Clay.beat(at: acts.seconds(of: "a", at: moment(beats))).map { beat in Int(beat) }
        }
        var acts = Acts<String>()
        #expect(acts.isEmpty)
        acts.start("a", at: start)
        #expect(acts.seconds(of: "a", at: start) == 0)
        #expect(acts.seconds(of: "b", at: start) == nil)
        // An animation and its pause last 12 beats, so this is the second repetition.
        #expect(beat(of: acts, at: 13.5) == 1)

        // The pointer leaves during the animation.
        acts.finish("a", at: moment(13.5))
        #expect(beat(of: acts, at: 20.9) == 8)
        #expect(acts.seconds(of: "a", at: moment(21.1)) == nil)
        // If the pointer returns during the animation, the animation does not restart.
        var again = acts
        again.start("a", at: moment(15))
        #expect(beat(of: again, at: 15.5) == 3)
        // Another figure has its own animation at the same time. `clear` removes both after they have ended.
        acts.start("b", at: moment(14))
        acts.finish("b", at: moment(14.5))
        acts.clear(at: moment(21.5))
        #expect(!acts.isEmpty)
        acts.clear(at: moment(30))
        #expect(acts.isEmpty)
    }

    @Test("A figure that rests between two acts is left at once")
    func leftAtRest() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        var acts = Acts<String>()
        acts.start("a", at: start)
        let resting = start.addingTimeInterval(10.5 * Clay.secondsPerBeat)
        acts.finish("a", at: resting)
        #expect(acts.seconds(of: "a", at: resting.addingTimeInterval(0.001)) == nil)
        acts.clear(at: resting)
        #expect(acts.isEmpty)
    }

    // MARK: The world

    @Test("The lands stay on the world, at every turn of the globe")
    func landsOnTheWorld() {
        for turn in stride(from: 0.0, to: 360, by: 4) {
            let lands = World.lands(facing: turn, tilt: World.tilt)
            #expect(!lands.isEmpty)
            lands.forEach { element in
                switch element {
                case .move(let point), .line(let point):
                    #expect(hypot(point.x, point.y) <= 1.0001)
                default:
                    break
                }
            }
        }
    }

    @Test(
        "A globe at rest shows the side of the world on which the Mac is",
        arguments: [
            ("America/New_York", -85.0), ("America/Sao_Paulo", -85), ("Pacific/Honolulu", -85),
            ("Europe/Istanbul", 18), ("Europe/London", 18), ("Africa/Johannesburg", 18),
            ("Asia/Kolkata", 115), ("Asia/Tokyo", 115), ("Pacific/Auckland", 115),
        ]
    )
    func home(zone: String, side: Double) throws {
        #expect(World.side(of: try #require(TimeZone(identifier: zone))) == side)
    }
}

import SwiftUI

/// The timing of the graph animations. The name refers to the marks, which look like solids of clay.
///
/// * `settle` animates a change of a mark. The mark exceeds its final position by 5 percent and then
///   returns to it.
/// * The entrance of a graph animates the marks one after another, in the order of time or along the path
///   of a packet.
/// * An act is a short animation of a figure (`Figure`) and lasts nine beats. It runs when new measurements
///   arrive and repeats while the pointer is over the piece of the figure (`Piece`). An act begins and ends
///   at the rest position.
/// * With Reduce Motion, the marks appear at their final position and the figures do not move.
enum Clay {
    /// The duration of `settle`.
    static let settleSeconds = 1.0 / 3

    /// The marks of an entrance start one after another within this time.
    static let entranceSpreadSeconds = 0.25
    static let entranceSeconds = entranceSpreadSeconds + settleSeconds
    /// The duration of the animation of new measurements. The beads of the Path graph take the longest: they
    /// travel for up to 1.2 seconds and fall for a quarter of a second.
    static let arrivalSeconds = 1.5

    /// The delay before a chip disappears when the pointer has left its piece (`Reach`), and before the chip
    /// of the vertical marker changes sides.
    static let lingerSeconds = settleSeconds

    /// The fade-out of the vertical marker and its chip after the pointer has left the graph (`Playhead`).
    static let fadeSeconds = 0.45
    /// The fade-in when the pointer returns before the fade-out has ended.
    static let returnSeconds = 0.15

    /// The minimum interval between two frames of an act. Each frame redraws the whole graph. The movements
    /// are so small that 120 frames a second would look the same and use twice the energy.
    static let secondsPerActFrame = 1.0 / 60

    static let secondsPerBeat = 1.0 / 6
    /// The length of an act. In seconds, it must equal `arrivalSeconds`, because the figures also act when
    /// new measurements arrive.
    static let beatsPerAct = 9
    /// The pause between two acts while the pointer remains on the piece.
    static let beatsOfRest = 3

    /// The position in an act that began `seconds` ago, in beats. It is nil during the pause between two acts
    /// and for a figure that does not act.
    static func beat(at seconds: Double?) -> Double? {
        guard let seconds else {
            return nil
        }
        let beat = (seconds / secondsPerBeat).truncatingRemainder(dividingBy: Double(beatsPerAct + beatsOfRest))
        return beat < Double(beatsPerAct) ? beat : nil
    }

    /// The displacement of a floating figure in each beat of its act: a damped oscillation.
    private static let swings = [1, -0.7, 0.8, -0.5, 0.5, -0.3, 0.2, 0, 0]

    /// The displacement of a floating figure as a fraction of the largest one. It is 0 at rest.
    static func swing(at seconds: Double?) -> Double {
        beat(at: seconds).map { beat in glide(from: 0, through: swings, to: 0, at: beat) } ?? 0
    }

    /// Interpolates the position of a moving part: `start` at beat 0, each value of `beats` in the middle of
    /// its beat, and `end` after the last beat. The curve is smooth and does not exceed these values.
    static func glide(from start: Double, through beats: [Double], to end: Double, at beat: Double) -> Double {
        let keys = [start] + beats + [end]
        let times = [0] + beats.indices.map { index in Double(index) + 0.5 } + [Double(beats.count)]
        let index = min(max(times.lastIndex { time in time <= beat } ?? 0, 0), keys.count - 2)
        func slope(_ index: Int) -> Double {
            (keys[index + 1] - keys[index]) / (times[index + 1] - times[index])
        }
        /// The slope at a key. It is 0 at both ends and where the direction changes.
        func speed(_ index: Int) -> Double {
            guard index > 0, index < keys.count - 1 else {
                return 0
            }
            let before = slope(index - 1), after = slope(index)
            return before * after > 0 ? 2 * before * after / (before + after) : 0
        }
        let length = times[index + 1] - times[index]
        let part = min(max((beat - times[index]) / length, 0), 1)
        let rest = 1 - part
        return keys[index] * rest * rest * (1 + 2 * part) + keys[index + 1] * part * part * (3 - 2 * part)
            + length * part * rest * (speed(index) * rest - speed(index + 1) * part)
    }

    /// The parameter of the easing curve in `settle`. The value 1.17 makes a mark exceed its final position
    /// by 5 percent.
    private static let overshoot = 1.17

    /// The progress of a change `seconds` after its start: 0 before the start, up to 1.05 during the change,
    /// and 1 at the end.
    static func settle(_ seconds: Double) -> Double {
        guard seconds > 0 else {
            return 0
        }
        guard seconds < settleSeconds else {
            return 1
        }
        let left = seconds / settleSeconds - 1
        return 1 + left * left * ((overshoot + 1) * left + overshoot)
    }
}

/// The curve of `Clay.settle` for `withAnimation` and `animation(_:value:)`.
struct ClayAnimation: CustomAnimation {
    func animate<Value: VectorArithmetic>(
        value: Value,
        time: TimeInterval,
        context: inout AnimationContext<Value>
    ) -> Value? {
        guard time < Clay.settleSeconds else {
            return nil
        }
        return value.scaled(by: Clay.settle(time))
    }
}

extension Animation {
    static let clay = Animation(ClayAnimation())
}

/// The elapsed time of the two animations that every graph has. `GraphSlot` keeps the time, so that a drawing
/// depends only on its document and its context.
struct GraphClock: Equatable, Sendable {
    /// The seconds since the graph appeared or its time window changed.
    var sinceEntrance: Double
    /// The seconds since the newest measurements arrived.
    var sinceArrival: Double

    /// Both animations have ended. Drawings always use this value with Reduce Motion.
    static let atRest = GraphClock(sinceEntrance: Clay.entranceSeconds, sinceArrival: Clay.arrivalSeconds)

    /// The tolerance covers a rounding error in the time of SwiftUI's last animation frame.
    private var hasEnteredAll: Bool {
        sinceEntrance >= Clay.entranceSeconds - 0.001
    }

    private var hasArrived: Bool {
        sinceArrival >= Clay.arrivalSeconds - 0.001
    }

    /// The progress of the entrance of a mark (`Clay.settle`). `part` is the position of the mark in the
    /// order of the entrance, from 0 for the first mark to 1 for the last.
    func entrance(ofPart part: Double) -> Double {
        if hasEnteredAll {
            return 1
        }
        return Clay.settle(sinceEntrance - part * Clay.entranceSpreadSeconds)
    }

    /// The time in its act at which a globe is drawn during its entrance, in seconds. The globe turns while
    /// it appears: the entrance covers the last three quarters of the act, so both end at the same time. It
    /// is nil before and after the entrance of the globe.
    func turnOfGlobe(ofPart part: Double) -> Double? {
        let settled = (sinceEntrance - part * Clay.entranceSpreadSeconds) / Clay.settleSeconds
        guard !hasEnteredAll, settled > 0, settled < 1 else {
            return nil
        }
        return Double(Clay.beatsPerAct) * Clay.secondsPerBeat * (1 + 3 * settled) / 4
    }

    /// All marks are at their final position. Tags appear from then on, because their connecting lines would
    /// otherwise point at moving solids.
    var entranceHasEnded: Bool {
        hasEnteredAll
    }

    /// The entrance of the mark at `part` has begun.
    func hasEntered(part: Double) -> Bool {
        hasEnteredAll || sinceEntrance > part * Clay.entranceSpreadSeconds
    }

    /// The progress of the animation of the newest measurements (`Clay.settle`).
    var arrival: Double {
        hasArrived ? 1 : Clay.settle(sinceArrival)
    }

    /// The seconds since the newest measurements arrived, or nil when their animation has ended. Figures and
    /// traveling beads use it.
    var arrivingSeconds: Double? {
        hasArrived ? nil : sinceArrival
    }
}

/// One run of an animation clock. SwiftUI animates `end`, and the elapsed time is the difference between the
/// animated value and `start`. A new run starts where the previous one ended, so the value needs no reset.
struct ClayRun: Equatable {
    var start: Double
    var end: Double

    /// A run with an elapsed time of 0.
    static let waiting = ClayRun(start: 0, end: 0)

    /// A run that is already complete.
    static func ended(lasting seconds: Double) -> ClayRun {
        ClayRun(start: -seconds, end: 0)
    }

    mutating func restart(lasting seconds: Double) {
        start = end
        end += seconds
    }
}

/// The entrance and arrival clocks of a `GraphSlot`, and the document for which they run.
struct SlotClocks: Equatable {
    struct Subject: Equatable {
        let name: String
        let window: TimeWindow
    }

    private(set) var entrance = ClayRun.waiting
    private(set) var arrival = ClayRun.ended(lasting: Clay.arrivalSeconds)
    private var documentNumber = 0
    private var subject: Subject?
    /// When the animation of the latest run ends.
    private var runEnds = Date.distantPast

    /// Tells whether a document starts the entrance. For a new document of the same subject, the animation of
    /// new measurements runs instead.
    func enters(_ subject: Subject) -> Bool {
        self.subject != subject
    }

    /// The clocks for the current frame. SwiftUI starts an animation one update after a document arrives.
    /// During that update, this function returns the start of the animation. Otherwise, the document would
    /// briefly appear in its final state.
    func drawn(forDocument number: Int, subject: Subject, at now: Date = .now) -> SlotClocks {
        guard number != documentNumber else {
            return self
        }
        var clocks = self
        if enters(subject) {
            clocks.entrance.start = entrance.end
        } else if now >= runEnds {
            clocks.arrival.start = arrival.end
        }
        return clocks
    }

    /// Starts the clock for a new document. The caller must animate this change over `seconds(for:)`.
    ///
    /// Measurements that arrive during an animation do not start another one, because every figure would jump
    /// back to the beginning of its act.
    mutating func start(forDocument number: Int, subject: Subject, at now: Date = .now) {
        if enters(subject) {
            entrance.restart(lasting: Clay.entranceSeconds)
            runEnds = now.addingTimeInterval(Clay.entranceSeconds)
        } else if now >= runEnds {
            arrival.restart(lasting: Clay.arrivalSeconds)
            runEnds = now.addingTimeInterval(Clay.arrivalSeconds)
        }
        documentNumber = number
        self.subject = subject
    }

    func seconds(for subject: Subject) -> Double {
        enters(subject) ? Clay.entranceSeconds : Clay.arrivalSeconds
    }
}

/// Passes the elapsed time of both clocks to its content in every frame.
struct Clockwork<Content: View>: View, Animatable {
    var entranceEnd: Double
    var arrivalEnd: Double
    let entranceStart: Double
    let arrivalStart: Double
    @ViewBuilder let content: (GraphClock) -> Content

    init(_ clocks: SlotClocks, @ViewBuilder content: @escaping (GraphClock) -> Content) {
        entranceEnd = clocks.entrance.end
        arrivalEnd = clocks.arrival.end
        entranceStart = clocks.entrance.start
        arrivalStart = clocks.arrival.start
        self.content = content
    }

    nonisolated var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(entranceEnd, arrivalEnd) }
        set {
            entranceEnd = newValue.first
            arrivalEnd = newValue.second
        }
    }

    var body: some View {
        content(GraphClock(
            sinceEntrance: max(0, entranceEnd - entranceStart),
            sinceArrival: max(0, arrivalEnd - arrivalStart)
        ))
    }
}

/// Passes two animated values to its content. The caller adds `animation(context.clay, value:)`, which does
/// not animate with Reduce Motion.
struct Settling<Content: View>: View, Animatable {
    var first: Double
    var second: Double
    @ViewBuilder let content: (Double, Double) -> Content

    nonisolated var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(first, second) }
        set {
            first = newValue.first
            second = newValue.second
        }
    }

    var body: some View {
        content(first, second)
    }
}

/// Animates a change of `value`, such as a selection, with a slight overshoot. The content receives the new
/// value and the progress of the change (`Clay.settle`). Without `animates`, the change appears immediately.
///
/// The content receives the new value only when the animation starts. Otherwise, the value would briefly
/// appear in its final state (see `SlotClocks.drawn`).
struct Jolt<Value: Equatable, Content: View>: View {
    private let value: Value
    private let animates: Bool
    private let content: (Value, Double) -> Content
    @State private var shown: Value
    @State private var run = ClayRun.ended(lasting: Clay.settleSeconds)

    init(_ value: Value, animates: Bool, @ViewBuilder content: @escaping (Value, Double) -> Content) {
        self.value = value
        self.animates = animates
        self.content = content
        _shown = State(initialValue: value)
    }

    var body: some View {
        JoltClock(end: run.end, start: run.start) { seconds in
            content(shown, seconds >= Clay.settleSeconds - 0.001 ? 1 : Clay.settle(seconds))
        }
        .onChange(of: value) {
            shown = value
            guard animates else {
                return
            }
            withAnimation(.linear(duration: Clay.settleSeconds)) {
                run.restart(lasting: Clay.settleSeconds)
            }
        }
    }
}

private struct JoltClock<Content: View>: View, Animatable {
    var end: Double
    let start: Double
    @ViewBuilder let content: (Double) -> Content

    nonisolated var animatableData: Double {
        get { end }
        set { end = newValue }
    }

    var body: some View {
        content(max(0, end - start))
    }
}

import SwiftUI

/// One element of a graph without a time axis, such as a hop of the route. The pointer, the arrow keys and
/// VoiceOver can reach it.
struct Piece<ID: Hashable> {
    let id: ID
    /// The area of the solid and of its figure.
    let area: CGRect
    /// The content of the chip and of the VoiceOver description.
    let reading: GraphReading
    var isSelected = false
    /// The areas of the tags of the piece. The pointer also reaches the piece there, and chips avoid these
    /// areas.
    var labels: [CGRect] = []
}

/// The piece that the pointer or the keyboard has reached. The graph displays its chip.
///
/// The chip remains for `Clay.lingerSeconds` after the pointer has left the piece, so it does not flicker
/// while the pointer moves to a neighboring piece.
struct Reach<ID: Hashable> {
    /// The piece whose chip is displayed.
    private(set) var piece: ID?
    /// The piece under the pointer now, or nil between two pieces.
    private(set) var asked: ID?

    /// Whether the chip remains although the pointer has left its piece.
    var lingers: Bool { asked == nil && piece != nil }

    mutating func point(at id: ID?) {
        asked = id
        if let id {
            piece = id
        }
    }

    /// Call this when the pointer has not returned to a piece within `Clay.lingerSeconds`.
    mutating func leave() {
        piece = asked
    }

    /// Selects a piece with the keyboard. With nil, the chip disappears immediately.
    mutating func move(to id: ID?) {
        asked = id
        piece = id
    }
}

/// The animations (acts) that figures perform because the pointer or the keyboard has reached their pieces.
///
/// A figure repeats its act as long as its piece is reached. Afterward, the current act continues to its end,
/// so the figure does not jump back to its rest position.
struct Acts<ID: Hashable>: Equatable {
    private var starts: [ID: Date] = [:]
    /// When the current acts of the pieces that are no longer reached will end.
    private var ends: [ID: Date] = [:]
    /// Pieces whose act ended while the figures still move for new measurements. They do not join this
    /// animation in the middle.
    private var rested: Set<ID> = []

    private static var actSeconds: Double { Double(Clay.beatsPerAct) * Clay.secondsPerBeat }
    private static var loopSeconds: Double {
        actSeconds + Double(Clay.beatsOfRest) * Clay.secondsPerBeat
    }

    /// Whether no piece has an act of its own. The animation for new measurements does not count.
    var isEmpty: Bool { starts.isEmpty }
    /// When the last act in `ends` will end.
    var lastEnd: Date? { ends.values.max() }

    /// Starts the act of a piece. If all figures already move because new measurements arrived
    /// `arrivingSeconds` ago, the figure continues this act and does not begin again.
    mutating func start(_ id: ID, at now: Date, arrivingSeconds: Double? = nil) {
        // An act that has not ended continues.
        if ends.removeValue(forKey: id).map({ end in end <= now }) ?? true {
            starts[id] = now.addingTimeInterval(-(arrivingSeconds ?? 0))
        }
    }

    mutating func finish(_ id: ID, at now: Date) {
        guard let start = starts[id] else {
            return
        }
        let elapsed = max(now.timeIntervalSince(start), 0)
        let loops = (elapsed / Self.loopSeconds).rounded(.down)
        ends[id] = max(start.addingTimeInterval(loops * Self.loopSeconds + Self.actSeconds), now)
    }

    /// Removes the acts that have ended.
    mutating func clear(at now: Date) {
        for (id, end) in ends where end <= now {
            ends[id] = nil
            starts[id] = nil
            rested.insert(id)
        }
    }

    /// Call this when the animation for new measurements has ended. The next one includes all figures again.
    mutating func arrivalHasEnded() {
        rested = []
    }

    /// The seconds since the act of a piece began (`Clay.beat`), or nil if its figure does not move. A piece
    /// without an act of its own follows the animation for new measurements, which arrived `arrivingSeconds`
    /// ago.
    func seconds(of id: ID, at now: Date, arrivingSeconds: Double? = nil) -> Double? {
        guard let start = starts[id] else {
            return rested.contains(id) ? nil : arrivingSeconds
        }
        guard ends[id].map({ end in now < end }) ?? true else {
            return nil
        }
        return max(now.timeIntervalSince(start), 0)
    }
}

/// The view that the graphs without a time axis share. It handles the pointer, the arrow keys and VoiceOver,
/// and it displays the chip of the reached piece. The graph supplies the pieces and draws the marks.
struct PiecePlot<ID: Hashable>: View {
    /// The pieces for a size of the drawing. The arrow keys and VoiceOver use their order.
    let pieces: (CGSize) -> [Piece<ID>]
    /// The action for a click on a piece and for the Return key, or nil if the pieces have no action.
    var activate: ((ID) -> Void)?
    /// How far a chip can extend above the drawing (`PieceChipPlacement`).
    var headroom = PieceChipPlacement.titleHeight
    /// The content of the readout of a tile while the pointer is not on a piece.
    var restReading: GraphReading?
    /// Its clock determines when all figures move for new measurements. The figures do not respond to the
    /// pointer before the entrance animation has ended.
    let context: GraphContext
    /// Draws the marks. The third argument is the reached piece. The last argument returns the seconds since
    /// the act of a piece began (`Acts`), or nil if its figure does not move, which is always the case with
    /// Reduce Motion.
    let marks: (inout GraphicsContext, CGSize, ID?, (ID) -> Double?) -> Void

    var body: some View {
        // The pieces and their readings do not depend on the pointer. This view computes them, so that
        // `PieceStage` does not repeat the work for each movement of the pointer.
        GeometryReader { geometry in
            let size = context.style.isTile ? TileReadout.plotSize(in: geometry.size) : geometry.size
            PieceStage(
                pieces: pieces(size), size: size, activate: context.style.isTile ? nil : activate, headroom: headroom, restReading: restReading,
                isTile: context.style.isTile, clock: context.clock, marks: marks
            )
        }
    }
}

/// The part of a `PiecePlot` that changes with the pointer.
private struct PieceStage<ID: Hashable>: View {
    let pieces: [Piece<ID>]
    let size: CGSize
    let activate: ((ID) -> Void)?
    let headroom: CGFloat
    let restReading: GraphReading?
    let isTile: Bool
    let clock: GraphClock
    let marks: (inout GraphicsContext, CGSize, ID?, (ID) -> Double?) -> Void

    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.opensTile) private var opensTile
    @State private var reach = Reach<ID>()
    @State private var acts = Acts<ID>()

    var body: some View {
        if isTile {
            VStack(alignment: .leading, spacing: 0) {
                TileReadout(reading: pieces.first { piece in piece.id == reach.piece }?.reading ?? restReading)
                stage
            }
        } else {
            stage
        }
    }

    private var stage: some View {
        ZStack(alignment: .topLeading) {
            TimelineView(.animation(minimumInterval: Clay.secondsPerActFrame, paused: acts.isEmpty)) { timeline in
                Canvas { graphics, size in
                    marks(&graphics, size, reach.piece) { id in
                        acts.seconds(of: id, at: timeline.date, arrivingSeconds: clock.arrivingSeconds)
                    }
                }
            }
            ForEach(pieces, id: \.id) { piece in
                Color.clear
                    .frame(width: piece.area.width, height: piece.area.height)
                    .accessibilityElement()
                    .accessibilityLabel(piece.reading.title)
                    .accessibilityValue(piece.reading.detail)
                    .accessibilityAddTraits(traits(of: piece))
                    .accessibilityRespondsToUserInteraction(activate != nil || opensTile != nil)
                    .accessibilityAction {
                        opensTile?.action()
                        activate?(piece.id)
                    }
                    .offset(x: piece.area.minX, y: piece.area.minY)
            }
            if !isTile, let piece = pieces.first(where: { piece in piece.id == reach.piece }) {
                chip(of: piece)
            }
        }
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            var under: ID?
            if case .active(let location) = phase {
                under = piece(at: location)
            }
            if under != reach.asked {
                reach.point(at: under)
            }
        }
        // Tiles disable this gesture, because a click on a tile opens the page of its graph (`Dashboard`).
        .gesture(SpatialTapGesture().onEnded { tap in
            if let id = piece(at: tap.location) {
                activate?(id)
            }
        }, including: isTile ? .subviews : .all)
        // As in the standard controls of macOS, the Tab key reaches the graph only if Keyboard Navigation is
        // on, and a click does not move the focus.
        .focusable(interactions: .activate)
        .onMoveCommand { direction in
            switch direction {
            case .left: step(by: -1)
            case .right: step(by: 1)
            default: break
            }
        }
        .onKeyPress(.return) {
            if let opensTile {
                opensTile.action()
                return .handled
            }
            guard let reached = reach.piece, let activate else {
                return .ignored
            }
            activate(reached)
            return .handled
        }
        .onExitCommand {
            reach.move(to: nil)
        }
        .task(id: reach.lingers) {
            guard reach.lingers else {
                return
            }
            try? await Task.sleep(for: .seconds(Clay.lingerSeconds))
            if !Task.isCancelled {
                reach.leave()
            }
        }
        .onChange(of: reach.piece) { left, reached in
            if let left {
                acts.finish(left, at: .now)
            }
            startAct(of: reached)
        }
        .onChange(of: clock.entranceHasEnded) {
            startAct(of: reach.piece)
        }
        .onChange(of: clock.arrivingSeconds == nil) {
            acts.arrivalHasEnded()
        }
        .task(id: acts.lastEnd) {
            guard let end = acts.lastEnd else {
                return
            }
            try? await Task.sleep(for: .seconds(max(end.timeIntervalSinceNow, 0)))
            if !Task.isCancelled {
                acts.clear(at: max(end, .now))
            }
        }
    }

    private func startAct(of id: ID?) {
        if let id, clock.entranceHasEnded, !reducesMotion {
            acts.start(id, at: .now, arrivingSeconds: clock.arrivingSeconds)
        }
    }

    private func traits(of piece: Piece<ID>) -> AccessibilityTraits {
        var traits: AccessibilityTraits = activate == nil ? [] : .isButton
        if piece.isSelected {
            traits.formUnion(.isSelected)
        }
        return traits
    }

    /// The piece at a point. Tags have priority over areas. If several areas contain the point, the one with
    /// the closest center is chosen.
    private func piece(at point: CGPoint) -> ID? {
        if let tagged = pieces.first(where: { piece in piece.labels.contains { label in label.contains(point) } }) {
            return tagged.id
        }
        return pieces
            .filter { piece in piece.area.contains(point) }
            .min { first, second in
                hypot(first.area.midX - point.x, first.area.midY - point.y) < hypot(second.area.midX - point.x, second.area.midY - point.y)
            }?.id
    }

    /// Moves to the next or the previous piece. If no piece is reached, it starts with the first or the last
    /// one.
    private func step(by delta: Int) {
        guard !pieces.isEmpty else {
            return
        }
        let index = pieces.firstIndex { piece in piece.id == reach.piece } ?? (delta > 0 ? -1 : pieces.count)
        reach.move(to: pieces[min(max(index + delta, 0), pieces.count - 1)].id)
    }

    private func chip(of piece: Piece<ID>) -> some View {
        PieceChipPlacement(
            piece: piece.area,
            avoid: pieces.flatMap { other in
                // An area is larger than the solid and the figure in it, so the areas of other pieces have a
                // quarter of the weight. Tags have a margin around them.
                (other.id == piece.id ? [] : [ChipPlacement.Area(rect: other.area, weight: 0.25)])
                    + other.labels.map { label in ChipPlacement.Area(rect: label.insetBy(dx: -6, dy: -3), weight: 1) }
            },
            headroom: headroom
        ) {
            ReadingChip(reading: piece.reading)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

import SwiftUI

/// The round-trip times of each target while this Mac was idle, receiving data and sending data.
struct LoadGraph: Graph {
    static let spec = GraphSpec(
        name: "Under Load",
        height: 220,
        usesTimeWindow: true
    )

    /// The latest load test of this session, shown as the first group.
    var test: LoadTestDocument?
    var isTesting = false
    /// The rate from which a minute counts as busy.
    var busyLimit = BusyLimit.standard

    // A new limit reloads the document but does not start the entrance animation (`subject`).
    var id: String { "\(Self.spec.name) above \(busyLimit.rawValue)" }
    var subject: String { Self.spec.name }
    var title: String { "Connection Under Load" }

    func load(from retro: Retro, window: TimeWindow) async throws -> LoadDocument {
        try await retro.load(window, busyAbove: busyLimit)
    }

    func emptyReason(of document: LoadDocument) -> String? {
        if test != nil || isTesting {
            return nil
        }
        let hasComparison = document.targets.contains { target in
            target.idle.minutes > 0 && (target.receiving.minutes > 0 || target.sending.minutes > 0)
        }
        if hasComparison {
            return nil
        }
        return "Deriba can compare the round-trip times only if this time window contains both idle and busy minutes. Run a load test, which sends and receives data at full speed for about 20 seconds."
    }

    /// The findings are empty if the traffic had no effect, and also if Deriba could not compare any target.
    func caption(of document: LoadDocument) -> String {
        var sentences = test?.findings ?? []
        sentences += document.findings
        if sentences.isEmpty {
            let comparedTargets = document.targets.count { target in
                target.receivingEffect != .unknown || target.sendingEffect != .unknown
            }
            sentences.append(comparedTargets == 0
                ? "Deriba could not compare the round-trip times, because this time window contains too few idle or busy minutes."
                : "The traffic of this Mac did not affect the round-trip times or the packet loss of \(Format.count(comparedTargets, "target", "targets")).")
            let limit = Format.bitsPerSecond(document.busyAboveBitsPerSecond)
            sentences.append("Minutes count as busy if this Mac received or sent at least \(limit).")
        }
        return sentences.joined(separator: " ")
    }
}

// MARK: The drawing

extension LoadGraph {
    func drawing(of document: LoadDocument, context: GraphContext) -> some View {
        LoadDrawing(document: document, test: test, context: context)
    }
}

private extension LoadEffect {
    func sentence(about kind: LoadDrawing.Kind) -> String {
        switch self {
        case .noEffect: "The target responded as quickly and as reliably as in the idle minutes while this Mac \(kind.phrase)."
        case .slower: "The target responded more slowly while this Mac \(kind.phrase)."
        case .moreLoss: "The target lost more pings while this Mac \(kind.phrase)."
        case .slowerAndMoreLoss: "The target responded more slowly and lost more pings while this Mac \(kind.phrase)."
        case .unknown: "Deriba has too few measurements to compare the idle minutes with the times when this Mac \(kind.phrase)."
        }
    }
}

/// The groups of bars for the load test and the targets, drawn in 3D or in 2D.
struct LoadDrawing: View {
    let document: LoadDocument
    let test: LoadTestDocument?
    let context: GraphContext

    /// The three kinds of traffic, from left to right in 2D and from front to back in 3D.
    enum Kind: Int, CaseIterable {
        case idle, receiving, sending

        var title: String {
            switch self {
            case .idle: "Idle"
            case .receiving: "Receiving"
            case .sending: "Sending"
            }
        }

        /// Completes a sentence that begins with "while this Mac".
        var phrase: String {
            switch self {
            case .idle: "was idle"
            case .receiving: "received data"
            case .sending: "sent data"
            }
        }

        /// The label below a bar that is too narrow for the title.
        var sign: String {
            switch self {
            case .idle: "idle"
            case .receiving: "↓"
            case .sending: "↑"
            }
        }
    }

    /// The measurements of one target, or of the load test, during one kind of traffic.
    struct Answers {
        var milliseconds: Double?
        var lossPercent: Double?
        var effect: LoadEffect?
    }

    struct Group: Identifiable {
        let id: String
        let name: String
        /// One element for each `Kind`, in the same order.
        let answers: [Answers]

        var idleMilliseconds: Double? { answers[0].milliseconds }

        /// The latency of a kind as a multiple of the idle latency.
        func ratio(of kind: Kind) -> Double? {
            guard let idle = idleMilliseconds, idle > 0, let value = answers[kind.rawValue].milliseconds else {
                return nil
            }
            return value / idle
        }

        /// The height of the bar of a kind as a multiple of the idle bar, or nil for a kind that was not
        /// measured. If all pings were lost, there is no latency. The bar is then as tall as the idle bar and
        /// entirely coral.
        func barRatio(of kind: Kind) -> Double? {
            ratio(of: kind) ?? ((answers[kind.rawValue].lossPercent ?? 0) > 99.9 ? 1 : nil)
        }

        /// The effect of the traffic according to Deriba: the text of the tag and the figure on the bar. It
        /// is nil for a kind without an effect.
        func effect(of kind: Kind) -> (text: String, figure: Figure)? {
            guard kind != .idle, barRatio(of: kind) != nil else {
                return nil
            }
            let found = answers[kind.rawValue].effect
            var parts: [String] = []
            let isSlower = [.slower, .slowerAndMoreLoss].contains(found)
            if isSlower, let ratio = ratio(of: kind) {
                parts.append(ratio.formatted(.number.precision(.significantDigits(2))) + "×")
            }
            if [.moreLoss, .slowerAndMoreLoss].contains(found) {
                parts.append("\(Format.percent(answers[kind.rawValue].lossPercent)) lost")
            }
            return parts.isEmpty ? nil : (parts.joined(separator: ", "), isSlower ? .tortoise : .bricks)
        }
    }

    var body: some View {
        let groups = context.style.isTile ? groupsOfTile : groups
        // The bars of a new load test rise from the floor. Their height is 0 until the animation starts
        // (`Jolt`).
        Jolt(test?.endedAt, animates: !context.reducesMotion) { shownTest, shown in
            let testGrown = shownTest == test?.endedAt ? shown : 0
            if context.style.isFlat {
                FlatLoadDrawing(load: self, groups: groups, testGrown: testGrown)
            } else {
                SolidLoadDrawing(load: self, groups: groups, testGrown: testGrown)
            }
        }
    }

    /// The identifier of the load test's group. It cannot equal the identifier of a target, because those do
    /// not contain spaces.
    static let testID = "Load test"

    /// The load test, followed by the targets of the document.
    var groups: [Group] {
        var groups: [Group] = []
        if let test, let base = test.baseRoundTripTimeMilliseconds {
            // The test loads the link in both directions at once, so both kinds have the same values.
            let loaded = Answers(milliseconds: test.loadedRoundTripTimeMilliseconds, effect: test.effect)
            groups.append(Group(id: Self.testID, name: "Load test", answers: [Answers(milliseconds: base), loaded, loaded]))
        }
        groups += document.targets.map { target in
            func answers(_ group: LoadGroup, effect: LoadEffect?) -> Answers {
                Answers(
                    milliseconds: group.medianMilliseconds,
                    lossPercent: group.lossPercent,
                    effect: effect
                )
            }
            return Group(id: target.targetIdentifier, name: target.name.name, answers: [
                answers(target.idle, effect: nil),
                answers(target.receiving, effect: target.receivingEffect),
                answers(target.sending, effect: target.sendingEffect),
            ])
        }
        return groups
    }

    /// The groups for a tile, which has limited space. The load test and the groups with an effect have
    /// priority. The order does not change.
    private var groupsOfTile: [Group] {
        let groups = groups
        let affected = groups.filter { group in
            group.id == Self.testID || Kind.allCases.contains { kind in group.effect(of: kind) != nil }
        }
        let identifiers = (affected + groups).map(\.id)
        var shown: Set<String> = []
        for identifier in identifiers where shown.count < Self.largestTileGroupCount {
            shown.insert(identifier)
        }
        return groups.filter { group in shown.contains(group.id) }
    }

    private static let largestTileGroupCount = 8

    /// The notches of the ruler. The numbers are multiples of the idle latency. The largest whole multiple
    /// has priority, and the smaller ones appear only where they have room.
    static func notches(upTo largest: Double, unit: CGFloat, floorY: CGFloat) -> [(y: CGFloat, text: String)] {
        func y(_ multiple: Int) -> CGFloat {
            floorY - CGFloat(multiple) * unit
        }
        var notches = [(y: y(1), text: "idle")]
        let top = Int(largest)
        for multiple in [top, 4, 2, 0] where multiple <= top && notches.allSatisfy({ notch in abs(notch.y - y(multiple)) >= 14 }) {
            notches.append((y(multiple), multiple == 0 ? "0" : "\(multiple)×"))
        }
        return notches
    }

    /// The color of a kind. The idle bars are the reference for the others and therefore paler. In 2D, they
    /// have the full color, because a flat area in a pale tone would look washed out.
    func ink(of kind: Kind) -> Ink {
        switch kind {
        case .idle: context.style.isFlat ? context.inks.lagoon : context.inks.lagoon.quiet
        case .receiving: context.inks.pine
        case .sending: context.inks.sapphire
        }
    }

    func reading(of group: Group) -> GraphReading {
        var reading = GraphReading(title: group.name)
        for kind in Kind.allCases {
            let answers = group.answers[kind.rawValue]
            reading.add(kind.title, Format.milliseconds(answers.milliseconds), swatch: ink(of: kind).body)
        }
        for kind in Kind.allCases {
            let answers = group.answers[kind.rawValue]
            if let loss = answers.lossPercent, loss >= PingStatistics.smallestLossPercent {
                reading.add("Lost while \(kind.title.lowercased())", Format.percent(loss), swatch: context.inks.coral.body)
            }
        }
        if group.id == Self.testID {
            reading.notes.append("The load test receives and sends data at the same time.")
            return reading
        }
        for kind in [Kind.receiving, .sending] {
            if let effect = group.answers[kind.rawValue].effect {
                reading.notes.append(effect.sentence(about: kind))
            }
        }
        return reading
    }
}

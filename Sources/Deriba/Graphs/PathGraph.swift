import SwiftUI

/// The current state of the connection: this Mac, the Wi-Fi, the router and the targets, in the order in
/// which a packet passes them.
///
/// The monitor reads the diagnosis about once per minute. This graph receives it from the monitor and does
/// not run a command.
struct PathGraph: Graph {
    static let spec = GraphSpec(
        name: "Path",
        height: 240,
        flatHeight: 176,
        usesTimeWindow: false
    )

    let diagnosis: DiagnoseDocument

    /// Each diagnosis is a new document.
    var id: String { "Path \(diagnosis.windowEnd.timeIntervalSince1970)" }
    /// Constant, so that a new diagnosis counts as new measurements of the same graph and does not repeat the
    /// entrance animation.
    var subject: String { "Path" }
    var title: String { "From This Mac to the Internet" }
    /// This graph does not follow the time window of the toolbar, unlike the other graphs of the page.
    var detail: String? { "Now" }

    func load(from retro: Retro, window: TimeWindow) async throws -> DiagnoseDocument {
        diagnosis
    }

    func emptyReason(of document: DiagnoseDocument) -> String? {
        document.targets.isEmpty ? "The configuration file does not contain any targets that the recorder could measure." : nil
    }

    /// The states of the targets by layer, in the order of a packet. Targets with the same state share a
    /// sentence without their values, which the Targets page lists.
    func caption(of document: DiagnoseDocument) -> String {
        var sentences: [String] = []
        if document.link.usesWifi, let signal = document.link.signalDbm, let strength = document.link.signalStrength {
            sentences.append("The Wi-Fi signal is \(strength.title.lowercased()) (\(Format.decibelMilliwatts(signal))).")
        }
        for layer in [Layer.thisComputer, .router, .localNetwork, .internet] {
            let targets = document.targets.filter { target in target.layer == layer }
            if targets.isEmpty {
                continue
            }
            sentences += Self.sentences(about: targets, in: layer)
        }
        return sentences.joined(separator: " ")
    }

    /// One sentence per state, in the order in which the states first occur. The first sentence names the
    /// layer.
    private static func sentences(about targets: [DiagnosedTarget], in layer: Layer) -> [String] {
        var states: [TargetState] = []
        for target in targets where !states.contains(target.state) {
            states.append(target.state)
        }
        return states.enumerated().map { index, state in
            let sameTargets = targets.filter { target in target.state == state }
            let names = Format.list(sameTargets.map(\.name.name))
            let subject = switch layer {
            case .router: targets.count == 1 ? "The router" : "The \(sameTargets.count == 1 ? "router" : "routers") \(names)"
            case .thisComputer: (index == 0 ? "On this Mac, " : "") + names
            case .localNetwork: (index == 0 ? "In the local network, " : "") + names
            case .internet: (index == 0 ? "On the internet, " : "") + names
            }
            return "\(subject) \(sameTargets.count == 1 ? sameTargets[0].phrase : state.pluralPhrase)."
        }
    }
}

// MARK: The drawing

extension PathGraph {
    func drawing(of document: DiagnoseDocument, context: GraphContext) -> some View {
        PathDrawing(document: document, context: context)
    }
}

/// Selects the 3D or the 2D drawing, and contains the places on the route of a packet that both display.
struct PathDrawing: View {
    let document: DiagnoseDocument
    let context: GraphContext

    /// A place on the route of a packet: this Mac, the Wi-Fi or a target.
    struct Token: Identifiable {
        let id: String
        let name: String
        /// The page that a click opens.
        let place: Place
        let figure: Figure
        /// The figure of the state, or nil if the state is OK.
        var emblem: Figure?
        let ink: Ink
        /// The state with its value, such as "Slow, 84.3 ms".
        let state: String
        var isOK = true
        var isDown = false
        /// Whether the token is a target of Deriba. A bead travels to it after each diagnosis.
        var isTarget = false
        /// The round-trip time, which determines how long the bead travels.
        var milliseconds: Double?
        /// The position on the route. Column 0 contains this Mac.
        var column = 0
        /// The position in the column. Row 0 is at the top in 2D and at the front in 3D.
        var row = 0
        let reading: GraphReading
    }

    var body: some View {
        if context.style.isFlat {
            FlatPathDrawing(path: self)
        } else {
            SolidPathDrawing(path: self)
        }
    }

    // MARK: The tokens

    /// The tokens in the order of a packet. The router and the devices of the local network share a column,
    /// as they share a page.
    var tokens: [Token] {
        let inks = context.inks
        var tokens: [Token] = []
        var column = 0
        func add(_ layers: [Layer], startsColumn: Bool) {
            let targets = layers.flatMap { layer in document.targets.filter { target in target.layer == layer } }
            guard !targets.isEmpty else {
                return
            }
            if startsColumn {
                column += 1
            }
            let firstRow = tokens.filter { token in token.column == column }.count
            for (index, target) in targets.enumerated() {
                var token = token(of: target)
                token.column = column
                token.row = firstRow + index
                tokens.append(token)
            }
        }

        let link = document.link
        var mac = GraphReading(title: "This Mac")
        mac.add("Network interface", link.interfaceName ?? Format.unknown)
        mac.add("Receives", Format.bitsPerSecond(link.receivedBitsPerSecond))
        mac.add("Sends", Format.bitsPerSecond(link.sentBitsPerSecond))
        let isProblem = document.location.place == .thisMac
        let state: String? = switch document.location {
        case .load: "Heavy Traffic"
        case .notConnected: "Not Connected"
        default: link.interfaceName
        }
        if document.location == .notConnected {
            mac.notes.append(document.summary)
        }
        tokens.append(Token(
            id: "This Mac", name: "This Mac", place: .thisMac,
            figure: .computer,
            emblem: isProblem ? .warning : nil,
            ink: isProblem ? inks.ink(of: document.location) : inks.lagoon,
            state: state ?? Format.unknown,
            isOK: !isProblem,
            reading: mac
        ))
        add([.thisComputer], startsColumn: false)

        if link.usesWifi {
            column += 1
            let strength = link.signalStrength
            let isProblem = document.location.place == .wifi || strength == .weak
            var wifi = GraphReading(title: "Wi-Fi")
            wifi.add("Signal", Format.decibelMilliwatts(link.signalDbm))
            wifi.add("Noise", Format.decibelMilliwatts(link.noiseDbm))
            var state = "Not Measured"
            if let strength, let signal = link.signalDbm {
                state = "\(strength.title), \(Format.decibelMilliwatts(signal))"
            }
            let arcs = switch strength {
            case .strong: 3
            case .moderate: 2
            case .weak: 1
            case nil: 0
            }
            tokens.append(Token(
                id: "Wi-Fi", name: "Wi-Fi", place: .wifi,
                figure: .mast(arcs: arcs),
                emblem: isProblem ? .warning : strength == nil ? .question : nil,
                ink: isProblem ? inks.brass : strength == nil ? inks.slate : inks.lagoon,
                state: state,
                isOK: !isProblem,
                column: column,
                reading: wifi
            ))
        }
        add([.router, .localNetwork], startsColumn: true)
        add([.internet], startsColumn: true)
        return tokens
    }

    private func token(of target: DiagnosedTarget) -> Token {
        var reading = GraphReading(title: target.name.name)
        reading.add("State", target.state.title, swatch: context.inks.ink(of: target.state).body)
        reading.add("Median", Format.milliseconds(target.medianMilliseconds))
        if let usual = target.usualMedianMilliseconds {
            reading.add("Usually", Format.milliseconds(usual))
        }
        reading.add("Packet loss", Format.percent(target.lossPercent))
        if !target.problem.isEmpty {
            reading.notes.append(target.problem)
        }
        var state = target.state.title
        switch target.state {
        case .ok, .slow:
            if let median = target.medianMilliseconds {
                state += ", \(Format.milliseconds(median))"
            }
        case .lossy:
            state += ", \(Format.percent(target.lossPercent))"
        case .down, .unknown:
            break
        }
        let figure: Figure = switch target.layer {
        case .router: .router
        case .internet: .globe
        default: .device
        }
        let emblem: Figure? = switch target.state {
        case .ok: nil
        case .slow: .tortoise
        case .lossy: .bricks
        case .down: .cross
        case .unknown: .question
        }
        return Token(
            id: target.targetIdentifier,
            name: target.name.name,
            place: target.layer.place,
            figure: figure,
            emblem: emblem,
            ink: context.inks.ink(of: target.state),
            state: state,
            isOK: target.state == .ok,
            isDown: target.state == .down,
            isTarget: true,
            milliseconds: target.medianMilliseconds,
            reading: reading
        )
    }

    /// Whether the line that all places of a column share is interrupted. This is the case for the route of
    /// the provider if all internet targets are down, and for the first line of a Mac without a network.
    func sharedLineIsBroken(before column: Int, among tokens: [Token]) -> Bool {
        switch document.location.place {
        case .thisMac where document.location == .notConnected: column == 1
        case .route:
            column == tokens.map(\.column).max()
                && tokens.allSatisfy { token in token.column != column || token.isDown }
        default: false
        }
    }
}

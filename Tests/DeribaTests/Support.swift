import AppKit
import SwiftUI
import Testing
@testable import Deriba

/// The deriba_cli repository beside this package. Some tests read its documentation or run its deriba
/// program. Without this repository, they are skipped and `NeighborTests` fails.
enum Neighbor {
    static let repository = URL(filePath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appending(path: "deriba_cli")

    static let retroProgram = repository.appending(path: "bin/deriba")
    static let documentationOfJSON = repository.appending(path: "wiki/json.md")
    static let documentationOfStatus = repository.appending(path: "wiki/api.md")

    static var hasRetro: Bool {
        FileManager.default.isExecutableFile(atPath: retroProgram.path)
    }

    static var hasDocumentation: Bool {
        FileManager.default.isReadableFile(atPath: documentationOfJSON.path)
    }

    /// The deriba program of the source tree with the files of the command-line installation on this Mac.
    /// Tests may use it only for commands that do not write.
    static var retro: Retro {
        Retro(runner: runner(environment: ProcessInfo.processInfo.environment))
    }

    /// Runs a test with a deriba program that stores its files in a temporary folder. Tests use it for
    /// commands that write.
    static func withSeparateRetro(_ test: (Retro, URL) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "deriba-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try await test(Retro(runner: runner(in: folder)), folder)
    }

    /// Runs the deriba program with all of its files in `folder`.
    static func runner(in folder: URL) -> ProcessRetroRunner {
        var environment = ProcessInfo.processInfo.environment
        environment["XDG_CONFIG_HOME"] = folder.appending(path: "config").path
        environment["XDG_DATA_HOME"] = folder.appending(path: "data").path
        environment["XDG_STATE_HOME"] = folder.appending(path: "state").path
        return runner(environment: environment)
    }

    private static func runner(environment: [String: String]) -> ProcessRetroRunner {
        ProcessRetroRunner(installation: RetroInstallation(
            kind: .development,
            retroProgram: retroProgram,
            environment: environment
        ))
    }
}

/// Fails if the deriba program is missing, because several suites are then skipped. Set
/// DERIBA_WITHOUT_PROGRAM to run the other tests without it.
@Suite("The repository beside this package")
struct NeighborTests {
    @Test(
        "deriba and its documentation exist",
        .enabled(if: ProcessInfo.processInfo.environment["DERIBA_WITHOUT_PROGRAM"] == nil)
    )
    func exists() {
        #expect(Neighbor.hasRetro, "Run `make build` in \(Neighbor.repository.path).")
        #expect(Neighbor.hasDocumentation, "There is no wiki/json.md in \(Neighbor.repository.path).")
    }
}

extension Trait where Self == TimeLimitTrait {
    /// Ends a test that hangs. The limit is long, because the time also passes while the pictures of other
    /// tests occupy the main thread.
    static var stopsHang: Self { .timeLimit(.minutes(10)) }
}

extension RetroCommand {
    /// A placeholder for the command in the errors of a test.
    static let ofTest = RetroCommand(["test"])
}

extension Data {
    /// Applies a change to this JSON document.
    func changingDocument(_ change: (inout [String: Any]) throws -> Void) throws -> Data {
        var document = try #require(JSONSerialization.jsonObject(with: self) as? [String: Any])
        try change(&document)
        return try JSONSerialization.data(withJSONObject: document)
    }
}

extension DiagnoseDocument {
    /// The diagnosis of the demonstration after this Mac has lost its network connection. As in the documents
    /// of Deriba, `link` still contains the interface and the signal of the latest connection.
    static func withoutNetwork(now: Date = .now) async throws -> DiagnoseDocument {
        let output = try await DemoRetroRunner(now: { now }).output(of: .diagnose).changingDocument { document in
            document["location"] = "not_connected"
            document["severity"] = "down"
            document["summary"] = "This computer is not connected to a network."
            document["link"] = try #require(document["link"] as? [String: Any]).adding(["is_connected": false])
            let targets = try #require(document["targets"] as? [[String: Any]])
            document["targets"] = targets.map { target in
                target.adding(["state": "down", "loss_percent": 100, "reason": "no_route", "median_milliseconds": NSNull()])
            }
        }
        return try RetroJSON.decode(DiagnoseDocument.self, from: output, of: .diagnose)
    }
}

extension DiagnoseDocument {
    /// An outage of the provider in a network with many devices.
    static func outageBehindManyDevices(now: Date = .now) async throws -> DiagnoseDocument {
        let output = try await DemoRetroRunner(now: { now }).output(of: .diagnose).changingDocument { document in
            document["location"] = "provider"
            document["severity"] = "down"
            let targets = try #require(document["targets"] as? [[String: Any]])
            let first = try #require(targets.first { target in target["layer"] as? String == "internet" })
            document["targets"] = targets.map { target in
                target["layer"] as? String == "internet"
                    ? target.adding(["state": "down", "loss_percent": 100, "median_milliseconds": NSNull()]) : target
            } + (1...9).map { number in
                first.adding(["target_identifier": "Home.Device\(number)", "layer": "local_network"])
            }
        }
        return try RetroJSON.decode(DiagnoseDocument.self, from: output, of: .diagnose)
    }
}

extension LoadDocument {
    /// Eight targets with long names. The first one loses all pings while this Mac sends a lot of data.
    static func withLostPings(now: Date = .now) async throws -> LoadDocument {
        let command = RetroCommand.load(.standard, busyAbove: .standard)
        let output = try await DemoRetroRunner(now: { now }).output(of: command).changingDocument { document in
            let first = try #require((document["targets"] as? [[String: Any]])?.first)
            let sending = try #require(first["sending"] as? [String: Any])
            document["targets"] = (1...8).map { number in
                let target = first.adding(["target_identifier": "Internet.CompanyWebsite\(number)"])
                return number > 1 ? target : target.adding([
                    "sending": sending.adding(["median_milliseconds": NSNull(), "loss_percent": 100]), "sending_effect": "more_loss",
                ])
            }
        }
        return try RetroJSON.decode(LoadDocument.self, from: output, of: command)
    }
}

extension OutagesDocument {
    /// The outages of the demonstration and an additional period of 50 minutes in which this Mac was not
    /// connected to a network.
    static func withTimeWithoutNetwork(now: Date = .now) async throws -> OutagesDocument {
        let output = try await DemoRetroRunner(now: { now }).output(of: .outages(.standard)).changingDocument { document in
            var incidents = try #require(document["incidents"] as? [[String: Any]])
            let start = Int(now.timeIntervalSince1970) - 6 * 3_600
            incidents.append(try #require(incidents.first).adding([
                "start_unix_seconds": start, "end_unix_seconds": start + 3_000, "duration_seconds": 3_000,
                "kind": "not_connected", "down_seconds": 0, "outages": [Any](), "reason": "no_route",
                "location": "not_connected", "summary": "This computer is not connected to a network.",
            ]))
            document["incidents"] = incidents
        }
        return try RetroJSON.decode(OutagesDocument.self, from: output, of: .outages(.standard))
    }
}

/// Runs the demonstration, but a test can replace the output of some commands.
struct RunnerWithAnswers: RetroRunning {
    private let demonstration = DemoRetroRunner()
    /// The lines of the commands that run continuously, such as `deriba live`. If it is nil, the
    /// demonstration provides the lines.
    var followedLines: [Data]?
    /// The output of a command, or nil for the output of the demonstration. If the closure throws an error,
    /// the command fails.
    let answer: @Sendable (RetroCommand) throws -> Data?

    func output(of command: RetroCommand) async throws -> Data {
        if let output = try answer(command) {
            return output
        }
        return try await demonstration.output(of: command)
    }

    func lines(of command: RetroCommand) -> AsyncThrowingStream<Data, any Error> {
        followedLines.map { lines in RunnerWithLines(lines: lines).lines(of: command) } ?? demonstration.lines(of: command)
    }
}

/// Prints the lines immediately and then fails with `failure`. Without `failure`, it runs until the reader
/// stops it.
struct RunnerWithLines: RetroRunning {
    let lines: [Data]
    var failure: RetroFailure?

    func output(of command: RetroCommand) async throws -> Data {
        Data()
    }

    func lines(of command: RetroCommand) -> AsyncThrowingStream<Data, any Error> {
        AsyncThrowingStream { continuation in
            for line in lines {
                continuation.yield(line)
            }
            if let failure {
                continuation.finish(throwing: failure)
            }
        }
    }
}

extension LiveRows {
    /// A measurement of the demonstration after this number of updates. There is one update per second.
    init(of live: DemoLive, updates: Int) throws {
        guard case .start(let start) = try Self.line(live.startLine) else {
            throw RetroFailure(sentence: "The first line is not the start.")
        }
        self.init(start)
        try add(0..<updates, of: live)
    }

    mutating func add(_ updates: Range<Int>, of live: DemoLive) throws {
        for line in updates.flatMap(live.lines(ofUpdate:)) {
            switch try Self.line(line) {
            case .start, .other: break
            case .update(let update): add(update)
            case .event(let event): add(event)
            }
        }
    }

    private static func line(_ line: [String: Any]) throws -> LiveLine {
        try RetroJSON.decode(LiveLine.self, from: JSONSerialization.data(withJSONObject: line), of: .ofTest)
    }
}

/// Runs a test with an app that uses a script in place of Deriba. The files of the script are in a temporary
/// folder, which the test receives. With a store, the app is the App Store app.
@MainActor
func withApp(script: String, store: (any Store)? = nil, _ test: @MainActor (AppModel, URL) async throws -> Void) async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "deriba-\(UUID().uuidString.prefix(8))")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let program = folder.appending(path: "deriba")
    try Data("#!/bin/sh\n\(script)\n".utf8).write(to: program)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
    try await test(AppModel(
        arguments: [],
        installation: RetroInstallation(kind: store == nil ? .development : .bundled(agentPropertyListName: "test.plist"), retroProgram: program, environment: [
            "XDG_CONFIG_HOME": folder.path, "XDG_DATA_HOME": folder.path, "XDG_STATE_HOME": folder.path,
        ]),
        defaults: MemoryDefaults(),
        store: store
    ), folder)
}

// MARK: Drawings without a window

extension GraphContext {
    /// The context of a drawing after the end of all animations, while the recorder is running.
    ///
    /// It reduces the transparency, because `ImageRenderer` does not draw the glass of the blade (the
    /// vertical marker of a 3D graph).
    static func atRest(
        scheme: ColorScheme = .light, increasesContrast: Bool = false, playhead: Playhead = Playhead(),
        reducesMotion: Bool = false, isLive: Bool = false, style: GraphStyle = .solid
    ) -> GraphContext {
        GraphContext(
            isRecording: true,
            playhead: playhead,
            navigation: Navigation(),
            inks: Inks(scheme: scheme, increasesContrast: increasesContrast),
            clock: .atRest,
            reducesMotion: reducesMotion,
            reducesTransparency: true,
            isLive: isLive,
            style: style
        )
    }
}

extension SmokeDrawing {
    /// The live graph of the first host, or of one of its routers, as `LiveSmokeGraph` draws it after the
    /// entrance animation.
    init(
        _ rows: LiveRows, router: Int? = nil, lasting length: LiveRows.AxisLength,
        scheme: ColorScheme = .light, increasesContrast: Bool = false, reducesMotion: Bool = false
    ) {
        let host = rows.hosts[0]
        let series = rows.document(
            of: router.map { index in host.routers[index].series } ?? host.series, lasting: length, reducesMotion: reducesMotion
        )
        let columns = SmokeColumn.columns(of: series)
        self.init(
            series: series, chartTitle: "", caption: "",
            context: .atRest(scheme: scheme, increasesContrast: increasesContrast, reducesMotion: reducesMotion, isLive: true),
            liveCeiling: SmokeColumn.liveCeiling(of: columns, after: nil),
            livePingCount: SmokeColumn.livePingCount(of: columns, after: nil)
        )
    }
}

extension View {
    @MainActor
    func image(scale: CGFloat, isOpaque: Bool = false) throws -> CGImage {
        let renderer = ImageRenderer(content: self)
        renderer.scale = scale
        renderer.isOpaque = isOpaque
        return try #require(renderer.cgImage)
    }
}

/// The labels and the values that VoiceOver finds in a view. The environment of the view must contain
/// `accessibilityEnabled`. For a page that scrolls, the list contains only the texts that the user can
/// select.
@MainActor
func words(in view: NSView) -> [String] {
    accessibilityElements(in: view).flatMap { element in
        [answer(to: "accessibilityLabel", of: element), answer(to: "accessibilityValue", of: element)].compactMap(\.self)
    }
}

/// The elements that VoiceOver finds in a view. The rows of a table do not provide their elements, so this
/// function uses the cells.
@MainActor
func accessibilityElements(in element: NSObject) -> [NSObject] {
    if let table = element as? NSTableView {
        return (0..<table.numberOfRows).flatMap { row in
            (0..<table.numberOfColumns).compactMap { column in table.view(atColumn: column, row: row, makeIfNecessary: true) }
        }.flatMap(accessibilityElements)
    }
    let children: [NSObject]? = answer(to: "accessibilityChildrenInNavigationOrder", of: element)
    return [element] + (children ?? []).flatMap(accessibilityElements)
}

/// Reads an accessibility attribute of an element. This function calls the method by its name, because the
/// elements of SwiftUI do not conform to the accessibility protocols of AppKit.
@MainActor
func answer<Answer>(to question: String, of element: NSObject) -> Answer? {
    let selector = NSSelectorFromString(question)
    return element.responds(to: selector) ? element.perform(selector)?.takeUnretainedValue() as? Answer : nil
}

/// The pixels of an image in the sRGB color space, row by row from the top. Each pixel has four bytes: red,
/// green, blue and alpha.
struct Pixels {
    let width: Int
    let height: Int
    let bytes: [UInt8]

    init(of image: CGImage) throws {
        let (width, height) = (image.width, image.height)
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        try bytes.withUnsafeMutableBytes { memory in
            let context = try #require(CGContext(
                data: memory.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        self.width = width
        self.height = height
        self.bytes = bytes
    }

    /// Whether this picture is the same as `other` after `other` has moved to the left by `shift` pixels.
    /// `columns` and `rows` limit the comparison.
    ///
    /// The channels may differ by up to 4 of 255 because of rounding errors. The pictures use the color
    /// profile of the display, which can change during the day.
    func isEqual(to other: Pixels, movedLeftBy shift: Int = 0, in columns: Range<Int>? = nil, rows: Range<Int>? = nil) -> Bool {
        let columns = columns ?? 0..<width
        return (rows ?? 0..<height).allSatisfy { row in
            let start = (row * width + columns.lowerBound) * 4
            let part = bytes[start..<start + columns.count * 4]
            let otherPart = other.bytes[start + shift * 4..<start + (shift + columns.count) * 4]
            return part == otherPart || zip(part, otherPart).allSatisfy { first, second in abs(Int(first) - Int(second)) <= 4 }
        }
    }

    /// Whether the drawing covers a pixel. Pixels with a low opacity do not count, because they belong to the
    /// soft edge of a shape.
    func hasInk(x: Int, y: Int) -> Bool {
        bytes[(y * width + x) * 4 + 3] > 40
    }

    func isOpaque(x: Int, y: Int) -> Bool {
        bytes[(y * width + x) * 4 + 3] == 255
    }

    /// Whether an opaque pixel has this color, apart from rounding errors.
    func hasColor(_ color: Color.Resolved, x: Int, y: Int) -> Bool {
        let start = (y * width + x) * 4
        return isOpaque(x: x, y: y) && zip([color.red, color.green, color.blue], bytes[start...]).allSatisfy { asked, drawn in
            abs(asked * 255 - Float(drawn)) <= 3
        }
    }
}

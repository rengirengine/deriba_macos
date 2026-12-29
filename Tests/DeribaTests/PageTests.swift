import AppKit
import SwiftUI
import Synchronization
import Testing
@testable import Deriba

/// Tests the texts that the pages and the settings show, for example if there are no measurements.
@Suite("The words of the pages and of the settings")
@MainActor
struct PageTests {
    private func pixels(of view: some View) throws -> [UInt8] {
        try Pixels(of: view.frame(width: 600, height: 320).image(scale: 1)).bytes
    }

    @Test("A page without targets says why Deriba does not know them", arguments: [Place.localNetwork, .route, .internet])
    func unknownTargets(place: Place) async throws {
        // Without an installation of Deriba, every diagnosis fails.
        let app = AppModel(arguments: [], installation: nil, defaults: MemoryDefaults())
        await app.monitor.read()
        let problem = try #require(app.monitor.diagnosisProblem)
        let page = try pixels(of: PlaceView(place: place).environment(app))
        #expect(try page == pixels(of: Notice(symbolName: "exclamationmark.triangle", text: problem)))
    }

    /// Draws a form of the settings with AppKit in memory, because `ImageRenderer` leaves a form empty.
    private func pixels(ofForm form: some View) throws -> [UInt8] {
        let view = NSHostingView(rootView: form)
        view.frame = CGRect(x: 0, y: 0, width: 540, height: 440)
        return try pixels(drawnBy: view)
    }

    private func pixels(drawnBy view: NSView) throws -> [UInt8] {
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return try Pixels(of: #require(bitmap.cgImage)).bytes
    }

    @Test("The settings of the targets and of the notifications say only that the app does not find deriba")
    func settingsWithoutRetro() throws {
        let problem = try pixels(ofForm: Form {
            ProblemLabel(RetroInstallation.sentenceAboutMissingProgram())
        }.formStyle(.grouped))
        let app = AppModel(arguments: [], installation: nil, defaults: MemoryDefaults())
        #expect(try pixels(ofForm: TargetSettings().environment(app)) == problem)
        #expect(try pixels(ofForm: NotificationSettings().environment(app)) == problem)

        // If the app finds Deriba, it shows the configuration of the command-line program.
        let installation = RetroInstallation(kind: .development, retroProgram: URL(filePath: "/nowhere/deriba"), environment: [:])
        let appWithRetro = AppModel(arguments: [], installation: installation, defaults: MemoryDefaults())
        #expect(try pixels(ofForm: TargetSettings().environment(appWithRetro)) != problem)
        #expect(try pixels(ofForm: NotificationSettings().environment(appWithRetro)) != problem)
    }

    // MARK: Views in a window that never appears on the screen

    func window(of part: some View, app: AppModel) -> NSWindow {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 760, height: 740), styleMask: .titled, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: part.environment(app).environment(\.accessibilityEnabled, true))
        window.layoutIfNeeded()
        return window
    }

    func sentences(in window: NSWindow) -> [String] {
        window.layoutIfNeeded()
        return window.contentView.map(words) ?? []
    }

    func buttons(_ title: String, in window: NSWindow) -> [NSObject] {
        window.layoutIfNeeded()
        let elements = window.contentView.map(accessibilityElements) ?? []
        return elements.filter { element in answer(to: "accessibilityLabel", of: element) == title }
    }

    func isEnabled(_ title: String, in window: NSWindow) -> Bool {
        let buttons = buttons(title, in: window)
        return !buttons.isEmpty && buttons.allSatisfy { button in button.value(forKey: "accessibilityEnabled") as? Bool == true }
    }

    func press(_ title: String, in window: NSWindow) {
        buttons(title, in: window).first?.perform(NSSelectorFromString("accessibilityPerformPress"))
    }

    func fields(in view: NSView) -> [NSTextField] {
        [view as? NSTextField].compactMap(\.self) + view.subviews.flatMap(fields)
    }

    func segmentedControls(in view: NSView) -> [NSSegmentedControl] {
        [view as? NSSegmentedControl].compactMap(\.self) + view.subviews.flatMap(segmentedControls)
    }

    func wait(until condition: () -> Bool) async throws {
        while !condition() {
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    @Test("Without a card, the Overview says why, also after a click on Fix My Internet", .stopsHang)
    func missingCard() async throws {
        try await withApp(script: """
            echo "deriba: reading the repairs: permission denied" >&2
            exit 1
            """) { app, _ in
            await app.repairer.read()
            let window = window(of: OverviewPlace(), app: app)
            defer { window.close() }
            try await wait { sentences(in: window).contains("Reading the repairs: permission denied.") }
            await app.repairer.fix()
            #expect(app.repairer.problem == "Reading the repairs: permission denied")
            #expect(sentences(in: window).contains("Reading the repairs: permission denied."))
        }
    }

    @Test("The settings say why deriba does not know the LLM or the company, and offer a new connection", .stopsHang)
    func unreadableConnections() async throws {
        try await withApp(script: """
            echo "deriba: the settings of the $1 are not readable" >&2
            exit 1
            """) { app, _ in
            let window = window(of: VStack {
                LanguageModelSettings()
                CompanySettings()
            }, app: app)
            defer { window.close() }
            for command in ["llm", "connect"] {
                try await wait { sentences(in: window).contains("The settings of the \(command) are not readable.") }
            }
            #expect(!sentences(in: window).contains { text in text.contains("connect one of them") || text.contains("If your company uses Deriba") })
            #expect(buttons("Connect…", in: window).count == 2)
            #expect(isEnabled("Connect…", in: window))
        }
    }

    /// A script in place of deriba whose recorder runs and refuses each request with this sentence.
    private static func refusing(_ sentence: String) async throws -> String {
        let status = String(decoding: try await DemoRetroRunner().output(of: .status), as: UTF8.self)
        return """
            [ "$1" = status ] && cat <<'END' && exit
            \(status)
            END
            echo 'deriba: \(sentence)' >&2
            exit 1
            """
    }

    @Test("The answer to Reload shows commands and settings without backticks", .stopsHang)
    func answerToReload() async throws {
        try await withApp(script: Self.refusing("the alert requires `type = loss|rtt`")) { app, _ in
            await app.monitor.read()
            let window = window(of: ConfigurationFileRow(), app: app)
            defer { window.close() }
            try await wait { isEnabled("Reload File", in: window) }
            press("Reload File", in: window)
            try await wait { sentences(in: window).contains { text in text.contains("type = loss|rtt") } }
            #expect(sentences(in: window).contains("The alert requires type = loss|rtt."))
        }
    }

    /// VoiceOver does not find the texts of a form in memory, so this test compares pictures. The code between
    /// the backticks is empty, because its font would differ from the font of the expected sentence.
    @Test("The answer to a test notification shows commands and settings without backticks", .stopsHang)
    func answerToTestNotification() async throws {
        func picture(afterAnswer sentence: String) async throws -> [UInt8] {
            var picture: [UInt8] = []
            try await withApp(script: Self.refusing(sentence)) { app, _ in
                await app.monitor.read()
                let window = window(of: NotificationSettings(), app: app)
                defer { window.close() }
                try await wait { isEnabled("Send Test Notification", in: window) }
                let view = try #require(window.contentView)
                let button = try #require(segmentedControls(in: view).first)
                // `press` would run its own event loop, which can end the process of the tests.
                button.trackingMode = .selectOne
                button.selectedSegment = 0
                _ = (button.target as? NSObject)?.perform(button.action, with: button)
                #expect(!isEnabled("Send Test Notification", in: window))
                try await wait { isEnabled("Send Test Notification", in: window) }
                picture = try pixels(drawnBy: view)
            }
            return picture
        }
        #expect(try await picture(afterAnswer: "the alert requires a `` type") == picture(afterAnswer: "the alert requires a  type"))
    }

    @Test("Each connection says beforehand what leaves the Mac", .stopsHang)
    func permission() async throws {
        let app = AppModel(arguments: [AppModel.demonstrationArgument], installation: nil, defaults: MemoryDefaults())
        let model = window(of: ConnectLanguageModelSheet(), app: app), company = window(of: ConnectCompanySheet {}, app: app)
        defer {
            model.close()
            company.close()
        }
        let ofModel = sentences(in: model).joined(separator: " "), ofCompany = sentences(in: company).joined(separator: " ")
        #expect(ofModel.contains("asks the service for an explanation automatically") && ofModel.contains("Anthropic") && ofModel.contains("OpenAI"))
        for text in [
            "macOS version", "the round-trip time of each minute", "only if you mention them in a question",
            "If your company uses Claude or ChatGPT, Deriba sends your questions through the server of the company",
        ] {
            #expect(ofCompany.contains(text))
        }
    }

    @Test("The box offers only the next step that its answer requires", .stopsHang, arguments: ["", "connect", "key", "limit", "license"])
    func box(kind: String) async throws {
        let answer = DemoCard().card.adding(["tip_kind": kind])
        let json = String(decoding: try JSONSerialization.data(withJSONObject: answer), as: UTF8.self)
        try await withApp(script: "cat <<'END'\n\(json)\nEND") { app, _ in
            let window = window(of: BoxView(), app: app)
            defer { window.close() }
            app.repairer.draft = "Why was it slow?"
            await app.repairer.ask()
            #expect(isEnabled("Close Answer", in: window))
            #expect(buttons("Connect Claude or ChatGPT…", in: window).isEmpty == !["connect", "key"].contains(kind))
            #expect(buttons("Change Monthly Limit…", in: window).isEmpty == (kind != "limit"))
            #expect(buttons("Full Version…", in: window).isEmpty == (kind != "license"))
        }
    }

    @Test("After an answer, the person can write the next question at once", .stopsHang)
    func focusAfterAnswer() async throws {
        let app = AppModel(arguments: [AppModel.demonstrationArgument], installation: nil, defaults: MemoryDefaults())
        let window = window(of: BoxView(), app: app)
        defer { window.close() }
        // The windows of other tests can take the focus away again, so the test records that the field received it.
        let receivedFocus = Mutex(false)
        let observation = window.observe(\.firstResponder) { window, _ in
            MainActor.assumeIsolated {
                if app.repairer.reply != nil, (window.firstResponder as? NSTextView)?.isFieldEditor == true {
                    receivedFocus.withLock { received in received = true }
                }
            }
        }
        defer { observation.invalidate() }
        app.repairer.draft = "Why was it slow?"
        try await wait { isEnabled("Ask", in: window) }
        press("Ask", in: window)
        try await wait { receivedFocus.withLock(\.self) }
    }

    @Test("The settings say that the company gets no reports without the recording", .stopsHang)
    func companyWithoutRecording() async throws {
        let app = AppModel(arguments: [AppModel.demonstrationArgument], installation: nil, defaults: MemoryDefaults())
        let sentence = "Your company does not receive data while the recording is stopped."
        await app.recorder.stop()
        try await app.retro.connectCompany(link: "https://deriba.example/join/CODE")
        let window = window(of: CompanySettings(), app: app)
        defer { window.close() }
        try await wait { sentences(in: window).contains(sentence) }
        press("Start Recording", in: window)
        try await wait { app.monitor.isRecording }
        #expect(!sentences(in: window).contains(sentence))
    }

    @Test("The settings of the company say why the recording did not start", .stopsHang)
    func companyWithBrokenRecorder() async throws {
        try await withApp(script: """
            [ "$*" = "connect --json" ] && echo '{"company": "Example", "last_contact_unix_seconds": null}' && exit
            echo "deriba: the disk is full" >&2
            exit 1
            """) { app, _ in
            let window = window(of: CompanySettings(), app: app)
            defer { window.close() }
            try await wait { isEnabled("Start Recording", in: window) }
            press("Start Recording", in: window)
            try await wait { sentences(in: window).contains("The disk is full.") }
        }
    }

    @Test("Only the app from the website offers to manage the file of a person")
    func manageInApp() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "configuration-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "deriba/config")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        func offersIt(_ kind: RetroInstallation.Kind) -> Bool {
            let installation = RetroInstallation(
                kind: kind, retroProgram: URL(filePath: "/nowhere/deriba"), environment: ["XDG_CONFIG_HOME": folder.path]
            )
            let window = window(of: ManageInAppButton(), app: AppModel(arguments: [], installation: installation, defaults: MemoryDefaults()))
            defer { window.close() }
            return isEnabled("Manage the Targets in the App…", in: window)
        }
        try Data("*** Targets ***\n".utf8).write(to: file)
        #expect(offersIt(.direct))
        #expect(!offersIt(.development))
        #expect(!offersIt(.bundled(agentPropertyListName: "agent.plist")))
        try Data(MeasurementPlan.starter.configurationText.utf8).write(to: file)
        #expect(!offersIt(.direct))
    }

    @Test("A connection cannot be canceled halfway, because it would go on without its sheet", .stopsHang, arguments: [true, false])
    func cancelDuringConnection(isOfCompany: Bool) async throws {
        try await withApp(script: """
            until [ -e "$XDG_STATE_HOME/answer" ]; do sleep 0.1; done
            echo "deriba: the server refused it" >&2
            exit 1
            """) { app, folder in
            let sheet = isOfCompany ? AnyView(ConnectCompanySheet {}) : AnyView(ConnectLanguageModelSheet())
            let window = window(of: sheet, app: app)
            defer { window.close() }
            let field = try #require(window.contentView.map(fields)?.first { field in field.isEditable })
            window.makeFirstResponder(field)
            window.firstResponder?.insertText("a-text-of-the-test")
            try await wait { isEnabled("Connect", in: window) }
            #expect(isEnabled("Cancel", in: window))
            press("Connect", in: window)
            try await wait { !isEnabled("Connect", in: window) }
            #expect(!isEnabled("Cancel", in: window))
            try Data().write(to: folder.appending(path: "answer"))
            try await wait { sentences(in: window).contains("The server refused it.") }
            #expect(isEnabled("Cancel", in: window))
        }
    }

    @Test("The reason why a host does not answer has room beside a long name, and the title keeps its height", arguments: [400, 500, 540])
    func longDetail(width: CGFloat) throws {
        func header(problem: String?) -> some View {
            SectionHeader(title: "Example", detail: "a-very-long-name-of-a-host.in-a-network.of-a-company.example.org", problem: problem)
                .frame(width: width, alignment: .leading)
        }
        let problem = "The host is not responding."
        #expect(NSHostingView(rootView: header(problem: problem)).fittingSize == NSHostingView(rootView: header(problem: nil)).fittingSize)
        // Another sentence results in another picture, so the sentence is visible.
        #expect(try pixels(of: header(problem: problem)) != pixels(of: header(problem: "The host does not arrive.")))
    }

    @Test("The title of a graph is complete beside a long name of a host")
    func longTitle() throws {
        func header(title: String) -> some View {
            SectionHeader(title: title, detail: "a-very-long-name-of-a-host.in-a-network.of-a-company.example.org", problem: "The host is not responding.")
                .frame(width: 500, alignment: .leading)
        }
        #expect(try pixels(of: header(title: "The Ping Times of a Web Page")) != pixels(of: header(title: "The Ping Times of a Web Site")))
    }

    @Test("The Wi-Fi page says why it has no Wi-Fi connection to show")
    func missingWiFi() {
        func sentences(interfaceName: String?, problems: [String]) -> [String] {
            WiFiPlace.sentences(about: LinkDocument(
                history: nil, historyProblem: "", interfaceName: interfaceName, network: nil, problems: problems,
                signalStrength: nil, tunnelInterfaceNames: [], wifi: nil
            ))
        }
        #expect(sentences(interfaceName: "en5", problems: [])
            == ["This Mac is connected to the network through the interface en5 instead of Wi-Fi."])
        #expect(sentences(interfaceName: nil, problems: ["this computer does not have a route to the internet"])
            == ["This computer does not have a route to the internet."])
        #expect(sentences(interfaceName: "en0", problems: ["the Wi-Fi connection of en0 is unknown: no answer"])
            == ["The Wi-Fi connection of en0 is unknown: no answer."])
    }
}

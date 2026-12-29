import AppKit
import SwiftUI
import Testing
@testable import Deriba

/// Tests the offer of the full version.
extension PageTests {
    /// A script in place of deriba after the end of the trial. It returns the expired license for `deriba
    /// license --json`, and it records and rejects all other commands.
    private static let expired = """
        [ "$1" = license ] && [ "$2" = --json ] && echo '{"state": "expired", "email": "", "trial_ends_unix_seconds": 1798300000,
            "locked": ["history", "report", "automatic", "box"]}' && exit
        echo "$*" >> "$XDG_STATE_HOME/commands"
        echo "deriba: this is not a valid license" >&2
        exit 1
        """

    private func text(in window: NSWindow) -> String {
        sentences(in: window).joined(separator: " ")
    }

    @Test("A new settings window shows the pane that was selected in the previous one", .stopsHang)
    func paneOfNewSettingsWindow() async throws {
        let app = AppModel(arguments: ["--demo"], installation: nil, defaults: MemoryDefaults())
        app.navigation.settingsPane = .targets
        let window = window(of: SettingsView(), app: app)
        defer { window.close() }
        try await wait { text(in: window).contains("Always measured") }
    }

    @Test("Before its trial, the App Store app says how long it lasts, what stops and what it costs", .stopsHang)
    func offerOfTrial() async throws {
        let store = FakeStore()
        store.failure = StoreFailure.incomplete
        try await withApp(script: "exit 1", store: store) { app, _ in
            await app.license.read()
            let window = window(of: SheetContent(sheet: .fullVersion(.box)), app: app)
            defer { window.close() }
            // If the App Store does not provide a price, the app does not offer the trial.
            try await wait { isEnabled("Try Again", in: window) }
            #expect(buttons("Start Free Trial", in: window).isEmpty)
            #expect(text(in: window).contains("The App Store did not complete the request."))
            store.failure = nil
            press("Try Again", in: window)
            try await wait { isEnabled("Start Free Trial", in: window) }
            let text = text(in: window)
            for part in [
                "Asking questions in your own words requires the full version of Deriba.", "You can use all features of Deriba free of charge for 14 days. The App Store does not charge you when the trial ends.",
                "After the trial, measurements older than 24 hours",
                "the report for your internet provider", "questions in your own words",
                "Deriba does not delete your older measurements.", "The full version costs 15,99 € once, without a subscription.",
            ] {
                #expect(text.contains(part), "\(part)")
            }
            #expect(isEnabled("Buy for 15,99 €", in: window) && isEnabled("Restore Purchases", in: window))
            // The App Store app does not mention another way to buy a license, and it does not offer
            // automatic repairs.
            #expect(!text.localizedCaseInsensitiveContains("website") && !text.contains("$") && !text.contains("key"))
            #expect(!text.contains("utomatic repairs"))
            #expect(store.bought.isEmpty)
            press("Start Free Trial", in: window)
            try await wait { app.license.document?.state == .trial }
            #expect(store.bought == [.trial])
        }
    }

    @Test("The App Store app says that a parent must approve the trial", .stopsHang)
    func offerWhileWaiting() async throws {
        let store = FakeStore()
        store.asksFamily = true
        try await withApp(script: "exit 1", store: store) { app, _ in
            // The page requests the price from the App Store automatically.
            let window = window(of: SheetContent(sheet: .fullVersion(nil)), app: app)
            defer { window.close() }
            try await wait { isEnabled("Start Free Trial", in: window) }
            press("Start Free Trial", in: window)
            try await wait { text(in: window).contains("The App Store will complete your request after a parent or guardian has approved it.") }
            #expect(app.license.document?.state == .beforeTrial)
        }
    }

    @Test("After the trial, the control for the time window stays at the last 24 hours", .stopsHang)
    func controlOfTimeWindow() async throws {
        try await withApp(script: Self.expired) { app, _ in
            let sentence = "Viewing measurements older than 24 hours requires the full version of Deriba."
            let calendar = self.window(of: PeriodPicker(window: .standard), app: app)
            defer { calendar.close() }
            #expect(!sentences(in: calendar).contains(sentence))
            await app.license.read()
            #expect(sentences(in: calendar).contains(sentence))
            let window = window(of: TimeWindowPicker(choosesPeriod: .constant(false)), app: app)
            defer { window.close() }
            @MainActor func controls(in view: NSView) -> [NSSegmentedControl] {
                [view as? NSSegmentedControl].compactMap(\.self) + view.subviews.flatMap(controls)
            }
            let control = try #require(window.contentView.map(controls)?.first)
            let present = try #require(TimeWindow.Span.allCases.firstIndex(of: .oneDay)), week = try #require(TimeWindow.Span.allCases.firstIndex(of: .sevenDays))
            #expect(control.selectedSegment == present)
            #expect(control.toolTip(forSegment: week) == sentence)
            control.selectedSegment = week
            control.sendAction(control.action, to: control.target)
            try await wait { app.navigation.sheet == .fullVersion(.history) }
            try await wait { control.selectedSegment == present }
        }
    }

    @Test("After its trial, the app from the website offers a field for the key", .stopsHang)
    func offerOfWebsite() async throws {
        try await withApp(script: Self.expired) { app, folder in
            await app.license.read()
            let window = window(of: SheetContent(sheet: .fullVersion(.history)), app: app)
            defer { window.close() }
            let text = text(in: window)
            #expect(text.contains("Viewing measurements older than 24 hours requires the full version of Deriba."))
            // The text continues with the other functions and does not mention the selected function again.
            #expect(text.contains("The full version also includes the report for your internet provider"))
            #expect(text.contains("automatic repairs"))
            #expect(text.contains("The full version costs $19.99 once, without a subscription."))
            #expect(buttons("Restore Purchases", in: window).isEmpty && buttons("Start Free Trial", in: window).isEmpty)
            let field = try #require(window.contentView.map(fields)?.first { field in field.isEditable })
            window.makeFirstResponder(field)
            // A pasted license does not require a click on Add.
            window.firstResponder?.insertText("DRB1.a.b")
            try await wait { app.license.problem != nil }
            #expect(sentences(in: window).contains("This is not a valid license."))
            #expect(commands(in: folder) == ["license add -"])
            // The problem disappears with the page, so the next offer does not show it.
            window.contentView = nil
            try await wait { app.license.problem == nil }
        }
    }

    private func commands(in folder: URL) -> [String] {
        let text = try? String(contentsOf: folder.appending(path: "commands"), encoding: .utf8)
        return (text ?? "").split(separator: "\n").map(String.init)
    }

    @Test("After the trial, the report and a yes to automatic repairs open the offer, and the box still accepts instructions", .stopsHang)
    func lockedFunctions() async throws {
        try await withApp(script: Self.expired) { app, folder in
            let question = CardDocument.Question(about: "harmless", text: "May Deriba repair alone?")
            let report = window(of: SheetContent(sheet: .providerReport), app: app)
            let box = window(of: BoxView(), app: app), card = window(of: CardQuestion(question: question), app: app)
            let recorder = window(of: CardQuestion(question: CardDocument.Question(about: "recorder", text: "Record?")), app: app)
            defer { [report, box, card, recorder].forEach { window in window.close() } }
            #expect(!text(in: report).contains("requires the full version"))
            await app.license.read()
            #expect(text(in: report).contains("The report for your internet provider requires the full version of Deriba."))
            try #require(!buttons("Ask", in: box).isEmpty)
            app.repairer.draft = "allow the VPN again"
            try await wait { isEnabled("Ask", in: box) }
            press("Ask", in: box)
            try await wait { commands(in: folder).contains("ask --json -- allow the VPN again") }
            try await wait { !app.repairer.isAsking }
            press("Yes", in: card)
            #expect(app.navigation.sheet == .fullVersion(.automatic))
            app.navigation.sheet = nil
            #expect(!commands(in: folder).contains { command in command.hasPrefix("answer") })
            let count = commands(in: folder).count
            // The start of the recording does not require the full version.
            press("Yes", in: recorder)
            try await wait { commands(in: folder).count > count }
            #expect(app.navigation.sheet == nil)
        }
    }

    @Test("Without the full version, the App Store app offers it, and its deriba follows only instructions", .stopsHang)
    func lockedBoxOfAppStore() async throws {
        let store = FakeStore()
        try await withApp(script: #"echo "$*" >> "$XDG_STATE_HOME/commands"; exit 1"#, store: store) { app, folder in
            let box = window(of: BoxView(), app: app)
            defer { box.close() }
            let sentence = "Asking questions in your own words requires the full version of Deriba."
            #expect(!text(in: box).contains(sentence))
            await app.license.read()
            #expect(text(in: box).contains(sentence))
            press("Full Version…", in: box)
            #expect(app.navigation.sheet == .fullVersion(.box))
            app.repairer.draft = "allow the VPN again"
            try await wait { isEnabled("Ask", in: box) }
            press("Ask", in: box)
            try await wait { commands(in: folder).contains("ask --json --unlicensed -- allow the VPN again") }
            try await wait { !app.repairer.isAsking }
            await app.license.buy(.trial)
            #expect(!text(in: box).contains(sentence))
            app.repairer.draft = "Why was it slow?"
            await app.repairer.ask()
            #expect(commands(in: folder).contains("ask --json -- Why was it slow?"))
        }
    }

    @Test("The settings unlock the app as soon as the Mac belongs to a company", .stopsHang)
    func companyAfterTrial() async throws {
        try await withApp(script: """
            state=expired locked='"history", "report", "automatic", "box"'
            [ -e "$XDG_STATE_HOME/connected" ] && state=company locked=
            case $1 in
            license) echo '{"state": "'$state'", "email": "", "trial_ends_unix_seconds": 0, "locked": ['"$locked"']}' ;;
            connect) echo '{"company": "Example", "last_contact_unix_seconds": null}' ;;
            *) exit 1 ;;
            esac
            """) { app, folder in
            await app.license.read()
            #expect(!app.license.allows(.box))
            try Data().write(to: folder.appending(path: "connected"))
            let window = window(of: CompanySettings(), app: app)
            defer { window.close() }
            try await wait { app.license.document?.state == .company }
            #expect(app.license.allows(.box))
        }
    }

    @Test("The settings of the App Store app have the full version and no company, and those of the website have both", .stopsHang, arguments: [true, false])
    func settingsOfEditions(isFromAppStore: Bool) async throws {
        try await withApp(script: Self.expired, store: isFromAppStore ? FakeStore() : nil) { app, _ in
            await app.license.read()
            let window = window(of: VStack { LicenseAndConnections() }, app: app)
            defer { window.close() }
            try await wait { isEnabled(isFromAppStore ? "Try or Buy…" : "Buy…", in: window) }
            #expect(sentences(in: window).contains("Company") != isFromAppStore)
            #expect(buttons("Add", in: window).isEmpty == isFromAppStore)
        }
    }
}

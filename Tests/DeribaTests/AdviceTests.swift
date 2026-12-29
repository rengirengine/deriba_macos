import Testing
@testable import Deriba

/// Deriba writes its advice for the terminal. The app replaces each command that it recognizes with a button.
@Suite("The advice of Deriba in a window")
struct AdviceTests {
    @Test("A sentence about the list of the outages has a button in its place")
    func outages() {
        let advice = Advice(["Run `deriba outages` to list the outages with their times and locations."])
        #expect(advice.actions == [.showOutages])
        #expect(advice.paragraph == nil)
    }

    @Test("`deriba start` is the Start Recording button")
    func start() {
        let advice = Advice(["The recorder is not running. Start the recorder with `deriba start` to see new pings"])
        #expect(advice.sentences == ["The recorder is not running."])
        #expect(advice.actions == [.startRecording])
    }

    @Test("`deriba status` needs no button, because the sidebar shows the end of the latest minute")
    func status() {
        let advice = Advice(["The recorder is already running and uses the socket /tmp/deribad.sock. Run `deriba status` to see its latest measurements"])
        #expect(advice.sentences == ["The recorder is already running and uses the socket /tmp/deribad.sock."])
        #expect(advice.actions.isEmpty)
    }

    @Test("`deriba diagnose` needs no button, because the app repeats the diagnosis after each minute")
    func diagnose() {
        let advice = Advice(["Wait two minutes. If the problem continues, run `deriba diagnose` again."])
        #expect(advice.sentences == ["Wait two minutes."])
        #expect(advice.actions.isEmpty)
    }

    @Test("`deriba hops TARGET` shows the route of that target")
    func hops() {
        let advice = Advice(["Run `deriba hops Internet.Cloudflare` to find the first router with a longer round-trip time or packet loss."])
        #expect(advice.sentences.isEmpty)
        #expect(advice.actions == [.showRoute(targetIdentifier: "Internet.Cloudflare")])
    }

    @Test("`deriba load` shows the traffic, and `deriba outages --report` the report")
    func loadAndReport() {
        let advice = Advice([
            "Pause the transfer, and check whether the connection recovers. Run `deriba load` to compare earlier minutes with and without traffic.",
            "Restart the modem or the router. If the problem continues, report it to your internet provider. Run `deriba outages --report` to create a report that you can send to the provider.",
        ])
        #expect(advice.sentences == [
            "Pause the transfer, and check whether the connection recovers.",
            "Restart the modem or the router.",
            "If the problem continues, report it to your internet provider.",
        ])
        #expect(advice.actions == [.showLoad, .providerReport])
    }

    @Test("The advice about a missing configuration and a setup that needs a check")
    func setup() {
        let missing = Advice(["The configuration file ~/.config/deriba/config does not exist. Run `deriba config init` to create it, or select another file with --config FILE"])
        #expect(missing.sentences == ["The configuration file ~/.config/deriba/config does not exist."])
        #expect(missing.actions == [.createConfiguration])
        #expect(Advice(["Run `deriba doctor` to find the cause."]).actions == [.checkSetup])
    }

    @Test("A command in parentheses leaves its sentence, and the sentence stays")
    func parentheses() {
        let advice = Advice(["The recorder does not start at login (install the service with `deriba service install`)"])
        #expect(advice.sentences == ["The recorder does not start at login"])
        #expect(advice.actions == [.startAtLogin])
        let missing = Advice(["The state directory ~/state (the XDG default, ~/.local/state) does not exist yet. You can create it with `deriba start`."])
        #expect(missing.sentences == ["The state directory ~/state (the XDG default, ~/.local/state) does not exist yet."])
        #expect(missing.actions == [.startRecording])
    }

    @Test("`deriba service install` is the button Start Recording at Login")
    func loginService() {
        let advice = Advice([
            "The recorder does not start when you log in, because the login service of launchd is not installed. Run `deriba service install` to install the service.",
        ])
        #expect(advice.sentences == ["The recorder does not start when you log in, because the login service of launchd is not installed."])
        #expect(advice.actions == [.startAtLogin])
    }

    @Test("`deriba reload` is the Reload Configuration button")
    func reload() {
        let advice = Advice(["The recorder does not measure Mac.Loop yet. Run `deriba reload` to load the changed configuration"])
        #expect(advice.sentences == ["The recorder does not measure Mac.Loop yet."])
        #expect(advice.actions == [.reloadConfiguration])
    }

    @Test("An action appears once, and a sentence without a command stays as it is")
    func other() {
        let advice = Advice([
            "Move the computer closer to the router or Wi-Fi access point, or remove obstacles between them.",
            "Start it with `deriba start`.",
            "Then run `deriba start` again.",
        ])
        #expect(advice.sentences == ["Move the computer closer to the router or Wi-Fi access point, or remove obstacles between them."])
        #expect(advice.actions == [.startRecording])
    }

    @Test("A command that the app does not know stays in its sentence")
    func unknownCommand() {
        let advice = Advice(["`deriba ping Internet.Cloudflare` pings the target now."])
        #expect(advice.sentences == ["`deriba ping Internet.Cloudflare` pings the target now."])
        #expect(advice.actions.isEmpty)
    }

    @Test("A period inside a command or a number does not end a sentence")
    func sentences() {
        #expect(Advice.sentences(of: "The router answers in 3.00 ms. `deriba hops Web.example.org` shows the route. Wait.")
            == ["The router answers in 3.00 ms.", "`deriba hops Web.example.org` shows the route.", "Wait."])
        #expect(Advice.command(in: "Start it with `deriba start`.") == ["start"])
        #expect(Advice.command(in: "The file `config` is missing.") == nil)
    }

    @Test("A problem of deriba becomes a whole sentence")
    func wholeSentences() {
        #expect(SentenceText.complete("the recorder, which stores one sample of the link per minute, has not stored any samples yet. Run `deriba status` to check whether it is running")
            == "The recorder, which stores one sample of the link per minute, has not stored any samples yet. Run `deriba status` to check whether it is running.")
        #expect(SentenceText.complete("Your internet connection is working.") == "Your internet connection is working.")
        #expect(SentenceText.complete("  ") == "")
    }
}

import Foundation
import StoreKit
import Synchronization
import Testing
@testable import Deriba

@MainActor
final class FakeStore: Store {
    var price: String? = "15,99 €"
    /// `known` contains the purchases that the App Store returns immediately. It returns those in `elsewhere`
    /// only after `synchronize`.
    var known: [StorePurchase] = []
    var elsewhere: [StorePurchase] = []
    /// The error of all requests that require the internet, or nil.
    var failure: (any Error)?
    var asksFamily = false
    /// The date of the next purchase.
    var date = Date(timeIntervalSince1970: 1_798_400_000)
    private(set) var bought: [StoreProduct] = []
    private let (news, sending) = AsyncStream<StorePurchase>.makeStream()

    func priceOfFullVersion() async throws -> String? {
        try failure.map { failure in throw failure }
        return price
    }

    func purchases() async -> [StorePurchase] { known }

    func changes() -> AsyncStream<StorePurchase> { news }

    func buy(_ product: StoreProduct) async throws -> StorePurchase? {
        try failure.map { failure in throw failure }
        bought.append(product)
        return asksFamily ? nil : purchase(of: product)
    }

    func synchronize() async throws {
        try failure.map { failure in throw failure }
        known += elsewhere
    }

    func purchase(of product: StoreProduct, isRevoked: Bool = false) -> StorePurchase {
        StorePurchase(id: product == .full ? 2 : 1, product: product, date: date, isRevoked: isRevoked)
    }

    func send(_ purchase: StorePurchase) {
        sending.yield(purchase)
    }
}

@Suite("The trial and the full version", .stopsHang)
@MainActor
struct LicenseTests {
    /// The current time of a test, and the sentences that VoiceOver has read.
    private final class Present {
        var now = Date(timeIntervalSince1970: 1_798_400_000)
        var spoken: [String] = []
    }

    private let present = Present()
    private let store = FakeStore()
    private let retro = Retro(runner: DemoRetroRunner())

    /// Two licenses with the same `defaults` simulate two starts of the app.
    private func license(retro: Retro? = nil, store: FakeStore? = nil, defaults: UserDefaults = MemoryDefaults()) -> License {
        let present = present
        return License(retro: retro ?? self.retro, store: store, defaults: defaults, now: { present.now }) { sentence in
            present.spoken.append(sentence)
        }
    }

    private func wait(until condition: () -> Bool) async throws {
        while !condition() {
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    // MARK: The App Store app

    @Test("In the App Store app, the trial begins with a click and lasts 14 days")
    func trialOfAppStore() async throws {
        let license = license(store: store)
        #expect(license.allows(.history), "Nothing is locked before the App Store has answered.")
        await license.read()
        #expect(license.document?.state == .beforeTrial)
        #expect(license.document?.locked == [.history, .report, .box])
        #expect(store.bought.isEmpty)

        await license.buy(.trial)
        #expect(store.bought == [.trial])
        #expect(license.document?.state == .trial)
        #expect(license.document?.trialEnds == store.date.addingTimeInterval(14 * 86_400))
        #expect(license.document?.locked == [])
        #expect(present.spoken.count == 1 && present.spoken[0].hasPrefix("You can use all features of Deriba free of charge until"))

        present.now = store.date.addingTimeInterval(14 * 86_400 - 1)
        await license.read()
        #expect(license.document?.state == .trial)
        present.now += 1
        await license.read()
        #expect(license.document?.state == .expired)
        #expect(!license.allows(.history) && !license.allows(.report) && !license.allows(.box))
        #expect(license.summary == "Your trial of the full version has ended.")
    }

    @Test("A second trial does not begin again, also on another Mac")
    func earliestTrial() async throws {
        let first = store.purchase(of: .trial)
        store.date += 20 * 86_400
        store.known = [StorePurchase(id: 9, product: .trial, date: store.date), first]
        present.now = store.date
        let license = license(store: store)
        await license.read()
        #expect(license.document?.state == .expired)
    }

    @Test("The full version unlocks everything, and it stays without the internet")
    func fullVersion() async throws {
        store.known = [store.purchase(of: .trial)]
        present.now += 30 * 86_400
        let license = license(store: store)
        await license.read()
        await license.buy(.full)
        #expect(license.document?.state == .licensed)
        #expect(license.document?.locked == [])
        #expect(present.spoken == ["You have the full version of Deriba."])
        // The next response of the App Store may not contain the purchase yet.
        await license.read()
        #expect(license.document?.state == .licensed)

        store.failure = StoreFailure.incomplete
        store.known.append(store.purchase(of: .full))
        let later = self.license(store: store)
        await later.read()
        #expect(later.document?.state == .licensed)
    }

    @Test("A purchase on another Mac arrives by itself, and a refund ends it")
    func changes() async throws {
        store.known = [store.purchase(of: .trial)]
        present.now += 30 * 86_400
        let license = license(store: store)
        license.start()
        try await wait { license.document?.state == .expired }
        store.send(store.purchase(of: .full))
        try await wait { license.document?.state == .licensed }
        store.send(store.purchase(of: .full, isRevoked: true))
        try await wait { license.document?.state == .expired }
        #expect(!license.allows(.history))
        // At the next start, the app finds the refund in the list of all purchases.
        store.known.append(store.purchase(of: .full, isRevoked: true))
        let later = self.license(store: store)
        await later.read()
        #expect(later.document?.state == .expired)
        #expect(present.spoken == ["You have the full version of Deriba.", "Your trial of the full version has ended."])
    }

    @Test("An App Store that knows nothing takes no purchase away, and only a refund does", arguments: [StoreProduct.full, .trial])
    func emptyAnswer(product: StoreProduct) async throws {
        let defaults = MemoryDefaults()
        store.known = [store.purchase(of: product)]
        await license(store: store, defaults: defaults).read()
        store.known = []
        let next = license(store: store, defaults: defaults)
        await next.read()
        #expect(next.document?.state == (product == .full ? .licensed : .trial))
        #expect(next.allows(.history))

        store.known = [store.purchase(of: product, isRevoked: true)]
        await next.read()
        #expect(next.document?.state == .beforeTrial)
        store.known = []
        let last = license(store: store, defaults: defaults)
        await last.read()
        #expect(last.document?.state == .beforeTrial)
    }

    @Test("A purchase in a test environment, which costs nothing, does not stay")
    func testPurchase() async throws {
        let defaults = MemoryDefaults()
        store.known = [StorePurchase(id: 2, product: .full, date: store.date, isTest: true)]
        let license = license(store: store, defaults: defaults)
        await license.read()
        #expect(license.document?.state == .licensed)
        store.known = []
        let next = self.license(store: store, defaults: defaults)
        await next.read()
        #expect(next.document?.state == .beforeTrial)
    }

    @Test("The locks begin at the end of the trial, while the app runs")
    func endWhileRunning() async throws {
        store.known = [store.purchase(of: .trial)]
        let end = store.date.addingTimeInterval(14 * 86_400)
        var start: Date?
        // The clock starts 100 milliseconds before the end of the trial.
        let license = License(retro: retro, store: store, defaults: MemoryDefaults(), now: {
            defer { start = start ?? .now }
            return end.addingTimeInterval(start.map(Date.now.timeIntervalSince) ?? -0.1)
        }) { _ in }
        license.start()
        try await wait { license.document?.state == .expired }
        #expect(start != nil)
    }

    @Test("A child waits for the family, and the approval unlocks everything")
    func askToBuy() async throws {
        store.asksFamily = true
        let license = license(store: store)
        license.start()
        try await wait { license.document != nil }
        await license.buy(.full)
        #expect(license.isWaiting)
        #expect(license.document?.state == .beforeTrial)
        #expect(present.spoken == [try #require(license.summary)])
        #expect(license.summary == "The App Store will complete your request after a parent or guardian has approved it.")
        store.send(store.purchase(of: .full))
        try await wait { license.document?.state == .licensed }
        #expect(!license.isWaiting)
        #expect(present.spoken.last == "You have the full version of Deriba.")
    }

    @Test("A known purchase does not end the waiting for another one")
    func readWhileWaiting() async throws {
        store.known = [store.purchase(of: .trial), store.purchase(of: .full, isRevoked: true)]
        store.asksFamily = true
        let license = license(store: store)
        await license.read()
        await license.buy(.full)
        await license.read()
        #expect(license.isWaiting)
        license.forgetResult()
        #expect(license.summary?.hasPrefix("You can use all features of Deriba free of charge until") == true)
    }

    @Test("A person who ends the dialog hears and reads nothing")
    func canceled() async throws {
        store.failure = CancellationError()
        let license = license(store: store)
        await license.read()
        await license.buy(.full)
        await license.restore()
        #expect(license.problem == nil)
        #expect(license.document?.state == .beforeTrial)
        #expect(present.spoken.isEmpty)
        #expect(!license.isBusy)
    }

    @Test("Without the internet, the price and the purchase say why they fail, and another try works")
    func noConnection() async throws {
        store.failure = StoreFailure.incomplete
        let license = license(store: store)
        await license.readPrice()
        #expect(license.price == nil)
        #expect(license.problem == "The App Store did not complete the request. Check whether your Mac is connected to the internet, and then try again.")
        await license.buy(.full)
        #expect(present.spoken.count == 2)
        store.failure = nil
        await license.readPrice()
        #expect(license.price == "15,99 €")
        #expect(license.problem == nil)
    }

    @Test("A person who closes the offer before the price arrives does not read that the App Store sells nothing", .stopsHang)
    func canceledPrice() async throws {
        let request = Task {
            withUnsafeCurrentTask { task in task?.cancel() }
            return try await AppleStore(bundleIdentifier: "org.example.Deriba").priceOfFullVersion()
        }
        await #expect(throws: CancellationError.self) { try await request.value }
    }

    @Test("An app without a product in the App Store says so")
    func missingProduct() async throws {
        store.price = nil
        let license = license(store: store)
        await license.readPrice()
        #expect(license.problem == "The App Store does not offer the full version of Deriba at the moment. Try again later.")
    }

    @Test("Restore Purchases finds the full version, or says that there is none")
    func restore() async throws {
        let license = license(store: store)
        await license.restore()
        #expect(license.problem == "The App Store did not find a purchase of the full version with your Apple Account. If you used a different Apple Account for the purchase, sign in to the App Store with that account.")
        #expect(present.spoken == [try #require(license.problem)])
        store.elsewhere = [store.purchase(of: .full)]
        await license.restore()
        #expect(license.problem == nil)
        #expect(license.document?.state == .licensed)
    }

    @Test("Only a value that Apple has signed counts")
    func verified() {
        #expect(VerificationResult<Int>.verified(1).verified == 1)
        #expect(VerificationResult<Int>.unverified(1, .invalidSignature).verified == nil)
    }

    // MARK: The other builds

    /// The deriba program with this license.
    private func retro(state: String, locked: [String] = [], end: Int = 0, email: String = "") throws -> Retro {
        let document = try JSONSerialization.data(withJSONObject: [
            "state": state, "locked": locked, "trial_ends_unix_seconds": end, "email": email,
        ])
        return Retro(runner: RunnerWithAnswers { command in command.arguments.first == "license" ? document : nil })
    }

    @Test("Without the App Store, deriba decides what is locked", arguments: [
        ("unlimited", nil), ("company", "You can use all features of Deriba while this Mac is connected to your company."),
        ("licensed", "You have the full version of Deriba, which was purchased with the e-mail address anna@example.com."), ("of a later version", nil),
    ])
    func statesOfRetro(state: String, summary: String?) async throws {
        let license = license(retro: try retro(state: state, email: "anna@example.com"))
        await license.read()
        #expect(license.summary == summary)
        #expect(!license.isForSale)
        #expect(license.allows(.automatic))
    }

    @Test("After the trial, deriba locks four functions")
    func expired() async throws {
        let locked = ["history", "report", "automatic", "box", "of a later version"]
        let license = license(retro: try retro(state: "expired", locked: locked, end: 1_798_300_000))
        await license.read()
        #expect(license.isForSale)
        #expect(license.functions.allSatisfy { function in !license.allows(function) })
        #expect(license.functions.count == 4)
        #expect(license.summary == "Your trial of the full version has ended. From now on, Deriba asks for your permission before all repairs.")
    }

    @Test("A trial that has not begun has no date")
    func trialBeforeRecorder() async throws {
        let functions = Format.list([
            "measurements older than 24 hours", "the report for your internet provider", "automatic repairs",
            "questions in your own words", "automatic explanations by Claude or ChatGPT",
        ])
        let license = license(retro: try retro(state: "trial"))
        await license.read()
        #expect(license.summary == "You can use all features of Deriba free of charge for 14 days after the first start of the recorder. Afterwards, \(functions) require the full version.")
    }

    @Test("A fault of deriba locks nothing")
    func fault() async throws {
        let runner = RunnerWithAnswers { command in
            throw RetroFailure(sentence: "Broken")
        }
        let license = license(retro: Retro(runner: runner))
        await license.read()
        #expect(license.document == nil)
        #expect(license.allows(.history))
    }

    @Test("A key that an e-mail has broken into lines still works, and a wrong one says why it does not")
    func key() async throws {
        #expect(RetroCommand.addLicense(key: "--json") == RetroCommand(["license", "add", "-"], input: "--json\n"))
        let license = license()
        await license.read()
        #expect(license.document?.state == .trial)
        await license.add(key: "somebody@example.com")
        #expect(license.problem == "The license key is not valid. Copy the whole key, which begins with DRB1, from the e-mail")
        #expect(license.document?.state == .trial)
        await license.add(key: " DRB1.abc\r\ndef.ghi\n")
        #expect(license.problem == nil)
        #expect(license.document?.state == .licensed)
        #expect(present.spoken == [
            "The license key is not valid. Copy the whole key, which begins with DRB1, from the e-mail",
            "You have the full version of Deriba, which was purchased with the e-mail address anna@example.com.",
        ])
    }

    @Test("A key reaches deriba without its line breaks")
    func wholeKey() async throws {
        let commands = Mutex<[RetroCommand]>([])
        let runner = RunnerWithAnswers { command in
            commands.withLock { commands in commands.append(command) }
            return nil
        }
        await license(retro: Retro(runner: runner)).add(key: " DRB1.abc\r\ndef.ghi\n")
        #expect(commands.withLock(\.self).first == .addLicense(key: "DRB1.abcdef.ghi"))
    }

    // MARK: Links

    @Test("Only a link to a license has a key", arguments: [
        ("deriba://license/DRB1.eyJ-_0.aB-_9", "DRB1.eyJ-_0.aB-_9"), ("deriba://license", nil), ("deriba://license/", nil),
        ("deriba://license/a/b", nil), ("deriba://other/DRB1.a.b", nil), ("https://license/DRB1.a.b", nil),
        ("deriba://license/DRB1.a%00.b", nil), ("deriba://license/DRB1.a%20.b", nil),
    ])
    func keyInLink(link: String, key: String?) throws {
        #expect(License.key(in: try #require(URL(string: link))) == key)
        #expect(License.key(in: try #require(URL(string: "deriba://license/" + String(repeating: "a", count: 5_000)))) == nil)
    }

    @Test("A link from the e-mail adds the license and shows the result, but never in the App Store app", arguments: [false, true])
    func openLink(isFromAppStore: Bool) async throws {
        try await withApp(script: """
            cd "$XDG_STATE_HOME"
            [ "$2" = add ] && cat > key && exit
            [ -e key ] && echo '{"state": "licensed", "locked": [], "email": "", "trial_ends_unix_seconds": 0}'
            """, store: isFromAppStore ? store : nil) { app, folder in
            await app.open(try #require(URL(string: "deriba://license/DRB1.a.b")))
            let key = try? String(contentsOf: folder.appending(path: "key"), encoding: .utf8)
            #expect(key == (isFromAppStore ? nil : "DRB1.a.b\n"))
            #expect(app.navigation.sheet == (isFromAppStore ? nil : .fullVersion(nil)))
            #expect(app.license.document?.state == (isFromAppStore ? nil : .licensed))
        }
    }

    @Test("A link does not replace a license, but it replaces one that deriba cannot read", arguments: ["anna@example.com", ""])
    func linkWithLicense(email: String) async throws {
        try await withApp(script: """
            [ "$2" = add ] && cat > "$XDG_STATE_HOME/key" && exit
            echo '{"state": "licensed", "locked": [], "email": "\(email)", "trial_ends_unix_seconds": 0}'
            """) { app, folder in
            await app.open(try #require(URL(string: "deriba://license/DRB1.a.b")))
            #expect(FileManager.default.fileExists(atPath: folder.appending(path: "key").path) == email.isEmpty)
            #expect(app.navigation.sheet == .fullVersion(nil))
        }
    }

    @Test("A link waits until the person has finished a note", .stopsHang)
    func linkDuringNote() async throws {
        let app = AppModel(arguments: [AppModel.demonstrationArgument], defaults: MemoryDefaults())
        app.navigation.sheet = .note
        let link = try #require(URL(string: "deriba://license/DRB1.a.b"))
        let opening = Task { await app.open(link) }
        try await Task.sleep(for: .milliseconds(50))
        #expect(app.navigation.sheet == .note)
        app.navigation.sheet = nil
        await opening.value
        #expect(app.navigation.sheet == .fullVersion(nil))
        #expect(app.license.document?.state == .licensed)
    }

    // MARK: The time window

    @Test("After the trial, a longer time window opens the offer, and the graphs keep the last 24 hours")
    func timeWindows() async throws {
        store.known = [store.purchase(of: .trial)]
        let license = license(store: store), navigation = Navigation(license: license)
        await license.read()
        navigation.show(.last(.sevenDays))
        #expect(navigation.timeWindow == .last(.sevenDays))
        #expect(navigation.sheet == nil)

        // The sheet does not open automatically at the end of the trial.
        present.now += 30 * 86_400
        await license.read()
        #expect(navigation.timeWindow == .last(.oneDay))
        #expect(navigation.sheet == nil)

        let now = Date.now
        for window in [TimeWindow.last(.thirtyDays), .between(now - 3 * 86_400, now - 2 * 86_400)] {
            navigation.show(window)
            #expect(navigation.sheet == .fullVersion(.history))
            #expect(navigation.timeWindow == .last(.oneDay))
            navigation.sheet = nil
        }
        for window in [TimeWindow.last(.oneHour), .between(now - 7_200, now - 3_600), .last(.oneDay)] {
            navigation.show(window)
            #expect(navigation.sheet == nil)
            #expect(navigation.timeWindow == window)
        }
        // The start of the last 24 hours is a valid time, although the time window around it begins earlier.
        navigation.showMoment(now - 86_400, now: now)
        #expect(navigation.timeWindow.span == nil)
        #expect(navigation.sheet == nil)
        navigation.leaveMoment()
        #expect(navigation.timeWindow == .last(.oneDay))
        navigation.showLive()
        #expect(navigation.isLive)
    }

    @Test("The purchase brings back the time window from the time of the trial")
    func timeWindowAfterPurchase() async throws {
        store.known = [store.purchase(of: .trial)]
        let license = license(store: store), navigation = Navigation(license: license)
        await license.read()
        navigation.show(.last(.thirtyDays))
        present.now += 30 * 86_400
        await license.read()
        #expect(navigation.timeWindow == .last(.oneDay))
        await license.buy(.full)
        #expect(navigation.timeWindow == .last(.thirtyDays))
    }
}

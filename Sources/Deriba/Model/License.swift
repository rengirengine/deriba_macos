import Foundation
import Observation

/// Determines which functions of the app are locked. No other part of the app decides this.
///
/// In the App Store app, the state follows from the purchases. In other builds, `deriba license` reports it.
@MainActor
@Observable
final class License {
    /// Nil before the first result and while the license cannot be read. Nothing is locked in that case, so
    /// that an error never blocks a customer.
    private(set) var document: LicenseDocument?
    /// The price of the full version, or nil until the App Store has reported it.
    private(set) var price: String?
    private(set) var problem: String?
    /// True while a purchase is waiting for the approval of a parent or guardian.
    private(set) var isWaiting = false
    private(set) var isBusy = false

    @ObservationIgnored private let retro: Retro
    /// Nil in builds outside the App Store.
    @ObservationIgnored private let store: (any Store)?
    @ObservationIgnored private var purchases: [UInt64: StorePurchase] = [:]
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let speak: @MainActor (String) -> Void
    @ObservationIgnored private var following: Task<Void, Never>?

    static let priceOnWebsite = "$19.99"
    nonisolated static let daysOfTrial = 14

    init(
        retro: Retro, store: (any Store)? = nil, defaults: UserDefaults = .standard, now: @escaping () -> Date = { .now },
        speak: @escaping @MainActor (String) -> Void = VoiceOver.speak
    ) {
        self.retro = retro
        self.store = store
        self.defaults = defaults
        self.now = now
        self.speak = speak
        price = store == nil ? Self.priceOnWebsite : nil
        if let data = defaults.data(forKey: Preferences.purchasesKey), let known = try? JSONDecoder().decode([StorePurchase].self, from: data) {
            purchases = Dictionary(known.map { purchase in (purchase.id, purchase) }) { first, _ in first }
        }
    }

    var isFromAppStore: Bool { store != nil }

    func allows(_ function: LockedFunction) -> Bool {
        document?.locked.contains(function) != true
    }

    /// deriba itself locks the questions to a language model, but not instructions such as "allow the VPN again". The
    /// deriba in the App Store app does not know the purchases, so the app must report a missing purchase.
    var isUnlicensedStoreApp: Bool {
        isFromAppStore && !allows(.box)
    }

    /// The functions that require the full version after the trial. The App Sandbox does not permit automatic
    /// repairs, so the App Store app does not list them.
    var functions: [LockedFunction] {
        isFromAppStore ? [.history, .report, .box] : [.history, .report, .automatic, .box]
    }

    /// The features of the full version as elements of a sentence, without one that the sentence already names. The
    /// App Store app does not explain problems with Claude or ChatGPT automatically.
    func features(without named: LockedFunction? = nil) -> String {
        let phrases = functions.filter { function in function != named }.map(\.phrase)
        return Format.list(isFromAppStore ? phrases : phrases + ["automatic explanations by Claude or ChatGPT"])
    }

    var isForSale: Bool {
        [.beforeTrial, .trial, .expired].contains(document?.state)
    }

    /// The state of the license in one or two sentences, or nil if the build has no limits or the state is
    /// unknown.
    var summary: String? {
        guard let document else {
            return nil
        }
        if isWaiting {
            return "The App Store will complete your request after a parent or guardian has approved it."
        }
        switch document.state {
        case .unlimited:
            return nil
        case .beforeTrial:
            return "You can try all features of Deriba free of charge for \(Self.daysOfTrial) days."
        case .trial:
            return sentenceAboutTrial(document) + " Afterwards, \(features()) require the full version."
        case .licensed:
            return "You have the full version of Deriba" + (document.email.isEmpty ? "." : ", which was purchased with the e-mail address \(document.email).")
        case .company:
            return "You can use all features of Deriba while this Mac is connected to your company."
        case .expired:
            return "Your trial of the full version has ended." + (allows(.automatic) ? "" : " From now on, Deriba asks for your permission before all repairs.")
        }
    }

    /// A shorter `summary` for a page that already lists the functions of the full version.
    var summaryBesideFunctions: String? {
        guard let document, document.state == .trial, !isWaiting else {
            return summary
        }
        return sentenceAboutTrial(document)
    }

    private func sentenceAboutTrial(_ document: LicenseDocument) -> String {
        document.endOfTrial.map { end in "You can use all features of Deriba free of charge until \(Format.dayAndTimeInSentence(end))." }
            ?? "You can use all features of Deriba free of charge for \(Self.daysOfTrial) days after the first start of the recorder."
    }

    // MARK: Following the license

    func start() {
        guard following == nil else {
            return
        }
        following = Task {
            async let time: Void = self.followTime()
            async let store: Void = self.followStore()
            _ = await (time, store)
        }
    }

    /// Reads the license when the trial ends and at least once an hour, because the user can also add a
    /// license in the terminal.
    private func followTime() async {
        while !Task.isCancelled {
            await read()
            let rest = document?.endOfTrial?.timeIntervalSince(now()) ?? 3_600
            try? await Task.sleep(for: .seconds(min(max(rest, 1), 3_600)))
        }
    }

    private func followStore() async {
        guard let store else {
            return
        }
        for await purchase in store.changes() {
            let earlier = document?.state
            take([purchase])
            if let earlier, earlier != document?.state {
                summary.map(speak)
            }
        }
    }

    func read() async {
        if let store {
            take(await store.purchases())
        } else if let present = try? await retro.license() {
            document = present
        }
    }

    /// Merges the new purchases into the known ones. A purchase that is missing in an answer stays valid,
    /// because the App Store can omit a recent purchase or return an empty list. Only a refund removes a
    /// purchase. The result is stored for the next launch.
    private func take(_ news: [StorePurchase]) {
        for purchase in news {
            if purchase.isRevoked {
                purchases[purchase.id] = nil
            } else if purchases.updateValue(purchase, forKey: purchase.id) == nil {
                isWaiting = false
            }
        }
        let real = purchases.values.filter { purchase in !purchase.isTest }
        defaults.set(try? JSONEncoder().encode(real), forKey: Preferences.purchasesKey)
        document = LicenseDocument(purchases: purchases.values, locks: functions, now: now())
    }

    // MARK: Buying

    /// The page that offers the trial must state the price of the full version.
    func readPrice() async {
        guard let store, price == nil else {
            return
        }
        await act(speaksResult: false) {
            price = try await store.priceOfFullVersion()
            if price == nil {
                throw StoreFailure.notForSale
            }
        }
    }

    func buy(_ product: StoreProduct) async {
        guard let store else {
            return
        }
        await act {
            if let purchase = try await store.buy(product) {
                take([purchase])
            } else {
                isWaiting = true
            }
        }
    }

    /// Restores a purchase from another Mac or from an earlier installation.
    func restore() async {
        guard let store else {
            return
        }
        await act {
            try await store.synchronize()
            await read()
            if document?.state != .licensed {
                throw StoreFailure.nothingToRestore
            }
        }
    }

    /// Stores the key from the purchase email. Email programs can insert line breaks, which are removed.
    func add(key: String) async {
        await act {
            try await retro.addLicense(key: key.filter { character in !character.isWhitespace })
            await read()
        }
    }

    /// Runs one change at a time. VoiceOver announces the result unless the user canceled.
    private func act(speaksResult: Bool = true, _ change: () async throws -> Void) async {
        guard !isBusy else {
            return
        }
        isBusy = true
        problem = nil
        defer { isBusy = false }
        do {
            try await change()
            if speaksResult {
                summary.map(speak)
            }
        } catch is CancellationError {
            // The user canceled, so there is no problem to report.
        } catch {
            problem = error.sentenceForUser
            problem.map(speak)
        }
    }

    /// Call this after the user has read the result. The App Store does not report that a parent or guardian
    /// declined a purchase, so `isWaiting` would otherwise remain true.
    func forgetResult() {
        problem = nil
        isWaiting = false
    }

    /// Returns the key of a link such as deriba://license/DRB1.…, which the purchase email and the shop
    /// contain. Any website can open such a link, so the format is checked strictly.
    static func key(in link: URL) -> String? {
        guard link.scheme == "deriba", link.host() == "license", link.pathComponents.count == 2,
              link.lastPathComponent.wholeMatch(of: /[A-Za-z0-9._-]{1,4096}/) != nil else {
            return nil
        }
        return link.lastPathComponent
    }
}

private extension LicenseDocument {
    /// Derives the license of the App Store app from its purchases. The trial begins with the first trial
    /// purchase.
    init(purchases: some Collection<StorePurchase>, locks functions: [LockedFunction], now: Date) {
        let trials = purchases.filter { purchase in purchase.product == .trial }
        let end = trials.map(\.date).min()?.addingTimeInterval(Double(License.daysOfTrial) * 86_400)
        let state: State = if purchases.contains(where: { purchase in purchase.product == .full }) {
            .licensed
        } else if let end {
            now < end ? .trial : .expired
        } else {
            .beforeTrial
        }
        let isLocked = state == .beforeTrial || state == .expired
        self.init(state: state, trialEnds: end ?? Date(timeIntervalSince1970: 0), email: "", locked: isLocked ? functions : [])
    }
}

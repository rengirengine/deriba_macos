import SwiftUI

/// The functions and the price of the full version, with the buttons to buy it.
///
/// The App Store app must also show this sheet before the trial begins (guideline 3.1.1 of App Review).
struct FullVersionSheet: View {
    /// The locked function that the user clicked, or nil if the user opened the sheet in the settings.
    var function: LockedFunction?
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let license = app.license
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            ForEach(sentences, id: \.self) { sentence in
                SentenceText(sentence)
            }
            if license.isForSale, !license.isFromAppStore {
                LicenseKeyField()
            }
            if let problem = license.problem {
                ProblemLabel(problem)
            }
            HStack {
                if license.isForSale, license.isFromAppStore {
                    Button("Restore Purchases") {
                        Task { await license.restore() }
                    }
                    .buttonStyle(.link)
                    .disabled(license.isBusy)
                }
                Spacer()
                if license.isBusy {
                    ProgressView()
                        .controlSize(.small)
                }
                if license.isForSale {
                    Button("Not Now", role: .cancel) {
                        dismiss()
                    }
                    .keyboardShortcut(.cancelAction)
                    if license.isFromAppStore {
                        StoreButtons()
                    } else if let shop = WebsitePages.ofThisBuild(isFromAppStore: false)?.shop {
                        Link("Buy on the Website", destination: shop)
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    Button("Done") {
                        dismiss()
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(24)
        .frame(width: 540)
        .task {
            await license.read()
            await license.readPrice()
        }
        .onDisappear {
            license.forgetResult()
        }
    }

    private var title: String {
        switch app.license.document?.state {
        case .beforeTrial: "Try the Full Version"
        case .trial, .expired: "Buy the Full Version"
        case .unlimited, .licensed, .company, nil: "Full Version"
        }
    }

    private var sentences: [String] {
        let license = app.license
        guard license.isForSale else {
            return [license.summary ?? "You can use all features in this copy of Deriba without a license."]
        }
        let isBeforeTrial = license.document?.state == .beforeTrial
        let hasEnded = license.document?.state == .expired
        // Before the trial, the list must contain all features, including the clicked one.
        let features = license.features(without: hasEnded ? function : nil)
        return [
            function?.sentence,
            isBeforeTrial && !license.isWaiting
                ? "You can use all features of Deriba free of charge for \(License.daysOfTrial) days. The App Store does not charge you when the trial ends." : license.summaryBesideFunctions,
            hasEnded
                ? "The full version \(function == nil ? "includes" : "also includes") \(features)."
                : "After the trial, \(features) require the full version.",
            "The recording, the live graphs, the measurements of the last 24 hours and the repairs that you start yourself remain free of charge. Deriba does not delete your older measurements.",
            license.price.map { price in "The full version costs \(price) once, without a subscription." },
        ].compactMap(\.self)
    }
}

/// The buttons for the trial and the purchase in the App Store. They appear only when the price is known,
/// because the user must see it first.
private struct StoreButtons: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let license = app.license
        let isBeforeTrial = license.document?.state == .beforeTrial
        if let price = license.price {
            Group {
                Button("Buy for \(price)") {
                    Task { await license.buy(.full) }
                }
                .keyboardShortcut(isBeforeTrial ? nil : .defaultAction)
                if isBeforeTrial {
                    Button("Start Free Trial") {
                        Task { await license.buy(.trial) }
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .disabled(license.isBusy)
        } else if !license.isBusy {
            Button("Try Again") {
                Task { await license.readPrice() }
            }
            .keyboardShortcut(.defaultAction)
        }
    }
}

/// Opens the sheet of the full version, which begins with the locked function unless `function` is nil.
struct FullVersionButton: View {
    let function: LockedFunction?
    @Environment(AppModel.self) private var app

    var body: some View {
        Button("Full Version…") {
            app.navigation.sheet = .fullVersion(function)
        }
    }
}

/// The field for the license key from the e-mail about the purchase.
struct LicenseKeyField: View {
    @Environment(AppModel.self) private var app
    @State private var key = ""

    var body: some View {
        HStack {
            TextField("License Key", text: $key, prompt: Text("Paste the license key from the e-mail about your purchase"))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .onSubmit(add)
                .onChange(of: key) { previous, present in
                    // Only a paste adds several characters at once. It contains the complete key.
                    if present.count > previous.count + 1 {
                        add()
                    }
                }
            Button("Add", action: add)
                .disabled(key.isEmpty)
        }
        .disabled(app.license.isBusy)
    }

    private func add() {
        guard !key.isEmpty else {
            return
        }
        Task { await app.license.add(key: key) }
    }
}

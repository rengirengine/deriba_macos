import SwiftUI

/// The trial and the full version. Empty in a build without limits.
struct LicenseSettings: View {
    @Environment(AppModel.self) private var app
    @State private var showsOffer = false

    var body: some View {
        let license = app.license
        if let summary = license.summary {
            Section {
                LabeledContent {
                    if license.isForSale {
                        Button(license.document?.state == .beforeTrial ? "Try or Buy…" : "Buy…") {
                            showsOffer = true
                        }
                    }
                } label: {
                    Text("Full Version")
                    Text(summary)
                }
                if license.isForSale, !license.isFromAppStore {
                    LicenseKeyField()
                    if let problem = license.problem {
                        ProblemLabel(problem)
                    }
                }
            }
            .task {
                await license.read()
            }
            .sheet(isPresented: $showsOffer) {
                FullVersionSheet()
            }
        }
    }
}

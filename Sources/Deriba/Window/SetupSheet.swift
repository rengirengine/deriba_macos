import SwiftUI

/// The results of the setup check, which covers the files, the network, the notifications and the recorder.
/// Commands that the deriba program recommends appear as buttons.
struct SetupSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    /// Each click on "Check Again" increases this number. The new ID makes `Loaded` run the check again.
    @State private var checkCount = 1

    var body: some View {
        Loaded(id: "setup \(checkCount)", usesTimeWindow: false) { retro, _ in
            try await retro.checkSetup()
        } content: { state in
            VStack(alignment: .leading, spacing: 12) {
                Text(title(for: state))
                    .font(.headline)
                if let problem = app.recorder.problem ?? app.recorder.problemOfLoginService {
                    ProblemLabel(problem)
                }
                LoadStateView(state: state, progressTitle: "Checking the setup of Deriba…") { report in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            ForEach(report.sections) { section in
                                SetupSection(section: section)
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .background(.background.secondary, in: .rect(cornerRadius: 6))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack {
                    if let report = state.value {
                        CopyButton(text: report.text)
                            .help("Copy the results of all checks as text")
                        Button("Check Again") {
                            checkCount += 1
                        }
                    }
                    Spacer()
                    Button("Done") {
                        dismiss()
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .scenePadding()
            .frame(width: 560)
            .frame(minHeight: 320, idealHeight: 520, maxHeight: 520)
        }
        // The sheet has shown the problem, so the alert of the main window must not repeat it.
        .onDisappear {
            app.recorder.dismissProblem()
        }
    }

    private func title(for state: LoadState<SetupReport>) -> String {
        guard let report = state.value else {
            return "Setup Check"
        }
        return report.problemCount == 0
            ? "Deriba Did Not Find Problems in the Setup"
            : "Deriba Found \(Format.count(report.problemCount, "Problem", "Problems")) in the Setup"
    }
}

private struct SetupSection: View {
    let section: SetupReport.Section

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(section.title)
                .fontWeight(.semibold)
                .accessibilityAddTraits(.isHeader)
            ForEach(Array(section.checks.enumerated()), id: \.offset) { _, check in
                Label {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(check.lines.enumerated()), id: \.offset) { _, line in
                            SentenceText(SentenceText.complete(Advice([line]).sentences.joined(separator: " ")))
                        }
                        AdviceButtons(Advice(check.lines).actions)
                    }
                } icon: {
                    Image(systemName: check.state.symbolName)
                        .foregroundStyle(check.state.color)
                        .accessibilityLabel(check.state.title)
                }
            }
            ForEach(Advice(section.notes).sentences, id: \.self) { note in
                SentenceText(note)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
    }
}

extension SetupReport.State {
    var title: String {
        switch self {
        case .ok: "OK"
        case .absent: "Not set up"
        case .problem: "Problem"
        }
    }

    var symbolName: String {
        switch self {
        case .ok: "checkmark.circle.fill"
        case .absent: "minus.circle"
        case .problem: "xmark.octagon.fill"
        }
    }

    var color: Color {
        switch self {
        case .ok: .green
        case .absent: .secondary
        case .problem: .red
        }
    }
}

import SwiftUI

/// The card on the Overview page: the current problem, the button that repairs it and the button that undoes
/// a repair. The texts come from the deriba program (`CardDocument`).
struct CardView: View {
    /// The width of the column with the symbol. Views below the card use it as their leading padding.
    static let widthOfSymbol: CGFloat = 48

    let card: CardDocument
    @Environment(AppModel.self) private var app
    @State private var showsReasons = false

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            symbol
                .frame(width: 34)
                .frame(width: Self.widthOfSymbol, alignment: .leading)
            VStack(alignment: .leading, spacing: 10) {
                SentenceText(card.headline, font: .title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                if !card.result.isEmpty {
                    SentenceText(card.result)
                }
                if !card.advice.isEmpty {
                    AdviceView([card.advice])
                }
                if let problem = app.repairer.problem {
                    ProblemLabel(problem)
                }
                buttons
                if !card.risk.isEmpty {
                    SentenceText(card.risk, font: .callout)
                        .foregroundStyle(.secondary)
                }
                if let question = app.repairer.question {
                    CardQuestion(question: question)
                }
                if !card.sentenceOfTip.isEmpty {
                    SentenceText(card.sentenceOfTip, font: .callout)
                        .foregroundStyle(.secondary)
                }
                if showsReasons {
                    CardReasons(reasons: card.why, diagnosis: app.monitor.diagnosis)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            // Limits the lines to about 100 characters, as in the captions of the graphs.
            .frame(maxWidth: 680, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var symbol: some View {
        if app.repairer.isBusy || card.state == .working {
            ProgressView()
                .controlSize(.regular)
        } else {
            Image(systemName: card.severity.symbolName)
                .font(.largeTitle)
                .foregroundStyle(card.severity.color)
                .accessibilityLabel(card.severity.title)
        }
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            if let progress = app.repairer.progress {
                Text(progress)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            } else {
                if let action = card.action {
                    Button(action.label) {
                        Task { await app.repairer.fix() }
                    }
                    .buttonStyle(.borderedProminent)
                    .help(action.needsHelper
                        ? "macOS asks once for the password of an administrator so that Deriba can install its helper, a small background program that makes repairs"
                        : "")
                }
                if let undo = card.undo {
                    Button(undo.label) {
                        Task { await app.repairer.undo(undo) }
                    }
                }
            }
            Button(showsReasons ? "Hide Reasons" : "Show Reasons") {
                showsReasons.toggle()
            }
            .buttonStyle(.link)
        }
    }
}

/// A question with the buttons Yes and No, for example whether Deriba may repair problems automatically.
struct CardQuestion: View {
    let question: CardDocument.Question
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            SentenceText(question.text)
            Button("Yes") {
                if question.isAboutAutomaticRepairs, !app.license.allows(.automatic) {
                    app.navigation.sheet = .fullVersion(.automatic)
                } else {
                    Task { await app.repairer.answer(question, isYes: true) }
                }
            }
            Button("No") {
                Task { await app.repairer.answer(question, isYes: false) }
            }
        }
        .disabled(app.repairer.isBusy || app.recorder.isBusy)
    }
}

/// The reasons for the card and the advice of the diagnosis, shown after a click on "Show Reasons".
private struct CardReasons: View {
    let reasons: [String]
    let diagnosis: DiagnoseDocument?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            AdviceView(reasons)
            if let diagnosis {
                AdviceView(diagnosis.advice)
                Text("Deriba used the measurements from \(Format.time(diagnosis.windowStart)) to \(Format.time(diagnosis.windowEnd)) for this diagnosis.")
                    .font(.callout)
            }
        }
        .textSelection(.enabled)
    }
}

/// The repairs since midnight, the latest first.
struct RepairedToday: View {
    let lines: [CardDocument.RepairedLine]
    /// The Events page lists all repairs.
    private let largestCount = 5

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Repaired Today")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            ForEach(Array(lines.prefix(largestCount).enumerated()), id: \.offset) { _, line in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(Format.time(line.unixSeconds))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    SentenceText(line.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

extension CardDocument {
    var severity: Severity {
        switch state {
        case .open, .working: isBroken ? .down : .degraded
        case .quiet, .done, .undone: isBroken ? .down : .ok
        }
    }
}

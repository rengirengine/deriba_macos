import SwiftUI

/// Shows a sentence of deriba. The parts between backticks are commands or settings and have a monospaced
/// font.
///
/// The sentences are not Markdown. Names such as `_gateway` and sections such as `*** Targets ***` must keep
/// all of their characters.
struct SentenceText: View {
    let sentence: String
    var font: Font = .body

    init(_ sentence: String, font: Font = .body) {
        self.sentence = sentence
        self.font = font
    }

    var body: some View {
        Text(Self.attributed(sentence, font: font))
            .font(font)
    }

    static func attributed(_ sentence: String, font: Font = .body) -> AttributedString {
        parts(of: sentence).reduce(into: AttributedString()) { result, part in
            var text = AttributedString(part.text)
            if part.isCode {
                text.font = font.monospaced()
            }
            result += text
        }
    }

    /// Splits a sentence at its backticks into text and code.
    static func parts(of sentence: String) -> [(text: String, isCode: Bool)] {
        sentence.split(separator: "`", omittingEmptySubsequences: false).enumerated().map { index, part in
            (String(part), index % 2 == 1)
        }
    }
}

extension SentenceText {
    /// Turns an error message of deriba into a complete sentence. Some fields, such as `history_problem`,
    /// begin with a lowercase letter and have no period, because deriba prints them after "deriba: " in the
    /// terminal.
    nonisolated static func complete(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = trimmed.last else {
            return trimmed
        }
        let sentence = trimmed.prefix(1).uppercased() + trimmed.dropFirst()
        return ".!?…:".contains(last) ? sentence : sentence + "."
    }
}

/// A sentence about a problem, with a warning symbol.
struct ProblemLabel: View {
    let problem: String

    init(_ problem: String) {
        self.problem = problem
    }

    var body: some View {
        Label {
            SentenceText(SentenceText.complete(problem))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                // VoiceOver finds selectable text of SwiftUI twice, and one of the two elements would keep an
                // earlier problem (macOS 27.0). A new identity replaces both.
                .id(problem)
        } icon: {
            Image(systemName: "exclamationmark.triangle")
        }
    }
}

/// The advice of a diagnosis, with a button for each action.
struct AdviceView: View {
    let advice: Advice

    init(_ advice: [String]) {
        self.advice = Advice(advice)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(advice.sentences, id: \.self) { sentence in
                SentenceText(sentence)
                    .fixedSize(horizontal: false, vertical: true)
            }
            AdviceButtons(advice.actions)
        }
    }
}

struct AdviceButtons: View {
    let actions: [AdvisedAction]
    @Environment(AppModel.self) private var app

    init(_ actions: [AdvisedAction]) {
        self.actions = actions
    }

    var body: some View {
        if !actions.isEmpty {
            HStack {
                ForEach(actions.map(app.offered), id: \.self) { action in
                    Button(action.title) {
                        app.perform(action)
                    }
                    .disabled(app.recorder.isBusy && (action == .startRecording || action == .startAtLogin))
                }
            }
        }
    }
}

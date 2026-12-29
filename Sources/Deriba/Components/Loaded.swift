import SwiftUI

/// The state of a document that a view loads from deriba.
enum LoadState<Value> {
    case loading
    case loaded(Value)
    /// The error message for the user.
    case failed(String)

    var value: Value? {
        if case .loaded(let value) = self {
            return value
        }
        return nil
    }
}

/// Loads a document from deriba and keeps it up to date.
///
/// The document is loaded again when the time window changes, when a new row of the window is complete
/// (`TimeWindow.endOfNewestRow`), and when the monitor reports an event or a new location. The previous
/// document remains visible in the meantime.
///
/// `content` returns one view, or no view if there is nothing to show.
struct Loaded<Value: Sendable, Content: View>: View {
    /// Identifies the request. The document is loaded again when this value changes.
    let id: String
    var usesTimeWindow = true
    /// While true, the view keeps its current document.
    var isPaused = false
    let load: @MainActor (Retro, TimeWindow) async throws -> Value
    @ViewBuilder let content: (LoadState<Value>) -> Content

    @Environment(AppModel.self) private var app
    @State private var state = LoadState<Value>.loading

    var body: some View {
        // SwiftUI does not run a task on content without a view. The stack always exists, so the task also
        // starts while the content is empty.
        ZStack {
            content(state)
        }
        .task(id: isPaused ? nil : request) {
            if !isPaused {
                await loadNow()
            }
        }
    }

    private struct Request: Hashable {
        let id: String
        let window: TimeWindow
        let endOfNewestRow: Date?
        let generation: Int
    }

    private var window: TimeWindow {
        usesTimeWindow ? app.navigation.timeWindow : .standard
    }

    private var request: Request {
        Request(
            id: id,
            window: window,
            endOfNewestRow: app.monitor.measuredUntil.map(window.endOfNewestRow),
            generation: app.monitor.generation
        )
    }

    private func loadNow() async {
        do {
            let value = try await load(app.retro, window)
            if !Task.isCancelled {
                state = .loaded(value)
            }
        } catch {
            if !Task.isCancelled {
                state = .failed(error.sentenceForUser)
            }
        }
    }
}

/// Shows the content of a loaded document, a progress indicator while it loads, or the error message if
/// loading failed.
struct LoadStateView<Value, Content: View>: View {
    let state: LoadState<Value>
    /// The text below the progress indicator, for commands that take a long time.
    var progressTitle: String?
    var progressSize = ControlSize.regular
    @ViewBuilder let content: (Value) -> Content

    var body: some View {
        switch state {
        case .loading:
            ProgressView {
                if let progressTitle {
                    Text(progressTitle)
                }
            }
            .controlSize(progressSize)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let sentence):
            Notice(symbolName: "exclamationmark.triangle", text: sentence)
        case .loaded(let value):
            content(value)
        }
    }
}

/// A message in place of content that could not be shown.
///
/// Sentences that recommend a command are omitted if the app has a button for it (`Advice`). The Overview
/// page shows this button.
struct Notice: View {
    let symbolName: String
    let text: String

    private var sentence: String {
        let sentences = Advice([text]).sentences
        return SentenceText.complete(sentences.isEmpty ? text : sentences.joined(separator: " "))
    }

    var body: some View {
        Label {
            SentenceText(sentence)
        } icon: {
            Image(systemName: symbolName)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(12)
        .help(sentence)
    }
}

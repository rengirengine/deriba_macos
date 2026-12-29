import SwiftUI

/// Adds a note of the user to the event log, such as "restarted the router". The graphs mark the time of the
/// note.
struct NoteSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var problem: String?
    @State private var isAdding = false
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add a Note")
                .font(.headline)
            Text("Deriba stores the note with the current time in the event log and marks this time in the graphs.")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Note", text: $text, prompt: Text("Restarted the router"))
                .labelsHidden()
                .focused($isFocused)
                .onSubmit(add)
            if let problem {
                ProblemLabel(problem)
            }
        }
        .scenePadding()
        .frame(width: 440)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    dismiss()
                }
                .disabled(isAdding)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Add Note", action: add)
                    .disabled(note.isEmpty || isAdding)
            }
        }
        // Closing the sheet would not cancel the note.
        .interactiveDismissDisabled(isAdding)
        .onAppear {
            isFocused = true
        }
    }

    private var note: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func add() {
        let note = self.note
        guard !note.isEmpty, !isAdding else {
            return
        }
        isAdding = true
        Task {
            defer { isAdding = false }
            do {
                _ = try await app.retro.note(note)
                await app.monitor.read(storedDataChanged: true)
                dismiss()
            } catch {
                problem = error.sentenceForUser
                VoiceOver.speak(error.sentenceForUser)
            }
        }
    }
}

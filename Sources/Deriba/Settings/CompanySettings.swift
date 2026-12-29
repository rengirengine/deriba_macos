import SwiftUI

/// The connection to a company, which can start repairs on this Mac and prohibit them.
struct CompanySettings: View {
    @Environment(AppModel.self) private var app
    @State private var company: CompanyDocument?
    /// The reason why deriba could not read the connection to the company.
    @State private var problemOfCompany: String?
    @State private var connects = false
    @State private var problem: String?

    var body: some View {
        Section {
            LabeledContent {
                if company?.isConnected == true {
                    Button("Disconnect") {
                        Task {
                            do {
                                problem = nil
                                try await app.retro.disconnectCompany()
                            } catch {
                                problem = error.sentenceForUser
                                VoiceOver.speak(error.sentenceForUser)
                            }
                            await read()
                        }
                    }
                } else {
                    Button("Connect…") {
                        connects = true
                    }
                    .disabled(company == nil && problemOfCompany == nil)
                }
            } label: {
                Text("Company")
                if problemOfCompany == nil {
                    Text(description)
                }
            }
            if company?.isConnected == true, !app.monitor.isRecording {
                LabeledContent("Your company does not receive data while the recording is stopped.") {
                    AdviceButtons([.startRecording])
                }
                if let problem = app.recorder.problem {
                    ProblemLabel(problem)
                }
            }
            if let problem = problem ?? problemOfCompany {
                ProblemLabel(problem)
            }
        }
        .task {
            await read()
        }
        .sheet(isPresented: $connects) {
            ConnectCompanySheet {
                await read()
            }
        }
    }

    private var description: String {
        guard let company, company.isConnected else {
            return "If your company uses Deriba, its administrator can send you a link that connects this Mac."
        }
        let connection = "This Mac is connected to \(company.company)."
        return company.lastContact.map { contact in
            "\(connection) Deriba last contacted the server of this company \(Format.dayAndTimeInSentence(contact))."
        } ?? connection
    }

    private func read() async {
        do {
            company = try await app.retro.company()
            problemOfCompany = nil
        } catch {
            company = nil
            problemOfCompany = error.sentenceForUser
        }
        // The connection to a company includes the full version, so the state of the license can change as
        // well.
        await app.license.read()
    }
}

/// Explains what the company can see before the user connects this Mac.
struct ConnectCompanySheet: View {
    let onEnd: () async -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var link = ""
    @State private var problem: String?
    @State private var isConnecting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Connect to Your Company")
                .font(.title2.weight(.semibold))
            SentenceText("""
            Your company can see the name, the model, the macOS version and the user of this Mac, the state of its internet \
            connection, and the repairs of Deriba. The company can also start repairs on this Mac and prohibit them.
            """)
            SentenceText("""
            While this Mac is in an office of the company, Deriba also transmits the packet loss and the round-trip time of each minute. \
            At home, your company sees only the days on which problems and repairs occurred, except for repairs that it started, and a \
            current problem only if Deriba offers a repair for it.
            """)
            SentenceText("""
            Deriba never transmits the names of networks, and it transmits the names of websites only if you mention them in a question.
            """)
            SentenceText("""
            If your company uses Claude or ChatGPT, Deriba sends your questions through the server of the company to Anthropic or \
            OpenAI. Deriba adds the state of your connection and the times of the latest problems and repairs, including those at \
            home. In an office, Deriba also asks for an explanation automatically when it detects a problem that it cannot repair.
            """)
            TextField("Link", text: $link, prompt: Text("Paste the link from your administrator (https://…/join/…)"))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .onSubmit(connect)
            if let problem {
                ProblemLabel(problem)
            }
            HStack {
                Spacer()
                if isConnecting {
                    ProgressView()
                        .controlSize(.small)
                }
                Button("Cancel", role: .cancel) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                .disabled(isConnecting)
                Button("Connect", action: connect)
                    .keyboardShortcut(.defaultAction)
                    .disabled(trimmedLink.isEmpty || isConnecting)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(24)
        .frame(width: 500)
        // Closing the sheet would not cancel the connection.
        .interactiveDismissDisabled(isConnecting)
    }

    private var trimmedLink: String { link.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func connect() {
        guard !isConnecting, !trimmedLink.isEmpty else {
            return
        }
        isConnecting = true
        problem = nil
        Task {
            defer { isConnecting = false }
            do {
                try await app.retro.connectCompany(link: trimmedLink)
                await onEnd()
                dismiss()
            } catch {
                problem = error.sentenceForUser
                VoiceOver.speak(error.sentenceForUser)
            }
        }
    }
}

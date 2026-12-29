import SwiftUI

/// The text field below the card in which the user asks questions or gives instructions, with the reply below
/// it. If the questions are locked, the user can still give instructions, for example to remove a rule.
struct BoxView: View {
    @Environment(AppModel.self) private var app
    @FocusState private var isWriting: Bool

    var body: some View {
        @Bindable var repairer = app.repairer
        let answersQuestions = app.license.allows(.box)
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                TextField(
                    answersQuestions ? "Question" : "Instruction",
                    text: $repairer.draft,
                    prompt: Text(answersQuestions ? "Enter a question or instruction to AI, such as: Why was my connection interrupted at 3?" : "Enter an instruction, such as: what did I allow?")
                )
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.large)
                    .focused($isWriting)
                    .onSubmit(send)
                Button("Ask", action: send)
                    .controlSize(.large)
                    .disabled(repairer.draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .disabled(repairer.isAsking || repairer.isBusy)
            .frame(maxWidth: 680)
            if repairer.isAsking {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Deriba is examining your connection and preparing the answer.")
                        .foregroundStyle(.secondary)
                }
            } else if let reply = repairer.reply {
                ReplyView(reply: reply)
            } else if !answersQuestions {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    SentenceText(LockedFunction.box.sentence, font: .callout)
                        .foregroundStyle(.secondary)
                    FullVersionButton(function: .box)
                }
            }
        }
        .padding(.leading, CardView.widthOfSymbol)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func send() {
        Task {
            await app.repairer.ask()
            // The field lost the focus while it was disabled.
            isWriting = true
        }
    }
}

private struct ReplyView: View {
    let reply: CardDocument
    @Environment(AppModel.self) private var app
    @State private var showsReasons = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach([reply.headline, reply.result, reply.advice].filter { text in !text.isEmpty }, id: \.self) { text in
                SentenceText(text, font: .title3)
                    .textSelection(.enabled)
            }
            HStack(spacing: 10) {
                if let action = reply.action {
                    Button(action.label) {
                        Task { await app.repairer.fix(action) }
                    }
                    .buttonStyle(.borderedProminent)
                }
                if let undo = reply.undo {
                    Button(undo.label) {
                        Task { await app.repairer.undo(undo) }
                    }
                }
                if let copy = reply.copy {
                    CopyButton(text: copy.text, title: copy.label)
                }
                if !reply.why.isEmpty {
                    Button(showsReasons ? "Hide Reasons" : "Show Reasons") {
                        showsReasons.toggle()
                    }
                    .buttonStyle(.link)
                }
                Button("Close Answer") {
                    app.repairer.closeReply()
                }
                .buttonStyle(.link)
            }
            if !reply.risk.isEmpty {
                SentenceText(reply.risk, font: .callout)
                    .foregroundStyle(.secondary)
            }
            if let question = reply.question {
                CardQuestion(question: question)
            }
            ReplyTip(reply: reply)
            if showsReasons {
                AdviceView(reply.why)
                    .textSelection(.enabled)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 680, alignment: .leading)
    }
}

/// A hint about what the user can write, or the reason why no LLM replied, with a button that resolves it.
private struct ReplyTip: View {
    let reply: CardDocument
    @Environment(AppModel.self) private var app
    @Environment(\.openSettings) private var openSettings
    @State private var showsConnection = false

    var body: some View {
        if !reply.sentenceOfTip.isEmpty {
            SentenceText(reply.sentenceOfTip, font: .callout)
                .foregroundStyle(.secondary)
        }
        switch reply.tipKind {
        case .connect, .key, .settings:
            Button("Connect Claude or ChatGPT…") {
                showsConnection = true
            }
            .sheet(isPresented: $showsConnection) {
                ConnectLanguageModelSheet()
            }
        case .limit:
            Button("Change Monthly Limit…") {
                app.navigation.settingsPane = .general
                openSettings()
            }
        case .license:
            // The headline of the reply names the locked function, which can also be the report.
            FullVersionButton(function: nil)
        case .nothing, nil:
            EmptyView()
        }
    }
}

/// Asks for an API key and states beforehand which data Deriba sends to Anthropic or OpenAI. deriba recognizes
/// from the key whether Claude or ChatGPT answers.
struct ConnectLanguageModelSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var problem: String?
    @State private var isConnecting = false

    private static let keysOfClaude = URL(string: "https://platform.claude.com/settings/keys")!
    private static let keysOfChatGPT = URL(string: "https://platform.openai.com/settings/organization/api-keys")!

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Connect Claude or ChatGPT")
                .font(.title2.weight(.semibold))
            SentenceText("""
            With an API key, Deriba can use Claude, a service of Anthropic, or ChatGPT, a service of OpenAI, to answer your questions \
            and explain problems. Anthropic charges you about 4 cents for an answer, while OpenAI charges about 2 cents. Subscriptions \
            to Claude or ChatGPT do not include an API key.
            """)
            SentenceText("""
            The service receives your question, the previous question with its answer if they are less than 10 minutes old, the checks \
            and measurements of your connection, the latest problems and repairs, and your permissions for repairs. It can also request \
            the measurements of a period of up to 24 hours and let Deriba check whether a website responds.
            """)
            SentenceText("""
            Deriba replaces IP addresses and the names of your Mac, your VPNs, your proxies and the measured servers with placeholders. \
            The names of your targets, such as Internet.Cloudflare, remain readable.
            """)
            SentenceText("""
            If Deriba detects a problem that it cannot repair, it asks the service for an explanation automatically, at most once a day \
            for the same problem. After an unusable answer, Deriba repeats the question one hour later.
            """)
            SecureField("API key", text: $key, prompt: Text("Paste the API key from Anthropic or OpenAI"))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .onSubmit(connect)
            HStack(spacing: 16) {
                Link("Create an API Key for Claude", destination: Self.keysOfClaude)
                Link("Create an API Key for ChatGPT", destination: Self.keysOfChatGPT)
            }
            if let problem {
                ProblemLabel(problem)
            }
            HStack {
                if let limit = app.repairer.languageModel?.monthlyLimitDollars {
                    SentenceText("After the costs of a month reach \(limit.inDollars), Deriba does not ask the service again until the next month. You can change this limit in the settings.", font: .callout)
                        .foregroundStyle(.secondary)
                }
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
                    .disabled(key.trimmingCharacters(in: .whitespaces).isEmpty || isConnecting)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(24)
        .frame(width: 500)
        // Closing the sheet would not cancel the connection attempt.
        .interactiveDismissDisabled(isConnecting)
    }

    private func connect() {
        guard !isConnecting else {
            return
        }
        isConnecting = true
        problem = nil
        Task {
            defer { isConnecting = false }
            do {
                try await app.repairer.connectLanguageModel(key: key.trimmingCharacters(in: .whitespacesAndNewlines))
                dismiss()
            } catch {
                problem = error.sentenceForUser
                VoiceOver.speak(error.sentenceForUser)
            }
        }
    }
}

/// The settings of Claude or ChatGPT.
struct LanguageModelSettings: View {
    @Environment(AppModel.self) private var app
    @State private var showsConnection = false
    @State private var isChanging = false
    @State private var problem: String?

    var body: some View {
        let model = app.repairer.languageModel
        let problemOfModel = app.repairer.problemOfLanguageModel
        Section {
            LabeledContent {
                if model?.isConnected == true {
                    Button("Disconnect") {
                        change { try await app.repairer.disconnectLanguageModel() }
                    }
                } else {
                    Button("Connect…") {
                        showsConnection = true
                    }
                    .disabled(model == nil && problemOfModel == nil)
                }
            } label: {
                Text(model.flatMap(\.service.name) ?? "Claude or ChatGPT")
                if problemOfModel == nil {
                    Text(Self.description(of: model))
                }
            }
            if let model, model.isConnected {
                LabeledContent {
                    NumberField(title: "Monthly spending limit in dollars", value: limit(of: model), range: Self.limits, width: 64)
                } label: {
                    Text("Monthly spending limit in dollars")
                    Text("When the costs of a month reach this limit, Deriba does not ask Claude or ChatGPT again until the next month.")
                }
            }
            if let problem = problem ?? problemOfModel {
                ProblemLabel(problem)
            }
        }
        .disabled(isChanging)
        .task {
            await app.repairer.readLanguageModel()
        }
        .sheet(isPresented: $showsConnection) {
            ConnectLanguageModelSheet()
        }
    }

    /// The range that `deriba llm limit` accepts, in dollars.
    private static let limits = 0...1_000

    private func limit(of model: LanguageModelDocument) -> Binding<Int> {
        let present = Int(model.monthlyLimitDollars.rounded())
        return Binding(
            get: { present },
            set: { dollars in
                let limit = min(max(dollars, Self.limits.lowerBound), Self.limits.upperBound)
                if limit != present {
                    change { try await app.repairer.limitLanguageModel(dollars: limit) }
                }
            }
        )
    }

    private func change(_ action: @escaping () async throws -> Void) {
        isChanging = true
        problem = nil
        Task {
            defer { isChanging = false }
            do {
                try await action()
            } catch {
                problem = error.sentenceForUser
                VoiceOver.speak(error.sentenceForUser)
            }
        }
    }

    static func description(of model: LanguageModelDocument?) -> String {
        let serviceOfCompany = model?.companyService.name
        guard let model, model.isConnected else {
            guard let serviceOfCompany else {
                return "Claude or ChatGPT can explain problems and answer your questions. Until you connect one of them, Deriba uses Apple Intelligence on this Mac if it is turned on. Otherwise, Deriba understands only instructions such as: never touch the VPN."
            }
            return "Deriba asks \(serviceOfCompany) through the server of your company. If you add your own API key, Deriba uses it whenever this server does not return a usable answer."
        }
        let costs = "have cost \(model.spentDollars.inDollars) of your limit of \(model.monthlyLimitDollars.inDollars) this month."
        guard let serviceOfCompany else {
            return "Deriba uses your API key to ask \(model.service.name ?? "the LLM service"). The answers \(costs)"
        }
        return "Deriba first asks \(serviceOfCompany) through the server of your company. If this server does not return a usable answer, Deriba uses your own API key. The answers with this key \(costs)"
    }
}

private extension Double {
    /// Such as "$0.13" in every locale, because Anthropic and OpenAI bill in US dollars.
    var inDollars: String {
        formatted(.currency(code: "USD").locale(Locale(identifier: "en_US")))
    }
}

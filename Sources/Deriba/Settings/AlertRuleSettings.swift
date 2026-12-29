import SwiftUI

/// The alert rules that the user has written as patterns. The switches for the standard alerts are in
/// `NotificationSettings`.
struct AlertRuleSettings: View {
    @Environment(AppModel.self) private var app
    @State private var sheet: AlertRuleSheet.Purpose?

    var body: some View {
        let configuration = app.configuration
        Section {
            ForEach(configuration.plan.alertRules) { rule in
                LabeledContent {
                    HStack(spacing: 12) {
                        Button("Edit…") {
                            sheet = .edit(rule)
                        }
                        Button("Remove \(rule.name)", systemImage: "minus.circle") {
                            let identifier = rule.id
                            app.changePlan { plan in
                                plan.alertRules.removeAll { rule in rule.id == identifier }
                            }
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Remove the alert \(rule.name) and stop its notifications")
                    }
                } label: {
                    Text(rule.name)
                    Text("\(rule.type.title): \(rule.pattern)")
                }
            }
        } header: {
            Text("Your Own Alerts")
        } footer: {
            HStack(alignment: .firstTextBaseline) {
                Text("Deriba sends a notification as soon as the packet loss or the round-trip times of the latest minutes match the pattern that you have defined for an alert. Alerts about the round-trip time do not apply to web pages.")
                Spacer()
                Button("Add Alert…") {
                    sheet = .add
                }
            }
        }
        .disabled(configuration.isApplying)
        .sheet(item: $sheet) { purpose in
            AlertRuleSheet(purpose: purpose)
        }
    }
}

/// Lists the alerts of a configuration file that the app does not manage. The user cannot edit them here.
struct ConfiguredAlertRules: View {
    /// Nil until the alerts are loaded, or if they could not be read.
    let rules: [AlertRule]?
    @State private var sheet: AlertRuleSheet.Purpose?

    var body: some View {
        Section {
            Text(rules?.isEmpty == true
                ? "The configuration file of your command-line installation does not contain any alerts. If you want to receive notifications, add an alert to this file and click Reload File in the Targets settings."
                : "The recorder uses the alerts in the configuration file of your command-line installation. If you want to change them, edit this file and click Reload File in the Targets settings.")
            ForEach(rules ?? []) { rule in
                LabeledContent {
                    Text(Format.count(rule.targetIdentifiers.count, "target", "targets"))
                        .help(Format.list(rule.targetIdentifiers))
                } label: {
                    Text(rule.alertName)
                    Text("\(AlertType(rawValue: rule.alertType)?.title ?? rule.alertType): \(rule.pattern)")
                    Text(rule.patternExplanation)
                }
            }
        } header: {
            Text("Notify About")
        } footer: {
            HStack {
                Spacer()
                ManageInAppButton()
                Button("Try a Pattern…") {
                    sheet = .tryPattern
                }
            }
        }
        .sheet(item: $sheet) { purpose in
            AlertRuleSheet(purpose: purpose)
        }
    }
}

/// Edits an alert pattern, explains it, and tests it with values that the user enters.
struct AlertRuleSheet: View {
    enum Purpose: Identifiable {
        case add
        case edit(PlannedAlertRule)
        /// Tests a pattern without saving it, for users who edit the configuration file themselves.
        case tryPattern

        var id: String {
            switch self {
            case .add: "add"
            case .edit(let rule): rule.id.uuidString
            case .tryPattern: "try"
            }
        }
    }

    let purpose: Purpose
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var rule: PlannedAlertRule
    @State private var history = ""
    @State private var isWholeHistory = false
    @State private var meaning: Answer?
    @State private var trial: Answer?
    @State private var problem: String?
    @State private var isSaving = false

    /// The response of deriba to a pattern or to a test.
    private enum Answer: Equatable {
        case sentence(String)
        case problem(String)
    }

    init(purpose: Purpose) {
        self.purpose = purpose
        if case .edit(let rule) = purpose {
            _rule = State(initialValue: rule)
        } else {
            _rule = State(initialValue: PlannedAlertRule(name: "", pattern: ""))
        }
    }

    var body: some View {
        Form {
            Section {
                if savesRule {
                    TextField("Name", text: $rule.name, prompt: Text("Heavy Packet Loss"))
                }
                Picker("Measured value", selection: $rule.type) {
                    ForEach(AlertType.allCases) { type in
                        Text(type.title).tag(type)
                    }
                }
                .pickerStyle(.segmented)
                TextField("Pattern", text: $rule.pattern, prompt: Text(rule.type.examplePattern))
                    .autocorrectionDisabled()
                if let meaning {
                    text(of: meaning)
                }
            } header: {
                Text(title)
            } footer: {
                Text(rule.type.syntax)
            }
            Section {
                TextField("Values", text: $history, prompt: Text(rule.type.exampleHistory))
                    .autocorrectionDisabled()
                Toggle("The measurements of the target began with the first of these minutes", isOn: $isWholeHistory)
                // If the pattern is invalid, both responses are the same message, which already appears below
                // the pattern.
                if let trial, trial != meaning {
                    text(of: trial)
                }
            } header: {
                Text("Try the Pattern")
            } footer: {
                Text("Enter the \(rule.type.unit) for consecutive minutes, beginning with the oldest minute, and separate the values with commas. Write U for minutes without a value.")
            }
            if let problem {
                Section {
                    ProblemLabel(problem)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: savesRule ? 500 : 450)
        .task(id: Question(rule: rule)) {
            await askForMeaning()
        }
        .task(id: Question(rule: rule, history: history, isWholeHistory: isWholeHistory)) {
            await tryHistory()
        }
        .toolbar {
            if savesRule {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if problem != nil {
                            app.configuration.dismissProblem()
                        }
                        dismiss()
                    }
                    .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Add" : "Save", action: save)
                        .disabled(!canSave)
                }
            } else {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }

    private var savesRule: Bool {
        if case .tryPattern = purpose { false } else { true }
    }

    private var isNew: Bool {
        if case .add = purpose { true } else { false }
    }

    private var title: String {
        switch purpose {
        case .add: "New Alert"
        case .edit: "Alert"
        case .tryPattern: "Pattern"
        }
    }

    private var canSave: Bool {
        guard case .sentence = meaning else {
            return false
        }
        return !rule.name.trimmingCharacters(in: .whitespaces).isEmpty && !isSaving
    }

    @ViewBuilder
    private func text(of answer: Answer) -> some View {
        switch answer {
        case .sentence(let sentence):
            Text(sentence)
                .fixedSize(horizontal: false, vertical: true)
        case .problem(let problem):
            ProblemLabel(problem)
        }
    }

    // MARK: The explanation and the test

    /// The input of a command. A change of these values restarts the task that runs it.
    private struct Question: Hashable {
        let type: AlertType
        let pattern: String
        var history = ""
        var isWholeHistory = false

        init(rule: PlannedAlertRule, history: String = "", isWholeHistory: Bool = false) {
            type = rule.type
            pattern = rule.pattern.trimmingCharacters(in: .whitespaces)
            self.history = history.trimmingCharacters(in: .whitespaces)
            self.isWholeHistory = isWholeHistory
        }
    }

    private func askForMeaning() async {
        let question = Question(rule: rule)
        guard !question.pattern.isEmpty else {
            meaning = nil
            return
        }
        let answer = await answer { retro in
            try await retro.explanation(ofPattern: question.pattern, type: question.type)
        }
        if let answer {
            meaning = answer
        }
    }

    private func tryHistory() async {
        let question = Question(rule: rule, history: history, isWholeHistory: isWholeHistory)
        guard !question.pattern.isEmpty, !question.history.isEmpty else {
            trial = nil
            return
        }
        let answer = await answer { retro in
            try await retro.test(
                pattern: question.pattern,
                type: question.type,
                history: question.history,
                isWholeHistory: question.isWholeHistory
            ).conclusion
        }
        if let answer {
            trial = answer
        }
    }

    /// Runs `ask` after a pause of 250 milliseconds in which the input does not change. Returns nil if the
    /// input changes before the response arrives.
    private func answer(_ ask: (Retro) async throws -> String) async -> Answer? {
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else {
            return nil
        }
        let answer: Answer
        do {
            answer = .sentence(try await ask(app.retro))
        } catch {
            answer = .problem(error.sentenceForUser)
        }
        return Task.isCancelled ? nil : answer
    }

    /// If deriba rejects the new configuration, the sheet remains open and shows the problem.
    private func save() {
        let rule = self.rule
        isSaving = true
        Task {
            defer { isSaving = false }
            let configuration = app.configuration
            await configuration.change { plan in
                if let index = plan.alertRules.firstIndex(where: { planned in planned.id == rule.id }) {
                    plan.alertRules[index] = rule
                } else {
                    plan.alertRules.append(rule)
                }
            }
            if let problem = configuration.problem {
                self.problem = problem
                VoiceOver.speak(problem)
            } else {
                dismiss()
            }
        }
    }
}

extension AlertType {
    var title: String {
        switch self {
        case .loss: "Packet Loss"
        case .rtt: "Round-Trip Time"
        }
    }

    /// The meaning of the values in a history.
    var unit: String {
        switch self {
        case .loss: "packet loss in percent"
        case .rtt: "median round-trip times in milliseconds"
        }
    }

    var examplePattern: String {
        switch self {
        case .loss: ">10%,>10%"
        case .rtt: "<100,>100,>100"
        }
    }

    var exampleHistory: String {
        switch self {
        case .loss: "0, 20, 30"
        case .rtt: "40, 120, 130"
        }
    }

    /// The instructions below the text field for the pattern.
    var syntax: String {
        let condition = switch self {
        case .loss: ">10% for a minute with more than 10% packet loss"
        case .rtt: ">100 for a minute with a median round-trip time above 100 ms"
        }
        return "Enter the conditions for consecutive minutes, beginning with the oldest minute, and separate them with commas. Write \(condition), and *3* for up to 3 minutes with any value."
    }
}

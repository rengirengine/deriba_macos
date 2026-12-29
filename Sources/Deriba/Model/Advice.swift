import Foundation

/// An action of the app that replaces a command in the advice of deriba.
enum AdvisedAction: Hashable, Sendable {
    case startRecording
    case startAtLogin
    case createConfiguration
    case reloadConfiguration
    case checkSetup
    case providerReport
    case showLoad
    case showOutages
    case showRoute(targetIdentifier: String)

    var title: String {
        switch self {
        case .startRecording: "Start Recording"
        case .startAtLogin: "Start Recording at Login"
        case .createConfiguration: "Create Configuration File"
        case .reloadConfiguration: "Reload Configuration File"
        case .checkSetup: "Check Setup…"
        case .providerReport: "Report for Provider…"
        case .showLoad: "Show Traffic"
        case .showOutages: "Show Outages"
        case .showRoute: "Show Route"
        }
    }
}

/// The advice of a diagnosis, adapted to the app.
///
/// deriba writes its advice for the terminal, as in "Start it with `deriba start`." Where the app has an
/// equivalent action, a button replaces the sentence. All other sentences remain unchanged.
struct Advice: Equatable, Sendable {
    private(set) var sentences: [String] = []
    private(set) var actions: [AdvisedAction] = []

    init(_ advice: [String]) {
        for sentence in advice.flatMap(Self.sentences(of:)) {
            guard let command = Self.command(in: sentence) else {
                sentences.append(sentence)
                continue
            }
            guard take(command) else {
                sentences.append(sentence)
                continue
            }
            // The command can be in parentheses at the end of a sentence with a finding. Keep the finding.
            let rest = sentence.replacing(/\s\([^()]*`deriba [^`]*`[^()]*\)/, with: "")
            if rest != sentence {
                sentences.append(rest)
            }
        }
    }

    var paragraph: String? {
        sentences.isEmpty ? nil : sentences.joined(separator: " ")
    }

    /// Adds the action that corresponds to a command. Returns false if the app has no equivalent.
    private mutating func take(_ command: [String]) -> Bool {
        switch (command.first, command.dropFirst().first) {
        case ("start", nil):
            add(.startRecording)
        case ("config", "init"):
            add(.createConfiguration)
        case ("reload", nil):
            add(.reloadConfiguration)
        case ("doctor", nil):
            add(.checkSetup)
        case ("service", "install"):
            add(.startAtLogin)
        case ("outages", "--report"):
            add(.providerReport)
        case ("outages", nil):
            add(.showOutages)
        case ("load", nil):
            add(.showLoad)
        case ("hops", let targetIdentifier?):
            add(.showRoute(targetIdentifier: targetIdentifier))
        case ("status", nil), ("diagnose", nil), ("alerts", "send-test"):
            // No button is necessary. The sidebar shows the status, the app repeats the diagnosis after each
            // recorded minute, and the settings can send a test notification.
            break
        default:
            return false
        }
        return true
    }

    private mutating func add(_ action: AdvisedAction) {
        if !actions.contains(action) {
            actions.append(action)
        }
    }

    /// The words after `deriba` in the first command of a sentence.
    static func command(in sentence: String) -> [String]? {
        let parts = sentence.split(separator: "`", omittingEmptySubsequences: false)
        for (index, part) in parts.enumerated() where index % 2 == 1 {
            let words = part.split(separator: " ").map(String.init)
            if words.first == "deriba", words.count > 1 {
                return Array(words.dropFirst())
            }
        }
        return nil
    }

    /// Splits a text after each period that is followed by a space and an uppercase letter or a backtick.
    /// Periods inside backticks do not count.
    static func sentences(of text: String) -> [String] {
        var sentences: [String] = []
        var current = ""
        var isInsideCommand = false
        let characters = Array(text)
        for (index, character) in characters.enumerated() {
            current.append(character)
            if character == "`" {
                isInsideCommand.toggle()
            }
            let next = index + 1 < characters.count ? characters[index + 1] : nil
            let afterNext = index + 2 < characters.count ? characters[index + 2] : nil
            let startsSentence = afterNext.map { character in character.isUppercase || character == "`" } ?? false
            if character == ".", !isInsideCommand, next == " ", startsSentence {
                sentences.append(current)
                current = ""
            }
        }
        sentences.append(current)
        return sentences
            .map { sentence in sentence.trimmingCharacters(in: .whitespaces) }
            .filter { sentence in !sentence.isEmpty }
    }
}

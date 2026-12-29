import Foundation

/// The error of a command that did not return its document. The app shows the message that deriba printed to
/// standard error.
struct RetroFailure: Error, LocalizedError, Sendable, Equatable {
    /// One or more sentences for the user.
    let sentence: String

    var errorDescription: String? { sentence }

    /// True if the command failed because the recorder is not running. Other messages of deriba also contain
    /// `deriba start`, for example if a running recorder could not load the configuration.
    var isAboutStoppedDaemon: Bool { sentence.contains("Start the recorder with `deriba start`") }

    /// Returns the message without the prefix "deriba: " and without the usage text that follows a problem
    /// with an option.
    static func sentence(fromErrorOutput errorOutput: Data, of command: RetroCommand) -> String {
        var text = String(decoding: errorOutput, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("deriba: ") {
            text.removeFirst("deriba: ".count)
        }
        if let usage = text.firstRange(of: "\nusage: ") {
            text.removeSubrange(usage.lowerBound...)
        }
        // The settings show a text field with the title Address instead of this option.
        text = text.replacing(" (--metrics-address)", with: "").replacing("--metrics-address", with: "address")
        if let commandOfAdministrator = commandOfAdministrator(insteadOf: command) {
            text = text.replacing("Run it with sudo", with: "Run \(commandOfAdministrator)")
        }
        if text.isEmpty {
            return "The command `\(command)` failed, but the program deriba did not report a reason."
        }
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// The command that an administrator can run in Terminal if Deriba runs for all users of the Mac.
    ///
    /// The user did not enter a command, so the message must contain the complete one. It does not include the
    /// key or the link, because both can come from any website.
    private static func commandOfAdministrator(insteadOf command: RetroCommand) -> String? {
        switch command.arguments.first {
        case "license": "`sudo deriba license add KEY` in Terminal, with your key instead of KEY"
        case "connect": "`sudo deriba connect LINK` in Terminal, with your link instead of LINK"
        case "disconnect": "`sudo deriba disconnect` in Terminal"
        default: nil
        }
    }
}

extension Error {
    var sentenceForUser: String {
        if let failure = self as? RetroFailure {
            return failure.sentence
        }
        return localizedDescription
    }
}

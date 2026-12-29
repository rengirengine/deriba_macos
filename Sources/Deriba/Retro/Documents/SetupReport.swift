import Foundation

/// The document of `deriba doctor --json`. The command checks the requirements of the recorder.
struct SetupReport: Decodable, Sendable, Equatable {
    struct Section: Decodable, Sendable, Equatable, Identifiable {
        let title: String
        let checks: [Check]
        /// Remarks below the checks, such as warnings about the configuration.
        let notes: [String]

        var id: String { title }
    }

    struct Check: Decodable, Sendable, Equatable {
        let state: State
        /// The result of the check. It has several lines if the configuration has several problems.
        let description: String

        var lines: [String] {
            description.split(separator: "\n").map(String.init)
        }
    }

    enum State: String, RetroValue {
        case ok
        /// Something is missing or not running, possibly on purpose.
        case absent
        case problem

        static let unrecognized = State.absent

        /// The symbol of the state in the output of `deriba doctor`.
        fileprivate var mark: String {
            switch self {
            case .ok: "[ok]"
            case .absent: "[--]"
            case .problem: "[!!]"
            }
        }
    }

    let problemCount: Int
    let sections: [Section]

    /// The report in the format of `deriba doctor`, which the user can send to another person.
    var text: String {
        let indentation = "       "
        return sections.map { section in
            let checks = section.checks.map { check in
                "  \(check.state.mark) \(check.lines.joined(separator: "\n" + indentation))\n"
            }
            let notes = section.notes.map { note in "\(indentation)\(note)\n" }
            return "\n\(section.title)\n" + (checks + notes).joined()
        }
        .joined()
    }
}

import Foundation

/// The document of `deriba config paths --json`.
struct FileLocationsDocument: Decodable, Sendable {
    let paths: [FileLocation]
}

struct FileLocation: Decodable, Sendable, Hashable, Identifiable {
    enum Kind: String, RetroValue, CaseIterable {
        case configuration = "configuration_file"
        case measurements = "data_directory"
        case eventLog = "event_log"
        case daemonLog = "daemon_log"
        /// A file that the user does not need to open, such as the socket of the recorder.
        case other

        static let unrecognized = Kind.other
    }

    let kind: Kind
    let path: String
    let exists: Bool
    /// The reason for this path, for example "the XDG default, ~/.config".
    let chosenBecause: String

    var id: String { path }
    var url: URL { URL(filePath: path) }
}

import Foundation
import Observation

/// The pings that the recorder sends to the targets of the current page, as they arrive.
///
/// They come from `deriba live --target`, which runs while Live is selected and the page has targets. The
/// command does not send pings itself, so it does not affect the measurement. Call `follow` from the `task`
/// of the main window so that the process ends when the page, the selection or the window changes.
@MainActor
@Observable
final class LiveTargets {
    /// The pings of the last 30 minutes, or nil until deriba has read them.
    private(set) var rows: LiveRows?
    private(set) var problem: String?

    /// Follows the pings to these targets until the task is canceled. If the command ends, it restarts after
    /// a pause. The earlier pings remain visible until deriba has read them again.
    func follow(_ targetIdentifiers: [String], with retro: Retro) async {
        problem = nil
        guard !targetIdentifiers.isEmpty else {
            rows = nil
            return
        }
        while !Task.isCancelled {
            do {
                try await LiveRows.read(retro.live(targetIdentifiers: targetIdentifiers), followsRecorder: true) { rows in
                    if rows.hasUpdate {
                        self.rows = rows
                        problem = nil
                    }
                }
            } catch {
                if !Task.isCancelled {
                    problem = error.sentenceForUser
                }
            }
            try? await Task.sleep(for: .seconds(10))
        }
    }
}

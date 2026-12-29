import Foundation
import Observation

/// The current traffic of the network link, with one sample per second.
///
/// The samples come from `deriba link --follow --json`. Call `follow` from `taskInOpenWindow` so that the
/// process ends when the view or its window closes.
@MainActor
@Observable
final class LiveLink {
    private(set) var latest: LinkSample?

    /// Runs until the task is canceled. If the command ends, it restarts after a pause.
    func follow(with retro: Retro) async {
        while !Task.isCancelled {
            do {
                for try await sample in retro.followLink() {
                    latest = sample
                }
            } catch {
                // Until the command restarts, the graphs show only the stored minutes.
            }
            if !Task.isCancelled {
                latest = nil
            }
            try? await Task.sleep(for: .seconds(10))
        }
    }
}

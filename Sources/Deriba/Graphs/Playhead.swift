import Foundation
import Observation

/// The time under the pointer, which all graphs with a time axis share. While the user points at one graph,
/// every graph of the page displays a vertical marker at that time.
@MainActor
@Observable
final class Playhead {
    /// The time at which the vertical marker is drawn. The pointer or the arrow keys determine it.
    var moment: Date? {
        get { latestMoment }
        set { stand(at: newValue) }
    }

    /// The position of the pointer on the axis of a live graph, from 0 to 1. The columns move under the
    /// pointer, so this position remains constant while `moment` changes. It is nil if `moment` does not
    /// depend on the pointer.
    private(set) var partOfLiveAxis: Double?

    /// Whether the marker is fading out because the pointer has left the graph.
    private(set) var isLeaving = false

    /// The time for the numbers of the tile under the pointer. While the pointer moves, it changes only every
    /// `readingSeconds`, so that the numbers remain readable.
    private(set) var readMoment: Date?

    /// The time for the numbers of the other tiles. It changes only when the pointer rests, because all these
    /// numbers would otherwise flicker.
    private(set) var restingMoment: Date?

    /// The interval between two updates of `readMoment`.
    static let readingSeconds = 0.12

    @ObservationIgnored private var reading: Task<Void, Never>?

    private var latestMoment: Date?
    @ObservationIgnored private var leaving: Task<Void, Never>?

    /// Sets the time that the pointer or the keyboard has reached.
    func stand(at moment: Date?, partOfLiveAxis: Double? = nil) {
        leaving?.cancel()
        leaving = nil
        latestMoment = moment
        if self.partOfLiveAxis != partOfLiveAxis {
            self.partOfLiveAxis = partOfLiveAxis
        }
        if isLeaving {
            isLeaving = false
        }
        read()
    }

    /// Updates `readMoment` until the pointer rests, and then `restingMoment`.
    private func read() {
        guard let latestMoment else {
            reading?.cancel()
            reading = nil
            (readMoment, restingMoment) = (nil, nil)
            return
        }
        guard reading == nil, latestMoment != restingMoment || latestMoment != readMoment else {
            return
        }
        readMoment = latestMoment
        reading = Task { [weak self] in
            while true {
                try? await Task.sleep(for: .seconds(Self.readingSeconds))
                guard !Task.isCancelled, let self, let latest = self.latestMoment else {
                    return
                }
                guard latest != readMoment else {
                    restingMoment = latest
                    reading = nil
                    return
                }
                readMoment = latest
            }
        }
    }

    /// Updates the time after the columns of a live graph have moved under the pointer.
    func pass(_ moment: Date?) {
        if partOfLiveAxis != nil, let moment, moment != latestMoment {
            latestMoment = moment
        }
    }

    /// Fades the marker out after the pointer has left the graph. `moment` remains until the end of the
    /// fade-out, so the marker does not flicker if the pointer returns or moves to the next graph.
    func leave() {
        guard moment != nil, !isLeaving else {
            return
        }
        isLeaving = true
        // The pointer did not rest before it left, so `restingMoment` must not change.
        reading?.cancel()
        reading = nil
        leaving = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Clay.fadeSeconds))
            if !Task.isCancelled {
                self?.moment = nil
            }
        }
    }
}

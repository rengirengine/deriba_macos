import SwiftUI

/// One graph of the app. It loads a document from Deriba, describes it in sentences and draws it.
///
/// A page shows a graph with a slot, such as `GraphSlot(SmokeGraph(target: target))`. The slot reloads the
/// document when a new row of the time window is complete, and it shows the loading, empty and error states.
///
/// To add a graph, add a type that conforms to this protocol, its `spec` to `GraphCatalogTests`, and a slot to
/// the page of the place that the graph measures.
@MainActor
protocol Graph {
    /// The data that the graph draws.
    associatedtype Document: Sendable
    associatedtype Drawing: View

    static var spec: GraphSpec { get }

    /// The identity of the slot. It distinguishes slots of the same graph type, such as the Smoke graphs of
    /// two targets. The slot reloads the document when it changes.
    var id: String { get }
    /// What the graph shows. A new subject starts the entrance animation. A new document of the same subject
    /// starts the animation of new measurements. Override this property if `id` can change while the subject
    /// remains the same.
    var subject: String { get }
    var title: String { get }
    /// A few words beside the title, such as the host of a target.
    var detail: String? { get }
    /// The series that the toolbar offers to export, or nil.
    var exportedSeries: ExportedSeries? { get }

    func load(from retro: Retro, window: TimeWindow) async throws -> Document

    /// The sentence that replaces the drawing if the document contains no data, or nil.
    func emptyReason(of document: Document) -> String?

    /// The document in one or two sentences, for the text below the graph and for VoiceOver.
    func caption(of document: Document) -> String

    @ViewBuilder func drawing(of document: Document, context: GraphContext) -> Drawing
}

extension Graph {
    var id: String { Self.spec.name }
    var subject: String { id }
    var title: String { Self.spec.name }
    var detail: String? { nil }
    var exportedSeries: ExportedSeries? { nil }

    func emptyReason(of document: Document) -> String? { nil }
}

/// The properties of a graph that do not depend on data.
struct GraphSpec: Sendable {
    let name: String
    /// The height of the drawing in points.
    let height: CGFloat
    /// The height of the flat drawing in points, if it differs.
    var flatHeight: CGFloat?
    /// The graph shows the time window of the toolbar.
    let usesTimeWindow: Bool
    /// The graph shows events above its time axis, and its header explains their figures.
    var hasEvents = false

    func height(for style: GraphStyle) -> CGFloat {
        style.isFlat ? flatHeight ?? height : height
    }
}

/// The input of a drawing besides the document. A drawing has no clock of its own: `GraphSlot` runs the
/// animation clocks, and SwiftUI calls the drawing for each frame.
@MainActor
struct GraphContext {
    /// The recorder is running, so the newest value is current.
    let isRecording: Bool
    /// The moment under the pointer, shared by the graphs of the page.
    let playhead: Playhead
    /// For clicks that open another page, such as a click on a place in the Path graph.
    let navigation: Navigation
    /// The colors for the appearance of the window and for Increase Contrast.
    let inks: Inks
    /// The elapsed time of the entrance and of the animation of new measurements.
    let clock: GraphClock

    // The other accessibility settings that a drawing must respect. Differentiate Without Color needs no
    // property, because each meaning also has a word, a figure or a position.

    /// Reduce Motion: marks are at their final position, and figures do not move. `clock` is then
    /// `GraphClock.atRest`.
    let reducesMotion: Bool
    /// Reduce Transparency: glass and translucent layers become opaque.
    let reducesTransparency: Bool
    /// The document is a running measurement (`LiveSmokeGraph`, `LiveRouteGraph`), not a stored series. The
    /// times include seconds, and the time axis moves with each new column.
    var isLive = false
    var style = GraphStyle.solid

    /// The animation for a new selection or a new value, or nil with Reduce Motion.
    var clay: Animation? {
        reducesMotion ? nil : .clay
    }

    /// The title of a chip for a moment of the time axis.
    func title(of moment: Date) -> String {
        isLive ? Format.timeWithSeconds(moment) : Format.dayAndTime(moment)
    }
}

/// The series that `deriba export` writes for a graph.
struct ExportedSeries: Hashable, Sendable {
    let targetIdentifier: String
    var hopNumber: Int?

    /// The name of the export file without its extension.
    var fileName: String {
        if let hopNumber {
            return "\(targetIdentifier) hop \(hopNumber)"
        }
        return targetIdentifier
    }
}

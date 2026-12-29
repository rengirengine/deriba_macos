import SwiftUI

/// How a graph is drawn. The user selects 3D or 2D for all graphs (`GraphStylePicker`). The dashboard uses
/// the two tile styles.
enum GraphStyle: Hashable, Sendable {
    /// 3D shapes. A graph with a time axis marks the playhead with a sheet of glass (`Slice`).
    case solid
    /// Flat shapes. A graph with a time axis marks the playhead with a line (`PlayheadLine`).
    case flat
    /// A flat drawing for a dashboard tile, without value axis, labels and event icons. The numbers at the
    /// playhead are above the plot.
    case tile
    /// A tile as wide as the page, with the numbers to the left of the plot. The rows of several hosts are
    /// below each other, and only the last one has a time axis.
    case row(hasTimeAxis: Bool)

    var isFlat: Bool { self != .solid }
    var isTile: Bool { self != .solid && self != .flat }
}

extension GraphContext {
    /// The 3D stage. Its depth increases during the entrance animation and is 0 for a flat drawing.
    var stage: Stage {
        Stage(pop: style.isFlat ? 0 : clock.entrance(ofPart: 0))
    }

    /// The stage at the end of the entrance animation, for the positions of labels.
    var finishedStage: Stage {
        Stage(pop: style.isFlat ? 0 : 1)
    }

    /// A less prominent variant of a color, for a large or less important shape.
    func quiet(_ ink: Ink) -> Ink {
        style.isFlat ? ink.deepened : ink.quiet
    }

    /// The columns of a tile are too narrow for outlines.
    var slabEdgeWidth: CGFloat { style.isTile ? 0 : inks.edgeWidth }

    func depth(_ depth: CGFloat) -> CGFloat {
        style.isFlat ? 0 : depth
    }
}

/// The settings outside a graph that affect its drawing: accessibility settings, the appearance of the window
/// and the choice between 3D and 2D. Every view that shows a graph uses it to create the `GraphContext`.
@MainActor
struct GraphSurroundings: DynamicProperty {
    @Environment(AppModel.self) private var app
    @Environment(Playhead.self) private var pagePlayhead: Playhead?
    @Environment(\.accessibilityReduceMotion) var reducesMotion
    @Environment(\.accessibilityReduceTransparency) private var reducesTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme
    @AppStorage(Preferences.showsFlatGraphs.key) private var showsFlatGraphs = Preferences.showsFlatGraphs.defaultValue
    @State private var ownPlayhead = Playhead()

    var chosenStyle: GraphStyle { showsFlatGraphs ? .flat : .solid }

    var isDark: Bool { scheme == .dark }
    var increasesContrast: Bool { contrast == .increased }

    /// The context for a picture of a graph, without animations and playhead. Transparency is off, because
    /// macOS does not render glass effects in memory.
    func contextOfPicture() -> GraphContext {
        GraphContext(
            isRecording: app.monitor.isRecording,
            playhead: Playhead(),
            navigation: app.navigation,
            inks: Inks(scheme: scheme, increasesContrast: increasesContrast),
            clock: .atRest,
            reducesMotion: true,
            reducesTransparency: true,
            style: chosenStyle
        )
    }

    /// If `style` is nil, the graph uses the style that the user selected.
    func context(at clock: GraphClock, style: GraphStyle? = nil, isRecording: Bool? = nil, isLive: Bool = false) -> GraphContext {
        GraphContext(
            isRecording: isRecording ?? app.monitor.isRecording,
            playhead: pagePlayhead ?? ownPlayhead,
            navigation: app.navigation,
            inks: Inks(scheme: scheme, increasesContrast: contrast == .increased),
            clock: reducesMotion ? .atRest : clock,
            reducesMotion: reducesMotion,
            reducesTransparency: reducesTransparency,
            isLive: isLive,
            style: style ?? chosenStyle
        )
    }
}

struct GraphStylePicker: View {
    @AppStorage(Preferences.showsFlatGraphs.key) private var showsFlatGraphs = Preferences.showsFlatGraphs.defaultValue

    var body: some View {
        Picker("Appearance of the Graphs", selection: $showsFlatGraphs) {
            Text("3D")
                .help("Show three-dimensional graphs")
                .tag(false)
            Text("2D")
                .help("Show two-dimensional graphs")
                .tag(true)
        }
        .pickerStyle(.segmented)
        .fixedSize()
    }
}

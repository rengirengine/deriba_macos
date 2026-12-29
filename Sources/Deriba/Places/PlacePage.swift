import SwiftUI

/// The scrolling content of a page. All graphs of the page share one `Playhead`, so the pointer over one
/// graph marks the same time in the others.
struct PlacePage<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(AppModel.self) private var app
    @State private var playhead = Playhead()

    var body: some View {
        VStack(spacing: 0) {
            // Separates the scroll view from the toolbar. Otherwise, the content would scroll underneath the
            // title of the page.
            Color.clear
                .frame(height: 1)
            ScrollView {
                PageStack {
                    content
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .overlay(alignment: .top) {
                LinearGradient(colors: [Color(.windowBackgroundColor), Color(.windowBackgroundColor).opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 12)
                    .allowsHitTesting(false)
            }
        }
        .smallestPageSize(app.pageIsLive ? PageSize.smallestLiveWidth : PageSize.smallestWidth)
        // The marked time may be outside the new time axis.
        .onChange(of: app.navigation.liveAxisLength) {
            playhead.moment = nil
        }
        .environment(playhead)
    }
}

extension View {
    /// Removes the gray background that macOS draws behind the toolbar while the content below it scrolls
    /// (macOS 27.0).
    func hidesToolbarBand() -> some View {
        toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
    }

    /// Sets the minimum size of the content of a page.
    ///
    /// The window derives its minimum size from the visible columns, so it grows automatically when a page
    /// opens an inspector. The following rules prevent layouts that the split view of AppKit cannot satisfy
    /// and therefore ends with an exception (macOS 27.0):
    ///
    /// - Do not set a minimum size on the whole window or around an inspector. It would be too small as soon
    /// as the inspector opens.
    ///
    /// - A page with an inspector sets the size inside the inspector and passes `besideInspector`. For this
    /// content, macOS counts the sidebar and the toolbar twice, so the values are reduced by 220 points for
    /// the sidebar and by 52 points for the toolbar.
    ///
    /// - Do not use text with `fixedSize` outside a scroll view. Its height at the minimum width becomes the
    /// minimum height of the window.
    func smallestPageSize(_ width: CGFloat = PageSize.smallestWidth, besideInspector: Bool = false) -> some View {
        modifier(SmallestPageSize(width: width, besideInspector: besideInspector))
    }
}

private struct SmallestPageSize: ViewModifier {
    let width: CGFloat
    let besideInspector: Bool
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        let width = width + (app.navigation.choiceBeforeMoment == nil ? 0 : PageSize.widthOfWayBack)
        content.frame(
            minWidth: besideInspector ? width - 220 : width,
            minHeight: besideInspector ? 420 - 52 : 320
        )
    }
}

enum PageSize {
    /// The minimum width of a page. At this width, the toolbar fits without the overflow button (»), and so
    /// do the ideal widths of the table columns, with which a new table starts. The drawing of a graph is 48
    /// points narrower than its page.
    static let smallestWidth: CGFloat = 680
    /// The minimum width of a page with live graphs, whose toolbar has an additional menu for the time axis.
    static let smallestLiveWidth: CGFloat = 750
    /// The minimum width of the Outages page in a window that is too narrow for the inspector. Its toolbar
    /// has three additional buttons.
    static let smallestOutagesWidth: CGFloat = 770
    /// The width of the Back button that appears after a click on a time in a graph.
    static let widthOfWayBack: CGFloat = 44
    /// The minimum width of a page beside its inspector. The toolbar extends over the inspector, so only the
    /// tables of the page determine this width.
    static let smallestWidthBesideInspector: CGFloat = 600
    /// The width of a window with the sidebar, the narrowest page and the inspector. The sidebar and the
    /// inspector are at most 220 and 300 points wide.
    static let windowWithInspector: CGFloat = 220 + smallestWidthBesideInspector + 300
}

extension EnvironmentValues {
    /// The window is at least `PageSize.windowWithInspector` wide. The sidebar may be hidden.
    @Entry var windowHoldsInspector = false
}

enum ColumnText {
    static func widest(_ texts: [String]) -> String {
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        var widest = (text: "", width: CGFloat(0))
        for text in Set(texts) {
            let width = (text as NSString).size(withAttributes: [.font: font]).width
            if width > widest.width {
                widest = (text, width)
            }
        }
        return widest.text
    }
}

/// A date and a time in a column of a table. All rows of the column omit the year if the widest text does not
/// fit.
struct DayAndTimeText: View {
    let moment: Date
    /// The widest text of the column, from `ColumnText.widest`.
    let widest: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ZStack(alignment: .leading) {
                Text(widest).hidden()
                Text(Format.dayAndTime(moment))
            }
            Text(Format.shortDayAndTime(moment))
        }
        .monospacedDigit()
        .help(Format.dayAndTime(moment))
    }
}

/// Stacks the parts of a page vertically, each with the width of the page. A part without content does not
/// add spacing, for example while its document is loading.
struct PageStack: Layout {
    var spacing: CGFloat = 28

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        var height: CGFloat = 0
        var width: CGFloat = 0
        var partCount = 0
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
            guard size.height > 0 else {
                continue
            }
            height += size.height
            width = max(width, size.width)
            partCount += 1
        }
        height += spacing * CGFloat(max(partCount - 1, 0))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var top = bounds.minY
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            subview.place(
                at: CGPoint(x: bounds.minX, y: top),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: bounds.width, height: size.height)
            )
            if size.height > 0 {
                top += size.height + spacing
            }
        }
    }
}

struct PageSection<Content: View>: View {
    private let header: SectionHeader
    @ViewBuilder let content: Content

    init(_ title: String, detail: String? = nil, problem: String? = nil, @ViewBuilder content: () -> Content) {
        header = SectionHeader(title: title, detail: detail, problem: problem)
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            content
        }
    }
}

struct PlaceView: View {
    let place: Place

    var body: some View {
        switch place {
        case .overview: OverviewPlace()
        case .outages: OutagesPlace()
        case .events: EventsPlace()
        case .targets: TargetsPlace()
        case .thisMac: ThisMacPlace()
        case .wifi: WiFiPlace()
        case .localNetwork: LocalNetworkPlace()
        case .route: RoutePlace()
        case .internet: InternetPlace()
        }
    }
}

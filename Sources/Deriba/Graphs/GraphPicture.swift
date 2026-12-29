import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// A graph as a picture that the user can copy or share. It contains the title, the drawing, the caption and
/// the time window.
///
/// The picture is rendered when `png()` is called. Two pictures with the same key are equal.
struct GraphPicture: Hashable, Sendable {
    /// All values that affect the content of a picture.
    struct Key: Hashable, Sendable {
        let title: String
        let detail: String?
        /// The result of `time(of:loadedAt:)`.
        let time: String
        /// Counts the documents that the slot has loaded.
        let documentNumber: Int
        let style: GraphStyle
        let isDark: Bool
        let increasesContrast: Bool
    }

    /// In points. The picture has two pixels per point.
    static let width: CGFloat = 900

    let key: Key
    private let render: @MainActor @Sendable () -> CGImage?

    /// `drawing` must not contain views that read the environment of the window, because it is rendered
    /// outside of the window. It receives `context` instead. If `hasEvents` is true, the picture has a legend of
    /// the event icons.
    init(
        key: Key, height: CGFloat, hasEvents: Bool, caption: String, context: GraphContext,
        drawing: @escaping @MainActor @Sendable (GraphContext) -> some View
    ) {
        self.key = key
        render = {
            let renderer = ImageRenderer(content: PicturePage(
                key: key, height: height, hasEvents: hasEvents, caption: caption, context: context, drawing: drawing(context)
            ))
            renderer.scale = 2
            renderer.isOpaque = true
            return renderer.cgImage
        }
    }

    /// The time below the picture. It includes a date, because "Last 24 hours" alone is not meaningful to a
    /// reader who receives the picture later. A graph without a time window has only the date.
    static func time(of window: TimeWindow?, loadedAt moment: Date) -> String {
        guard let window else {
            return Self.date(moment)
        }
        return window.span == nil ? window.title : "\(window.title) until \(Self.date(moment))"
    }

    /// An absolute date, because "Today" would be wrong on the next day.
    private static func date(_ moment: Date) -> String {
        moment.formatted(date: .abbreviated, time: .shortened)
    }

    /// The contents of a PNG file, or nil if macOS cannot render the picture.
    @MainActor
    func png() -> Data? {
        render().flatMap { image in NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) }
    }

    @MainActor
    func copy() {
        guard let png = png() else {
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(png, forType: .png)
    }

    /// The file name without its extension. A slash in the title would separate folders.
    var fileName: String {
        key.title.replacing("/", with: "-")
    }

    static func == (first: GraphPicture, second: GraphPicture) -> Bool {
        first.key == second.key
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(key)
    }
}

/// The content of a picture.
private struct PicturePage<Drawing: View>: View {
    let key: GraphPicture.Key
    let height: CGFloat
    let hasEvents: Bool
    let caption: String
    let context: GraphContext
    let drawing: Drawing
    /// The event icons that the graph shows at the width of the picture. They can differ from the icons on the
    /// page.
    @State private var eventFigures: [Figure] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TitleAndLegend {
                SectionHeader(title: key.title, detail: key.detail)
                if hasEvents {
                    EventLegend(figures: eventFigures, context: context)
                }
            }
            drawing
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .onPreferenceChange(DrawnEventFigures.self) { figures in eventFigures = figures }
            Text(caption)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Text(key.time)
                Spacer()
                Text("Deriba")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(width: GraphPicture.width)
        .background(key.isDark ? Color(hex: 0x1E1E1E) : .white)
        .environment(\.colorScheme, key.isDark ? .dark : .light)
    }
}

extension GraphPicture: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { picture in
            guard let png = await picture.png() else {
                throw CocoaError(.fileWriteUnknown)
            }
            return png
        }
        .suggestedFileName { picture in "\(picture.fileName).png" }
    }
}

import AppKit
import SwiftUI

/// The events of a time window.
///
/// This is an AppKit table for performance. A SwiftUI `Table` lays out a view for each cell to determine the
/// height of a row and repeats this during each step of a scroll or a resize. The page was slow with a few
/// dozen events, because their descriptions have up to four lines. Here, the height of a row is calculated
/// from the width of its text, which is measured once.
struct EventTable: NSViewRepresentable {
    /// The newest event is the first one.
    let events: [Event]

    func makeCoordinator() -> EventTableController {
        EventTableController()
    }

    func makeNSView(context: Context) -> NSScrollView {
        context.coordinator.scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.show(events)
    }
}

@MainActor
final class EventTableController: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    private enum Column: String, CaseIterable {
        case time = "Time"
        case kind = "Event"
        case description = "Description"

        /// The time and the kind are as wide as their longest text. The description uses the remaining width.
        @MainActor var widths: (min: CGFloat, ideal: CGFloat, max: CGFloat) {
            switch self {
            case .time: (EventTableController.shortTimeWidth, max(150, EventTableController.shortTimeWidth), 176)
            case .kind: (150, 175, 210)
            case .description: (140, 400, .greatestFiniteMagnitude)
            }
        }
    }

    private static let mostLines = 4
    /// The sum of the space above and below the text of a row.
    private static let rowPadding: CGFloat = 8
    private static let font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
    private static let timeFont = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
    private static let lineHeight = NSLayoutManager().defaultLineHeight(for: font).rounded(.up)

    /// The width of the longest time without a year in the language of the user, such as "Yesterday at 10:48
    /// PM". The limits are 120 and 176 points.
    private static let shortTimeWidth: CGFloat = {
        let today = Calendar.current.startOfDay(for: .now)
        let widest = [
            Format.dayAndTime(today.addingTimeInterval(-86_400 + 22 * 3_600 + 48 * 60)),
            Format.shortDayAndTime(today.addingTimeInterval(-10 * 86_400 + 22 * 3_600 + 48 * 60)),
        ].map { time in widthOfTime(time) }.max() ?? 0
        return min(176, max(120, widest + 4))
    }()

    let scrollView = NSScrollView()
    private let table = NSTableView()
    private var events: [Event] = []
    /// The day on which the times were formatted. The table must be reloaded on the next day, because its
    /// times contain words such as "Today".
    private var day = Date.distantPast
    /// The width of the longest time of all rows, including the year.
    private var widestTime: CGFloat = 0
    /// The times omit the year, because the longest one does not fit in the column.
    private var hasShortTimes = false
    /// The formatted descriptions with their widths on a single line.
    private var descriptions: [String: (text: NSAttributedString, width: CGFloat)] = [:]
    /// The heights of the descriptions that need more than one line, valid for `measuredWidth`.
    private var heights: [String: CGFloat] = [:]
    private var measuredWidth: CGFloat = 0

    override init() {
        super.init()
        for column in Column.allCases {
            let tableColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(column.rawValue))
            tableColumn.title = column.rawValue
            (tableColumn.minWidth, tableColumn.width, tableColumn.maxWidth) = column.widths
            table.addTableColumn(tableColumn)
        }
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.usesAlternatingRowBackgroundColors = true
        table.selectionHighlightStyle = .none
        table.allowsColumnReordering = false
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityLabel("Events")
        scrollView.documentView = table
        scrollView.hasVerticalScroller = true
    }

    /// Replaces the events and keeps the scroll position. If the table is at the top, it remains there and
    /// shows the newest events.
    func show(_ events: [Event]) {
        let day = Calendar.current.startOfDay(for: .now)
        guard events != self.events || day != self.day else {
            return
        }
        let anchor = firstVisibleEvent()
        widestTime = events.map { event in Self.widthOfTime(Format.dayAndTime(event.occurredAt)) }.max() ?? 0
        self.day = day
        self.events = events
        chooseTimes()
        table.reloadData()
        if let anchor, let index = events.firstIndex(of: anchor.event) {
            table.scroll(CGPoint(x: 0, y: table.rect(ofRow: index).minY + anchor.distance))
        } else {
            table.scroll(CGPoint(x: 0, y: -scrollView.contentInsets.top - (table.headerView?.frame.height ?? 0)))
        }
    }

    /// The event in the first visible row and the distance in points by which the top of this row is scrolled
    /// out of view, or nil while the table is at the top.
    private func firstVisibleEvent() -> (event: Event, distance: CGFloat)? {
        let top = table.visibleRect.minY
        let index = table.row(at: CGPoint(x: 1, y: top + 1))
        guard index > 0, events.indices.contains(index) else {
            return nil
        }
        return (events[index], top - table.rect(ofRow: index).minY)
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        events.count
    }

    /// Events cannot be selected, because the app has no actions for them.
    func tableView(_ tableView: NSTableView, shouldSelectRow index: Int) -> Bool {
        false
    }

    // MARK: The heights

    func tableView(_ tableView: NSTableView, heightOfRow index: Int) -> CGFloat {
        let width = widthOfDescription
        if width != measuredWidth {
            measuredWidth = width
            heights.removeAll(keepingCapacity: true)
        }
        return height(of: events[index].description, inWidth: width) + Self.rowPadding
    }

    private var widthOfDescription: CGFloat {
        (table.tableColumns.last?.width ?? 0) - 2 * EventCell.textInset
    }

    private func height(of sentence: String, inWidth width: CGFloat) -> CGFloat {
        let description = description(sentence)
        if description.width <= width {
            return Self.lineHeight
        }
        if let height = heights[sentence] {
            return height
        }
        let bounds = description.text.boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        let height = min(max((bounds.height / Self.lineHeight).rounded(), 2), CGFloat(Self.mostLines)) * Self.lineHeight
        heights[sentence] = height
        return height
    }

    private func description(_ sentence: String) -> (text: NSAttributedString, width: CGFloat) {
        if let known = descriptions[sentence] {
            return known
        }
        let text = NSMutableAttributedString()
        for part in SentenceText.parts(of: sentence) {
            let font = part.isCode ? NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular) : Self.font
            text.append(NSAttributedString(string: part.text, attributes: [.font: font, .foregroundColor: NSColor.labelColor]))
        }
        // `NSTextField` needs slightly more width than its text.
        let description = (text: text as NSAttributedString, width: text.size().width.rounded(.up) + 1)
        descriptions[sentence] = description
        return description
    }

    func tableViewColumnDidResize(_ notification: Notification) {
        if chooseTimes() {
            table.reloadData(forRowIndexes: IndexSet(events.indices), columnIndexes: [0])
        }
        guard widthOfDescription != measuredWidth else {
            return
        }
        // Without the default animation, the heights follow a resize of the window immediately.
        NSAnimationContext.runAnimationGroup { animation in
            animation.duration = 0
            table.noteHeightOfRows(withIndexesChanged: IndexSet(events.indices))
        }
    }

    // MARK: The cells

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row index: Int) -> NSView? {
        guard let identifier = tableColumn?.identifier, let column = Column(rawValue: identifier.rawValue), events.indices.contains(index) else {
            return nil
        }
        let cell = tableView.makeView(withIdentifier: identifier, owner: nil) as? EventCell
            ?? EventCell(identifier: identifier, mostLines: column == .description ? Self.mostLines : 1)
        let event = events[index]
        switch column {
        case .time:
            let time = Format.dayAndTime(event.occurredAt)
            cell.show(hasShortTimes ? Format.shortDayAndTime(event.occurredAt) : time, font: Self.timeFont, help: time)
        case .kind:
            cell.show(event.eventKind.title, font: Self.font, symbolName: event.eventKind.category.symbolName, help: event.eventKind.title)
        case .description:
            cell.show(description(event.description).text, help: event.description)
        }
        return cell
    }

    /// Decides for the whole column whether its times omit the year, so that all rows have the same format.
    /// Returns whether the decision has changed.
    @discardableResult
    private func chooseTimes() -> Bool {
        let isShort = widestTime > (table.tableColumns.first?.width ?? 0) - 2 * EventCell.textInset
        defer { hasShortTimes = isShort }
        return isShort != hasShortTimes
    }

    private static func widthOfTime(_ text: String) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: timeFont]).width.rounded(.up) + 1
    }
}

/// A cell with text. In the Event column, it has a symbol before the text.
private final class EventCell: NSTableCellView {
    /// The space that `NSTextField` leaves on each side of its text.
    static let textInset: CGFloat = 2
    /// The symbols are centered in a column of this width.
    private static let symbolWidth: CGFloat = 24

    private let text: NSTextField
    private let symbol = NSImageView()

    init(identifier: NSUserInterfaceItemIdentifier, mostLines: Int) {
        text = NSTextField(wrappingLabelWithString: "")
        super.init(frame: .zero)
        self.identifier = identifier
        text.isSelectable = false
        text.maximumNumberOfLines = mostLines
        text.lineBreakMode = mostLines == 1 ? .byTruncatingTail : .byWordWrapping
        text.cell?.truncatesLastVisibleLine = true
        symbol.contentTintColor = .labelColor
        symbol.setAccessibilityElement(false)
        addSubview(text)
        textField = text
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("The table makes its cells in code.")
    }

    func show(_ string: String, font: NSFont, symbolName: String? = nil, help: String) {
        text.font = font
        text.stringValue = string
        toolTip = help
        if let symbolName {
            symbol.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)
            if symbol.superview == nil {
                addSubview(symbol)
            }
        }
        needsLayout = true
    }

    func show(_ string: NSAttributedString, help: String) {
        text.attributedStringValue = string
        toolTip = help
        needsLayout = true
    }

    override func layout() {
        super.layout()
        var place = bounds
        if symbol.superview != nil {
            symbol.frame = CGRect(x: 0, y: 0, width: Self.symbolWidth, height: bounds.height)
            place.origin.x = Self.symbolWidth + 4
            place.size.width -= place.origin.x
        }
        let height = min(text.sizeThatFits(CGSize(width: place.width, height: .greatestFiniteMagnitude)).height, bounds.height)
        text.frame = CGRect(x: place.minX, y: ((bounds.height - height) / 2).rounded(), width: place.width, height: height)
    }
}

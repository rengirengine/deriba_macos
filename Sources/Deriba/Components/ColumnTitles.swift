import AppKit

/// Ignores clicks on column titles that do not sort a table.
///
/// AppKit highlights every clicked title. If the click has no effect, the title looks like a broken button.
@MainActor
enum ColumnTitles {
    /// The distance in points from the edge of a column within which a drag changes its width.
    private static let widthHandle: CGFloat = 5

    private static var monitor: Any?

    /// Applies to all tables of the app.
    static func ignorePressesWithoutOrder() {
        guard monitor == nil else {
            return
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            MainActor.assumeIsolated { isPressWithoutEffect(event) } ? nil : event
        }
    }

    private static func isPressWithoutEffect(_ event: NSEvent) -> Bool {
        // The first click on an inactive window activates it, so it must not be ignored.
        guard let window = event.window, window.isKeyWindow, let content = window.contentView,
              let header = content.superview?.hitTest(event.locationInWindow) as? NSTableHeaderView
        else {
            return false
        }
        return hasNoEffect(at: header.convert(event.locationInWindow, from: nil), in: header)
    }

    /// True if a click at this point neither sorts the table nor changes the width of a column.
    static func hasNoEffect(at point: CGPoint, in header: NSTableHeaderView) -> Bool {
        let column = header.column(at: point)
        guard let table = header.tableView, table.tableColumns.indices.contains(column),
              table.tableColumns[column].sortDescriptorPrototype == nil
        else {
            return false
        }
        let title = header.headerRect(ofColumn: column)
        return point.x - title.minX > widthHandle && title.maxX - point.x > widthHandle
    }
}

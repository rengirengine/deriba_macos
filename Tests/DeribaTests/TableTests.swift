import AppKit
import SwiftUI
import Synchronization
import Testing
@testable import Deriba

@Suite("The tables")
@MainActor
struct TableTests {
    private let controller = EventTableController()
    private let window: NSWindow

    init() {
        window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 800, height: 300), styleMask: .titled, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = controller.scrollView
    }

    private var table: NSTableView {
        controller.scrollView.documentView as? NSTableView ?? NSTableView()
    }

    private func events(_ descriptions: [String]) -> [Event] {
        descriptions.enumerated().map { number, description in
            Event(
                eventNumber: number, occurredAt: .now.addingTimeInterval(-3_600), eventKind: .networkChanged,
                description: description, targetIdentifier: nil
            )
        }
    }

    private func show(_ events: [Event]) {
        controller.show(events)
        controller.scrollView.layoutSubtreeIfNeeded()
    }

    @Test("The height of a row follows from its description, with four lines at most")
    func heights() {
        let long = String(repeating: "The network changed again. ", count: 40)
        show(events(["Short.", "With `deriba status`.", long]))
        let heights = (0..<3).map { index in table.rect(ofRow: index).height }
        #expect(heights[0] == heights[1])
        #expect(heights[2] == heights[0] + 3 * (heights[0] - 8))
        // In a wider window, the text needs fewer lines.
        let middle = String(repeating: "The network changed again. ", count: 4)
        show(events([middle]))
        let narrow = table.rect(ofRow: 0).height
        window.setContentSize(CGSize(width: 1_600, height: 300))
        controller.scrollView.layoutSubtreeIfNeeded()
        #expect(table.rect(ofRow: 0).height < narrow)
        #expect(table.rect(ofRow: 0).height == heights[0])
    }

    @Test("New events do not move the rows that a person reads")
    func keepsPlace() {
        let all = events((0..<60).map { number in "Event \(number)." })
        show(Array(all.dropFirst(5)))
        table.scroll(CGPoint(x: 0, y: table.rect(ofRow: 20).minY + 7))
        let before = table.visibleRect.minY - table.rect(ofRow: 20).minY
        show(all)
        #expect(table.numberOfRows == 60)
        #expect(table.visibleRect.minY - table.rect(ofRow: 25).minY == before)
    }

    @Test("A table inside a page has room for all of its rows, so it cannot scroll")
    func wholeTable() throws {
        struct Row: Identifiable {
            let id: Int
        }
        for rowCount in [1, 5, 12] {
            let view = NSHostingView(rootView: Table((0..<rowCount).map(Row.init)) {
                TableColumn("Number") { row in Text("\(row.id)") }
            }.showsWholeTable(rowCount: rowCount))
            window.contentView = view
            view.layoutSubtreeIfNeeded()
            let table = try #require(view.descendants.compactMap { view in view as? NSTableView }.first)
            let clip = try #require(table.enclosingScrollView?.contentView)
            table.layoutSubtreeIfNeeded()
            #expect(table.frame.height + TableMetrics.headerHeight <= clip.bounds.height, "\(rowCount) rows")
        }
    }

    @Test("The link of all time windows is read ahead, each one once")
    func linkAhead() async throws {
        let commands = Mutex<[RetroCommand]>([])
        let retro = Retro(runner: RunnerWithAnswers { command in
            commands.withLock { commands in commands.append(command) }
            return nil
        })
        await retro.readLinkAhead()
        #expect(commands.withLock(\.count) == TimeWindow.Span.allCases.count)
        for span in TimeWindow.Span.allCases {
            _ = try await retro.link(.last(span))
        }
        #expect(commands.withLock(\.count) == TimeWindow.Span.allCases.count)

        // After one minute, only the time windows whose rows cover one minute have a new row.
        let measuredUntil = Date(timeIntervalSince1970: 1_798_113_600)
        commands.withLock { commands in commands = [] }
        await retro.measurementsWereStored(from: measuredUntil, until: measuredUntil.addingTimeInterval(60))
        await retro.readLinkAhead()
        let windowsWithNewRow = TimeWindow.Span.allCases.map(TimeWindow.last).filter { window in window.rowSeconds == 60 }
        #expect(!windowsWithNewRow.isEmpty)
        #expect(Set(commands.withLock(\.self)) == Set(windowsWithNewRow.map(RetroCommand.link)))

        // An event can change all rows.
        commands.withLock { commands in commands = [] }
        await retro.measurementsWereStored()
        await retro.readLinkAhead()
        #expect(commands.withLock(\.count) == TimeWindow.Span.allCases.count)
    }

    @Test("A press on the title of a column has no effect where the column has no order")
    func titlesWithoutOrder() throws {
        let table = NSTableView(frame: CGRect(x: 0, y: 0, width: 400, height: 100))
        for title in ["Fixed", "Sortable"] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(title))
            column.width = 150
            table.addTableColumn(column)
        }
        table.tableColumns[1].sortDescriptorPrototype = NSSortDescriptor(key: "name", ascending: true)
        let header = try #require(table.headerView)
        header.frame = CGRect(x: 0, y: 0, width: 400, height: 28)
        let fixed = header.headerRect(ofColumn: 0), sortable = header.headerRect(ofColumn: 1)
        #expect(ColumnTitles.hasNoEffect(at: CGPoint(x: fixed.midX, y: 10), in: header))
        #expect(!ColumnTitles.hasNoEffect(at: CGPoint(x: sortable.midX, y: 10), in: header))
        // A drag at the edge of a column title still changes the width of the column.
        #expect(!ColumnTitles.hasNoEffect(at: CGPoint(x: fixed.maxX - 2, y: 10), in: header))
    }
}

private extension NSView {
    var descendants: [NSView] {
        subviews + subviews.flatMap(\.descendants)
    }
}

import SwiftUI

/// The Events page: the event log of the time window as a table with filters. The graphs mark the same events
/// on their time axes.
struct EventsPlace: View {
    @Environment(AppModel.self) private var app
    @State private var searchText = ""
    @State private var category: EventCategory?
    @State private var targetIdentifier: String?

    var body: some View {
        Loaded(id: "events") { retro, window in
            try await retro.events(window)
        } content: { state in
            let events = events(of: state)
            EventTable(events: events)
            .overlay {
                if events.isEmpty {
                    LoadStateView(state: state) { _ in
                        reasonForNoEvents
                    }
                }
            }
            .smallestPageSize()
        }
        .searchable(text: $searchText, prompt: "Search Events")
        .toolbar {
            ToolbarItem {
                // The symbol is filled while a filter is active, as in the apps of macOS.
                Menu {
                    Picker("Kind of Event", selection: $category) {
                        Text("All Events").tag(EventCategory?.none)
                        Divider()
                        ForEach(EventCategory.allCases) { category in
                            Label(category.title, systemImage: category.symbolName)
                                .tag(EventCategory?.some(category))
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    Picker("Target", selection: $targetIdentifier) {
                        Text("All Targets").tag(String?.none)
                        Divider()
                        ForEach(app.monitor.targets) { target in
                            Text(target.name.name)
                                .tag(String?.some(target.targetIdentifier))
                        }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label(
                        filterTitle.map { title in "Filter: \(title)" } ?? "Filter",
                        systemImage: filterTitle == nil
                            ? "line.3.horizontal.decrease.circle"
                            : "line.3.horizontal.decrease.circle.fill"
                    )
                }
                .menuIndicator(.hidden)
                .help("Show only the events of one kind or of one target")
            }
        }
    }

    /// Such as "Alerts, Cloudflare", or nil without a filter.
    private var filterTitle: String? {
        let titles = [category?.title, targetIdentifier.map { identifier in TargetName(identifier: identifier).name }]
            .compactMap { title in title }
        return titles.isEmpty ? nil : titles.joined(separator: ", ")
    }

    private var filterPhrase: String {
        switch (category, targetIdentifier) {
        case (_, nil): "this kind"
        case (nil, _): "this target"
        default: "this kind and this target"
        }
    }

    /// The events that match the filters, the newest first.
    private func events(of state: LoadState<[Event]>) -> [Event] {
        (state.value ?? []).reversed().filter { event in
            if let category, event.eventKind.category != category {
                return false
            }
            if let targetIdentifier, event.targetIdentifier != targetIdentifier {
                return false
            }
            if !searchText.isEmpty,
               !event.description.localizedCaseInsensitiveContains(searchText),
               !event.eventKind.title.localizedCaseInsensitiveContains(searchText) {
                return false
            }
            return true
        }
    }

    @ViewBuilder
    private var reasonForNoEvents: some View {
        if !searchText.isEmpty {
            ContentUnavailableView.search(text: searchText)
        } else if let filterTitle {
            ContentUnavailableView {
                Label(filterTitle, systemImage: category?.symbolName ?? Place.targets.symbolName)
            } description: {
                Text("Deriba did not record any events of \(filterPhrase) in \(app.navigation.timeWindow.phrase).")
            } actions: {
                Button("Show All Events") {
                    category = nil
                    targetIdentifier = nil
                }
            }
        } else {
            ContentUnavailableView(
                "Deriba Did Not Record Any Events",
                systemImage: Place.events.symbolName,
                description: Text("Alerts, changes to your network, repairs and your own notes appear in this list. To see older events, choose a longer time window.")
            )
        }
    }
}

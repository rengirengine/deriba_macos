import Foundation

/// A page of the main window, listed in the sidebar.
///
/// The second group of the sidebar contains the places that a packet passes on its way from this Mac to a
/// target on the internet. `deriba diagnose` identifies one of them as the location of a problem. Each graph
/// is on the page of the place that it measures. The pages of the first group concern the whole connection.
///
/// To add a page, add a case, its `SidebarItem` and its view in `PlaceView`. The compiler reports each switch
/// that requires the new case.
enum Place: String, CaseIterable, Identifiable, Sendable {
    // The connection as a whole.
    case overview
    case outages
    case events
    case targets
    // The places on the way. The sidebar lists them in this order.
    case thisMac
    case wifi
    case localNetwork
    case route
    case internet

    var id: String { rawValue }

    enum Group: CaseIterable, Sendable {
        case connection
        case way

        /// The top group of a sidebar usually has no title.
        var title: String? {
            switch self {
            case .connection: nil
            case .way: "Parts of the Connection"
            }
        }

        var places: [Place] {
            Place.allCases.filter { place in place.group == self }
        }
    }

    /// The window and the menu also use the title.
    private struct SidebarItem {
        let group: Group
        let title: String
        let symbolName: String
        /// What the user finds on the page. It is the help tag of the item.
        let contents: String
    }

    private var sidebarItem: SidebarItem {
        switch self {
        case .overview:
            SidebarItem(
                group: .connection, title: "Overview", symbolName: "scope",
                contents: "The state of your internet connection and the most important graphs"
            )
        case .outages:
            SidebarItem(
                group: .connection, title: "Outages", symbolName: "bolt.horizontal",
                contents: "Outages and periods of packet loss with their times and causes"
            )
        case .events:
            SidebarItem(
                group: .connection, title: "Events", symbolName: "list.bullet.rectangle",
                contents: "Alerts, changes to your network, repairs and your notes"
            )
        case .targets:
            SidebarItem(
                group: .connection, title: "Targets", symbolName: "target",
                contents: "Round-trip times and packet loss of all targets in one table"
            )
        case .thisMac:
            SidebarItem(
                group: .way, title: "This Mac", symbolName: "laptopcomputer",
                contents: "The traffic of this Mac and its effect on the round-trip times"
            )
        case .wifi:
            SidebarItem(
                group: .way, title: "Wi-Fi", symbolName: "wifi",
                contents: "The strength of the Wi-Fi signal and the details of the connection"
            )
        case .localNetwork:
            SidebarItem(
                group: .way, title: "Local Network", symbolName: "wifi.router",
                contents: "How quickly your router and other devices in your local network respond"
            )
        case .route:
            SidebarItem(
                group: .way, title: "Route", symbolName: "point.topleft.down.to.point.bottomright.curvepath",
                contents: "The routers along the path to a target with their round-trip times and packet loss"
            )
        case .internet:
            SidebarItem(
                group: .way, title: "Internet", symbolName: "globe",
                contents: "How quickly the targets on the internet respond and how many pings are lost"
            )
        }
    }

    var group: Group { sidebarItem.group }
    var title: String { sidebarItem.title }
    var symbolName: String { sidebarItem.symbolName }
    var contents: String { sidebarItem.contents }

    /// True if the toolbar offers the choice between 3D and 2D graphs. The tiles of the dashboard are always
    /// 2D.
    var hasSolidGraphs: Bool {
        switch self {
        case .overview, .outages, .thisMac, .wifi, .localNetwork, .route, .internet: true
        case .events, .targets: false
        }
    }

    /// The digit of the keyboard shortcut, which exists for the first nine places.
    var shortcutDigit: Character? {
        zip(Place.allCases, "123456789").first { place, _ in place == self }?.1
    }
}

extension Layer {
    /// The place whose page shows the targets of this layer.
    var place: Place {
        switch self {
        case .thisComputer: .thisMac
        case .router, .localNetwork: .localNetwork
        case .internet: .internet
        }
    }
}

extension ProblemLocation {
    /// The place in the sidebar that belongs to the location of the problem, or nil.
    var place: Place? {
        switch self {
        case .load, .notConnected: .thisMac
        case .wifi: .wifi
        case .localNetwork: .localNetwork
        case .provider, .vpnOrProvider: .route
        // Deriba counts a target whose name cannot be resolved as an internet target, so its failed checks
        // are on that page.
        case .ipv4, .ipv6, .destination, .nameResolution: .internet
        case .ok, .notMeasured, .unknownLocation, .other: nil
        }
    }
}

import Foundation
import Observation

/// The current page, time window and sheet of the main window.
@MainActor
@Observable
final class Navigation {
    var place: Place = .overview

    /// The time window of all pages. While `isLive` is true, it is the last hour, and the live graphs have
    /// their own time axis. If the trial ends, the standard window replaces a longer one until the user has
    /// the full version.
    var timeWindow: TimeWindow { isWindowOfHistory && !hasHistory ? .standard : chosenWindow }
    private var chosenWindow = TimeWindow.standard
    /// True if `chosenWindow` began more than 24 hours ago when the user selected it.
    private var isWindowOfHistory = false
    /// The ping graphs show the live pings of the recorder. This is always false after launch, because Live
    /// requires a running deriba process.
    private(set) var isLive = false
    var liveAxisLength = LiveRows.AxisLength.oneMinute
    /// True while the toolbar shows the fields for a custom period.
    var choosesPeriod = false

    var sheet: Sheet?
    /// The page of the settings window. Buttons in the main window can select it.
    var settingsPane = SettingsPane.general

    /// The selected target of the Route page. Other pages set it to open the route of a target.
    var routeTargetIdentifier: String?
    /// The selected row of the Targets page. It is kept while the user looks at another page.
    var targetIdentifier: String?

    enum Sheet: Hashable, Identifiable {
        case note
        case providerReport
        case setup
        /// The offer of the full version, with the locked function that the user tried to use.
        case fullVersion(LockedFunction?)

        var id: Self { self }
    }

    enum SettingsPane: String, CaseIterable, Identifiable {
        case general = "General"
        case targets = "Targets"
        case notifications = "Notifications"
        case advanced = "Advanced"

        var id: Self { self }
    }

    @ObservationIgnored private let license: License?

    /// Without a `License` object, nothing is locked.
    init(license: License? = nil) {
        self.license = license
    }

    /// True if the user can view measurements that are older than 24 hours.
    var hasHistory: Bool { license?.allows(.history) != false }

    func show(_ place: Place) {
        self.place = place
    }

    /// Shows a time window, or the offer of the full version if the window requires it.
    func show(_ timeWindow: TimeWindow) {
        if timeWindow.isLongerThanLastDay(), !hasHistory {
            sheet = .fullVersion(.history)
        } else {
            choose(timeWindow)
        }
    }

    func showLive() {
        choose(.last(.oneHour), isLive: true)
    }

    private func choose(_ timeWindow: TimeWindow, isLive: Bool = false) {
        chosenWindow = timeWindow
        isWindowOfHistory = timeWindow.isLongerThanLastDay()
        self.isLive = isLive
        choiceBeforeMoment = nil
    }

    // MARK: The 30 minutes around a moment

    /// The selection in the toolbar that a click on a moment in a graph replaced.
    enum Choice: Equatable {
        case live
        case window(TimeWindow)

        /// The name of the selection for use in the middle of a sentence.
        var phrase: String {
            switch self {
            case .live: "the live graphs"
            case .window(let window): window.phrase
            }
        }
    }

    /// The length of the time window around a moment. At this length, each minute has its own column.
    static let secondsAroundMoment: TimeInterval = 1_800

    /// The selection that `leaveMoment` restores.
    private(set) var choiceBeforeMoment: Choice?

    /// False if the current time window is not longer than the window around a moment.
    var canShowMoment: Bool { timeWindow.seconds > Self.secondsAroundMoment }

    /// Shows the 30 minutes around a moment, or the latest 30 minutes if the moment is close to the current
    /// time.
    func showMoment(_ moment: Date, now: Date = .now) {
        guard canShowMoment else {
            return
        }
        let choice = isLive ? Choice.live : .window(timeWindow)
        // The window ends at a full minute, because deriba omits incomplete minutes.
        let latest = (min(moment.addingTimeInterval(Self.secondsAroundMoment / 2), now).timeIntervalSince1970 / 60).rounded(.down) * 60
        choose(.between(
            Date(timeIntervalSince1970: latest - Self.secondsAroundMoment), Date(timeIntervalSince1970: latest)
        ))
        choiceBeforeMoment = choice
    }

    func leaveMoment() {
        switch choiceBeforeMoment {
        case .live: showLive()
        case .window(let window): choose(window)
        case nil: break
        }
    }
}

enum WindowIdentifier {
    static let main = "main"
    static let ping = "ping"
    static let help = "help"
}

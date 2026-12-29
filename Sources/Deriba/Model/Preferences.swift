/// The stored settings of the app. Never change a key, because users would lose the stored value.
enum Preferences {
    /// With the menu bar item, the app keeps running after its last window has closed.
    static let showsMenuBarItem = Preference(key: "showsMenuBarItem", defaultValue: true)
    /// Shows 2D graphs instead of 3D graphs.
    static let showsFlatGraphs = Preference(key: "showsFlatGraphs", defaultValue: false)
    /// The dashboard tiles that the user has shown or hidden.
    static let dashboardTiles = Preference(key: "dashboardTiles", defaultValue: DashboardChoice())
    /// Shows a row for each host on the dashboard, even if there are many.
    static let showsAllHosts = Preference(key: "showsAllHosts", defaultValue: false)
    static let showsIncidentInspector = Preference(key: "showsIncidentInspector", defaultValue: true)
    /// The traffic rate from which a minute counts as busy on the page This Mac.
    static let busyLimit = Preference(key: "busyLimit", defaultValue: BusyLimit.standard)
    /// The address on which the recorder serves its metrics. Without an address, it does not serve them. The
    /// App Store app does not offer this setting.
    static let metricsAddress = Preference<String?>(key: "metricsAddress", defaultValue: nil)
    /// Stored as JSON.
    static let measurementPlan = Preference(key: "measurementPlan", defaultValue: MeasurementPlan.starter)
    /// The app copies a stored plan to this key if it cannot read the plan. It never reads the copy.
    static let unreadableMeasurementPlanKey = "unreadableMeasurementPlan"

    /// The version of the app from the website that last started its recorder.
    static let versionOfRecorderKey = "versionOfRecorder"

    /// The build of the App Store app that last registered its login agent. The value is missing until the
    /// user has agreed to the agent.
    static let buildOfAgentKey = "buildOfAgent"

    /// The known purchases in the App Store, stored as JSON.
    static let purchasesKey = "purchases"

    /// True if the app installed the login service and has not removed it since.
    static let expectsLoginServiceKey = "expectsLoginService"
}

struct Preference<Value: Sendable>: Sendable {
    let key: String
    let defaultValue: Value
}

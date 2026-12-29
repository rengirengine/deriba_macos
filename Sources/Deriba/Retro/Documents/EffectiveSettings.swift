import Foundation

/// The document of `deriba config explain --json`.
struct EffectiveSettingsDocument: Decodable, Sendable {
    let targets: [EffectiveSettings]
}

/// The settings of one target, including inherited and default values.
struct EffectiveSettings: Decodable, Sendable, Equatable {
    struct Setting: Decodable, Sendable, Equatable {
        let name: String
        let value: String
        /// For example "seconds". Empty for a value without a unit.
        let unit: String
        let origin: Origin
    }

    struct Origin: Decodable, Sendable, Equatable {
        let kind: OriginKind
        /// Nil for a value that is not set in the configuration.
        let position: Position?
        /// For example "inherited from the section *** Targets ***".
        let description: String
    }

    enum OriginKind: String, RetroValue {
        case setHere = "set_here"
        case inherited
        /// A setting of the probe whose value comes from the target.
        case target
        case standard = "default"

        static let unrecognized = OriginKind.standard
    }

    /// A line of the configuration file, or of a file that it includes.
    struct Position: Decodable, Sendable, Equatable {
        let file: String
        let line: Int
    }

    struct Probe: Decodable, Sendable, Equatable {
        let probeName: String
        /// The type, such as ICMP. `probeName` is the name in the configuration, which can differ.
        let probeType: String
        let settings: [Setting]
    }

    struct Storage: Decodable, Sendable, Equatable {
        let dataFilePath: String
        /// Nil for a probe that does not measure the route.
        let hopDirectory: String?
        let keptData: [KeptData]
    }

    /// The retention period of one type of measurements.
    struct KeptData: Decodable, Sendable, Equatable {
        /// For example "statistics per minute for 90 days".
        let description: String
    }

    struct Alert: Decodable, Sendable, Equatable {
        let alertName: String
        let pattern: String
        let patternExplanation: String
    }

    let targetIdentifier: String
    let settings: [Setting]
    /// `probe` and `storage` are nil for a group of targets.
    let probe: Probe?
    let storage: Storage?
    let alerts: [Alert]

    /// Searches the settings of the target first and then those of its probe.
    func value(of name: String) -> String? {
        (settings + (probe?.settings ?? [])).first { setting in setting.name == name }?.value
    }
}

// MARK: The table of the settings

extension EffectiveSettings {
    struct Section: Equatable, Identifiable {
        let title: String
        let rows: [Row]

        var id: String { title }
    }

    struct Row: Equatable {
        let name: String
        let value: String
        /// Where the value is set, for example "inherited from the section Targets". Empty for a value without an
        /// origin, such as a file path.
        var origin = ""
        /// `origin` followed by the file and the line number.
        var detailedOrigin = ""
        /// An additional text, such as the explanation of a pattern.
        var note = ""
    }

    var sections: [Section] {
        var sections = [Section(title: "Target \(targetIdentifier)", rows: settings.map(Row.init))]
        if let probe {
            sections.append(Section(title: "Probe \(probe.probeName)", rows: probe.settings.map(Row.init)))
        }
        if let storage {
            sections.append(Section(title: "Storage", rows: storage.tableRows))
        }
        sections.append(Section(title: "Alerts", rows: alerts.map { alert in
            Row(name: alert.alertName, value: alert.pattern, note: alert.patternExplanation)
        }))
        return sections.filter { section in !section.rows.isEmpty }
    }
}

extension EffectiveSettings.Row {
    init(setting: EffectiveSettings.Setting) {
        // Removes the asterisks around the name of a section, as in *** Targets ***.
        var origin = setting.origin.description.replacing(/\*{3} (.+?) \*{3}/) { match in match.1 }
        if setting.origin.kind == .target {
            origin += " (see above)"
        }
        self.init(
            name: setting.name,
            value: setting.valueWithUnit,
            origin: origin,
            detailedOrigin: origin + (setting.origin.position?.suffix ?? "")
        )
    }
}

private extension EffectiveSettings.Setting {
    /// For example "2 seconds" or "1 second".
    var valueWithUnit: String {
        if value.isEmpty {
            return "(none)"
        }
        if unit.isEmpty {
            return value
        }
        return "\(value) \(value == "1" && unit.hasSuffix("s") ? String(unit.dropLast()) : unit)"
    }
}

private extension EffectiveSettings.Position {
    var suffix: String { " (\(file):\(line))" }
}

private extension EffectiveSettings.Storage {
    var tableRows: [EffectiveSettings.Row] {
        var rows = [EffectiveSettings.Row(name: "measurements of the target", value: dataFilePath)]
        if let hopDirectory {
            rows.append(EffectiveSettings.Row(
                name: "measurements of the routers",
                value: hopDirectory,
                note: "The recorder stores these measurements in a separate file for each router that has responded. "
                    + "It keeps the statistics per minute for 30 days and the statistics per hour for 5 years."
            ))
        }
        return rows + keptData.map { kept in EffectiveSettings.Row(name: "stored data", value: kept.description) }
    }
}

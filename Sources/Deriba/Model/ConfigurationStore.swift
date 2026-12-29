import Foundation
import Observation

/// Stores the measurement plan and writes the configuration file of Deriba from it.
@MainActor
@Observable
final class ConfigurationStore {
    enum Ownership: Sendable, Equatable {
        /// The app writes this file. The App Store app keeps it in the container of its app group.
        case app(file: URL)
        /// The user wrote this file, which the app from the website shares with the `deriba` command. The app
        /// replaces it only in `takeOver`. A file of the app whose plan was lost is treated in the same way.
        case person(file: URL)
        /// A development build uses the configuration of the command-line installation and never changes it.
        case commandLine
        /// The demonstration has no configuration file.
        case demonstration
    }

    private(set) var ownership: Ownership

    /// The current plan. A file with `Ownership.person` does not contain it until `takeOver` writes it.
    private(set) var plan = Preferences.measurementPlan.defaultValue
    private(set) var isApplying = false
    /// Explains why the latest change was not applied. After launch, it can describe a stored plan that the
    /// app could not read.
    private(set) var problem: String?

    @ObservationIgnored private let retro: Retro
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var latestChange: Task<Void, Never>?

    init(ownership: Ownership, retro: Retro, defaults: UserDefaults = .standard) {
        self.ownership = ownership
        self.retro = retro
        self.defaults = defaults
        guard ownership != .commandLine else {
            return
        }
        guard let stored = defaults.object(forKey: Preferences.measurementPlan.key) else {
            // The app never parses the configuration file. If the preferences were lost or the file comes
            // from another Mac, only the file contains the targets. Treat it as the user's file to avoid
            // overwriting it.
            if case .app(let file) = ownership, let text = try? String(contentsOf: file, encoding: .utf8), text != plan.configurationText {
                self.ownership = .person(file: file)
            }
            return
        }
        if let data = stored as? Data, let storedPlan = try? JSONDecoder().decode(MeasurementPlan.self, from: data) {
            plan = storedPlan
        } else {
            // Keep a copy, because the next change of the plan overwrites the stored value.
            defaults.set(stored, forKey: Preferences.unreadableMeasurementPlanKey)
            problem = "Deriba could not read your saved targets and notifications and shows the default settings instead. Your earlier settings remain in the preferences of the app under the key `\(Preferences.unreadableMeasurementPlanKey)`."
        }
    }

    var canEdit: Bool {
        switch ownership {
        case .app, .demonstration: true
        case .person, .commandLine: false
        }
    }

    /// The path to which `takeOver` copies the user's file, or nil if there is no such file. The name is
    /// numbered if earlier copies exist.
    var placeOfCopy: URL? {
        guard case .person(let file) = ownership else {
            return nil
        }
        var place = file.appendingPathExtension("before-app"), number = 2
        while FileManager.default.fileExists(atPath: place.path) {
            place = file.appendingPathExtension("before-app-\(number)")
            number += 1
        }
        return place
    }

    /// A missing file and a file that begins with `MeasurementPlan.firstLine` belong to the app. Any other
    /// file belongs to the user.
    static func ownership(ofFile file: URL) -> Ownership {
        guard let content = try? String(contentsOf: file, encoding: .utf8) else {
            return isMissing(file) ? .app(file: file) : .person(file: file)
        }
        return content.hasPrefix(MeasurementPlan.firstLine) ? .app(file: file) : .person(file: file)
    }

    /// `attributesOfItem` does not follow symbolic links. A link whose target is unavailable, for example on
    /// a disconnected disk, counts as an existing file of the user.
    private static func isMissing(_ file: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: file.path)) == nil
    }

    /// Throws if the user has replaced the file while the app was running. The new `ownership` makes the
    /// settings offer `takeOver` again.
    private func requireOwnFile(_ file: URL) throws {
        let present = Self.ownership(ofFile: file)
        guard present == .app(file: file) else {
            ownership = present
            throw FileOfPerson()
        }
    }

    private struct FileOfPerson: LocalizedError {
        let errorDescription: String? = "Another program has changed the configuration file since Deriba wrote it. To keep these changes, Deriba did not overwrite the file. If you want to replace it, click Manage the Targets in the App in the settings."
    }

    /// The recorder does not start without a configuration file.
    func writeConfigurationIfMissing() throws {
        guard case .app(let file) = ownership, Self.isMissing(file) else {
            return
        }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(plan.configurationText.utf8).write(to: file, options: .atomic)
        try store(plan)
    }

    private func store(_ plan: MeasurementPlan) throws {
        defaults.set(try JSONEncoder().encode(plan), forKey: Preferences.measurementPlan.key)
    }

    func createConfiguration() async throws {
        switch ownership {
        case .app:
            try writeConfigurationIfMissing()
        case .person, .commandLine:
            try await retro.createConfiguration()
        case .demonstration:
            break
        }
    }

    /// Changes the plan, writes the configuration file and tells the recorder to reload it. If a step fails,
    /// all three keep their previous state, and `problem` contains the reason. Changes run one after another
    /// because each one builds on the result of the previous one.
    func change(_ edit: @escaping @MainActor (inout MeasurementPlan) -> Void) async {
        let earlier = latestChange
        let change = Task {
            await earlier?.value
            await apply(edit)
        }
        latestChange = change
        await change.value
    }

    private func apply(_ edit: @MainActor (inout MeasurementPlan) -> Void) async {
        guard canEdit else {
            return
        }
        var candidate = plan
        edit(&candidate)
        problem = candidate.problem
        guard problem == nil, candidate != plan else {
            return
        }
        isApplying = true
        defer { isApplying = false }
        do {
            if case .app(let file) = ownership {
                try requireOwnFile(file)
                try await write(candidate, to: file)
            }
            plan = candidate
            try store(candidate)
        } catch {
            problem = error.sentenceForUser
        }
    }

    func dismissProblem() {
        problem = nil
    }

    /// Copies the user's file to `placeOfCopy` and replaces it with the plan of the app. Ask the user for
    /// permission before calling this method. If a step fails, the file remains unchanged, and `problem`
    /// contains the reason.
    func takeOver() async {
        guard case .person(let file) = ownership, let copy = placeOfCopy else {
            return
        }
        problem = nil
        isApplying = true
        defer { isApplying = false }
        do {
            // Copying a symbolic link itself would create a second link to the new file.
            try FileManager.default.copyItem(at: file.resolvingSymlinksInPath(), to: copy)
            do {
                try await write(plan, to: file)
            } catch {
                if FileManager.default.contentsEqual(atPath: file.path, andPath: copy.path) {
                    try? FileManager.default.removeItem(at: copy)
                }
                throw error
            }
            ownership = .app(file: file)
            try store(plan)
        } catch {
            problem = error.sentenceForUser
        }
    }

    /// deriba checks the new file before it replaces the previous one. The previous file is restored if the
    /// recorder cannot load the new one.
    private func write(_ candidate: MeasurementPlan, to file: URL) async throws {
        try writeConfigurationIfMissing()
        // `replaceItemAt` does not replace symbolic links, so the target of the link is replaced.
        let place = file, file = file.resolvingSymlinksInPath()
        let previous = try Data(contentsOf: file), next = Data(candidate.configurationText.utf8)
        // The user could already have a file named config.new.
        let candidateFile = file.appendingPathExtension("new-\(UUID().uuidString)")
        try next.write(to: candidateFile, options: .atomic)
        do {
            try await retro.checkConfiguration(at: candidateFile)
            // The user could have saved the file during the check, which takes a few seconds.
            guard try Data(contentsOf: file) == previous else {
                ownership = Self.ownership(ofFile: place)
                throw FileOfPerson()
            }
        } catch {
            try? FileManager.default.removeItem(at: candidateFile)
            throw error
        }
        _ = try FileManager.default.replaceItemAt(file, withItemAt: candidateFile)
        do {
            try await retro.reload()
        } catch let failure as RetroFailure where failure.isAboutStoppedDaemon {
            // The recorder is stopped. It reads the file when it starts.
        } catch {
            if try Data(contentsOf: file) == next {
                try previous.write(to: file, options: .atomic)
            }
            throw error
        }
    }
}

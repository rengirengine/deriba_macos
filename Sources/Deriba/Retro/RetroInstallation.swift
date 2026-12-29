import Foundation
import Security

/// The copy of deriba that the app runs, and the environment of its commands.
struct RetroInstallation: Sendable, Equatable {
    enum Kind: Sendable, Equatable {
        /// The App Store app, with deriba inside its login agent (wiki/developers/app-store.md, "Bundle").
        /// `agentPropertyListName` is the file in Contents/Library/LaunchAgents that defines the login agent.
        case bundled(agentPropertyListName: String)
        /// The app from the website or from Homebrew, without a sandbox. It uses the same files as the
        /// command-line installation, so both share one recorder.
        case direct
        /// A development build with deriba from a source tree or from a command-line installation.
        case development
    }

    let kind: Kind
    let retroProgram: URL
    let environment: [String: String]

    /// The path of deriba in the App Store app. contrib/macos/appstore/embed.sh in the deriba_cli repository
    /// creates it.
    static let bundledProgramPath = "Contents/Helpers/DeribaAgent.app/Contents/Helpers/deriba"

    /// The path of deriba in the app from the website. Website/build.sh creates it.
    static let directProgramPath = "Contents/Resources/deriba/bin/deriba"

    /// The environment variable with the path of deriba for a development build.
    static let programVariable = "DERIBA_PROGRAM"

    /// Returns nil if the app cannot find deriba.
    static func locate() -> RetroInstallation? {
        let bundle = Bundle.main, processEnvironment = ProcessInfo.processInfo.environment
        let bundledProgram = bundle.bundleURL.appending(path: bundledProgramPath)
        if FileManager.default.isExecutableFile(atPath: bundledProgram.path),
           let bundleIdentifier = bundle.bundleIdentifier {
            var environment = processEnvironment
            // Deriba stores its files in the container of this app group. The property list of the login
            // agent sets the same variable, so the recorder uses the same files.
            if let applicationGroup = firstApplicationGroup() {
                environment["DERIBA_APP_GROUP"] = applicationGroup
            }
            return RetroInstallation(
                kind: .bundled(agentPropertyListName: bundleIdentifier + ".agent.plist"),
                retroProgram: bundledProgram,
                environment: environment
            )
        }
        let directProgram = bundle.bundleURL.appending(path: directProgramPath)
        if FileManager.default.isExecutableFile(atPath: directProgram.path) {
            return RetroInstallation(kind: .direct, retroProgram: directProgram, environment: processEnvironment)
        }
        for candidate in developmentPrograms(processEnvironment) {
            if FileManager.default.isExecutableFile(atPath: candidate.path) {
                return RetroInstallation(kind: .development, retroProgram: candidate, environment: processEnvironment)
            }
        }
        return nil
    }

    /// The message for the user when `locate` returns nil.
    static func sentenceAboutMissingProgram(
        processEnvironment: [String: String] = ProcessInfo.processInfo.environment
    ) -> String {
        let programs = developmentPrograms(processEnvironment).map { program in "`\(program.path)`" }
        let problem = "The app could not find the program deriba, which measures your internet connection."
        guard !programs.isEmpty else {
            return "\(problem) Delete this incomplete copy of the app, and install Deriba again."
        }
        return "\(problem) The app searched for \(programs.formatted(.list(type: .and))). Run `make build` in the deriba_cli repository, and open the app again."
    }

    /// The app group from the entitlements in the signature of the app, which are the only place that defines
    /// it.
    static func firstApplicationGroup() -> String? {
        guard let task = SecTaskCreateFromSelf(nil) else {
            return nil
        }
        let value = SecTaskCopyValueForEntitlement(task, "com.apple.security.application-groups" as CFString, nil)
        let groups = value as? [String]
        return groups?.first
    }

    private static func developmentPrograms(_ processEnvironment: [String: String]) -> [URL] {
        var programs: [URL] = []
        if let path = processEnvironment[programVariable], !path.isEmpty {
            programs.append(URL(filePath: path))
        }
        #if DEBUG
        // The deriba_cli repository in the same folder as this package. The path of this file is
        // deriba_macos/Sources/Deriba/Retro/RetroInstallation.swift.
        let package = URL(filePath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        programs.append(package.deletingLastPathComponent().appending(path: "deriba_cli/bin/deriba"))
        #endif
        return programs
    }
}

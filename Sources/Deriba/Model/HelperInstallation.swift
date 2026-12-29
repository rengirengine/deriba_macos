import Foundation

/// Installs the helper, which makes the repairs that require root.
///
/// macOS requests the password in its own dialog, so the app never receives it.
enum HelperInstallation {
    private static let script = """
        on run arguments
            do shell script (quoted form of item 1 of arguments) & " helper install" ¬
                with prompt "macOS requires the password of an administrator once so that Deriba can install its helper, a small background program with administrator rights that makes repairs." with administrator privileges
        end run
        """

    /// Returns false if the user cancels the password dialog. The dialog closes when the app quits.
    static func install(program: URL, interpreter: URL = URL(filePath: "/usr/bin/osascript")) async throws -> Bool {
        let runner = ProcessRetroRunner(installation: RetroInstallation(
            kind: .direct, retroProgram: interpreter, environment: ProcessInfo.processInfo.environment
        ))
        do {
            _ = try await runner.output(of: RetroCommand(["-e", script, program.path]))
            return true
        } catch let failure as RetroFailure {
            // AppleScript reports a canceled dialog with the error number -128.
            if failure.sentence.contains("-128") {
                return false
            }
            throw RetroFailure(sentence: "Deriba could not install its helper: \(failure.sentence)")
        }
    }
}

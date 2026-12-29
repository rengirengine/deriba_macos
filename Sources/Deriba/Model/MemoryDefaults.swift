import Foundation

/// Preferences that exist only in memory, for the demonstration and the tests. A suite of `UserDefaults`
/// would leave a file in ~/Library/Preferences. Views with `@AppStorage` observe the changes.
final class MemoryDefaults: UserDefaults {
    private var values: [String: Any] = [:]

    override func object(forKey name: String) -> Any? { values[name] }
    override func string(forKey name: String) -> String? { values[name] as? String }
    override func data(forKey name: String) -> Data? { values[name] as? Data }
    override func removeObject(forKey name: String) { set(nil, forKey: name) }

    /// Reports a change only if the value differs, as `UserDefaults` does. While the app has no open window,
    /// SwiftUI writes the visibility of the menu bar item again after each change. The app would then hang.
    override func set(_ value: Any?, forKey name: String) {
        guard value as? NSObject != values[name] as? NSObject else {
            return
        }
        willChangeValue(forKey: name)
        values[name] = value
        didChangeValue(forKey: name)
    }
}

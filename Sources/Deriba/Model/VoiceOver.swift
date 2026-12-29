import Accessibility
import Foundation

/// Announces changes outside the focused element to VoiceOver, such as the result of a repair.
enum VoiceOver {
    @MainActor
    static func speak(_ text: String) {
        // deriba marks commands and settings with backticks.
        var announcement = AttributedString(text.replacing("`", with: ""))
        // If the button of the action disappears, VoiceOver reads the next element. The high priority ensures
        // that the result is still announced.
        announcement.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(announcement).post()
    }
}

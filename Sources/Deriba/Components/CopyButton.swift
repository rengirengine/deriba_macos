import AppKit
import SwiftUI

struct CopyButton: View {
    let text: String
    var title = "Copy"

    var body: some View {
        Button(title) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
    }
}

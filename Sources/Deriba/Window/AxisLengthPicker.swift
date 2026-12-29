import SwiftUI

/// The picker for the length of the time axis of the live graphs. The window sets the style that fits in its
/// toolbar.
struct AxisLengthPicker: View {
    @Binding var length: LiveRows.AxisLength

    var body: some View {
        Picker("Time Axis", selection: $length) {
            ForEach(LiveRows.AxisLength.allCases) { length in
                Text(Self.shortTitle(of: length))
                    .help("Show the last \(Format.duration(seconds: length.seconds)) in the live graphs")
                    .tag(length)
            }
        }
        .fixedSize()
    }

    static func shortTitle(of length: LiveRows.AxisLength) -> String {
        Format.shortDuration(seconds: length.seconds, width: .narrow)
    }
}

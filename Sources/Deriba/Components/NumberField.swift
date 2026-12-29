import SwiftUI

/// A number field with a stepper. The title is only for VoiceOver, because the row of the form shows the
/// label.
struct NumberField: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step = 1
    var unit: String?
    let width: CGFloat

    var body: some View {
        HStack(spacing: 6) {
            TextField(title, value: $value, format: .number)
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .frame(width: width)
            if let unit {
                Text(unit)
            }
            Stepper(title, value: $value, in: range, step: step)
                .labelsHidden()
        }
    }
}

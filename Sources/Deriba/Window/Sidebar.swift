import SwiftUI

/// The list of all pages. The first group concerns the whole connection. The second group follows the path of
/// a packet, ordered by the distance from this Mac.
struct Sidebar: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        List(selection: selection) {
            ForEach(Place.Group.allCases, id: \.self) { group in
                if let title = group.title {
                    Section(title) {
                        rows(of: group)
                    }
                } else {
                    Section {
                        rows(of: group)
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            RecorderStatus()
        }
    }

    private func rows(of group: Place.Group) -> some View {
        ForEach(group.places) { place in
            SidebarRow(place: place, attention: app.monitor.attention(at: place), severity: app.monitor.severity)
                .tag(place)
        }
    }

    /// Ignores an empty selection, because the sidebar always has a selected page.
    private var selection: Binding<Place?> {
        Binding(
            get: { app.navigation.place },
            set: { place in
                if let place {
                    app.navigation.place = place
                }
            }
        )
    }
}

private struct SidebarRow: View {
    let place: Place
    let attention: Monitor.Attention
    let severity: Severity

    var body: some View {
        HStack {
            Label(place.title, systemImage: place.symbolName)
            Spacer()
            if let symbolName = attention.symbolName {
                Image(systemName: symbolName)
                    .foregroundStyle(attention == .placeOfProblem ? severity.color : .secondary)
                    .accessibilityLabel(attention.description ?? "")
            }
        }
        .help(place.contents)
    }
}

/// The state of the recorder at the bottom of the sidebar, with the button that starts or stops it.
private struct RecorderStatus: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let isRecording = app.monitor.isRecording
        HStack(spacing: 8) {
            Image(systemName: isRecording ? "record.circle.fill" : "stop.circle")
                .foregroundStyle(isRecording ? Color.red : Color.secondary)
                .imageScale(.large)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(isRecording ? "Recording" : "Not Recording")
                    .font(.callout.weight(.medium))
                // "Measured until 11:58 PM" is slightly too wide for the space beside the button, so the text shrinks
                // instead of wrapping at some times of the day.
                Text(detail)
                    .font(.caption)
                    .monospacedDigit()
                    .lineLimit(app.monitor.measuredUntil == nil ? 2 : 1)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            if app.recorder.isBusy {
                ProgressView()
                    .controlSize(.small)
            } else {
                Button(isRecording ? "Stop" : "Start") {
                    app.toggleRecording()
                }
                .controlSize(.small)
                .help(isRecording
                    ? "Stop measuring your internet connection without deleting the measurements"
                    : "Measure your internet connection in the background, even after you close this window")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var detail: String {
        switch app.recorder.activity {
        case .starting:
            return "Starting…"
        case .stopping:
            return "Stopping…"
        case .idle:
            break
        }
        return app.monitor.progress ?? "Your connection is not being measured"
    }
}

import SwiftUI

/// The Wi-Fi page: the signal over the time window and the details of the current connection.
struct WiFiPlace: View {
    @Environment(AppModel.self) private var app
    @State private var live = LiveLink()

    var body: some View {
        PlacePage {
            GraphSlot(SignalGraph(live: live))
            Loaded(id: "wifi", usesTimeWindow: false) { retro, window in
                try await retro.link(window)
            } content: { state in
                if let link = state.value {
                    connection(of: link)
                }
            }
        }
        .taskInOpenWindow {
            await live.follow(with: app.retro)
        }
    }

    private func connection(of link: LinkDocument) -> some View {
        PageSection("Current Wi-Fi Connection") {
            if let wifi = link.wifi {
                Facts([
                    Fact("Network", wifi.networkName),
                    Fact("Access Point", wifi.accessPoint),
                    Fact("Channel", channel(of: wifi)),
                    Fact("Signal", signal(of: link)),
                    Fact("Noise", wifi.noiseDbm.map(Format.decibelMilliwatts)),
                    Fact("Signal Above Noise", wifi.signalToNoiseDecibels.map { value in
                        value.formatted(.number.precision(.fractionLength(0))) + " dB"
                    }),
                    Fact("Transmission Rate", wifi.transmitRateMegabitsPerSecond.map(Format.megabitsPerSecond)),
                    Fact("Wi-Fi Standard", wifi.phyMode),
                ])
            }
            ForEach(Self.sentences(about: link), id: \.self) { sentence in
                SentenceText(sentence)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// The values that Deriba could not read, or the reason why there is no Wi-Fi connection.
    static func sentences(about link: LinkDocument) -> [String] {
        if link.wifi == nil, link.problems.isEmpty, let interfaceName = link.interfaceName {
            return ["This Mac is connected to the network through the interface \(interfaceName) instead of Wi-Fi."]
        }
        return link.problems.map(SentenceText.complete)
    }

    private func channel(of wifi: WiFiConnection) -> String? {
        guard let channel = wifi.channel else {
            return nil
        }
        // Such as "149 (5 GHz, 80 MHz wide)".
        var parts: [String] = []
        if let band = wifi.bandGigahertz {
            parts.append("\(Format.axis(band)) GHz")
        }
        if let width = wifi.channelWidthMegahertz {
            parts.append("\(width.formatted(.number.precision(.fractionLength(0)))) MHz wide")
        }
        return parts.isEmpty ? String(channel) : "\(channel) (\(parts.joined(separator: ", ")))"
    }

    private func signal(of link: LinkDocument) -> String? {
        guard let signal = link.wifi?.signalDbm else {
            return nil
        }
        guard let strength = link.signalStrength else {
            return Format.decibelMilliwatts(signal)
        }
        return "\(Format.decibelMilliwatts(signal)) (\(strength.title.lowercased()))"
    }
}

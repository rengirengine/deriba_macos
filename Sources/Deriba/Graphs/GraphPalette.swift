import SwiftUI

/// The tones of one color of the graphs. Each face of a solid has one flat tone, without a gradient or a
/// shadow (`Stage`).
struct Ink: Sendable {
    /// The tone closest to the background of the window.
    let wash: Color
    /// The front of a solid.
    let body: Color
    /// The tone for text and for lines on the background of the window, such as the connecting line of a tag.
    /// Its contrast to the window is at least 4.5 to 1.
    let line: Color
    /// The tone for the edges of a solid, the darkest one in light and dark mode. It contrasts with the body,
    /// not with the window.
    let deep: Color
    /// The pale tone that is mixed into the lid. White would make the lids of the warm colors look cream.
    let light: Color

    /// The top face of a solid.
    var lid: Color {
        body.mix(with: light, by: 0.55)
    }

    /// The right face of a solid.
    var flank: Color {
        body.mix(with: deep, by: 0.45)
    }

    /// The tone of details on the face of a figure, such as the screen of the computer. Its contrast to the
    /// body is at least 3 to 1.
    var mark: Color {
        deep.mix(with: .black, by: 0.4)
    }

    /// A paler version of the ink, for large or less important solids.
    var quiet: Ink {
        Ink(wash: wash, body: middle, line: line, deep: deep, light: light)
    }

    /// A darker version of the ink. Flat drawings use it instead of `quiet`, because a flat area in a pale
    /// tone would look washed out.
    var deepened: Ink {
        Ink(wash: wash, body: flank, line: line, deep: deep, light: light)
    }

    /// The ink of a figure that is drawn on an area of this ink.
    var onItself: Ink {
        Ink(wash: wash, body: light, line: line, deep: deep, light: .white)
    }

    var middle: Color {
        wash.mix(with: body, by: 0.5)
    }
}

/// The colors of the graphs for light or dark mode, derived from the app icon. Everything that is not a
/// measurement, such as the floor, the ruler and the tags, is gray.
///
/// Four inks form a scale from good to bad:
///
/// | Ink    | A measurement                 | A state        |
/// |--------|-------------------------------|----------------|
/// | lagoon | The usual, or the fastest     | OK             |
/// | brass  | Slower than the usual         | Slow           |
/// | peach  | The slowest                   | Packet loss    |
/// | coral  | Lost                          | Down           |
///
/// Sapphire and pine do not rate a value. Sapphire is used for the Wi-Fi signal and sent data, and pine for
/// received data. Slate is used for noise and for missing measurements.
///
/// Each meaning also has a word, a figure or a position, so that it does not depend on the color alone.
struct Inks: Sendable {
    let lagoon: Ink
    let coral: Ink
    let peach: Ink
    let brass: Ink
    let sapphire: Ink
    let pine: Ink
    let slate: Ink
    /// The floor of a stage.
    let floor: (lid: Color, body: Color, flank: Color)
    /// The highlight on a bead.
    let gloss: Color
    /// A lit lamp or screen of a figure.
    let lamp = Color.white
    /// The light on the narrow sides of the glass marker (`Blade`), and its outline. Both are neutral, so
    /// that the marker is distinct from solids of every color.
    let pane: (light: Color, edge: Color)
    /// The background of a tag (`Tag`) and its edge.
    let paper: (body: Color, edge: Color)
    /// The width of the edges of solids, in points. Increase Contrast doubles it.
    let edgeWidth: CGFloat
    /// The color of text without an ink.
    let label = Color.primary

    init(scheme: ColorScheme, increasesContrast: Bool) {
        let isDark = scheme == .dark
        func ink(_ wash: UInt32, _ body: UInt32, _ line: UInt32, deep: UInt32) -> Ink {
            Ink(
                wash: Color(hex: wash), body: Color(hex: body), line: Color(hex: line), deep: Color(hex: deep),
                light: Color(hex: isDark ? line : wash)
            )
        }
        lagoon = isDark ? ink(0x0E4548, 0x33CCB8, 0xBDF5EB, deep: 0x0B5C60) : ink(0xC4EFE7, 0x33CCB8, 0x0B5C60, deep: 0x0B5C60)
        coral = isDark ? ink(0x552429, 0xEC6A67, 0xFFD0C7, deep: 0x8A2530) : ink(0xF8D0CA, 0xE65C5C, 0x9B2B33, deep: 0x9B2B33)
        peach = isDark ? ink(0x57300F, 0xFF9F68, 0xFFC9A3, deep: 0xAD3A04) : ink(0xFFD3B5, 0xFF9F68, 0xBA3E06, deep: 0xBA3E06)
        brass = isDark ? ink(0x4A3A0C, 0xE9B849, 0xFFDF85, deep: 0x835A08) : ink(0xFFE59C, 0xEFBD4B, 0x835A08, deep: 0x835A08)
        sapphire = isDark ? ink(0x1C2F69, 0x5C8BFA, 0xD0DEFF, deep: 0x1A38A6) : ink(0xD5E1FF, 0x4274F8, 0x1A38A6, deep: 0x1A38A6)
        pine = isDark ? ink(0x0D3A32, 0x5DB68D, 0xC9EFDC, deep: 0x0B3B33) : ink(0xCBE4DA, 0x2F9E86, 0x0F4D43, deep: 0x0B3B33)
        slate = isDark ? ink(0x1E3234, 0x7FA3A6, 0xD7E6E5, deep: 0x1F3A3B) : ink(0xD2E0E0, 0x5E878B, 0x1F3A3B, deep: 0x1F3A3B)
        floor = isDark
            ? (lid: Color(hex: 0x3A3A3C), body: Color(hex: 0x2E2E30), flank: Color(hex: 0x262628))
            : (lid: Color(hex: 0xF1F1F3), body: Color(hex: 0xE4E4E7), flank: Color(hex: 0xD5D5D9))
        gloss = Color.white.opacity(isDark ? 0.55 : 0.7)
        pane = isDark
            ? (light: .white, edge: Color(hex: increasesContrast ? 0xAEAEB2 : 0x5A5A5E))
            : (light: .white, edge: Color(hex: increasesContrast ? 0x3A3A3C : 0x6C6C70))
        paper = isDark
            ? (body: Color(hex: 0x2A2A2C), edge: Color(hex: increasesContrast ? 0xAEAEB2 : 0x646468))
            : (body: .white, edge: Color(hex: increasesContrast ? 0x6C6C70 : 0xACACB1))
        edgeWidth = increasesContrast ? 2 : 1
    }

    func ink(of state: TargetState) -> Ink {
        switch state {
        case .ok: lagoon
        case .slow: brass
        case .lossy: peach
        case .down: coral
        case .unknown: slate
        }
    }

    /// The ink for a problem of this Mac or of the shared line, which the Path graph marks at their places.
    func ink(of location: ProblemLocation) -> Ink {
        switch location {
        case .notConnected: brass
        case .load: peach
        default: coral
        }
    }
}

extension Color {
    /// An sRGB color from six hexadecimal digits, such as 0x33CCB8.
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

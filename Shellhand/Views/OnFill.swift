import AppKit
import SwiftUI

/// Whether the words on a filled ground should be dark or light, from the
/// ground's own brightness.
///
/// **For a fill this app chooses, never for a system control.** macOS draws
/// white on the accent whatever the accent is — `NSColor
/// .alternateSelectedControlTextColor` resolves to `#FFFFFF` under all eight
/// of them, measured — so a list's selected row matching the platform is
/// right even where that comes out thin. A capsule this app fills itself has
/// no such cover: it is the app's own drawing, and unreadable is unreadable.
///
/// The accents are the reason. Measured by resolving
/// `selectedContentBackgroundColor` in a throwaway process under
/// `-AppleAccentColor`, white on it runs from 8.4:1 on purple down to
/// **2.08:1 on yellow** in light mode, with orange 3.47 and green 3.29 —
/// against 4.5:1 for words this small. Picking the words from the ground
/// instead clears it everywhere, by a margin: yellow goes to 10.2:1.
///
/// The threshold is where black overtakes white, which falls out of the
/// contrast formula rather than being chosen: black beats white once the
/// ground's relative luminance passes √0.0525 − 0.05, about 0.179.
nonisolated enum OnFill {
    /// WCAG relative luminance of an sRGB colour, each channel 0...1.
    static func luminance(r: Double, g: Double, b: Double) -> Double {
        func straight(_ v: Double) -> Double {
            v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * straight(r) + 0.7152 * straight(g) + 0.0722 * straight(b)
    }

    /// The contrast ratio between two relative luminances, the lighter over
    /// the darker.
    static func ratio(_ one: Double, _ other: Double) -> Double {
        (max(one, other) + 0.05) / (min(one, other) + 0.05)
    }

    /// Where black overtakes white as the more readable of the two.
    static let threshold = (0.0525 as Double).squareRoot() - 0.05

    /// Whether this ground takes dark words.
    static func wantsDarkWords(r: Double, g: Double, b: Double) -> Bool {
        luminance(r: r, g: g, b: b) > threshold
    }

    /// Whether this ground takes dark words, resolved in `appearance` —
    /// which is the view's own, since `selectedContentBackgroundColor` is
    /// darker in dark mode and a colour resolved once at launch would freeze
    /// the answer for the other one.
    static func wantsDarkWords(on ground: NSColor, in appearance: NSAppearance?) -> Bool {
        var dark = false
        let ask = {
            guard let srgb = ground.usingColorSpace(.sRGB) else { return }
            dark = wantsDarkWords(
                r: Double(srgb.redComponent),
                g: Double(srgb.greenComponent),
                b: Double(srgb.blueComponent))
        }
        if let appearance { appearance.performAsCurrentDrawingAppearance(ask) } else { ask() }
        return dark
    }
}

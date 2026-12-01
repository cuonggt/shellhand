import Testing

@testable import Shellhand

/// Words on a ground this app fills itself.
///
/// The grounds below are **measured**, not guessed: a throwaway tool resolved
/// `NSColor.selectedContentBackgroundColor` under `-AppleAccentColor`, which
/// overrides the accent for one process without touching the Mac's own
/// setting, in both appearances. They are here rather than read live because
/// a test that resolves them reads whatever accent the machine running it
/// happens to be set to — which is blue, the one accent where white was
/// never the problem.
@Suite("Words on a filled ground")
struct OnFillTests {
    /// A measured `selectedContentBackgroundColor`, by accent.
    struct Ground {
        let accent: String
        let mode: String
        let r: Double, g: Double, b: Double
        /// What white on this ground measured, for the record.
        let white: Double

        init(_ accent: String, _ mode: String, _ hex: Int, white: Double) {
            self.accent = accent
            self.mode = mode
            self.r = Double((hex >> 16) & 0xFF) / 255
            self.g = Double((hex >> 8) & 0xFF) / 255
            self.b = Double(hex & 0xFF) / 255
            self.white = white
        }
    }

    static let grounds = [
        Ground("blue", "light", 0x0064E1, white: 5.37),
        Ground("red", "light", 0xC4262B, white: 5.74),
        Ground("orange", "light", 0xD96B0A, white: 3.47),
        Ground("yellow", "light", 0xE1AC15, white: 2.08),
        Ground("green", "light", 0x4DA033, white: 3.29),
        Ground("purple", "light", 0x7D2A7E, white: 8.39),
        Ground("pink", "light", 0xD93B86, white: 4.27),
        Ground("blue", "dark", 0x0059D1, white: 6.27),
        Ground("orange", "dark", 0xC96003, white: 4.07),
        Ground("yellow", "dark", 0xD19E00, white: 2.44),
        Ground("green", "dark", 0x43932A, white: 3.86),
        Ground("pink", "dark", 0xC93379, white: 4.96),
    ]

    /// The rule's whole point: whichever words it picks are readable, on
    /// every accent somebody can choose. Five of these twelve fail it with
    /// white, which is what the chip drew.
    @Test("the words it picks clear 4.5:1 on every measured accent")
    func everyAccentIsReadable() {
        for ground in Self.grounds {
            let dark = OnFill.wantsDarkWords(r: ground.r, g: ground.g, b: ground.b)
            let words = dark ? 0.0 : 1.0
            let got = OnFill.ratio(
                words, OnFill.luminance(r: ground.r, g: ground.g, b: ground.b))
            #expect(
                got >= 4.5,
                "\(ground.accent) in \(ground.mode) reads \(got):1 with \(dark ? "dark" : "light") words")
        }
    }

    /// And it is never worse than always-white, which is the thing it
    /// replaces: where white already cleared 4.5:1 the rule keeps it.
    @Test("it never picks words that read worse than white did")
    func neverWorseThanWhite() {
        for ground in Self.grounds {
            let luminance = OnFill.luminance(r: ground.r, g: ground.g, b: ground.b)
            let dark = OnFill.wantsDarkWords(r: ground.r, g: ground.g, b: ground.b)
            let got = OnFill.ratio(dark ? 0.0 : 1.0, luminance)
            #expect(got >= ground.white - 0.02, "\(ground.accent) in \(ground.mode)")
            if ground.white >= 4.5 { #expect(!dark, "\(ground.accent) already cleared it with white") }
        }
    }

    /// The light accents are the ones that turn over, and naming them pins
    /// which way round the answer goes rather than only that it is readable.
    @Test("yellow, green and orange take dark words where blue takes white")
    func whichWayRound() {
        func dark(_ accent: String, _ mode: String) -> Bool {
            let ground = Self.grounds.first { $0.accent == accent && $0.mode == mode }!
            return OnFill.wantsDarkWords(r: ground.r, g: ground.g, b: ground.b)
        }
        #expect(dark("yellow", "light"))
        #expect(dark("green", "light"))
        #expect(dark("orange", "light"))
        #expect(!dark("blue", "light"))
        #expect(!dark("purple", "light"))
        #expect(!dark("red", "light"))
    }

    /// Black and white are the ends of it, so the rule has to agree about
    /// them whatever else it does.
    @Test("black takes light words and white takes dark")
    func theEnds() {
        #expect(!OnFill.wantsDarkWords(r: 0, g: 0, b: 0))
        #expect(OnFill.wantsDarkWords(r: 1, g: 1, b: 1))
    }

    /// The threshold is derived, not chosen: it is where black overtakes
    /// white, so at it the two read the same.
    @Test("the threshold is where the two are equal")
    func thresholdIsTheCrossing() {
        let at = OnFill.threshold
        #expect(abs(OnFill.ratio(0, at) - OnFill.ratio(1, at)) < 0.0001)
        #expect(at > 0.17 && at < 0.19)
    }

    /// Luminance against values with a known answer, so a change to the
    /// formula shows up here rather than only as a ratio that moved.
    @Test("luminance knows black, white and mid grey")
    func luminanceIsItself() {
        #expect(OnFill.luminance(r: 0, g: 0, b: 0) == 0)
        #expect(abs(OnFill.luminance(r: 1, g: 1, b: 1) - 1) < 0.0001)
        // sRGB 0.5 is about 21.4% of the light, not 50%: the gamma is the
        // whole reason a colour cannot be judged by its channel values.
        #expect(abs(OnFill.luminance(r: 0.5, g: 0.5, b: 0.5) - 0.2140) < 0.001)
        #expect(OnFill.ratio(1, 0) == 21)
    }
}

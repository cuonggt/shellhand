import AppKit
import SwiftUI
import Testing

@testable import Shellhand

/// That a row's mark is still there once the row is picked.
///
/// **The bug this is about could not be seen in a render of the row alone.**
/// A glyph held to `.tint` draws perfectly well on nothing; what made All
/// Hosts' mark vanish was the ground underneath it, which macOS fills with
/// the accent on a selected `List` row — accent on accent. So the rule is
/// read off the environment value SwiftUI sets there, and what is checked is
/// both halves: the decision, and that the modifier really branches on it.
///
/// The claim is comparative on purpose — **the mark is whatever an unstyled
/// glyph beside it would be** — because the accent is the test host's own
/// setting and a hue asserted here would be asserting this Mac's. It is also
/// the claim that matters: a row's contents agreeing with each other is the
/// whole of "still there".
@MainActor
@Suite("a row's mark on a selected row")
struct RowMarkTests {
    /// The average colour of the ink, which tells one colour of glyph from
    /// another without depending on which pixels anti-aliasing touched.
    ///
    /// Half alpha, not nine tenths: `.primary` is a semantic colour that
    /// resolves to about 85% opaque, so a stricter threshold reads an
    /// unstyled glyph as blank — which is how the first version of this test
    /// failed, and a useful thing to have found out, since it says the mark
    /// and the words around it are not drawn at the same opacity either.
    private func ink(_ view: some View) -> (r: CGFloat, g: CGFloat, b: CGFloat)? {
        let renderer = ImageRenderer(content: view.frame(width: 16, height: 16))
        renderer.scale = 4
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff)
        else { return nil }
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, n: CGFloat = 0
        for x in 0..<rep.pixelsWide {
            for y in 0..<rep.pixelsHigh {
                guard let colour = rep.colorAt(x: x, y: y), colour.alphaComponent > 0.5,
                      let srgb = colour.usingColorSpace(.sRGB)
                else { continue }
                r += srgb.redComponent; g += srgb.greenComponent; b += srgb.blueComponent
                n += 1
            }
        }
        guard n > 0 else { return nil }
        return (r / n, g / n, b / n)
    }

    private func apart(
        _ a: (r: CGFloat, g: CGFloat, b: CGFloat), _ b: (r: CGFloat, g: CGFloat, b: CGFloat)
    ) -> CGFloat {
        abs(a.r - b.r) + abs(a.g - b.g) + abs(a.b - b.b)
    }

    private var plain: some View {
        Image(systemName: "square.stack.3d.up").resizable().scaledToFit()
    }

    private var marked: some View {
        Image(systemName: "square.stack.3d.up").resizable().scaledToFit().rowMark()
    }

    @Test("a selected row is where the mark gives up the accent")
    func theDecision() {
        #expect(RowMark.standsDown(on: .increased))
        #expect(!RowMark.standsDown(on: .standard))
    }

    /// **The branch, not only the enum.** The rule could be right and the
    /// view read it the wrong way round, which is exactly the shape of the
    /// bug being fixed, so the mark is drawn under both values.
    @Test("on an ordinary row the mark is the accent, not the row's colour")
    func ordinaryRowTakesTheAccent() throws {
        let bare = try #require(
            ink(plain.environment(\.backgroundProminence, .standard)), "nothing was drawn")
        let mark = try #require(
            ink(marked.environment(\.backgroundProminence, .standard)), "no mark was drawn")
        #expect(apart(bare, mark) > 0.1,
                "the mark is not standing out from the row's own colour: \(bare) \(mark)")
    }

    @Test("on a selected row it takes whatever the row is drawn in")
    func selectedRowTakesTheRowsColour() throws {
        let bare = try #require(
            ink(plain.environment(\.backgroundProminence, .increased)), "nothing was drawn")
        let mark = try #require(
            ink(marked.environment(\.backgroundProminence, .increased)), "no mark was drawn")
        #expect(apart(bare, mark) < 0.02,
                "a selected row's mark is not drawn as the row is: \(bare) \(mark)")
    }

    /// And that the two rows really are two colours, so neither test above
    /// is passing because the renderer answers the same thing twice.
    @Test("the two rows draw the mark differently")
    func theRowsDiffer() throws {
        let ordinary = try #require(
            ink(marked.environment(\.backgroundProminence, .standard)), "no mark was drawn")
        let picked = try #require(
            ink(marked.environment(\.backgroundProminence, .increased)), "no mark was drawn")
        #expect(apart(ordinary, picked) > 0.1,
                "both rows drew the mark the same colour: \(ordinary) \(picked)")
    }
}

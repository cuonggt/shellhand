import CoreGraphics
import Testing
@testable import Shellhand

/// A sheet over the host window fits the room below its toolbar: the host
/// editor, 720 tall, hung below the window at its default 1100×720 in 0.1.7.
@Suite("A sheet's height over the host window")
nonisolated struct SheetHeightTests {
    @Test("a sheet is as tall as it was measured to be wherever that fits")
    func fits() {
        #expect(SheetHeight.fitted(720, in: nil) == 720)
        // The README's window, 1220×798: 746 below its toolbar.
        #expect(SheetHeight.fitted(720, in: 746) == 720)
        // The group editor and the import fit the window at its default.
        #expect(SheetHeight.fitted(570, in: 668) == 570)
        #expect(SheetHeight.fitted(560, in: 668) == 560)
    }

    @Test("over a window too short for it, a sheet is the room less a margin")
    func shorter() {
        // The window at its default 1106×720: 668 below its toolbar.
        #expect(SheetHeight.fitted(720, in: 668) == 668 - SheetHeight.margin)
        // However little room, never so short that nothing fits in it…
        #expect(SheetHeight.fitted(720, in: 200) == SheetHeight.least)
        // …nor taller than it asked to be.
        #expect(SheetHeight.fitted(300, in: 200) == 300)
    }

    /// **Five suites of rationing used to live here** — `commandCap` both
    /// ways, `commandShown`, how a line along the foot ate the form's spare,
    /// and where a command got cut partway down a line. All of it went on
    /// 2026-12-07 with the thing it rationed: the command moved out of the
    /// host editor's foot and into a pane beside the form, where it has the
    /// sheet's whole height and there is nothing to divide.
    ///
    /// What is left above is the rule that still has a job: a sheet fits the
    /// room the window has under its toolbar, which is why the host editor at
    /// 720 hung below the window in 0.1.7.
    /// **The host editor has outgrown the sheet**, and this says so rather
    /// than hiding it. At 770 — measured, General coming back `form 573
    /// SCROLLS short by 46` at 718 with a jump host only ssh knows and a key
    /// kept off `~/.ssh`, which is the worst case `window-check.sh` has
    /// seeded since 2026-12-09 — it is taller than the 668 a 1106×720 window
    /// leaves below its toolbar **and** than the 746 the README's 1220×798
    /// leaves, which 718 still fitted whole. So the editor is cut short on
    /// both and its form scrolls.
    ///
    /// Room of 786 is the first that holds it, which is a window about 840
    /// tall. A window of its own removes the cap altogether, which is the
    /// planned answer; until then the number here is the honest one.
    @Test("the host editor is now taller than any window here gives it")
    func hostEditorOutgrewTheSheet() {
        #expect(SheetHeight.fitted(770, in: 668) == 668 - SheetHeight.margin)
        // And on the README's window, which 718 still fitted whole.
        #expect(SheetHeight.fitted(770, in: 746) == 746 - SheetHeight.margin)
        // The room that holds it whole: the height, and the margin under it.
        #expect(SheetHeight.fitted(770, in: 786) == 770)
    }
}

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
    @Test("the host editor asks for a height that fits the window at its default")
    func hostEditorFitsTheDefaultWindow() {
        // 641 over the 668 a 1106×720 window leaves below its toolbar: it
        // fits whole, where every height this editor had before 2026-12-07
        // was cut short there and had to decide what gave way.
        #expect(SheetHeight.fitted(641, in: 668) == 641)
        // And over the README's window, which has more room still.
        #expect(SheetHeight.fitted(641, in: 746) == 641)
    }
}

import SwiftUI

/// Whether a mark drawn in the accent colour should stand down to whatever
/// the row around it is drawn in.
///
/// **A glyph forced to the accent disappears on a selected row**, because
/// macOS fills that row with the accent itself: accent on accent. All Hosts'
/// mark in the sidebar vanished the moment the row was picked, which is the
/// one row somebody picks most, and the pane's folders and the plain server
/// behind every host that has never said what it runs went the same way —
/// three sites, one defect, reported once.
///
/// It is **not** the rule `OnFill` keeps. That one is about a ground this app
/// fills itself, where there is no cover and the words have to be picked from
/// the fill's own luminance. Here macOS fills the ground and already draws
/// everything on it in a colour that reads — `alternateSelectedControlTextColor`,
/// white under all eight accents — so the fix is to stop overriding it rather
/// than to compute anything.
///
/// Out here as a value rather than inline in three views for the reason every
/// rule in this app is lifted: a decision inside a view can only be checked by
/// driving the view.
nonisolated enum RowMark {
    /// Given how prominent the row's background is, whether the mark gives up
    /// the accent.
    ///
    /// `.increased` is SwiftUI's word for a selected row in a list, which is
    /// exactly and only the case where the accent is already under the glyph.
    static func standsDown(on background: BackgroundProminence) -> Bool {
        background == .increased
    }
}

private struct RowMarkStyle: ViewModifier {
    @Environment(\.backgroundProminence) private var background

    func body(content: Content) -> some View {
        if RowMark.standsDown(on: background) {
            // No style at all, so the glyph takes the row's own foreground —
            // the selection's text colour. Setting `.foreground` explicitly
            // would be the same thing said twice.
            content
        } else {
            content.foregroundStyle(.tint)
        }
    }
}

extension View {
    /// Draws this as a row's mark: the accent colour, except on a selected
    /// row, where it takes the row's own colour so that it is still there.
    func rowMark() -> some View { modifier(RowMarkStyle()) }
}

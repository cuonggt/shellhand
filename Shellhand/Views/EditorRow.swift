import AppKit
import SwiftUI

/// A form row whose label takes the width of the longest label the editors
/// draw, and no more.
///
/// **A grouped `Form` splits a `LabeledContent` about half and half**, which
/// is what both editors shipped with: against a 560pt form the labels —
/// "Name", "User", "Key", none of them long — were given 450pt of column and
/// every field started past the middle of the sheet. Nothing in these editors
/// asked for a width, so SwiftUI's own split stood.
///
/// The column is measured rather than chosen, as `ValueRow.labelColumn` is
/// for the inspector: the widest label either editor draws, in the font it is
/// drawn in. A label added later that is wider moves the column by itself.
///
/// **It also puts every control on one left edge**, which the Advanced tab
/// did not have: Colours' swatch, the agent's switch and the startup
/// snippet's menu each sat where their own content put them.
nonisolated enum EditorLabel {
    /// Every label either editor draws. Out here rather than counted by eye,
    /// so the column follows the labels instead of being remembered.
    static let all = [
        "Name", "Address", "Port", "Username", "Key", "Password", "Jump host", "Group", "Tags",
        "Colours", "Agent forwarding", "Startup snippet",
    ]

    /// How wide the widest of them stands, in the body font a form uses.
    static let column: CGFloat = {
        let font = NSFont.preferredFont(forTextStyle: .body)
        let widest = all
            .map { ($0 as NSString).size(withAttributes: [.font: font]).width }
            .max() ?? 0
        // **This padding outlived what it was for.** A `*` used to follow
        // two of them — "Name *" and "Connect to *" — and the column had to
        // hold it or those two wrapped where the rest did not; both
        // asterisks came off on 2026-12-11, the Name one having become
        // false when `Naming.suggest` made that field the one that cannot
        // be missing. It is left in rather than taken out because removing
        // it narrows a measured column, which moves every row in both
        // editors, and nothing has asked for that. The widest label is
        // "Agent forwarding" either way, so this is a couple of points of
        // slack and not a wrong column.
        let star = (" *" as NSString).size(withAttributes: [.font: font]).width
        return (widest + star).rounded(.up)
    }()
}

/// The style itself, applied to both editors' forms.
struct EditorRowStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        // **The label on the content's first baseline**, which is what the
        // rows already set among themselves: centred, a label beside a field
        // stood 1.5pt above the field's words, and beside the tag field it
        // stood higher still.
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            configuration.label
                .frame(width: EditorLabel.column, alignment: .leading)
            configuration.content
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

extension View {
    /// How a field in either editor is drawn: **borderless, with its words
    /// at the trailing edge**, which is where a grouped form puts a value
    /// and what macOS draws in its own settings.
    ///
    /// **This reverses a rule of this app's, at the owner's word
    /// (2026-12-10).** The editors used `.roundedBorder` with
    /// `.multilineTextAlignment(.leading)` on the reasoning that a
    /// trailing-aligned field "reads as a value already decided rather than
    /// something to type in, where a label beside a rounded field is what
    /// looks editable". That was a reading of the platform as it then drew
    /// grouped forms, and the platform has since gone the other way; the
    /// rule was ours rather than anyone's, so it is the owner's to reverse.
    ///
    /// `EditorRowStyle` already gives the content the whole value column at
    /// `.trailing`, so the field's frame still spans it: a click anywhere
    /// right of the label lands in the field, which is the one thing a
    /// border was doing that the alignment is not.
    func editorField() -> some View {
        textFieldStyle(.plain)
            .labelsHidden()
            .multilineTextAlignment(.trailing)
    }
}

import AppKit
import SwiftUI

/// A plain text box for a shell script.
///
/// **macOS would otherwise rewrite the script as it is typed.** An
/// `NSTextView` — which is what SwiftUI's `TextEditor` is — has the system's
/// "Smart quotes and dashes" on by default, so `"` becomes `"`, `'` becomes
/// `'` and `--` becomes an en dash. A script with a curly quote in it fails
/// on the far side with a message about an unexpected token, several hops
/// away from the window that typed it, and nothing on this Mac would ever
/// show you why. SwiftUI has no modifier for any of that on macOS —
/// `textInputAutocapitalization` is iOS-only, and `autocorrectionDisabled`
/// reaches spelling rather than substitution — so the view is made here and
/// the switches are thrown by hand.
///
/// Monospaced, because a script is read as code and a proportional font makes
/// indentation lie about itself.
///
/// It cannot be checked with `ImageRenderer` like the views this app renders
/// in tests: anything AppKit backs comes out a yellow placeholder there. What
/// is worth holding is out in `Snippets` instead — what goes down the pty,
/// and what a row shows of a script.
struct ScriptEditor: NSViewRepresentable {
    @Binding var text: String

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        guard let view = scroll.documentView as? NSTextView else { return scroll }

        view.delegate = context.coordinator
        view.string = text
        view.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        // Plain text: a script has no bold in it, and rich text would let a
        // paste carry a font and a colour in from wherever it came from.
        view.isRichText = false
        view.allowsUndo = true
        // The six that would rewrite what is typed.
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isContinuousSpellCheckingEnabled = false
        view.isGrammarCheckingEnabled = false
        // The window draws the band's own background, as the terminal's inset
        // does, so the text sits on the window's ground rather than on a
        // white sheet painted over it.
        view.drawsBackground = false
        view.textContainerInset = NSSize(width: 8, height: 8)

        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView else { return }
        context.coordinator.text = $text
        // **Only when it really differs.** Assigning the string on every
        // update rewrites the whole document as somebody types in it, which
        // sends the insertion point to the end and loses the undo stack —
        // the first thing anybody notices is that typing in the middle of a
        // line jumps the caret.
        if view.string != text { view.string = text }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>

        init(text: Binding<String>) { self.text = text }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            text.wrappedValue = view.string
        }
    }
}

import AppKit
import SwiftUI

/// The window the host editor lives in.
///
/// **A window rather than a sheet since 2026-12-10 — and since 2026-12-11
/// for what this editor does rather than for how tall it is.**
///
/// It was moved on a measurement. A sheet over the host window is capped by
/// the room below that window's toolbar (`SheetHeight`), and at the 770
/// points this form then needed there was no window this app opens with the
/// room to give it: 1106×720, the window's own default, leaves 668, and the
/// README's 1220×798 leaves 746. So in its worst case — a jump host only
/// ssh knows beside a key kept off `~/.ssh`, both rows drawn two controls
/// tall — General scrolled wherever you opened it, against a standing rule
/// that neither tab of either editor ever scrolls.
///
/// **That premise lapsed the next day.** The jump host and the startup
/// snippet became buttons opening dialogs, which took each of those rows
/// from two controls tall to one, and the fit arm now reads
/// `form 536 fits pane 569` in a window of 650 — where the group editor's
/// 484 fits a sheet at 629. The gap that forced the move is gone. What does
/// **not** follow is a sheet height computed from 536: this form has a
/// sidebar the group editor's has not and no segmented control where it has
/// one, and arithmetic off arithmetic is what produced 700, then 650, and
/// what the arm then contradicted. The measurement would be to make it a
/// sheet, run the arm and read the number.
///
/// **What keeps it a window is three things this editor does and the group
/// editor does not.** Two can be open at once, which is what Duplicate
/// Host… is for — it opens the editor on a *copy*, so the ordinary case is
/// the copy beside the original, where a sheet would pin the window and show
/// one of them; there is no Duplicate Group…, deliberately. It is opened
/// from the **SFTP window**, by the `HostRequest` that `Places.trouble`'s
/// Edit Host… posts, by somebody who means to put the host right and go
/// back — so a sheet would pin the window they are passing through. And its
/// footer holds **Test connection** and **Copy as ssh Command**, neither of
/// which the group editor has: a test runs a real `ssh` on a bounded wait,
/// and the command is a line you paste into a terminal tab in this same app.
///
/// **What modality would buy, this form does not need.** A sheet says answer
/// me before you go on, which is for a form with unsaved state to protect,
/// and `windowWillClose` below records that there is none.
///
/// The group editor stays a sheet: at 629 it fits the 668 the default window
/// gives, so it has not outgrown anything — and stays one at the owner's
/// word, asked on 2026-12-10. Symmetry between the two is not a reason to
/// move either; the question was put again on 2026-12-11 and answered this
/// way.
///
/// **One per record.** Asking to edit the same host twice brings its window
/// forward, since two editors on one row would be two windows racing to save
/// their own copy of it; every *new* host gets a window of its own, because a
/// new host has no id to key it on and New Host… handing back the editor that
/// New Host Inside Production… opened would be a different host, silently.
///
/// Made here rather than as a SwiftUI `Window` scene for the reasons
/// `CLAUDE.md` records: `openWindow` does nothing unless a live view asks for
/// it, and the first scene in `body` is the one macOS opens at launch, so a
/// second needs suppressing or it comes up instead of the host list.
@MainActor
final class HostEditorWindowController: NSWindowController, NSWindowDelegate {
    /// The editors open, by what each is editing. Held because a controller
    /// nothing refers to is deallocated with its window still on screen.
    private static var open: [String: HostEditorWindowController] = [:]

    /// How many new-host editors have been opened, so each gets a key nothing
    /// else answers to.
    private static var minted = 0

    /// This one's key in `open`, so closing takes the right one out.
    private let key: String

    /// What the window opens at: the pane list beside the width every field
    /// in this form was measured against, and the height the form needs.
    ///
    /// **740 since 2026-12-10**, where it was `DialogSize.large`'s 820. That
    /// width was for the command's pane beside the form; the command is in
    /// the More menu now, so what is left is the form's own 560 and the 180
    /// the sidebar takes.
    private static var opening: NSSize {
        NSSize(width: HostEditorView.sidebar + DialogSize.medium,
               height: HostEditorView.opening)
    }

    /// Opens the editor on a host, or brings forward the one already open on
    /// it.
    static func show(store: HostStore, host: Host) {
        let key: String
        if host.id.isEmpty {
            minted += 1
            key = "new-\(minted)"
        } else {
            key = host.id
        }
        if let already = open[key] {
            already.showWindow(nil)
            return
        }
        let controller = HostEditorWindowController(store: store, host: host, key: key)
        // They all open centred at one size, so a second would land exactly
        // on top of the first and the two would read as one window.
        if let other = open.values.compactMap(\.window).first, let window = controller.window {
            window.setFrameTopLeftPoint(
                NSPoint(x: other.frame.minX + 26, y: other.frame.maxY - 26))
        }
        open[key] = controller
        controller.showWindow(nil)
    }

    private init(store: HostStore, host: Host, key: String) {
        self.key = key
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.opening),
            styleMask: [.titled, .closable, .resizable, .miniaturizable,
                        // The one that matters, as the Settings window
                        // records: without it there is no glass, and setting
                        // it afterwards through an `NSViewRepresentable` does
                        // not hold — SwiftUI puts the window back as it had
                        // it.
                        .fullSizeContentView],
            backing: .buffered,
            defer: false)
        super.init(window: window)

        // **The Settings window's chrome**, at the owner's word
        // (2026-12-10): these two lines are that window's, beside the
        // `.fullSizeContentView` above. Nothing is hidden and the bar is not
        // made transparent, which is the whole of what Settings does.
        window.toolbarStyle = .automatic
        window.isMovableByWindowBackground = true
        // **The title is set in the view and not here, which is a
        // measurement rather than a preference.** An `NSHostingController`
        // bridges the scene's title by default — `sceneBridgingOptions`
        // reads **3**, `.title` and `.toolbars` — so SwiftUI owns this
        // window's title and **wipes whatever the controller assigned, to
        // the empty string**. This window carried `window.title`, a visible
        // title bar and an opaque one, and drew no title at all for exactly
        // that reason: probed with a hosting controller round a view of this
        // shape, the title field reads `'' hidden=false alpha=1.0`, and with
        // a `.navigationTitle` on the root view it reads the name. So
        // `HostEditorView` sets it, and the Window menu lists this window by
        // what it sets.
        //
        // Wider is harmless — the form takes the room — and narrower is not:
        // the form is `DialogSize.medium` exactly, which is where its
        // captions, its fields and the room kept for a field's menu were all
        // measured, and the sidebar is pinned beside it. Shorter is allowed
        // down to the floor the sheet had, below which there is no editor
        // left to show, and from there the form scrolls and says so.
        window.minSize = NSSize(width: HostEditorView.sidebar + DialogSize.medium,
                                height: SheetHeight.least)
        // A window made in code is released when it closes, which would leave
        // this controller holding a freed one. The controller owns it instead.
        window.isReleasedWhenClosed = false
        window.delegate = self
        // The safe area is left alone, so SwiftUI lays the form out below
        // the bar: with the title back in the bar there is something drawn
        // there to stay clear of. It was taken away (`safeAreaRegions = []`)
        // while the title was in the content, which is the only thing that
        // needed the band.
        window.contentViewController = NSHostingController(
            rootView: HostEditorView(store: store, host: host, close: { [weak window] in
                // Weak: the window owns the hosting controller, which owns
                // this closure.
                window?.close()
            }))
        // The content size after the hosting controller, as the SFTP,
        // Settings, Identities and Snippets windows learned: a hosting
        // controller sizes the window to its view's minimum and throws away
        // the rect `NSWindow` was given.
        window.setContentSize(Self.opening)
        window.center()
        // **And no autosaved frame, which is the one place this window
        // differs from the other four.** Those are browsers you keep open
        // and come back to, so a size you set is worth keeping. This one is
        // a form you open, change and close — and the rule it exists to keep
        // is that neither tab ever scrolls, which an autosaved frame can
        // break silently: shrink the editor once and every later open would
        // be a scrolling form, with the measurement that says it fits still
        // perfectly true of the size it was measured at. So it opens at what
        // the form needs, every time. It stays resizable, for a long command
        // in the pane beside; what it does not do is remember.
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("The host editor is not made from a nib.")
    }

    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    /// **Nothing is waiting to be written.** Add and Save are the only things
    /// that reach the store, so closing the window over a half-typed host
    /// abandons it exactly as Cancel does — which is what closing a window
    /// over an unanswered form should do.
    func windowWillClose(_ notification: Notification) {
        Self.open[key] = nil
    }
}

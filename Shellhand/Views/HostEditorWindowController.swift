import AppKit
import SwiftUI

/// The window the host editor lives in.
///
/// **A window rather than a sheet since 2026-12-10**, because this editor
/// outgrew the sheet rather than having been mis-measured. A sheet over the
/// host window is capped by the room below that window's toolbar
/// (`SheetHeight`), and at the 770 points this form needs there is no window
/// this app opens with the room to give it: 1106×720, the window's own
/// default, leaves 668, and the README's 1220×798 leaves 746. So in its worst
/// case — a jump host only ssh knows beside a key kept off `~/.ssh`, both
/// rows drawn two controls tall — General scrolled wherever you opened it,
/// against a standing rule that neither tab of either editor ever scrolls.
/// The number could have been shrunk to fit the window instead, and that
/// would have been measuring the sheet rather than the form.
///
/// The group editor stays a sheet: at 629 it fits the 668 the default window
/// gives, so it has not outgrown anything — and stays one at the owner's
/// word, asked the same day. Symmetry between the two is not a reason to move
/// it; its own form needing more room than the window has would be.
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

        // **The Settings window's chrome**, at the owner's word (2026-12-10):
        // these three lines are that window's, copied, so the editor's title
        // bar is the rounded translucent one macOS 26 draws rather than an
        // opaque strip over a form.
        //
        // **Its title is still the record's**, where Settings titles itself
        // by the pane it is showing. That is the one thing not copied, and
        // deliberately: Settings is one window whose panes are what you are
        // looking at, while this is one window **per host**, so "General"
        // would name neither the host nor, with two open, which window you
        // are in. The editor's own header names the record too, as Settings'
        // does the pane.
        window.title = host.name.isEmpty ? "New Host" : host.name
        window.toolbarStyle = .automatic
        window.isMovableByWindowBackground = true
        // **The title is in the content, not the bar**, at the owner's word
        // (2026-12-10): the editor's own header already draws the record's
        // name with a line under it saying where empty fields come from, so
        // the bar repeating it centred was the same word twice.
        //
        // `title` is still set, and that matters for a reason the bar does
        // not show: **AppKit lists a window in the Window menu by its
        // title**, so hiding it here and leaving it unset would list this as
        // nothing. Settings has the same split from the other side — its bar
        // says the pane and `changeWindowsItem` puts "Settings" back in the
        // menu.
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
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
        let hosting = NSHostingController(
            rootView: HostEditorView(store: store, host: host, close: { [weak window] in
                // Weak: the window owns the hosting controller, which owns
                // this closure.
                window?.close()
            }))
        // **The form is given the whole window, the title bar's band
        // included**, at the owner's word (2026-12-10). With
        // `.fullSizeContentView` the view already fills the window, but
        // SwiftUI is handed the bar as a safe area and lays everything out
        // below it — so the editor's own title sat the bar's 32 points down,
        // behind nothing, with a strip
        // of bare ground above it, which is neither a window title nor
        // anything else. Given no safe area, the title stands in that band and
        // the sidebar's ground runs up behind the traffic lights, which is
        // what `HostEditorView.titleBar` keeps its rows clear of.
        hosting.safeAreaRegions = []
        window.contentViewController = hosting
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

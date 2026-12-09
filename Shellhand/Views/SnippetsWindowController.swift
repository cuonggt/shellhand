import AppKit
import SwiftUI

/// The window the snippets manager lives in. **One at a time**, as the SFTP
/// browser and the Identities window are.
///
/// A window rather than a sheet, for the reasons `IdentitiesWindowController`
/// records and one more of its own: a snippet is a script you check against
/// the machine you are about to run it on, and a sheet is the one shape that
/// will not let you go and look at the terminal behind it.
///
/// Made here rather than as a SwiftUI `Window` scene for the reasons
/// `CLAUDE.md` records: `openWindow` does nothing unless a live view asks for
/// it, and the first scene in `body` is the one macOS opens at launch.
@MainActor
final class SnippetsWindowController: NSWindowController, NSWindowDelegate {
    /// The one open, if any. Held because a controller nothing refers to is
    /// deallocated with its window still on screen.
    private static var shared: SnippetsWindowController?

    /// What is being edited in it, so closing can write what is waiting.
    private let snippets: SnippetsModel

    /// Whether there is one to bring forward, for File ▸ Snippets… to stay
    /// live while the host window is not in front.
    static var isOpen: Bool { shared != nil }

    /// What the window opens at — **the Identities window's own size since
    /// 2026-12-09**, when this became a table like it. It was 600 tall
    /// because the thing being edited was a script in a pane beside the
    /// list, and at 520 that editor had room for about eight lines; the
    /// script is in the dialog now, so the extra 80 points were holding
    /// nothing open.
    private static let opening = NSSize(width: 820, height: 520)

    /// Opens the manager, or brings the one open forward.
    static func show(store: HostStore) {
        if front() { return }
        let controller = SnippetsWindowController(store: store)
        shared = controller
        controller.showWindow(nil)
    }

    /// Brings it forward if there is one, and says whether there was.
    /// **Needs no store**, which is the whole point: `AppActions` is nil
    /// whenever the host window is not in front, and that includes standing
    /// in this window — so the menu item would have greyed out on the one
    /// window it is about.
    @discardableResult
    static func front() -> Bool {
        guard let shared else { return false }
        shared.showWindow(nil)
        return true
    }

    private init(store: HostStore) {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.opening),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false)
        snippets = SnippetsModel(store: store)
        super.init(window: window)

        window.title = "Snippets"
        // Below this the split's own two minimums (200 and 380) start
        // fighting the window, and there is no list left to show.
        window.minSize = NSSize(width: 640, height: 380)
        // A window made in code is released when it closes, which would leave
        // this controller holding a freed one. The controller owns it instead.
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentViewController = NSHostingController(
            rootView: SnippetsView(snippets: snippets))
        // These three in this order, as the SFTP, Settings and Identities
        // windows learned: a hosting controller sizes the window to its
        // view's minimum and throws away the rect `NSWindow` was given, and
        // setting the autosave name applies a saved frame straight away, so
        // it comes last.
        window.setContentSize(Self.opening)
        window.center()
        window.setFrameAutosaveName("SnippetsWindow")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Snippets is not made from a nib.")
    }

    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    /// **Writes what is waiting before letting go**, which as a sheet would be
    /// `.onDisappear`'s job. A window closes through here, and the state it
    /// has to flush is the model's rather than a view's for exactly this
    /// reason: the last paragraph typed into a script lands here or nowhere.
    /// **Nothing to flush any more.** This called `snippets.close()`, which
    /// wrote whatever the debounce still held and dropped a draft nobody had
    /// typed into — the one arm of either manager window that only a drive
    /// by hand could prove, since it needed real keys inside a 500ms window.
    /// A dialog writes on Add or Save and nothing else, so closing the window
    /// under one abandons it, which is what Cancel does.
    func windowWillClose(_ notification: Notification) {
        Self.shared = nil
    }
}

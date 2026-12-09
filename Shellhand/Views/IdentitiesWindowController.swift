import AppKit
import SwiftUI

/// The window the identities manager lives in. **One at a time**, as the SFTP
/// browser is.
///
/// A window rather than a sheet, at the owner's word (2026-12-06): a sheet
/// pins the host window while it is up, and an identity is something you come
/// back to while looking at the hosts that use it — the "Used by" list names
/// them, and a sheet is the one shape that will not let you go and look.
/// Having a window also means a size you can keep: the sheet was capped by
/// whatever room the host window had under its toolbar, so on a short screen
/// it gave rows up.
///
/// Made here rather than as a SwiftUI `Window` scene for the reasons
/// `CLAUDE.md` records: `openWindow` does nothing unless a live view asks for
/// it, and the first scene in `body` is the one macOS opens at launch, so a
/// second needs suppressing or it comes up instead of the host list.
@MainActor
final class IdentitiesWindowController: NSWindowController, NSWindowDelegate {
    /// The one open, if any. Held because a controller nothing refers to is
    /// deallocated with its window still on screen.
    private static var shared: IdentitiesWindowController?

    /// What is being edited in it, so closing can write what is waiting.
    private let identities: IdentitiesModel

    /// Whether there is one to bring forward, for File ▸ Identities… to stay
    /// live while the host window is not in front.
    static var isOpen: Bool { shared != nil }

    /// What the window opens at. The sheet's own 820×520, which was measured:
    /// neither side clips when it is cut short, since the list scrolls and the
    /// form scrolls.
    private static let opening = NSSize(width: 820, height: 520)

    /// Opens the manager, or brings the one open forward.
    static func show(store: HostStore) {
        if front() { return }
        let controller = IdentitiesWindowController(store: store)
        shared = controller
        controller.showWindow(nil)
    }

    /// Brings it forward if there is one, and says whether there was.
    /// **Needs no store**, which is the whole point: `AppActions` is nil
    /// whenever the host window is not in front, and that includes standing in
    /// this window — so the menu item would have greyed out on the one window
    /// it is about. Opening needs the store the host window holds; bringing an
    /// open one forward does not, and if you are looking at it, one exists.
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
        identities = IdentitiesModel(store: store)
        super.init(window: window)

        window.title = "Identities"
        // Below this the split's own two minimums (200 and 380) start fighting
        // the window, and there is no list left to show.
        window.minSize = NSSize(width: 640, height: 380)
        // A window made in code is released when it closes, which would leave
        // this controller holding a freed one. The controller owns it instead.
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentViewController = NSHostingController(
            rootView: IdentitiesView(identities: identities))
        // These three in this order, as the SFTP and Settings windows learned:
        // a hosting controller sizes the window to its view's minimum and
        // throws away the rect `NSWindow` was given, and setting the autosave
        // name applies a saved frame straight away, so it comes last.
        window.setContentSize(Self.opening)
        window.center()
        window.setFrameAutosaveName("IdentitiesWindow")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Identities is not made from a nib.")
    }

    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    /// **Nothing is waiting to be written any more.** This flushed the
    /// model's pending save and the password typed into it, because the list
    /// held a row somebody was still typing into: the last few characters of
    /// a name, and a password typed and not Set, landed here or nowhere.
    /// Since 2026-12-09 nothing reaches the store until a dialog is
    /// answered, so closing the window under an open dialog abandons it
    /// exactly as Cancel does — which is what closing a window over an
    /// unanswered form should do, and was the one thing the old shape could
    /// not say without a drive by hand to prove it.
    func windowWillClose(_ notification: Notification) {
        Self.shared = nil
    }
}

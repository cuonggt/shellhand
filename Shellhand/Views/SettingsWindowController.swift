import AppKit
import SwiftUI

/// The window Settings lives in.
///
/// An `NSWindow` made here rather than a SwiftUI `Settings` scene, because
/// the style mask is the thing that matters and a scene does not expose it:
/// `.fullSizeContentView` is what gets the rounded, translucent chrome macOS
/// 26 draws, and setting it afterwards through an `NSViewRepresentable` does
/// not hold — SwiftUI puts the window back the way it had it.
///
/// What the `Settings` scene gave for free was Shellhand ▸ Settings on ⌘,.
/// That is bought back in `Commands.swift` with a `CommandGroup(replacing:
/// .appSettings)`, so the item stays where every Mac app keeps it.
@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private static var shared: SettingsWindowController?

    /// The Window menu lists it as Settings, whichever pane is in front. By
    /// its title — the pane's name, as System Settings titles itself — it was
    /// "SFTP" on its SFTP pane, beside the SFTP window of the same name.
    /// AppKit lists a window afresh whenever its title changes, so this puts
    /// the name back each time it does.
    private var titleWatch: NSKeyValueObservation?

    /// Opens Settings, on a given tab if one is asked for.
    static func show(storePath: String, configPath: String, tab: SettingsTab? = nil) {
        if let tab { SettingsNavigation.shared.selectedTab = tab }
        if shared == nil {
            shared = SettingsWindowController(storePath: storePath, configPath: configPath)
        }
        shared?.showWindow(nil)
    }

    /// As tall as its tallest pane, General, which runs 911pt down with its
    /// last section and wants the form's 20 under it, and a fraction more.
    ///
    /// **That 911 was read in a 1000pt window and the pane reads 902 in this
    /// one**, the layout settling a little differently at each height, so
    /// the number is taken at its largest and 932 leaves about 30pt rather
    /// than the 21 the arithmetic alone would give. At
    /// 500, General's last section and Terminal's Keyboard sat wholly below
    /// the edge, each pane ending on a whole section with room under it,
    /// which said there was nothing more: macOS shows no scroll bar until
    /// something scrolls.
    ///
    /// **It ran 736 until 2026-12-09**, when the Host keys row and the
    /// sentence about them went into "Where things are" — and 757 then cut
    /// that sentence off mid-line at the window's foot. Measured by
    /// photographing the window and scanning for the last section's edge,
    /// which is the only way: a Settings pane has no `AXScrollArea` at any
    /// depth, so its fit cannot be read the way an editor's form can.
    /// **820 until Restore Defaults, 736 before the Host keys row**, both on
    /// 2026-12-09: a section costs General about 90pt, and this number has
    /// moved twice in a day. 932 still fits the screen it was measured on
    /// (1084pt) and would be clamped by macOS on a 13-inch laptop, where
    /// General would scroll — which is what the editors' own cap does on
    /// purpose. **The next thing added to General breaks the rule rather
    /// than the number**: "as tall as its tallest pane" stops being possible
    /// somewhere around here, and the answer then is to split General rather
    /// than to grow the window again.
    private static let opening = CGSize(width: 700, height: 932)

    private init(storePath: String, configPath: String) {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.opening),
            styleMask: [.titled, .closable, .resizable, .miniaturizable,
                        // The one that matters: without it there is no glass.
                        .fullSizeContentView],
            backing: .buffered,
            defer: false)
        super.init(window: window)

        window.title = "Settings"
        window.toolbarStyle = .automatic
        window.isMovableByWindowBackground = true
        window.minSize = NSSize(width: 620, height: 420)
        // A window made in code is released when it closes, which would leave
        // this controller holding a freed one. The controller owns it instead.
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentViewController = NSHostingController(
            rootView: SettingsRootView(storePath: storePath, configPath: configPath))
        // These three in this order, as the SFTP window's: a hosting
        // controller sizes its window to the view's minimum, and setting the
        // autosave name applies a saved frame at once. Before the controller
        // they were undone by it — Settings opened at its minimum, 620×472,
        // every time, re-centred, and no resize stuck — so every frame saved
        // under the old name is that minimum, and it is let go.
        //
        // **`SettingsFrame` is let go the same way, on 2026-12-09.** A saved
        // frame is applied the moment the autosave name is set, which is the
        // whole reason for the order above — so raising `opening` to 841
        // moved nothing for anybody who had ever opened Settings: the window
        // came back at the 757 they had saved, still cutting the sentence
        // that the extra height is there to make room for. Driven and
        // photographed before this line, where the window opened 700×757
        // against an `opening` of 841. The **name** moves rather than the
        // frame being removed on every launch, so a resize still sticks —
        // under the new name, which nothing has written yet.
        window.setContentSize(Self.opening)
        window.center()
        UserDefaults.standard.removeObject(forKey: "NSWindow Frame SettingsWindow")
        UserDefaults.standard.removeObject(forKey: "NSWindow Frame SettingsFrame")
        window.setFrameAutosaveName("SettingsFrame2")
        titleWatch = window.observe(\.title) { [weak self] _, _ in
            Task { @MainActor in self?.listInWindowMenu() }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Settings is not made from a nib.")
    }

    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        window?.makeKeyAndOrderFront(nil)
        // Shellhand keeps a Dock icon, so there is no activation policy to
        // step up here — the window just needs bringing to the front.
        NSApp.activate(ignoringOtherApps: true)
        listInWindowMenu()
    }

    /// Only while it is up: AppKit adds a window not in the menu, and drops
    /// one as it closes.
    private func listInWindowMenu() {
        guard let window, window.isVisible else { return }
        NSApp.changeWindowsItem(window, title: "Settings", filename: false)
    }

    func windowWillClose(_ notification: Notification) {
        Self.shared = nil
    }
}

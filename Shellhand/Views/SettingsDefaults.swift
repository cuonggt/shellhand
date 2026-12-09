import Foundation

/// What Restore Defaults may put back, and what it may not.
///
/// Out of the panes for the reason `Panes` and `Browsing` are out of theirs:
/// which keys a button takes away is a rule, and a rule in a view can only be
/// tested by driving the view.
///
/// **Restoring is removing, never writing.** Every key here has a reader that
/// already answers for "nothing stored" — `Closing.confirms`, `Host.asks`,
/// `Places.opensHidden`, `TerminalSession.scrollbackLines` and
/// `preferredFontSize`, `TerminalFont.preferred`, `Themes.inSettings`,
/// `Core`'s transfer width — so taking the key away puts the default back by
/// definition, and what this button restores cannot drift from what the rest
/// of the app falls back to. Writing values here would be a second copy of
/// every default, which is the thing those readers exist to prevent.
nonisolated enum SettingsDefaults {
    /// The keys a pane owns, and **only** those.
    ///
    /// `hostInspector` and `libraryLayout` are deliberately absent, and that
    /// is the whole of the care this type needs: they are where a window was
    /// left rather than anything chosen, and a Restore Defaults that took
    /// them away would rearrange somebody's window as a side effect of
    /// putting a font back. The line is visible in the source — every key
    /// below is declared by `SettingsPanes`, while those two are declared by
    /// `ContentView` and `HostsPane` — and a test pins it rather than
    /// trusting it.
    ///
    /// **Sparkle's update switch is not here either.** This app only mirrors
    /// `automaticallyChecksForUpdates`; the preference is Sparkle's, and
    /// turning update checking back on for somebody who turned it off is the
    /// one reset on this window that would reach outside the app.
    static func keys(of tab: SettingsTab) -> [String] {
        switch tab {
        case .general:
            [Closing.setting, Host.askingSetting]
        case .terminal:
            [Themes.settingKey, TerminalFont.setting, TerminalSession.fontSizeSetting,
             TerminalSession.scrollbackSetting, TerminalSession.optionAsMetaSetting]
        case .files:
            [TransferQueue.widthSetting, Places.hiddenSetting]
        }
    }

    /// Every key any pane owns, for the test that says the two window-state
    /// keys are not among them.
    static var all: [String] { SettingsTab.allCases.flatMap(keys(of:)) }

    /// Whether anything in a pane has been set at all, which is what greys
    /// the button: one that would do nothing is greyed, the way a menu item
    /// that would do nothing is. **Asked of the key, not the value** — a
    /// font size somebody set to 12 by hand is still something they set, and
    /// `object(forKey:)` is the only thing that can tell that from a key
    /// never written.
    static func changed(_ tab: SettingsTab, in store: UserDefaults = .standard) -> Bool {
        keys(of: tab).contains { store.object(forKey: $0) != nil }
    }

    /// Takes them away, so every reader falls back.
    static func restore(_ tab: SettingsTab, in store: UserDefaults = .standard) {
        for key in keys(of: tab) { store.removeObject(forKey: key) }
    }
}

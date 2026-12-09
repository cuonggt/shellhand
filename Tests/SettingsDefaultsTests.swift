// `Foundation` for `UserDefaults` and `UUID`. Nothing here names `Host`,
// which is the type that would go ambiguous with it.
import Foundation
import Testing
@testable import Shellhand

/// Which keys Restore Defaults takes away, and — the part worth a test —
/// which it must not.
@Suite("Settings defaults")
nonisolated struct SettingsDefaultsTests {
    /// A domain of this test's own, removed after. The app's keys live under
    /// the bundle id, so a test that wrote to `.standard` would be editing
    /// the Settings of whoever ran it.
    private func withScratch(_ body: (UserDefaults) -> Void) {
        let name = "shellhand-tests-\(UUID().uuidString)"
        guard let store = UserDefaults(suiteName: name) else {
            Issue.record("no scratch defaults domain")
            return
        }
        defer { store.removePersistentDomain(forName: name) }
        body(store)
    }

    @Test("where a window was left is never restorable")
    func leavesWindowStateAlone() {
        // Written out here rather than read from where they are declared, so
        // that moving one of them into `SettingsDefaults` fails this test
        // instead of agreeing with it.
        #expect(!SettingsDefaults.all.contains("hostInspector"))
        #expect(!SettingsDefaults.all.contains("libraryLayout"))
        // The control. Without it both readings above would hold just as
        // well over an empty list.
        #expect(SettingsDefaults.all.contains(Closing.setting))
        #expect(SettingsDefaults.all.count == 9)
    }

    @Test("no key belongs to two panes")
    func noKeyTwice() {
        #expect(Set(SettingsDefaults.all).count == SettingsDefaults.all.count)
    }

    @Test("nothing set is nothing to restore")
    func nothingSet() {
        withScratch { store in
            for tab in SettingsTab.allCases {
                #expect(SettingsDefaults.changed(tab, in: store) == false)
            }
        }
    }

    @Test("a pane restores its own and leaves the rest alone")
    func restoresItsOwnOnly() {
        withScratch { store in
            store.set(false, forKey: Closing.setting)
            store.set(25_000, forKey: TerminalSession.scrollbackSetting)
            store.set("grid", forKey: "libraryLayout")

            #expect(SettingsDefaults.changed(.general, in: store))
            #expect(SettingsDefaults.changed(.terminal, in: store))
            #expect(SettingsDefaults.changed(.files, in: store) == false)

            SettingsDefaults.restore(.general, in: store)
            #expect(SettingsDefaults.changed(.general, in: store) == false)
            // The other pane is untouched, which is the whole point of the
            // button being per pane rather than one for the window.
            #expect(SettingsDefaults.changed(.terminal, in: store))

            // And where a window was left survives every pane being restored.
            for tab in SettingsTab.allCases { SettingsDefaults.restore(tab, in: store) }
            #expect(store.object(forKey: "libraryLayout") != nil)
        }
    }

    @Test("a key set to the value it already falls back to still counts")
    func setToTheDefaultStillCounts() {
        withScratch { store in
            // `object(forKey:)` is the only thing that tells this from a key
            // never written, which is why `changed` asks after the key rather
            // than comparing values.
            store.set(TerminalSession.defaultScrollback,
                      forKey: TerminalSession.scrollbackSetting)
            #expect(SettingsDefaults.changed(.terminal, in: store))
        }
    }
}

import SwiftUI

/// What the Identities window is in the middle of: which row is picked, and
/// the one being filled in behind a dialog, if any.
///
/// **A dialog, not an inline draft**, at the owner's word (2026-12-09) after
/// Proxyman's Scripting window, where `+` opens a form and the list holds
/// only what has been written. What that replaces is a row somebody was
/// typing into while it sat in the list, saved on a 500ms debounce and
/// flushed by the window on its way out — and with it goes every state that
/// shape had to carry: a record half-written, a `−` that meant Discard here
/// and Delete there, a password belonging to a row with no id yet, and a
/// flush only a drive by hand could prove. **A dialog has two answers and no
/// middle**, so none of those states exist to get wrong.
///
/// Still out of the view, for the second of the two reasons it moved here:
/// the decisions are testable without one.
@Observable
@MainActor
final class IdentitiesModel {
    let store: HostStore

    /// The row picked in the table, by id. What `−` and Edit… act on.
    var selected: String?

    /// The one being filled in, and nil when no dialog is up. A copy: nothing
    /// it holds reaches the store until Add or Save.
    var editing: Identity? {
        didSet { if let editing { lastShown = editing } }
    }

    /// The last record this was editing, kept for one reason: **the dialog
    /// outlives `editing` by one animation.** Cancel sets that to nil, the
    /// sheet begins to dismiss, and SwiftUI goes on drawing its content
    /// until the animation ends — so a form bound to `editing ?? Identity()`
    /// emptied itself on screen and only then slid away, which reads as
    /// Cancel having wiped the record before closing it. Reported by the
    /// owner, 2026-12-10.
    private var lastShown = Identity()

    /// What the dialog draws: what is being edited, or — while the sheet is
    /// on its way out — the last thing that was. **Every read the dialog
    /// makes for drawing goes through this**, and only the binding's `set`
    /// still asks `editing`, since that one is about whether a write is
    /// still wanted rather than about what to put on the screen.
    var shown: Identity { editing ?? lastShown }

    /// Whether the dialog is making one or changing one, which is the whole
    /// of the difference between them — the fields are the same.
    var isNew = false

    /// A password typed into the dialog, written when it is answered.
    ///
    /// **It no longer has to outlive anything.** Held beside the draft it was
    /// wiped by `.task(id:)` on the `"" -> id` change a row made when its name
    /// first saved, which lost it in silence; a dialog writes the record,
    /// takes the id that comes back, and files the password under it in the
    /// same breath, so there is no moment where a password exists without an
    /// id to file it under.
    var password = ""

    /// Whether Save forgets the one the keychain already holds, which is the
    /// bin at the end of the Password row.
    ///
    /// **Here rather than in the view, for the reason `password` is**, and
    /// because a dialog has two answers and no middle: this used to be a
    /// Forget it button that called `Keychain.remove` on the press, so the
    /// password was gone whether you then pressed Save or **Cancel**. Every
    /// other thing this dialog touches waits for the button at its foot.
    var forgetting = false

    var confirmingDelete = false

    init(store: HostStore) { self.store = store }

    /// The identity the table has picked, if it still exists.
    var picked: Identity? {
        guard let selected else { return nil }
        return store.snapshot.identities.first { $0.id == selected }
    }

    /// What the dialog's footer says, if anything, and what greys its button.
    var problem: String? {
        guard let editing else { return nil }
        return Validation.problem(
            with: editing,
            among: store.snapshot.identities.filter { $0.id != editing.id })
    }

    // MARK: the dialog

    func add() {
        password = ""
        isNew = true
        editing = Identity()
    }

    /// Edit…, ⌘↩, and a double-click on a row, which are three ways to the
    /// one thing.
    func edit() {
        guard let picked else { return }
        password = ""
        isNew = false
        editing = picked
    }

    /// Cancel, Escape, and the window closing under it: nothing was written,
    /// so there is nothing to undo.
    func cancel() {
        editing = nil
        password = ""
        forgetting = false
    }

    /// Add or Save. **The record first, then the password under the id it
    /// comes back with** — a new identity has no id until it is written, and
    /// the keychain files one against the id a record is saved with.
    func commit() async {
        guard let now = editing, problem == nil else { return }
        let written = await store.save(now) ?? now
        if let id = Self.filedUnder(written) {
            // Nowhere left to report a keychain that refuses it: the dialog
            // is going. The record's own write drops its result the same way.
            switch PasswordField.change(typed: password, forgetting: forgetting) {
            case .set(let typed): try? Keychain.save(typed, for: id)
            case .forget: try? Keychain.remove(id)
            case .keep: break
            }
        }
        password = ""
        forgetting = false
        if !written.id.isEmpty { selected = written.id }
        editing = nil
    }

    /// Which id a password typed into the dialog is filed under, and whether
    /// there is one at all: the keychain files one under the id a record is
    /// saved with, and a record that logs in with a key keeps no password,
    /// so one typed before the kind was changed is not filed against it.
    ///
    /// **Asked of the record as written**, which for a new identity carries
    /// the id the store has just minted. That is the whole of what went
    /// wrong before: the old shape had to answer this while the row was
    /// still a draft with no id, so the only honest answer was nil and the
    /// password had to be carried somewhere until an id arrived.
    nonisolated static func filedUnder(_ identity: Identity?) -> String? {
        guard let identity, !identity.id.isEmpty, identity.kind == .password else { return nil }
        return identity.id
    }

    // MARK: the list

    /// What `−` does, and what ⌘⌫ does. **Always Delete now**:
    /// with nothing half-written in the list there is no draft to discard,
    /// which is why this no longer asks which of two things it is.
    func less() {
        guard picked != nil else { return }
        confirmingDelete = true
    }

    func remove() {
        guard let identity = picked else { return }
        // The password goes with it: a keychain item filed under an identity
        // nothing names any more is one nobody can reach again.
        let next = Self.next(after: identity.id, in: store.identitiesByName)
        selected = next?.id
        try? Keychain.remove(identity.id)
        Task { await store.delete(identity) }
    }

    /// Which row takes a deleted one's place: the one under it, or the one
    /// above it where it was last. Nothing, where it was the only one.
    ///
    /// The pane flipped to nothing selected after every delete, which over a
    /// list that still has rows reads as the selection having been lost
    /// rather than as one row having gone — and left the next delete needing
    /// a click first.
    nonisolated static func next(after id: String, in rows: [Identity]) -> Identity? {
        guard let at = rows.firstIndex(where: { $0.id == id }) else { return nil }
        var left = rows
        left.remove(at: at)
        guard !left.isEmpty else { return nil }
        return left[min(at, left.count - 1)]
    }

    /// What the footer says the keys do.
    ///
    /// **These are the keys no menu shows.** ⌘W closes the window and Escape
    /// leaves a dialog, and macOS announces both; ⌫ on a list, and the two
    /// below it, are conventions this app obeys and nothing else names.
    /// Proxyman prints its list's keys along the bottom for the same reason.
    ///
    /// **All three are named, ⌘N included, since 2026-12-09** — at the
    /// owner's word, and they sit on a line above the buttons rather than at
    /// the trailing end of their row. This had said ⌘N could never fire,
    /// because `File ▸ New Host…` holds it and a disabled menu item still
    /// takes its key; what that missed is that the key is not on a menu item
    /// here but on **this window's own `+`**, and a window's own controls see
    /// a key before the menus — which is what the SFTP window's ⌘R and ⇧⌘N
    /// already rest on. Reasoning is not what settles it: `window-check.sh`
    /// presses ⌘N with this window in front on every run and reads the
    /// dialog back.
    ///
    /// **Delete is ⌘⌫ and plain ⌫ does nothing**, also at the owner's word:
    /// `onDeleteCommand` came off this table on 2026-12-09 as it came off
    /// the Snippets one, since the footer names ⌘⌫ and an unmodified key was
    /// both a second way nothing said and the one that can be pressed by
    /// accident while a row is picked.
    nonisolated static let keyHints = "New: ⌘N    Edit: ⌘↩    Delete: ⌘⌫"

    /// What `−` and Edit… say they would do, for the tooltip and for
    /// accessibility.
    nonisolated static let lessTitle = "Delete this identity"
    nonisolated static let editTitle = "Edit this identity"

    /// The More menu's wording for the same action. Named for its subject as
    /// a row's menu names its own — `Delete Host…`, `Delete Group…` — where
    /// `lessTitle` is a tooltip over a glyph and says "this" because the
    /// pointer is already on the row.
    nonisolated static let lessMenuTitle = "Delete Identity\u{2026}"
}

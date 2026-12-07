import SwiftUI

/// What the Identities window is in the middle of: the row being edited, the
/// password typed into it, and the writes still waiting.
///
/// **Out of the view because the window has to be able to close it.** As a
/// sheet this all sat in `@State` and was flushed by `.onDisappear`, which is
/// a promise SwiftUI keeps when a sheet goes. A window closes through its
/// controller, and a controller cannot reach a view's state — so the state
/// moved here, where `IdentitiesWindowController.windowWillClose` can flush
/// it, exactly as `FilesWindowController` closes `FilesModel`. That the
/// decisions became testable without a view is the second reason.
@Observable
@MainActor
final class IdentitiesModel {
    let store: HostStore

    /// The working copy: the row selected, or a new one not yet written, so a
    /// half-typed identity never shows up in a host's menu.
    var editing: Identity?

    /// A password typed into the form and not yet Set.
    ///
    /// **Held beside `editing` rather than in the form**, because what has to
    /// be known about it is when the row under it goes. Kept in the form's
    /// own state it was wiped by `.task(id: identity.id)`, which fires on the
    /// `"" -> id` change a draft makes the moment its name first saves:
    /// picking "A password", typing one and then typing the name lost the
    /// password with nothing said, and what goes wrong next is a connection
    /// refused with "Permission denied", which reads as a wrong password
    /// rather than as no password at all.
    var password = ""

    var confirmingDelete = false

    private var pendingSave: Task<Void, Never>?

    init(store: HostStore) { self.store = store }

    var isDraft: Bool { editing.map { $0.id.isEmpty } ?? false }

    /// What the problem line along the foot says, if anything.
    var problem: String? {
        guard let editing else { return nil }
        return Validation.problem(with: editing, among: store.snapshot.identities)
    }

    // MARK: moving about

    /// Moves to another row, writing anything still waiting first: switching
    /// away should not be how the last few characters are lost.
    ///
    /// **A click on the row already selected is not a move.** A draft's own
    /// tag is the empty string, so flushing there dropped a password typed on
    /// a draft nobody was leaving — and on a saved row it wrote the record and
    /// then read `editing` back from a snapshot the write had not reached yet,
    /// putting the field back as it was.
    func choose(_ id: String?) {
        guard id != editing?.id else { return }
        flush()
        guard let id, !id.isEmpty else {
            if id == nil { editing = nil }
            return
        }
        editing = store.snapshot.identities.first { $0.id == id }
    }

    func add() {
        flush()
        editing = Identity()
    }

    /// What `−` does, and what ⌫ on the list does.
    ///
    /// **A draft is discarded here**, where the button was greyed out for one:
    /// pressing `+` and changing your mind left a row called "New identity"
    /// that could only be got rid of by picking another — and on a list with
    /// no other row, which is where somebody meets this window for the first
    /// time, the only way out of a draft nobody wanted was to close it.
    /// Nothing is written for a draft, so there is nothing to ask about. A
    /// saved identity asks first.
    func less() {
        guard let now = editing else { return }
        guard !now.id.isEmpty else {
            pendingSave?.cancel()
            // Nothing was written for it, so a password typed on it has
            // nowhere to go either.
            password = ""
            editing = nil
            return
        }
        confirmingDelete = true
    }

    func remove() {
        guard let identity = editing, !identity.id.isEmpty else { return }
        pendingSave?.cancel()
        // The password goes with it, and one being typed is dropped rather
        // than written: a keychain item filed under an identity nothing names
        // any more is one nobody can ever reach again.
        password = ""
        // Read before the delete lands, so the row going is still in the list
        // to count from.
        editing = Self.next(after: identity.id, in: store.identitiesByName)
        try? Keychain.remove(identity.id)
        Task { await store.delete(identity) }
    }

    /// Which row takes a deleted one's place: the one under it, or the one
    /// above it where it was last. Nothing, where it was the only one.
    ///
    /// The detail pane flipped to "Nothing selected" after every delete, which
    /// over a list that still has rows reads as the selection having been lost
    /// rather than as one row having gone — and left the next delete needing a
    /// click first.
    nonisolated static func next(after id: String, in rows: [Identity]) -> Identity? {
        guard let at = rows.firstIndex(where: { $0.id == id }) else { return nil }
        var left = rows
        left.remove(at: at)
        guard !left.isEmpty else { return nil }
        return left[min(at, left.count - 1)]
    }

    /// What `−` would do, which is not the same thing twice: a draft is
    /// discarded and a saved identity is deleted, and the button says which.
    nonisolated static func lessTitle(draft: Bool) -> String {
        "\(lessVerb(draft: draft)) this identity"
    }

    /// The one verb, so the button and the key hint beside it cannot come to
    /// disagree — which is the whole of why this is a function and not two
    /// strings written out twice.
    nonisolated static func lessVerb(draft: Bool) -> String {
        draft ? "Discard" : "Delete"
    }

    /// What the footer says the ⌫ key does.
    ///
    /// **The only key in this window no menu shows.** Everything else here
    /// is a button you can see or a key macOS puts in a menu of its own —
    /// ⌘W closes it, Escape leaves it — where ⌫ on the list is a convention
    /// the app obeys and nothing announces. Proxyman prints its list's keys
    /// along the bottom for the same reason: its windows have no menu bar
    /// entries to carry them.
    nonisolated static func lessKey(draft: Bool) -> String {
        "\(lessVerb(draft: draft)): ⌫"
    }

    // MARK: writing

    /// Holds the write back a moment, and replaces one still waiting.
    ///
    /// **Never write to the store while a list is drawing.** Every save
    /// rereads the store and resolves every host's inheritance, which is far
    /// too much work to do per character — and it mutates the list the `List`
    /// is drawing from while it draws, which crashes the table view reading
    /// it.
    func save(_ now: Identity) {
        pendingSave?.cancel()
        guard Validation.problem(with: now, among: store.snapshot.identities) == nil
        else { return }
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, let self else { return }
            let saved = await store.save(now)
            // A draft becomes a real row the moment it is first written, and
            // the selection has to follow it or the next keystroke makes a
            // second one.
            if now.id.isEmpty, let saved { editing = saved }
        }
    }

    /// Writes whatever is waiting, now. The window closing is the last chance,
    /// which is what `close()` is.
    ///
    /// The password goes first, and outside the record's own guard: an
    /// identity whose name has just been cleared is not written, and the
    /// password typed on it still belongs under the id it already has.
    func flush() {
        flushPassword()
        pendingSave?.cancel()
        guard let now = editing,
              Validation.problem(with: now, among: store.snapshot.identities) == nil
        else { return }
        Task { await store.save(now) }
    }

    /// What the window does on its way out.
    func close() { flush() }

    /// A password typed into the form but not Set, written under the row it
    /// was typed on — as the record beside it is flushed on the way out, and
    /// for the same reason: typed and not Set was typed and lost.
    ///
    /// What it is **not** is written on the `"" -> id` change a draft makes
    /// when its name first saves. That is the same row gaining an id, not
    /// somebody picking another identity, so nothing is flushed there and the
    /// password stays in the field with Set now live.
    private func flushPassword() {
        defer { password = "" }
        guard !password.isEmpty, let id = Self.filedUnder(editing) else { return }
        // There is nowhere left to report a keychain that refuses it: the row
        // is being left, and the form that would show the complaint is going
        // with it. The record's own flush drops its result the same way.
        try? Keychain.save(password, for: id)
    }

    /// Which id a password typed into the form is filed under, and whether
    /// there is one at all: a draft has no id yet — the keychain files one
    /// under the id a record only gets when it is written — and a record that
    /// logs in with a key keeps no password, so one typed before the kind was
    /// changed is not filed against it.
    nonisolated static func filedUnder(_ identity: Identity?) -> String? {
        guard let identity, !identity.id.isEmpty, identity.kind == .password else { return nil }
        return identity.id
    }
}

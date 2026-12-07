import SwiftUI

/// What the Snippets window is in the middle of: the row being edited and the
/// write still waiting.
///
/// **Out of the view because the window has to be able to close it**, which is
/// the lesson `IdentitiesModel` was moved out for: a window closes through its
/// controller, and a controller cannot reach a view's `@State`, so the last
/// few characters typed into a script land here or nowhere.
@Observable
@MainActor
final class SnippetsModel {
    let store: HostStore

    /// The working copy: the row selected, or a new one not yet written, so a
    /// half-typed snippet never shows up in a host's Startup menu.
    var editing: Snippet?

    var confirmingDelete = false

    private var pendingSave: Task<Void, Never>?

    init(store: HostStore) { self.store = store }

    var isDraft: Bool { editing.map { $0.id.isEmpty } ?? false }

    /// What the problem line along the foot says, if anything.
    var problem: String? {
        guard let editing else { return nil }
        return Validation.problem(with: editing, among: store.snapshot.snippets)
    }

    // MARK: moving about

    /// Moves to another row, writing anything still waiting first: switching
    /// away should not be how the last few characters are lost.
    ///
    /// **A click on the row already selected is not a move**, as the
    /// identities' is not: a draft's own tag is the empty string, and
    /// flushing there wrote the record and then read `editing` back from a
    /// snapshot the write had not reached yet, putting the field back as it
    /// was.
    func choose(_ id: String?) {
        guard id != editing?.id else { return }
        flush()
        guard let id, !id.isEmpty else {
            if id == nil { editing = nil }
            return
        }
        editing = store.snapshot.snippets.first { $0.id == id }
    }

    func add() {
        flush()
        // Named up front, where an identity's draft starts nameless: a
        // snippet's name is the one field a host's menu lists it by, and
        // "New snippet" in the list is how somebody finds the row they just
        // made. `untitled` keeps it unique, which `Validation` requires.
        editing = Snippet(name: Snippets.untitled(among: store.snapshot.snippets))
    }

    /// What `−` does, and what ⌫ on the list does.
    ///
    /// **A draft is discarded here**, for the reason the identities' is:
    /// pressing `+` and changing your mind would otherwise leave a row called
    /// "New snippet" that could only be shed by picking another — and a list
    /// somebody meets for the first time has none. Nothing is written for a
    /// draft, so there is nothing to ask about. A saved snippet asks first.
    func less() {
        guard let now = editing else { return }
        guard !now.id.isEmpty else {
            pendingSave?.cancel()
            editing = nil
            return
        }
        confirmingDelete = true
    }

    func remove() {
        guard let snippet = editing, !snippet.id.isEmpty else { return }
        pendingSave?.cancel()
        // Read before the delete lands, so the row going is still in the list
        // to count from.
        editing = Self.next(after: snippet.id, in: store.snippetsByName)
        Task { await store.delete(snippet) }
    }

    /// Which row takes a deleted one's place: the one under it, or the one
    /// above it where it was last. Nothing, where it was the only one.
    nonisolated static func next(after id: String, in rows: [Snippet]) -> Snippet? {
        guard let at = rows.firstIndex(where: { $0.id == id }) else { return nil }
        var left = rows
        left.remove(at: at)
        guard !left.isEmpty else { return nil }
        return left[min(at, left.count - 1)]
    }

    /// What `−` would do, which is not the same thing twice: a draft is
    /// discarded and a saved snippet is deleted, and the button says which.
    nonisolated static func lessTitle(draft: Bool) -> String {
        "\(lessVerb(draft: draft)) this snippet"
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
    /// it. A script is typed into by the paragraph, so this matters more here
    /// than anywhere else in the app.
    func save(_ now: Snippet) {
        pendingSave?.cancel()
        guard Validation.problem(with: now, among: store.snapshot.snippets) == nil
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
    func flush() {
        pendingSave?.cancel()
        guard let now = editing,
              Validation.problem(with: now, among: store.snapshot.snippets) == nil
        else { return }
        Task { await store.save(now) }
    }

    /// What the window does on its way out.
    ///
    /// **A draft nobody typed into is dropped rather than written.** The `+`
    /// has to write a row for the detail pane to have something to edit, so
    /// closing on one would leave "New snippet" in the list for ever — which
    /// is how the cut implementation's list filled up with them. A name typed
    /// and nothing else is kept: that is somebody who started.
    func close() {
        if let now = editing, now.id.isEmpty, Snippets.abandoned(now) {
            pendingSave?.cancel()
            editing = nil
            return
        }
        flush()
    }
}

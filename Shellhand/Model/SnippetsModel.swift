import SwiftUI

/// What the Snippets window is in the middle of: which row is picked, and the
/// one being filled in behind a dialog, if any.
///
/// **A table and a dialog, as Identities is**, at the owner's word
/// (2026-12-09) — the same supersession that window went through a few hours
/// earlier, and for the same reasons. What it replaces is a list beside an
/// editor pane, with `+` putting a half-typed row into the list itself,
/// saved on a 500ms debounce and flushed by the window on its way out.
///
/// **Everything that hung off the draft went with it**: the debounce and its
/// `pendingSave`, the flush on close, `choose` and its guard against
/// re-picking the row already selected, a `−` that meant Discard here and
/// Delete there, and — in `Core/Snippets.swift` — `untitled`, `untitledBase`,
/// `isUntitled` and `abandoned`, the four rules that existed to give a draft
/// a name nobody typed and then to drop it again. A dialog has two answers
/// and no middle, so none of those states exist to get wrong.
///
/// Still out of the view, for the second of the two reasons it moved here:
/// the decisions are testable without one.
@Observable
@MainActor
final class SnippetsModel {
    let store: HostStore

    /// The row picked in the table, by id. What `−` and Edit… act on.
    var selected: String?

    /// The one being filled in, and nil when no dialog is up. A copy: nothing
    /// it holds reaches the store until Add or Save.
    var editing: Snippet? {
        didSet { if let editing { lastShown = editing } }
    }

    /// The last record this was editing — what the dialog draws while the
    /// sheet dismisses, for the reason `IdentitiesModel.lastShown` gives.
    private var lastShown = Snippet()

    /// What the dialog draws: what is being edited, or the last thing that
    /// was while the sheet is on its way out.
    var shown: Snippet { editing ?? lastShown }

    /// Whether the dialog is making one or changing one, which is the whole
    /// of the difference between them — the fields are the same.
    var isNew = false

    var confirmingDelete = false

    init(store: HostStore) { self.store = store }

    /// The snippet the table has picked, if it still exists.
    var picked: Snippet? {
        guard let selected else { return nil }
        return store.snapshot.snippets.first { $0.id == selected }
    }

    /// What the dialog's footer says, if anything, and what greys its button.
    var problem: String? {
        guard let editing else { return nil }
        return Validation.problem(
            with: editing,
            among: store.snapshot.snippets.filter { $0.id != editing.id })
    }

    // MARK: the dialog

    /// **Nameless, as a new identity is.** The old `+` had to name the row
    /// "New snippet" up front, because a row in the list with no name at all
    /// is unfindable — which is what `Snippets.untitled` was for. A dialog
    /// puts the empty Name field in front of somebody with the reason it is
    /// needed written under it, so there is nothing to name on their behalf.
    func add() {
        isNew = true
        editing = Snippet()
    }

    /// Edit…, ⌘↩, and a double-click on a row, which are three ways to the
    /// one thing.
    func edit() {
        guard let picked else { return }
        isNew = false
        editing = picked
    }

    /// Cancel, Escape, and the window closing under it: nothing was written,
    /// so there is nothing to undo — and nothing to flush, which is the arm
    /// of this window that only a drive by hand could ever prove.
    func cancel() { editing = nil }

    /// Add or Save.
    func commit() async {
        guard let now = editing, problem == nil else { return }
        let written = await store.save(now) ?? now
        if !written.id.isEmpty { selected = written.id }
        editing = nil
    }

    // MARK: the list

    /// What `−` does. **Always Delete now**: with nothing half-written in the
    /// list there is no draft to discard, which is why this no longer asks
    /// which of two things it is and why `lessVerb` is gone.
    func less() {
        guard picked != nil else { return }
        confirmingDelete = true
    }

    func remove() {
        guard let snippet = picked else { return }
        // Read before the delete lands, so the row going is still in the list
        // to count from.
        let next = Self.next(after: snippet.id, in: store.snippetsByName)
        selected = next?.id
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

    /// What the footer says the keys do — the Identities footer's own line,
    /// word for word, since the two windows now have the same three actions.
    ///
    /// **Three keys here where there were two.** The old shape had no Edit:
    /// the editor was the pane beside the list, so there was nothing for ⌘↩
    /// to open. ⌘N is on this window's own `+` and reaches it although
    /// `File ▸ New Host…` holds that key and is greyed with this window in
    /// front, a window's own controls seeing a key before the menus.
    nonisolated static let keyHints = "New: ⌘N    Edit: ⌘↩    Delete: ⌘⌫"

    /// What `−` and Edit… say they would do, for the tooltip and for
    /// accessibility.
    nonisolated static let lessTitle = "Delete this snippet"
    nonisolated static let editTitle = "Edit this snippet"

    /// The More menu's wording for the same action, named for its subject as
    /// a row's menu names its own — and with the ellipsis this app puts on an
    /// item that asks something before it acts, which deleting one does.
    nonisolated static let lessMenuTitle = "Delete Snippet\u{2026}"
}

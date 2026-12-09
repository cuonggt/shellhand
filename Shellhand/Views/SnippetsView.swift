import SwiftUI

/// Snippets: a script kept by name, run in the session in front of you or
/// typed by a host as soon as it connects.
///
/// **A table, and `+` opens a dialog**, at the owner's word (2026-12-09) —
/// the shape Identities took the same day, here for the same reasons. What it
/// replaces is a list beside an editor pane with `+` putting a half-typed row
/// into the list: the table says in three columns what that pane had to be
/// opened to read, and the dialog takes the record's whole lifetime down to
/// two answers. `SnippetsModel` says what left with the draft.
///
/// Nothing here is a secret: a snippet is a script, and the YAML export
/// carries these as they stand.
struct SnippetsView: View {
    @Bindable var snippets: SnippetsModel

    private var store: HostStore { snippets.store }

    var body: some View {
        VStack(spacing: 0) {
            table
            Divider()
            footer
        }
        .frame(minWidth: 620, minHeight: 360)
        .sheet(isPresented: Binding(
            get: { snippets.editing != nil },
            set: { if !$0 { snippets.cancel() } })
        ) {
            SnippetDialog(snippets: snippets)
        }
        // Deleting one clears it off every host and group that runs it, so
        // nothing is left dangling — but those stop running it on connecting,
        // and nothing else here would say so.
        .confirmationDialog(
            snippets.picked.map { "Delete \($0.name.isEmpty ? "this snippet" : $0.name)?" }
                ?? "",
            isPresented: $snippets.confirmingDelete, titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) { snippets.remove() }
        } message: {
            if let picked = snippets.picked { Text(store.deletionWarning(for: picked)) }
        }
    }

    // MARK: the table

    /// Three columns, the script taking the slack — a snippet has fewer facts
    /// than an identity, and the one thing here that can be long is the one
    /// worth the room.
    private var table: some View {
        Table(store.snippetsByName, selection: $snippets.selected) {
            TableColumn("Name") { snippet in
                Text(snippet.name).lineLimit(1)
            }
            .width(min: 110, ideal: 150, max: 220)
            TableColumn("Script") { snippet in
                Text(Self.script(snippet))
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(snippet.saysNothing ? .tertiary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(Self.script(snippet))
            }
            // **No width, so this one takes the table's spare room**, as the
            // identities' third column does: the first line of a script is
            // what tells one snippet from another where the name does not.
            TableColumn("Used by") { snippet in
                Text(IdentitiesView.usedBy(store.using(snippet).hosts.count))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .width(min: 70, ideal: 90, max: 120)
        }
        // **No `onDeleteCommand`**, at the owner's word (2026-12-09): plain
        // ⌫ used to do what `−` does, as in any Mac list, and the footer now
        // names ⌘⌫ — so the unmodified key was a second way nothing said,
        // and the one that could be pressed by accident with a row picked.
        //
        // **`primaryAction`, never a `TapGesture(count: 2)`**, which makes
        // every single click wait to find out whether a second is coming.
        .contextMenu(forSelectionType: Snippet.ID.self) { _ in
        } primaryAction: { chosen in
            guard let id = chosen.first else { return }
            snippets.selected = id
            snippets.edit()
        }
        .overlay { if store.snapshot.snippets.isEmpty { empty } }
    }

    /// What the Script column says: the first line, or that there is none
    /// yet. `Snippet.summary` is the same first line the editors' Startup
    /// rows show, so one script reads the same wherever it is listed.
    nonisolated static func script(_ snippet: Snippet) -> String {
        snippet.saysNothing ? "No script yet" : snippet.summary
    }

    /// What an empty table says, and the two things worth knowing before
    /// making a first snippet: where it runs, and that a host can run one by
    /// itself.
    private var empty: some View {
        ContentUnavailableView(
            "No snippets", systemImage: "text.alignleft",
            description: Text(
                "A snippet is a script kept by name — attach to tmux, tail a log, "
                    + "activate an environment. Run one in the session in front of you "
                    + "from the Terminal menu, or give a host one to run every time it "
                    + "connects. Press + to make one."))
    }

    // MARK: the footer

    /// The Identities footer, action for action: `+` and `−` as one
    /// `ControlGroup`, **Edit…** beside it, a More menu at the far end, and
    /// the keys named on a line above the row.
    ///
    /// **Edit… is what the shape change bought.** With the editor in a
    /// dialog there is something for a button and for ⌘↩ to open, where
    /// before the editor was the pane beside the list and a button would
    /// have opened what was already open.
    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(SnippetsModel.keyHints)
                .font(.caption2)
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                ControlGroup {
                    Button { snippets.add() } label: { glyph("plus") }
                        .accessibilityLabel("New snippet")
                        .help("New snippet")
                        // The window's own control, which sees a key before
                        // the menus — so ⌘N reaches it although `File ▸ New
                        // Host…` holds that key and is greyed with this
                        // window in front.
                        .keyboardShortcut("n", modifiers: .command)
                    Button { snippets.less() } label: { glyph("minus") }
                        .accessibilityLabel(SnippetsModel.lessTitle)
                        .help(SnippetsModel.lessTitle)
                        // **The script box went into the dialog with the
                        // editor**, so the question a window-wide ⌘⌫ raised
                        // here — whether it shadows an `NSTextView`'s own
                        // `deleteToBeginningOfLine:` — no longer arises: the
                        // box is in a sheet, which is its own window, as the
                        // Identities dialog's fields are.
                        .keyboardShortcut(.delete, modifiers: .command)
                        .disabled(snippets.picked == nil)
                }
                .fixedSize()
                Button("Edit\u{2026}") { snippets.edit() }
                    .disabled(snippets.picked == nil)
                    .keyboardShortcut(.return, modifiers: .command)
                    .help(SnippetsModel.editTitle)
                Spacer()
                more
            }
        }
        .padding(12)
    }

    /// The same three actions as a menu, at the trailing end.
    ///
    /// **Proxyman's wording and its key column**, at the owner's word
    /// (2026-12-09), from the SSL Proxying List's own More menu: a button
    /// that says **More** rather than an ellipsis glyph, "Add Snippet…"
    /// where the `+` would be, a bare "Edit…", a bare "Delete", and each
    /// item drawing the key its button holds — with a divider between the
    /// three, as that menu has.
    ///
    /// **The items carry the keys as well as the buttons**, which is the one
    /// thing this had refused: two controls in one window holding one key is
    /// the hazard Connect's ⌘↩ is kept in a single place to avoid. It is not
    /// that hazard here — both holders call the same method, so whichever
    /// `performKeyEquivalent` reaches first does the same thing — and
    /// without them the menu is the one place in either window that teaches
    /// a key by showing it, which is what a Mac menu is for.
    ///
    /// **Delete drops the ellipsis** the File menu's Delete Host… keeps,
    /// though both ask before they act: the wording here is the one in the
    /// window this was drawn from.
    private var more: some View {
        Menu("More") {
            Button("Add Snippet\u{2026}") { snippets.add() }
                .keyboardShortcut("n", modifiers: .command)
            Divider()
            Button("Edit\u{2026}") { snippets.edit() }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(snippets.picked == nil)
            Divider()
            Button("Delete") { snippets.less() }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(snippets.picked == nil)
        }
        .menuStyle(.automatic)
        .fixedSize()
        .help("More actions")
    }

    private func glyph(_ name: String) -> some View {
        Image(systemName: name).frame(width: 16, height: 16)
    }

    /// The name field's example, never a snippet already here and never a
    /// host's or a group's name, for the reason the other editors' examples
    /// are chosen that way: a name out of the list reads as a value already
    /// chosen rather than as an example.
    nonisolated static func nameExample(avoiding taken: [String]) -> String {
        let taken = Set(taken.map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
        return ["attach to tmux", "tail the log", "activate venv"]
            .first { !taken.contains($0) } ?? "a script"
    }
}

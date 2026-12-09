import SwiftUI

/// Identities: a login written once — who to log in as, and the key or the
/// password to log in with — pointed at from the hosts and groups that use it.
///
/// **A table, and `+` opens a dialog**, at the owner's word (2026-12-09)
/// after Proxyman's Scripting window. What it replaces is a list beside a
/// detail pane, with `+` putting a half-typed row into the list itself. The
/// table says in four columns what that pane had to be opened to read, so
/// the pane stopped earning its place; and the dialog takes the record's
/// whole lifetime down to two answers, which is what let a debounce, a
/// flush on close, a Discard-or-Delete button and a password with no id to
/// live under all leave at once.
///
/// It stays a **window** rather than becoming a sheet, and for the reason it
/// became one: an identity is worth looking at beside the hosts that use it,
/// which is now a column rather than a pane.
///
/// Nothing here is a secret. A key is a path handed to ssh, which does its own
/// expanding — the same thing the host editor's Key row holds — and the YAML
/// export carries these as they stand. A password is not here at all: it is in
/// this Mac's keychain, and the field over one never reads it back.
struct IdentitiesView: View {
    @Bindable var identities: IdentitiesModel

    private var store: HostStore { identities.store }

    var body: some View {
        VStack(spacing: 0) {
            table
            Divider()
            footer
        }
        .frame(minWidth: 620, minHeight: 360)
        .sheet(isPresented: Binding(
            get: { identities.editing != nil },
            set: { if !$0 { identities.cancel() } })
        ) {
            IdentityDialog(identities: identities)
        }
        // Deleting one clears it off every host and group that points at it,
        // so nothing is left dangling — but those records lose the user and
        // the key or password they log in with, and nothing else here would
        // say so.
        .confirmationDialog(
            identities.picked.map { "Delete \($0.name.isEmpty ? "this identity" : $0.name)?" }
                ?? "",
            isPresented: $identities.confirmingDelete, titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) { identities.remove() }
        } message: {
            if let picked = identities.picked { Text(store.deletionWarning(for: picked)) }
        }
    }

    // MARK: the table

    /// Four columns, the widest third, as the window this was drawn from has
    /// them. `Used by` is the one that took a pane to read before.
    private var table: some View {
        Table(store.identitiesByName, selection: $identities.selected) {
            TableColumn("Name") { identity in
                Text(identity.name).lineLimit(1)
            }
            .width(min: 110, ideal: 150, max: 220)
            TableColumn("User") { identity in
                Text(identity.user.isEmpty ? "—" : identity.user)
                    .foregroundStyle(identity.user.isEmpty ? .tertiary : .secondary)
                    .lineLimit(1)
            }
            .width(min: 80, ideal: 110, max: 170)
            TableColumn("Logs in with") { identity in
                Text(Self.logsInWith(identity))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .help(Self.logsInWith(identity))
            }
            // **No width, so this one takes the table's spare room**, as the
            // SFTP window's Name column does while Size and Modified are
            // held to what they hold. Given every column an ideal, the four
            // came to about 570 of an 820pt window and the rest was dead
            // space to the right of a column separator.
            TableColumn("Used by") { identity in
                Text(Self.usedBy(store.using(identity).hosts.count))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .width(min: 70, ideal: 90, max: 120)
        }
        // **No `onDeleteCommand`**, at the owner's word (2026-12-09): plain
        // ⌫ used to do what `−` does, as in any Mac list, and the footer
        // names ⌘⌫ — so the unmodified key was a second way nothing said,
        // and the one that could be pressed by accident with a row picked.
        // The Snippets table lost it the same day, and for the same reason.
        // **`primaryAction`, never a `TapGesture(count: 2)`**, which makes
        // every single click wait to find out whether a second is coming.
        .contextMenu(forSelectionType: Identity.ID.self) { _ in
        } primaryAction: { chosen in
            guard let id = chosen.first else { return }
            identities.selected = id
            identities.edit()
        }
        .overlay { if store.snapshot.identities.isEmpty { empty } }
    }

    /// What the third column says: the key it hands over, or that it is a
    /// password. The same two things `Identity.summary` joins, which the row
    /// used to say in one line and the table now gives a column of its own.
    nonisolated static func logsInWith(_ identity: Identity) -> String {
        switch identity.kind {
        case .key:
            let key = identity.keyPath.trimmingCharacters(in: .whitespaces)
            return key.isEmpty ? "A key, not yet named" : key
        case .password:
            return "A password"
        }
    }

    /// The count a column can hold, where the pane named them one by one. The
    /// names are still in the dialog, which is where they can be acted on.
    nonisolated static func usedBy(_ hosts: Int) -> String {
        switch hosts {
        case 0: "—"
        case 1: "1 host"
        default: "\(hosts) hosts"
        }
    }

    /// What an empty table says, and the one thing worth knowing before
    /// making a fourth identity: a login a whole environment shares belongs
    /// on the group, where it reaches everything beneath it.
    private var empty: some View {
        ContentUnavailableView(
            "No identities", systemImage: "person.badge.key",
            description: Text(
                "An identity names a user and a key once, so a dozen hosts need not "
                    + "repeat them. A login a whole environment shares can go on the "
                    + "group instead, and reach every host in it. Press + to make one."))
    }

    // MARK: the footer

    /// `+` and `−` as one group, Edit… beside it and a More menu at the far
    /// end — with the keys named **above** all four.
    ///
    /// **Three controls, not two.** The first drawing of this had the keys
    /// named along the bottom and nothing to click for Edit, which is the
    /// gap anybody hits the moment they have a row picked. A key and a
    /// double-click are both invisible; one of the three ways has to be a
    /// button you can see.
    ///
    /// **And a More menu beside them, at the owner's word (2026-12-09)**,
    /// where this had argued one was wrong: a menu of two being a click to
    /// open before a click to choose is why "Logs in with" is segmented, and
    /// it is why Edit… is a button rather than *becoming* a menu. It is a
    /// weaker argument against a menu that stands **beside** the buttons and
    /// takes nothing away — it is where somebody who has not found the keys
    /// or the `+` looks, and it is what the window this was drawn from does.
    ///
    /// **The keys moved above the row** the same day, also at the owner's
    /// word, from the trailing end where Proxyman prints its list's keys. A
    /// line of its own is where they can name all three without the row
    /// having to hold them and four controls at once.
    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Above the buttons they belong to, so each key sits over the
            // thing it presses rather than at the other end of the row.
            Text(IdentitiesModel.keyHints)
                .font(.caption2)
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                ControlGroup {
                    Button { identities.add() } label: { glyph("plus") }
                        .accessibilityLabel("New identity")
                        .help("New identity")
                        // **⌘N here is the window's own control**, which sees
                        // a key before the menus do — the rule the SFTP
                        // window's ⌘R and ⇧⌘N already stand on. `File ▸ New
                        // Host…` holds ⌘N and is greyed with this window in
                        // front, and a disabled menu item still swallows its
                        // key, so this only works from the window side;
                        // `window-check.sh` presses it on every run rather
                        // than leaving that to reasoning.
                        .keyboardShortcut("n", modifiers: .command)
                    Button { identities.less() } label: { glyph("minus") }
                        .accessibilityLabel(IdentitiesModel.lessTitle)
                        .help(IdentitiesModel.lessTitle)
                        .keyboardShortcut(.delete, modifiers: .command)
                        .disabled(identities.picked == nil)
                }
                .fixedSize()
                Button("Edit\u{2026}") { identities.edit() }
                    .disabled(identities.picked == nil)
                    .keyboardShortcut(.return, modifiers: .command)
                    .help(IdentitiesModel.editTitle)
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
    /// that says **More** rather than an ellipsis glyph, "Add Identity…"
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
            Button("Add Identity\u{2026}") { identities.add() }
                .keyboardShortcut("n", modifiers: .command)
            Divider()
            Button("Edit\u{2026}") { identities.edit() }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(identities.picked == nil)
            Divider()
            Button("Delete") { identities.less() }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(identities.picked == nil)
        }
        .menuStyle(.automatic)
        .fixedSize()
        .help("More actions")
    }

    private func glyph(_ name: String) -> some View {
        Image(systemName: name).frame(width: 16, height: 16)
    }

    /// The name field's example, never an identity already here and never a
    /// group's name: "Production" over a list holding a Production group reads
    /// as the group rather than as an example.
    nonisolated static func nameExample(avoiding taken: [String]) -> String {
        let taken = Set(taken.map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
        return ["deploy", "operator", "readonly"].first { !taken.contains($0) } ?? "login"
    }
}

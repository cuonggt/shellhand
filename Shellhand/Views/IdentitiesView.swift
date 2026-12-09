import SwiftUI

/// Identities: a login written once — who to log in as, and the key or the
/// password to log in with — pointed at from the hosts and groups that use it.
///
/// **A window, not a sheet**, at the owner's word (2026-12-06), and so one of
/// the two shapes this app has for managing a list rather than the dialog it
/// was: the list beside the one selected in an `HSplitView`, `+` and `−` at
/// the bottom left, and the window's own close where a sheet had Done. A
/// sheet pinned the host window while it was up, and an identity is a thing
/// you want to look at beside the hosts that use it — "Used by" names them,
/// and a sheet is the one shape that will not let you go and look.
///
/// What it is in the middle of lives in `IdentitiesModel`, because a window
/// closes through its controller and a controller cannot reach a view's
/// state.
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
            HSplitView {
                list
                    .frame(minWidth: 200, idealWidth: 250, maxWidth: 320, maxHeight: .infinity)
                detail
                    .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
            }
            // Without this the split sizes itself to its content and sits in a
            // band across the middle.
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()
            HStack {
                Button { identities.add() } label: { glyph("plus") }
                    .accessibilityLabel("New identity")
                    .help("New identity")
                Button { identities.less() } label: { glyph("minus") }
                    .accessibilityLabel(lessTitle)
                    .help(lessTitle)
                    .disabled(identities.editing == nil)
                Spacer()
                // Where Proxyman prints its list's keys, and for the reason
                // it does: a key no menu carries is a key nobody finds. Only
                // the one — ⌘W and Escape are macOS's own and announce
                // themselves, and `+` has no key at all.
                if identities.editing != nil {
                    Text(IdentitiesModel.lessKey(draft: identities.isDraft))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(12)
        }
        .frame(minWidth: 620, minHeight: 360)
        // Deleting one clears it off every host and group that points at it,
        // so nothing is left dangling — but those records lose the user and
        // the key or password they log in with, and nothing else here would
        // say so.
        .confirmationDialog(
            identities.editing.map { "Delete \($0.name.isEmpty ? "this identity" : $0.name)?" }
                ?? "",
            isPresented: $identities.confirmingDelete, titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) { identities.remove() }
        } message: {
            if let editing = identities.editing { Text(store.deletionWarning(for: editing)) }
        }
    }

    /// Both glyphs held to one box, so `+` and `−` come out one size.
    ///
    /// `minus` is a bar 4pt tall where `plus` is 13, and a bordered button is
    /// as tall as its label, so the two were never a pair: read off the window
    /// itself they measured 37.5×20.5 and 37.5×11.5 — the `−` nine points
    /// shorter than the `+` beside it and floating in the middle of its
    /// height, which is an eleven-point target on the button that deletes
    /// things. Held to 16pt both measure 40×24, which was Done's height while
    /// there was a Done and is a comfortable target now there is not.
    private func glyph(_ name: String) -> some View {
        Image(systemName: name).frame(width: 16, height: 16)
    }

    private var lessTitle: String { IdentitiesModel.lessTitle(draft: identities.isDraft) }

    // MARK: the list

    private var list: some View {
        List(selection: Binding(
            get: { identities.editing?.id }, set: { identities.choose($0) })
        ) {
            // A draft sits at the top under the empty tag, so picking it back
            // after looking at another row does not make a second one.
            if let editing = identities.editing, editing.id.isEmpty {
                row(editing).tag("")
            }
            ForEach(store.identitiesByName) { identity in
                row(identity).tag(identity.id)
            }
        }
        .listStyle(.inset)
        // ⌫ on the list does what `−` does, and is handed nil with nothing
        // picked, as the SFTP window's Delete is.
        .onDeleteCommand(perform: identities.editing == nil ? nil : { identities.less() })
        .overlay {
            if store.snapshot.identities.isEmpty, identities.editing == nil { empty }
        }
    }

    /// What an empty list says, and the one thing worth knowing before making
    /// a fourth identity: a login a whole environment shares belongs on the
    /// group, where it reaches everything beneath it.
    private var empty: some View {
        ContentUnavailableView(
            "No identities", systemImage: "person.badge.key",
            description: Text(
                "An identity names a user and a key once, so a dozen hosts need not "
                    + "repeat them. A login a whole environment shares can go on the "
                    + "group instead, and reach every host in it."))
    }

    private func row(_ identity: Identity) -> some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text(identity.name.isEmpty ? "New identity" : identity.name)
                    .foregroundStyle(identity.name.isEmpty ? .secondary : .primary)
                Text(identity.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            // What deleting it would cost, where its row can say so without
            // being opened.
            if !identity.id.isEmpty {
                let reach = store.using(identity)
                let count = reach.hosts.count
                if count > 0 {
                    Text(count == 1 ? "1 host" : "\(count) hosts")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 1)
    }

    // MARK: the one selected

    @ViewBuilder
    private var detail: some View {
        if identities.editing != nil {
            IdentityDetail(
                store: store,
                identity: Binding(
                    get: { identities.editing ?? Identity() },
                    set: { now in
                        identities.editing = now
                        identities.save(now)
                    }),
                password: $identities.password,
                problem: identities.problem)
        } else {
            ContentUnavailableView(
                "Nothing selected", systemImage: "person.badge.key",
                description: Text("Pick an identity, or press + to make one."))
        }
    }

    /// The name field's example, never an identity already here and never a
    /// group's name: "Production" over a list holding a Production group reads
    /// as the group rather than as an example.
    nonisolated static func nameExample(avoiding taken: [String]) -> String {
        let taken = Set(taken.map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
        return ["deploy", "operator", "readonly"].first { !taken.contains($0) } ?? "login"
    }
}


/// One identity: what it is called, who it logs in as, and the key it logs in
/// with — with what points at it underneath, because that is the number worth
/// knowing before changing either field.
struct IdentityDetail: View {
    let store: HostStore
    @Binding var identity: Identity
    /// Empty means "leave the keychain alone", which is why the field says
    /// *unchanged* rather than showing anything: a password is not read back
    /// to be displayed.
    ///
    /// The sheet holds it, since the sheet is what knows when the row under
    /// it goes — see `IdentitiesModel.password`.
    @Binding var password: String
    let problem: String?

    @State private var trouble: String?
    @State private var note: String?
    /// Whether one is stored, read when the row changes rather than on every
    /// redraw: this is drawn as somebody types, and a keychain call per
    /// keystroke is not a thing to do quietly either.
    @State private var stored = false

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    LabeledContent("Name") {
                        TextField("", text: $identity.name, prompt: Text(
                            IdentitiesView.nameExample(
                                avoiding: store.snapshot.identities.map(\.name)
                                    + store.snapshot.groups.map(\.name)))
                        )
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        .multilineTextAlignment(.leading)
                    }
                    LabeledContent("User") {
                        TextField("", text: $identity.user, prompt: Text(
                            HostEditorSheet.userExample(avoiding: usersInList))
                        )
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        .multilineTextAlignment(.leading)
                    }
                    LabeledContent("Logs in with") {
                        // **Segmented, and starting where the fields start.**
                        // A pop-up menu of two is a click to open and a click
                        // to choose, for a setting with two named answers —
                        // the shape agent forwarding was given up for in
                        // 0.5.0, a menu of three for two. It was also the one
                        // control here that did not start where the fields
                        // start: 118pt wide at the right-hand end of a 241.5pt
                        // column, so the value column read ragged. Segmented
                        // these two labels measure 209, which the column holds
                        // with 32 to spare, so neither had to be shortened.
                        Picker("", selection: $identity.kind) {
                            ForEach(Identity.Kind.allCases, id: \.self) { kind in
                                Text(kind.title).tag(kind)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        // **`alignment: .leading`, because a segmented control
                        // will not stretch.** Given the column's width it keeps
                        // its own 209 and centres in what is left, which read
                        // off the window put it at x=1019.0 against the fields'
                        // 1002.5 — lined up with nothing, where the menu it
                        // replaced at least shared their right-hand edge. Told
                        // where to sit in the room it does not use, it starts
                        // where every field starts.
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if identity.kind == .key {
                        // **The keys on this Mac, rather than a field to type
                        // a path into.** `keyExample` offers
                        // `~/.ssh/id_ed25519` and two more by name — a guess
                        // at what somebody might have, where nothing in this
                        // app had ever looked at what they do have. Other…
                        // keeps every path that is not one of these typable,
                        // which is the shape the jump host and New group…
                        // already use.
                        LabeledContent("Key") {
                            // **Read here rather than held in state.** It
                            // was `@State`, filled by the `.task` below
                            // beside the keychain read, and drew an empty
                            // pop-up: a counter put into the help string
                            // read `n=0 direct=5` — the state empty while
                            // the very same call at draw time found five
                            // keys. Rather than go on guessing at when that
                            // task runs, the call is made here. It is one
                            // `readdir` of a folder holding eighteen things,
                            // timed at **79 microseconds**, where the
                            // keychain read beside it can block on a prompt:
                            // the two are not the same cost, and this
                            // comment said they were until it was measured.
                            KeyPicker(
                                path: $identity.keyPath, found: SSHKeys.found(),
                                prompt: HostEditorSheet.keyExample(avoiding: keysInList))
                        }
                    }
                }

                if identity.kind == .password { passwordSection }

                // Said quietly, as New Group says a missing name: an identity
                // with neither is a record somebody has started, not a
                // mistake, so it is not a warning — but a host pointed at it
                // would inherit nothing and nothing else would say why.
                if identity.saysNothing {
                    Section {
                        Label(
                            "This fills nothing in yet. A host pointed at it takes its user "
                                + "and key from its groups, as before.",
                            systemImage: "info.circle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                usedBy
            }
            .formStyle(.grouped)

            if let problem {
                Divider()
                Label(problem, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
            }
        }
    }

    /// What this identity reaches.
    ///
    /// The hosts are the ones it actually fills in for, read off what the
    /// resolver says reaches them — so a host under a group that points at
    /// this identity is counted, rather than only the hosts pointing straight
    /// at it. The groups are named beside them, since a group is where that
    /// pointer would be changed.
    @ViewBuilder
    private var usedBy: some View {
        if !identity.id.isEmpty {
            let reach = store.using(identity)
            Section("Used by") {
                if reach.hosts.isEmpty, reach.groups.isEmpty {
                    Text("Nothing points at it yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(reach.groups) { group in
                        LabeledContent {
                            Text("passes it down").foregroundStyle(.secondary)
                        } label: {
                            Label(store.path(of: group), systemImage: "folder")
                        }
                    }
                    ForEach(reach.hosts) { host in
                        LabeledContent {
                            Text(place(of: host)).foregroundStyle(.secondary)
                        } label: {
                            Label(host.name, systemImage: "server.rack")
                        }
                    }
                    Text("Changing the user or the key changes it for all of them.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    /// The one field here that is **not** saved as it is typed, because it is
    /// not saved to the same place: it goes to the keychain, under an id the
    /// identity only has once it has been written. The record beside it
    /// debounces to the store; writing half a password to the keychain on
    /// every keystroke is not a thing to do quietly.
    @ViewBuilder
    private var passwordSection: some View {
        Section("The password") {
            LabeledContent("Password") {
                HStack(spacing: 6) {
                    SecureField("", text: $password, prompt: Text(
                        stored ? "unchanged" : "needed to connect"))
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        .multilineTextAlignment(.leading)
                        .onSubmit { set() }
                    Button("Set") { set() }
                        .disabled(password.isEmpty || identity.id.isEmpty)
                }
            }
            if stored {
                Button("Forget it", role: .destructive) { forget() }
                    .controlSize(.small)
            }
            Text("Kept in this Mac's keychain, never in the host list or its export."
                + (identity.id.isEmpty
                    ? " Give it a name first — the keychain files it under the id it "
                        + "gets when it is saved. What is typed here is held until then."
                    : ""))
                .font(.caption)
                .foregroundStyle(.secondary)
            if let trouble {
                Text(trouble).font(.caption).foregroundStyle(.red)
            } else if let note {
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
        }
        // **Not `password = ""` here.** This fires on the `"" -> id` change
        // a draft makes the moment its name first saves, which is the same
        // row gaining an id — and clearing it there is how a password typed
        // before the name was lost without a word. The sheet empties it
        // when a row is really left, having written it first
        // (`IdentitiesModel.flushPassword`); by the time this runs for
        // another row it is already empty.
        .task(id: identity.id) {
            stored = !identity.id.isEmpty && Keychain.has(identity.id)
            note = nil
            trouble = nil
        }
    }

    private func set() {
        guard !password.isEmpty, !identity.id.isEmpty else { return }
        do {
            try Keychain.save(password, for: identity.id)
            trouble = nil
            note = "Saved to the keychain."
            stored = true
            password = ""
        } catch {
            trouble = error.localizedDescription
        }
    }

    private func forget() {
        do {
            try Keychain.remove(identity.id)
            trouble = nil
            note = "Forgotten."
            stored = false
            password = ""
        } catch {
            trouble = error.localizedDescription
        }
    }

    /// Where a host is filed, as the sidebar and the inspector name it.
    private func place(of host: Host) -> String {
        guard let group = store.group(host.groupId) else { return "Ungrouped" }
        return store.path(of: group)
    }

    /// Every user the list logs in as — hosts', groups' and the other
    /// identities' — so the example names none of them.
    private var usersInList: [String] {
        store.snapshot.hosts.map(\.user) + store.snapshot.groups.map(\.user)
            + store.snapshot.identities.filter { $0.id != identity.id }.map(\.user)
    }

    /// The same for keys.
    private var keysInList: [String] {
        store.snapshot.hosts.map(\.keyPath) + store.snapshot.groups.map(\.keyPath)
            + store.snapshot.identities.filter { $0.id != identity.id }.map(\.keyPath)
    }
}

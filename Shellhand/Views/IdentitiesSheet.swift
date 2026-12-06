import SwiftUI

/// Identities: a login written once — who to log in as, and the key to log in
/// with — pointed at from the hosts and groups that use it.
///
/// **The shape every manager here uses**: the list beside the one selected in
/// an `HSplitView`, `+` and `−` at the bottom left, Done at the right, at
/// `DialogSize.large`. Two of the managers this stands in place of started as
/// a list that opened a second sheet on top of itself, which hid the list
/// behind the thing being edited and gave one dialog two footers.
///
/// Nothing here is a secret. A key is a path handed to ssh, which does its
/// own expanding — the same thing the host editor's Key row holds — and the
/// YAML export carries these as they stand.
struct IdentitiesSheet: View {
    let store: HostStore
    let room: SheetRoom

    /// The working copy: the row selected, or a new one not yet written, so a
    /// half-typed identity never shows up in a host's menu.
    @State private var editing: Identity?
    @State private var pendingSave: Task<Void, Never>?
    @State private var confirmingDelete = false
    /// A password typed into the form and not yet Set.
    ///
    /// **Held here rather than in the form**, because what has to be known
    /// about it is when the row under it goes — and the sheet is what knows
    /// that. Kept in the form's own state it was wiped by
    /// `.task(id: identity.id)`, which fires on the `"" -> id` change a
    /// draft makes the moment its name first saves: picking "A password",
    /// typing one and then typing the name lost the password with nothing
    /// said, and what goes wrong next is a connection refused with
    /// "Permission denied", which reads as a wrong password rather than as
    /// no password at all.
    @State private var password = ""
    @Environment(\.dismiss) private var dismiss

    init(store: HostStore, room: SheetRoom = SheetRoom()) {
        self.store = store
        self.room = room
    }

    private var isDraft: Bool { editing.map { $0.id.isEmpty } ?? false }

    /// **Neither side clips when this is cut short** — the list scrolls and
    /// the form scrolls — so unlike the two editors, which are sized so that
    /// neither tab ever scrolls, a short window only costs this one a couple
    /// of visible rows.
    private var height: CGFloat { SheetHeight.fitted(520, in: room.height) }

    var body: some View {
        VStack(spacing: 0) {
            HSplitView {
                list
                    .frame(minWidth: 200, idealWidth: 250, maxWidth: 320, maxHeight: .infinity)
                detail
                    .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
            }
            // Without this the split sizes itself to its content and sits in
            // a band across the middle of the sheet.
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()
            HStack {
                Button { add() } label: { glyph("plus") }
                    .accessibilityLabel("New identity")
                    .help("New identity")
                Button { less() } label: { glyph("minus") }
                    .accessibilityLabel(lessTitle)
                    .help(lessTitle)
                    .disabled(editing == nil)
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: DialogSize.large, height: height)
        // Deleting one clears it off every host and group that points at it,
        // so nothing is left dangling — but those records lose the user and
        // the key they log in with, and nothing else here would say so.
        .confirmationDialog(
            editing.map { "Delete \($0.name.isEmpty ? "this identity" : $0.name)?" } ?? "",
            isPresented: $confirmingDelete, titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) { remove() }
        } message: {
            if let editing { Text(store.deletionWarning(for: editing)) }
        }
        .onDisappear { flush() }
        // The one dialog here with no keyboard way out: every other sheet
        // binds Cancel to `.cancelAction`, and the palette picker, which has
        // a Done and no Cancel as this does, answers Escape through this.
        // Escape is Done here rather than a cancel, and says so: there is
        // nothing to undo, since every field is written as it is typed.
        .onExitCommand { dismiss() }
    }

    /// Both glyphs held to one box, so `+` and `−` come out one size and
    /// stand at Done's height.
    ///
    /// `minus` is a bar 4pt tall where `plus` is 13, and a bordered button
    /// is as tall as its label, so the two were never a pair: read off the
    /// window itself they measured 37.5×20.5 and 37.5×11.5 — the `−` nine
    /// points shorter than the `+` beside it and floating in the middle of
    /// its height, beside a Done of 24. Three heights in one footer, and an
    /// eleven-point hit area on the button that deletes things. Held to
    /// 16pt both measure 40×24, which is Done's own.
    private func glyph(_ name: String) -> some View {
        Image(systemName: name).frame(width: 16, height: 16)
    }

    private var lessTitle: String { Self.lessTitle(draft: isDraft) }

    /// What `−` would do, which is not the same thing twice: a draft is
    /// discarded and a saved identity is deleted, and the button says which.
    nonisolated static func lessTitle(draft: Bool) -> String {
        draft ? "Discard this identity" : "Delete this identity"
    }

    // MARK: the list

    private var list: some View {
        List(selection: Binding(get: { editing?.id }, set: { choose($0) })) {
            // A draft sits at the top under the empty tag, so picking it back
            // after looking at another row does not make a second one.
            if let editing, editing.id.isEmpty {
                row(editing).tag("")
            }
            ForEach(store.identitiesByName) { identity in
                row(identity).tag(identity.id)
            }
        }
        .listStyle(.inset)
        // ⌫ on the list does what `−` does, and is handed nil with nothing
        // picked, as the SFTP window's Delete is.
        .onDeleteCommand(perform: editing == nil ? nil : { less() })
        .overlay {
            if store.snapshot.identities.isEmpty, editing == nil { empty }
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
        if editing != nil {
            IdentityDetail(
                store: store,
                identity: Binding(
                    get: { editing ?? Identity() },
                    set: { now in
                        editing = now
                        save(now)
                    }),
                password: $password,
                problem: problem)
        } else {
            ContentUnavailableView(
                "Nothing selected", systemImage: "person.badge.key",
                description: Text("Pick an identity, or press + to make one."))
        }
    }

    private var problem: String? {
        guard let editing else { return nil }
        return Validation.problem(with: editing, among: store.snapshot.identities)
    }

    // MARK: moving about and writing

    /// Moves to another row, writing anything still waiting first: switching
    /// away should not be how the last few characters are lost.
    ///
    /// **A click on the row already selected is not a move.** A draft's own
    /// tag is the empty string, so flushing there dropped a password typed
    /// on a draft nobody was leaving — and on a saved row it wrote the
    /// record and then read `editing` back from a snapshot the write had not
    /// reached yet, putting the field back as it was.
    private func choose(_ id: String?) {
        guard id != editing?.id else { return }
        flush()
        guard let id, !id.isEmpty else {
            if id == nil { editing = nil }
            return
        }
        editing = store.snapshot.identities.first { $0.id == id }
    }

    private func add() {
        flush()
        editing = Identity()
    }

    /// What `−` does, and what ⌫ on the list does.
    ///
    /// **A draft is discarded here**, where the button was greyed out for
    /// one: pressing `+` and changing your mind left a row called "New
    /// identity" that could only be got rid of by picking another — and on
    /// an empty list there is no other row, so the only way out of a draft
    /// nobody wanted was Done. Nothing is written for it, so there is
    /// nothing to ask about. A saved identity asks first, below.
    private func less() {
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

    private func remove() {
        guard let identity = editing, !identity.id.isEmpty else { return }
        pendingSave?.cancel()
        // The password goes with it, and one being typed is dropped rather
        // than written: a keychain item filed under an identity nothing
        // names any more is one nobody can ever reach again.
        password = ""
        // Read before the delete lands, so the row going is still in the
        // list to count from.
        editing = Self.next(after: identity.id, in: store.identitiesByName)
        try? Keychain.remove(identity.id)
        Task { await store.delete(identity) }
    }

    /// Which row takes a deleted one's place: the one under it, or the one
    /// above it where it was last. Nothing, where it was the only one.
    ///
    /// The detail pane flipped to "Nothing selected" after every delete,
    /// which over a list that still has rows reads as the selection having
    /// been lost rather than as one row having gone — and left the next
    /// delete needing a click first.
    nonisolated static func next(after id: String, in rows: [Identity]) -> Identity? {
        guard let at = rows.firstIndex(where: { $0.id == id }) else { return nil }
        var left = rows
        left.remove(at: at)
        guard !left.isEmpty else { return nil }
        return left[min(at, left.count - 1)]
    }

    /// Holds the write back a moment, and replaces one still waiting.
    ///
    /// **Never write to the store while a list is drawing.** Every save
    /// rereads the store and resolves every host's inheritance, which is far
    /// too much work to do per character — and it mutates the list this
    /// `List` is drawing from while it draws, which crashes the table view
    /// reading it.
    private func save(_ now: Identity) {
        pendingSave?.cancel()
        guard Validation.problem(with: now, among: store.snapshot.identities) == nil
        else { return }
        pendingSave = Task {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            let saved = await store.save(now)
            // A draft becomes a real row the moment it is first written, and
            // the selection has to follow it or the next keystroke makes a
            // second one.
            if now.id.isEmpty, let saved { editing = saved }
        }
    }

    /// Writes whatever is waiting, now. The sheet closing is the last chance.
    ///
    /// The password goes first, and outside the record's own guard: an
    /// identity whose name has just been cleared is not written, and the
    /// password typed on it still belongs under the id it already has.
    private func flush() {
        flushPassword()
        pendingSave?.cancel()
        guard let now = editing,
              Validation.problem(with: now, among: store.snapshot.identities) == nil
        else { return }
        Task { await store.save(now) }
    }

    /// A password typed into the form but not Set, written under the row it
    /// was typed on — as the record beside it is flushed on the way out,
    /// and for the same reason: typed and not Set was typed and lost.
    ///
    /// What it is **not** is written on the `"" -> id` change a draft makes
    /// when its name first saves. That is the same row gaining an id, not
    /// somebody picking another identity, so nothing is flushed there and
    /// the password stays in the field with Set now live.
    private func flushPassword() {
        defer { password = "" }
        guard !password.isEmpty, let id = Self.filedUnder(editing) else { return }
        // There is nowhere left to report a keychain that refuses it: the
        // row is being left, and the form that would show the complaint is
        // going with it. The record's own flush drops its result the same
        // way.
        try? Keychain.save(password, for: id)
    }

    /// Which id a password typed into the form is filed under, and whether
    /// there is one at all: a draft has no id yet — the keychain files one
    /// under the id a record only gets when it is written — and a record
    /// that logs in with a key keeps no password, so one typed before the
    /// kind was changed is not filed against it.
    nonisolated static func filedUnder(_ identity: Identity?) -> String? {
        guard let identity, !identity.id.isEmpty, identity.kind == .password else { return nil }
        return identity.id
    }

    /// The name field's example, never an identity already here and never a
    /// group's name: "Production" over a list holding a Production group
    /// reads as the group rather than as an example.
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
    /// it goes — see `IdentitiesSheet.password`.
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
                            IdentitiesSheet.nameExample(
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
                        Picker("", selection: $identity.kind) {
                            ForEach(Identity.Kind.allCases, id: \.self) { kind in
                                Text(kind.title).tag(kind)
                            }
                        }
                        .labelsHidden()
                    }
                    if identity.kind == .key {
                        LabeledContent("Key") {
                            TextField("", text: $identity.keyPath, prompt: Text(
                                HostEditorSheet.keyExample(avoiding: keysInList))
                            )
                            .textFieldStyle(.roundedBorder)
                            .labelsHidden()
                            .multilineTextAlignment(.leading)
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
        // (`IdentitiesSheet.flushPassword`); by the time this runs for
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

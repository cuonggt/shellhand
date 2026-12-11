import SwiftUI

/// Making an identity, or changing one: the same fields either way, behind
/// Cancel and one button that writes.
///
/// **`DialogSize.medium`, a record's width.** It holds one record's fields
/// and the list of what points at it — which the detail pane used to carry
/// and a column can only count.
///
/// **The password has no Set button here.** It had one because the pane
/// wrote the record as you typed while the keychain could not be written
/// until the record had an id, so the two had to be answered separately.
/// A dialog writes both when it is answered, in that order, so Add *is* the
/// Set and there is nothing left to press.
struct IdentityDialog: View {
    @Bindable var identities: IdentitiesModel

    @State private var stored = false

    private var store: HostStore { identities.store }

    /// A new identity nobody has typed into, which is told what it needs but
    /// not **warned** — `SnippetDialog.isUntouched`'s rule, which this
    /// window did not keep. Found by the walk after 0.8.0, photographed
    /// beside New host: both say a record needs a name before anything has
    /// been typed, and that one said it in grey with an info mark where this
    /// said it in orange with a triangle. A warning before anyone has had
    /// the chance to give a name is nagging, whichever window draws it.
    ///
    /// **The host editor no longer draws either** (2026-12-10): it says
    /// nothing at all about a field that is merely empty, since the row is
    /// on screen beside a greyed Add. A dialog of one field has no such
    /// row to look at, so this keeps the quiet line.
    private var isUntouched: Bool {
        guard identities.isNew else { return false }
        let draft = identities.shown
        return draft.name.isEmpty && draft.user.isEmpty && draft.keyPath.isEmpty
    }

    /// The copy being filled in. Nothing it holds reaches the store until
    /// the button at the foot is pressed.
    private var identity: Binding<Identity> {
        Binding(
            get: { identities.shown },
            // **Dropped once there is nothing being edited.** A text field
            // commits its value as it loses focus, which happens *after*
            // Cancel or Save has set `editing` to nil — and that write put a
            // blank identity back, which the sheet's own `isPresented` reads as
            // "still editing", so the dialog came straight back empty over
            // the list instead of going away.
            set: { if identities.editing != nil { identities.editing = $0 } })
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(identities.isNew ? "New identity" : "Edit identity")
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 20)

            Form {
                Section {
                    LabeledContent("Name") {
                        TextField("", text: identity.name, prompt: Text(
                            IdentitiesView.nameExample(
                                avoiding: store.snapshot.identities
                                    .filter { $0.id != identity.wrappedValue.id }.map(\.name)
                                    + store.snapshot.groups.map(\.name)))
                        )
                        .editorField()
                    }
                    LabeledContent("Username") {
                        TextField("", text: identity.user, prompt: Text(
                            HostEditorView.userExample(
                                avoiding: store.snapshot.identities.map(\.user)))
                        )
                        .editorField()
                    }
                    LabeledContent("Credential") {
                        Picker("", selection: identity.kind) {
                            ForEach(Identity.Kind.allCases, id: \.self) { kind in
                                Text(kind.title).tag(kind)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        // A segmented control will not stretch, so `maxWidth`
                        // alone centres it in the room it does not use — so
                        // it is fixed first and hung at the trailing edge,
                        // which is what the host editor's own Credential row
                        // does and where every control in these rows now
                        // ends.
                        .fixedSize()
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    // **Key or Password, in the row under Credential**, at
                    // the owner's word (2026-12-11), where the password was
                    // a section of its own headed "The password" below this
                    // one. It is the shape both record editors already have:
                    // the credential chosen, then the one row that credential
                    // needs. A section apart put two answers to one question
                    // in two places, and left this section ending on Key for
                    // one kind and on Credential for the other.
                    if identity.wrappedValue.kind == .key {
                        LabeledContent("Key") {
                            KeyPicker(
                                path: identity.keyPath, found: SSHKeys.found(),
                                prompt: HostEditorView.keyExample(
                                    avoiding: store.snapshot.identities.map(\.keyPath)),
                                aligned: .trailing)
                        }
                    } else {
                        LabeledContent("Password") {
                            // **`PasswordField`, as both editors draw it**, so
                            // the bin that forgets one and the eye over one
                            // typed are where they are everywhere else. It
                            // carries the keychain sentence as the field's own
                            // tooltip, which is what the caption under the old
                            // section said.
                            PasswordField(
                                typed: $identities.password,
                                forgetting: $identities.forgetting,
                                keeps: stored,
                                // An identity is the top of the walk: nothing
                                // above it can hand a password down.
                                inherited: false)
                        }
                    }
                }
                // **The field rows only, never `usedBy`.** This style gives
                // the label a fixed measured column, which is right for a
                // row whose label is a word and wrong for one whose label is
                // a host's name or a group's path — those would be clipped
                // into about 120 points.
                .labeledContentStyle(EditorRowStyle())


                if identity.wrappedValue.saysNothing {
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

            Divider()
            HStack(spacing: 10) {
                if let problem = identities.problem {
                    Label(
                        problem,
                        systemImage: isUntouched ? "info.circle" : "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(isUntouched ? Color.secondary : Color.orange)
                        .lineLimit(2)
                }
                Spacer(minLength: 8)
                Button("Cancel", role: .cancel) { identities.cancel() }
                    .keyboardShortcut(.cancelAction)
                Button(identities.isNew ? "Add" : "Save") {
                    Task { await identities.commit() }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(identities.problem != nil)
            }
            .padding(16)
        }
        .frame(width: DialogSize.medium)
        .task(id: identity.wrappedValue.id) {
            let id = identity.wrappedValue.id
            stored = !id.isEmpty && Keychain.has(id)
        }
    }

    /// What this identity reaches, named rather than counted — the column
    /// outside gives the number, and this is where a name can be acted on.
    ///
    /// The hosts are the ones it actually fills in for, read off what the
    /// resolver says reaches them, so a host under a group that points at
    /// this identity is counted rather than only the hosts pointing straight
    /// at it. The groups are named beside them, since a group is where that
    /// pointer would be changed.
    @ViewBuilder
    private var usedBy: some View {
        if !identity.wrappedValue.id.isEmpty {
            let reach = store.using(identity.wrappedValue)
            Section("Used by") {
                if reach.hosts.isEmpty, reach.groups.isEmpty {
                    Text("Nothing points at it yet.").foregroundStyle(.secondary)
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

    /// Where a host is filed, as the sidebar and the inspector name it.
    private func place(of host: Host) -> String {
        guard let group = store.group(host.groupId) else { return "Ungrouped" }
        return store.path(of: group)
    }
}

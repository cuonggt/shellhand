import SwiftUI

/// Snippets: a script written once, run in the session in front of you or
/// typed by a host's tab as soon as it connects.
///
/// **A window, not a sheet**, as Identities is and for the same reasons: a
/// script is a thing you look at beside the machine you are running it on,
/// and a sheet pins the host window while it is up. What it is in the middle
/// of lives in `SnippetsModel`, because a window closes through its
/// controller and a controller cannot reach a view's state.
///
/// Nothing here is a secret, and the export carries these as they stand — the
/// header it writes says so. A script is a good place to put a password and a
/// bad place to keep one; what goes in one is the person's to decide.
struct SnippetsView: View {
    @Bindable var snippets: SnippetsModel

    private var store: HostStore { snippets.store }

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
                Button { snippets.add() } label: { glyph("plus") }
                    .accessibilityLabel("New snippet")
                    .help("New snippet")
                Button { snippets.less() } label: { glyph("minus") }
                    .accessibilityLabel(lessTitle)
                    .help(lessTitle)
                    .disabled(snippets.editing == nil)
                Spacer()
                // Where Proxyman prints its list's keys, and for the reason
                // it does: a key no menu carries is a key nobody finds. Only
                // the one — ⌘W and Escape are macOS's own and announce
                // themselves, and `+` has no key at all.
                if snippets.editing != nil {
                    Text(SnippetsModel.lessKey(draft: snippets.isDraft))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(12)
        }
        .frame(minWidth: 620, minHeight: 360)
        // Deleting one clears it off every host and group that runs it, so
        // nothing is left dangling — but those stop running it on connecting,
        // and nothing else here would say so.
        .confirmationDialog(
            snippets.editing.map { "Delete \($0.name.isEmpty ? "this snippet" : $0.name)?" }
                ?? "",
            isPresented: $snippets.confirmingDelete, titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) { snippets.remove() }
        } message: {
            if let editing = snippets.editing { Text(store.deletionWarning(for: editing)) }
        }
    }

    /// Both glyphs held to one box, so `+` and `−` come out one size — the
    /// measurement the Identities footer was fixed by: `minus` is a bar 4pt
    /// tall where `plus` is 13, and a bordered button is as tall as its
    /// label, so untouched they draw 37.5×20.5 and 37.5×11.5.
    private func glyph(_ name: String) -> some View {
        Image(systemName: name).frame(width: 16, height: 16)
    }

    private var lessTitle: String { SnippetsModel.lessTitle(draft: snippets.isDraft) }

    // MARK: the list

    private var list: some View {
        List(selection: Binding(
            get: { snippets.editing?.id }, set: { snippets.choose($0) })
        ) {
            // A draft sits at the top under the empty tag, so picking it back
            // after looking at another row does not make a second one.
            if let editing = snippets.editing, editing.id.isEmpty {
                row(editing).tag("")
            }
            ForEach(store.snippetsByName) { snippet in
                row(snippet).tag(snippet.id)
            }
        }
        .listStyle(.inset)
        // ⌫ on the list does what `−` does, and is handed nil with nothing
        // picked, as the SFTP window's Delete is.
        .onDeleteCommand(perform: snippets.editing == nil ? nil : { snippets.less() })
        .overlay {
            if store.snapshot.snippets.isEmpty, snippets.editing == nil { empty }
        }
    }

    /// What an empty list says, and the two things worth knowing before making
    /// a first snippet: where it runs, and that a host can run one by itself.
    private var empty: some View {
        ContentUnavailableView(
            "No snippets", systemImage: "text.alignleft",
            description: Text(
                "A snippet is a script kept by name — attach to tmux, tail a log, "
                    + "activate an environment. Run one in the session in front of you "
                    + "from the Terminal menu, or give a host one to run every time it "
                    + "connects."))
    }

    private func row(_ snippet: Snippet) -> some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text(snippet.name.isEmpty ? Snippets.untitledBase : snippet.name)
                    .foregroundStyle(snippet.name.isEmpty ? .secondary : .primary)
                Text(snippet.saysNothing ? "No script yet" : snippet.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    // A script is the one field here that can be long and is
                    // shown small: the first line, cut at the row's width,
                    // tells one snippet from another where the name does not.
                    .truncationMode(.tail)
            }
            Spacer(minLength: 4)
            // What a host would lose, where its row can say so without being
            // opened — the count the Identities list shows beside a name.
            if !snippet.id.isEmpty {
                let count = store.using(snippet).hosts.count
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
        if snippets.editing != nil {
            SnippetDetail(
                store: store,
                snippet: Binding(
                    get: { snippets.editing ?? Snippet() },
                    set: { now in
                        snippets.editing = now
                        snippets.save(now)
                    }),
                problem: snippets.problem)
        } else {
            ContentUnavailableView(
                "Nothing selected", systemImage: "text.alignleft",
                description: Text("Pick a snippet, or press + to make one."))
        }
    }

    /// The name field's example, never a snippet already here and never a
    /// host's or a group's name, for the reason the other editors' examples
    /// are chosen that way: a name out of the list reads as a value already
    /// set rather than as an example.
    nonisolated static func nameExample(avoiding taken: [String]) -> String {
        let taken = Set(taken.map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
        return ["attach to tmux", "tail the log", "disk and memory"]
            .first { !taken.contains($0) } ?? "a script"
    }
}


/// One snippet: what it is called, the script, and who runs it on connecting.
///
/// **The script takes the slack and what runs it is a sentence.** A dialog
/// holding a long list and an editor gives each its own band, or the editor
/// scrolls off the top behind two hundred rows — so the hosts that run this
/// are counted in a line (`Snippets.runBy`) rather than listed the way the
/// Identities window lists what points at an identity.
struct SnippetDetail: View {
    let store: HostStore
    @Binding var snippet: Snippet
    let problem: String?

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    LabeledContent("Name") {
                        TextField("", text: $snippet.name, prompt: Text(
                            SnippetsView.nameExample(
                                avoiding: store.snapshot.snippets.map(\.name)
                                    + store.snapshot.hosts.map(\.name)
                                    + store.snapshot.groups.map(\.name)))
                        )
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        .multilineTextAlignment(.leading)
                    }
                }
            }
            .formStyle(.grouped)
            // The form holds one row, so it is given exactly that: left to
            // itself a grouped Form takes every point it is offered, and the
            // script — the point of the record — got what was left.
            .frame(height: 76)

            Divider()
            script
            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Text(runBy).font(.caption).foregroundStyle(.secondary)
                if let problem {
                    Label(problem, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    /// The script, in a band of its own that takes whatever the window has.
    ///
    /// `ScriptEditor` rather than a `TextEditor`, for the reason it records:
    /// macOS turns `"` into a curly quote and `--` into an en dash as you
    /// type, and SwiftUI has no modifier for either on this platform.
    private var script: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScriptEditor(text: $snippet.script)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .topLeading) {
                    // The editor has no prompt of its own, so the example is
                    // drawn behind it — inset to the text's own origin, or it
                    // reads as a line of the script.
                    if snippet.script.isEmpty {
                        Text("docker compose logs -f --tail=100")
                            .font(.system(.body, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 9)
                            .allowsHitTesting(false)
                    }
                }
            // **Said once, where it is true.** Pasting a script of several
            // lines runs all but the last however it is sent, because a shell
            // runs a line when it sees the newline that ends it. Worth saying
            // out loud rather than surprising somebody with — and not said at
            // all for a one-line script, where it would be noise.
            if Snippets.pasteRunsSomeOfIt(snippet.script) {
                Text("More than one line: pasting this runs all but the last line.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
        }
    }

    /// Who runs it on connecting, by what the resolver says reaches each host
    /// — so a host under a group that runs it is counted, not only the hosts
    /// naming it themselves.
    private var runBy: String {
        guard !snippet.id.isEmpty else {
            return "Not saved yet. Give it a name and a script."
        }
        let reach = store.using(snippet)
        return Snippets.runBy(
            hosts: reach.hosts.count,
            groups: reach.groups.map { store.path(of: $0) }
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending })
    }
}

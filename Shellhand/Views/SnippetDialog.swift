import SwiftUI

/// Making a snippet, or changing one: the same fields either way, behind
/// Cancel and one button that writes.
///
/// **`DialogSize.medium`, a record's width**, as the identity dialog is — not
/// the 820 the window used to be, which was that width because it held a list
/// *beside* a detail. The script box is what wanted the room then; here it
/// has the dialog's whole middle band.
///
/// **The script box is in a sheet, and that is worth knowing**: a sheet is
/// its own window, so the footer's ⌘⌫ out in the Snippets window cannot
/// reach it. While the editor was a pane in that window, a window-wide ⌘⌫
/// and an `NSTextView` were in the same window and the question of which got
/// the key had to be driven.
struct SnippetDialog: View {
    @Bindable var snippets: SnippetsModel

    private var store: HostStore { snippets.store }

    /// A new snippet nobody has typed into, told what it needs and not
    /// warned, as both record editors say it and as the identity dialog
    /// beside this one now does. The walk after 0.8.0 found the same orange
    /// triangle here, before a key had been pressed.
    private var isUntouched: Bool {
        guard snippets.isNew else { return false }
        let draft = snippets.shown
        return draft.name.isEmpty && draft.script.isEmpty
    }

    /// The copy being filled in. Nothing it holds reaches the store until
    /// the button at the foot is pressed.
    private var snippet: Binding<Snippet> {
        Binding(
            get: { snippets.shown },
            // **Dropped once there is nothing being edited.** A text field
            // commits its value as it loses focus, which happens *after*
            // Cancel or Save has set `editing` to nil — and that write put a
            // blank snippet back, which the sheet's own `isPresented` reads as
            // "still editing", so the dialog came straight back empty over
            // the list instead of going away.
            set: { if snippets.editing != nil { snippets.editing = $0 } })
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(snippets.isNew ? "New snippet" : "Edit snippet")
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 20)

            Form {
                Section {
                    LabeledContent("Name") {
                        TextField("", text: snippet.name, prompt: Text(
                            SnippetsView.nameExample(
                                avoiding: store.snapshot.snippets.map(\.name)
                                    + store.snapshot.hosts.map(\.name)
                                    + store.snapshot.groups.map(\.name)))
                        )
                        .editorField()
                    }
                }
            }
            .formStyle(.grouped)
            // Form-wide here, where the identity dialog styles its field
            // sections one by one: this form is the one row and has no
            // list of names under it to clip.
            .labeledContentStyle(EditorRowStyle())
            // One row, so it is given exactly that: left to itself a grouped
            // Form takes every point it is offered and the script — the point
            // of the record — got what was left.
            .frame(height: 76)

            Divider()
            script
            Divider()

            Text(runBy)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

            Divider()
            HStack(spacing: 10) {
                if let problem = snippets.problem {
                    Label(
                        problem,
                        systemImage: isUntouched ? "info.circle" : "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(isUntouched ? Color.secondary : Color.orange)
                        .lineLimit(2)
                }
                Spacer(minLength: 8)
                Button("Cancel", role: .cancel) { snippets.cancel() }
                    .keyboardShortcut(.cancelAction)
                Button(snippets.isNew ? "Add" : "Save") {
                    Task { await snippets.commit() }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(snippets.problem != nil)
            }
            .padding(16)
        }
        .frame(width: DialogSize.medium, height: 460)
    }

    /// The script, in a band of its own.
    ///
    /// `ScriptEditor` rather than a `TextEditor`, for the reason it records:
    /// macOS turns `"` into a curly quote and `--` into an en dash as you
    /// type, and SwiftUI has no modifier for either on this platform — which
    /// fails on the far side with a message about an unexpected token, several
    /// hops from the window that wrote it.
    ///
    /// **The default button is `.defaultAction`, so ⏎ writes the record** —
    /// and the box takes its own Return, being a text view, so a newline
    /// typed into the script stays a newline rather than pressing Add.
    private var script: some View {
        ScriptEditor(text: snippet.script)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topLeading) {
                // The editor has no prompt of its own, so the example is
                // drawn behind it — inset to the text's own origin, or it
                // reads as a line of the script.
                if snippet.wrappedValue.script.isEmpty {
                    Text("docker compose logs -f --tail=100")
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 21)
                        .padding(.vertical, 12)
                        .allowsHitTesting(false)
                }
            }
    }

    /// What runs it, as a sentence — the column outside gives the number, and
    /// this says which hosts and groups, since a group is where that pointer
    /// would be changed.
    ///
    /// **A sentence rather than Identities' named list**, which is the one
    /// thing this dialog does differently: a snippet's own band is the script,
    /// and listing every host the way that dialog does would push the box
    /// somebody came here to type in off the top.
    private var runBy: String {
        guard !snippet.wrappedValue.id.isEmpty else {
            return "Not saved yet. Give it a name and a script."
        }
        let reach = store.using(snippet.wrappedValue)
        return Snippets.runBy(
            hosts: reach.hosts.count,
            groups: reach.groups.map(\.name))
    }
}

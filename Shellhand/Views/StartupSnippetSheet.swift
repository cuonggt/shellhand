import SwiftUI

/// Picking a startup snippet from a dialog, at the owner's word (2026-12-11),
/// where the row was a `Menu`.
///
/// **It is the jump host dialog's shape, for the jump host dialog's reason**:
/// a menu names a snippet and nothing else, where a row here can say what the
/// script starts with — and the first line of a script is what tells one
/// snippet from another when the name does not, which is why the Snippets
/// table gives the script a column of its own.
///
/// It also ends the one control in either editor that drew a `Menu`'s single
/// chevron beside everything else's double one. That was never worth
/// converting to a `Picker` — a record can hold the opt-out while the opt-out
/// is not on offer, and a `Picker` with no matching tag draws blank — and a
/// dialog has the same freedom a menu did: it draws its own label whatever
/// the value is.
///
/// **No search**, where the jump host's dialog has one: a snippet list is a
/// handful by nature, having neither folders nor variables, where the host
/// list is the app's main list. Add one when a list here outgrows the band.
///
/// It takes a binding and writes it on Choose alone, so Escape leaves the row
/// as it was.
struct StartupSnippetSheet: View {
    /// What the record stores: empty to inherit, a snippet's id, or
    /// `Snippets.nothing`.
    @Binding var choice: String

    let snippets: [Snippet]

    /// What the record is called, for the title.
    let subject: String
    /// One line saying what picking here does, in the caller's words.
    let about: String

    /// What the groups above give, which the first row has to say.
    let inherited: String
    let inheritedFrom: String
    let inheritedOptsOut: Bool

    @Environment(\.dismiss) private var dismiss

    @State private var picked: String
    @FocusState private var focused: Bool

    init(
        choice: Binding<String>,
        snippets: [Snippet],
        subject: String = "",
        about: String = "",
        inherited: String = "",
        inheritedFrom: String = "",
        inheritedOptsOut: Bool = false
    ) {
        _choice = choice
        self.snippets = snippets
        self.subject = subject
        self.about = about
        self.inherited = inherited
        self.inheritedFrom = inheritedFrom
        self.inheritedOptsOut = inheritedOptsOut
        _picked = State(initialValue: choice.wrappedValue)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            list
            Divider()
            footer
        }
        .frame(width: DialogSize.medium, height: Self.opening)
        .onAppear { focused = true }
    }

    private static let opening: CGFloat = 460

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(StartupList.title(for: subject))
                .font(.headline)
            if !about.isEmpty {
                Text(about)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 12)
    }

    private var list: some View {
        List(selection: $picked) {
            // What inheriting gives, first, where the menu put it and for
            // the same reason: this is where the row sits before anybody
            // touches it.
            Section {
                VStack(alignment: .leading, spacing: 1) {
                    Text(Snippets.inheritedTitle(
                        inherited, from: inheritedFrom, optsOut: inheritedOptsOut))
                    Text(StartupList.inheritCaption(inherited: inherited, optsOut: inheritedOptsOut))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .tag("")
            }
            if !snippets.isEmpty {
                Section {
                    ForEach(snippets) { snippet in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(snippet.name)
                            Text(StartupList.opening(of: snippet.script))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .tag(snippet.id)
                    }
                } header: {
                    HStack(spacing: 6) {
                        Text("Your snippets")
                        Spacer(minLength: 8)
                        Text("\(snippets.count)")
                            .monospacedDigit()
                    }
                }
            } else {
                Section {
                    Text(StartupList.nothingToShow)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            // Last and apart, where the menu kept it: this is the one that
            // overrides a group rather than following it, and it is offered
            // only where there is something to override.
            if Snippets.offersTheOptOut(inherited: inherited) {
                Section {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(Snippets.nothingTitle)
                        Text("Run nothing, whatever the groups above say")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .tag(Snippets.nothing)
                }
            }
        }
        .frame(maxHeight: .infinity)
        .focused($focused)
        .contextMenu(forSelectionType: String.self) { _ in
        } primaryAction: { chosen in
            guard let first = chosen.first else { return }
            picked = first
            choose()
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Spacer(minLength: 8)
            Button("Cancel", role: .cancel) { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button("Choose") { choose() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
        }
        .padding(16)
    }

    private func choose() {
        choice = picked
        dismiss()
    }
}

/// What the startup snippet dialog says, apart from the view that says it.
nonisolated enum StartupList {
    static func title(for subject: String) -> String {
        let who = subject.trimmingCharacters(in: .whitespaces)
        return who.isEmpty ? "Startup snippet" : "Startup snippet for \(who)"
    }

    /// What the first row says under its title — which is what **empty**
    /// means in the record, the distinction the jump host dialog was wrong
    /// about and this one is built already knowing.
    static func inheritCaption(inherited: String, optsOut: Bool) -> String {
        if optsOut { return "The group above says its hosts run nothing" }
        return inherited.trimmingCharacters(in: .whitespaces).isEmpty
            ? "No group above names one"
            : "Taken from the groups above"
    }

    /// The first line a script does anything on, which is what tells one
    /// snippet from another where the name does not. Blank lines and
    /// comments are skipped: a script that opens with `#!/bin/sh` and three
    /// comments would otherwise read as four identical snippets.
    static func opening(of script: String) -> String {
        for line in script.split(separator: "\n", omittingEmptySubsequences: false) {
            let bare = line.trimmingCharacters(in: .whitespaces)
            if bare.isEmpty || bare.hasPrefix("#") { continue }
            return bare
        }
        return "Nothing but comments"
    }

    /// What the row shows as its value — the host editor's menu and the
    /// group editor's button both, so the two cannot come to say different
    /// things about one record.
    ///
    /// While it inherits, the whole phrase with its source, as the palette's
    /// row shows it, so the row says what will happen without being opened.
    /// An id nothing answers to reads as inheriting, which is what the
    /// resolver does with it.
    static func shown(
        choice: String, snippets: [Snippet],
        inherited: String, inheritedFrom: String, inheritedOptsOut: Bool
    ) -> String {
        let inheritTitle = Snippets.inheritedTitle(
            inherited, from: inheritedFrom, optsOut: inheritedOptsOut)
        if choice.isEmpty { return inheritTitle }
        if Snippets.optsOut(choice) { return Snippets.nothingTitle }
        return Snippets.pointed(at: choice, in: snippets)?.name ?? inheritTitle
    }

    static let nothingToShow =
        "No snippets yet — File ▸ Snippets… is where they are made."
}

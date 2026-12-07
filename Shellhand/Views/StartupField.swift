import SwiftUI

/// The Startup snippet row, in both editors: what this host or group types as
/// soon as it connects.
///
/// **A menu of three kinds of answer**, where agent forwarding beside it is a
/// switch: a setting with two named answers gets a switch, and this one has
/// as many answers as there are snippets. The three kinds are what inheriting
/// gives, each snippet by name, and Nothing — which is a real answer and not
/// the absence of one. A host under a group that attaches to tmux has to be
/// able to say it runs nothing, and leaving the row empty cannot say that,
/// because empty already means "ask the group above".
///
/// Where the value came from stands beside it in the words every inherited
/// value in this app uses, at the size the palette's "System from Settings"
/// is drawn at in its own row — a smaller grey beside a larger grey reads as
/// a different kind of thing, which is the measurement `AgentSwitch` records.
struct StartupField: View {
    /// What the record stores: empty to inherit, a snippet's id, or
    /// `Snippets.nothing`.
    @Binding var choice: String
    /// The snippets to choose from, by name.
    let snippets: [Snippet]
    /// What the groups above give — the snippet's name, empty where they
    /// name none — which group gave it, and whether what they give is the
    /// opt-out rather than nothing at all.
    let inherited: String
    let inheritedFrom: String
    let inheritedOptsOut: Bool

    var body: some View {
        HStack(spacing: 8) {
            Menu {
                // What inheriting gives, first, as the palette's picker puts
                // it first: this is where the row sits before anybody
                // touches it.
                Button(inheritTitle) { choice = "" }
                if !snippets.isEmpty {
                    Divider()
                    ForEach(snippets) { snippet in
                        Button(snippet.name) { choice = snippet.id }
                    }
                }
                // Last, and apart: this is the one that overrides a group
                // rather than following it — and it is offered only where
                // there is something to override, or it reads as a second
                // "Nothing" beside the one inheriting already gives.
                if Snippets.offersTheOptOut(inherited: inherited) {
                    Divider()
                    Button(Snippets.nothingTitle) { choice = Snippets.nothing }
                }
            } label: {
                Text(label)
            }
            // **Trailing, with Colours and the agent's switch.** The rule
            // the Advanced tab keeps is that what takes text is a field and
            // what chooses from a list is a pop-up at the trailing edge —
            // Group's picker is one, Colours' swatch is one — and this was
            // the only one leading-aligned, so it lined up with neither.
            .frame(maxWidth: .infinity, alignment: .trailing)
            .help(help)
        }
    }

    /// What the menu shows as its value.
    ///
    /// While it inherits, what inheriting gives — the whole phrase, source
    /// and all, as the palette's row shows it, so the row says what will
    /// happen without being opened.
    private var label: String {
        if choice.isEmpty { return inheritTitle }
        if Snippets.optsOut(choice) { return Snippets.nothingTitle }
        // An id nothing answers to reads as inheriting, which is what the
        // resolver does with it: the store clears every pointer when a
        // snippet is deleted, so this is a list edited from outside.
        return Snippets.pointed(at: choice, in: snippets)?.name ?? inheritTitle
    }

    private var inheritTitle: String {
        Snippets.inheritedTitle(
            inherited, from: inheritedFrom, optsOut: inheritedOptsOut)
    }

    private var help: String {
        choice.isEmpty || Snippets.pointed(at: choice, in: snippets) == nil
            ? "Typed as soon as the connection is through. Taken from the groups above."
            : "Typed as soon as the connection is through."
    }
}

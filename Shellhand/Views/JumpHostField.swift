import SwiftUI

/// A jump host, typed or picked from your hosts — in both editors. The group
/// editor's was a field alone, though a group needs the menu as much as a
/// host does: EU and US send all six of their hosts through bastion.
///
/// The field and its menu (`JumpHostMenu`) are apart, so that the rows beside
/// the jump host's keep the menu's room where it stands (`FieldMenu.room`),
/// and every field in them ends at one edge. Drawn as one, the jump host's
/// field ended a menu short of the key's above it, and the menu's arrow 7pt
/// short of the key's border, a borderless menu padding its glyph.
struct JumpHostField: View {
    @Binding var text: String
    /// The inherited value or an example, never `—`.
    let prompt: String

    var body: some View {
        TextField("", text: $text, prompt: Text(prompt))
            .textFieldStyle(.roundedBorder)
            .labelsHidden()
            .multilineTextAlignment(.leading)
    }
}

/// What a jump field holds: one of your hosts, nothing, or a machine only
/// ssh knows about.
///
/// **The third case is why this is not a plain pop-up.** The resolver hands
/// a name it does not recognise straight to ssh — `chain(from:)` stops its
/// walk and leaves it alone — so `user@bastion.example.com`, or a name out
/// of your own ssh config, is a working jump host that Shellhand has never
/// heard of. A pop-up of your hosts alone would quietly take that away.
nonisolated enum JumpChoice: Hashable {
    case none
    case host(String)
    case other

    /// Which of the three a typed value is, matched without regard to case
    /// or stray spaces, as names are matched everywhere else here.
    static func of(_ typed: String, among names: [String]) -> JumpChoice {
        let wanted = typed.trimmingCharacters(in: .whitespaces)
        guard !wanted.isEmpty else { return .none }
        if let found = names.first(where: {
            $0.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(wanted)
                == .orderedSame
        }) {
            return .host(found)
        }
        return .other
    }

    /// What the pop-up shows as its value.
    var title: String {
        switch self {
        case .none: "None"
        case let .host(name): name
        case .other: "Other…"
        }
    }

    /// Whether the field under the pop-up is drawn: for a machine that is
    /// not one of yours, or because Other… was just chosen and there is
    /// nothing typed yet.
    static func showsField(_ typed: String, among names: [String], asked: Bool) -> Bool {
        asked || of(typed, among: names) == .other
    }
}

/// A jump host picked from your hosts, or typed where it is not one of them.
///
/// The pop-up at the trailing edge with Group's and Colours', and the field
/// under it when Other… is chosen — exactly the shape the Group row has for
/// New group…, where a name typed for a group being made sits under its
/// menu rather than taking a row of its own.
struct JumpHostPicker: View {
    @Binding var text: String
    /// The hosts it could name, the one being edited left out.
    let hosts: [Host]
    /// The inherited value or an example, never `—`.
    let prompt: String

    /// Whether Other… was chosen. Held, because choosing it before anything
    /// is typed leaves nothing for `JumpChoice` to read.
    @State private var asked = false

    private var names: [String] { hosts.map(\.name) }

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            Picker("", selection: choice) {
                Text(JumpChoice.none.title).tag(JumpChoice.none)
                if !hosts.isEmpty {
                    Divider()
                    ForEach(hosts) { other in
                        Text(other.name).tag(JumpChoice.host(other.name))
                    }
                }
                Divider()
                Text(JumpChoice.other.title).tag(JumpChoice.other)
            }
            .labelsHidden()
            .fixedSize()
            if JumpChoice.showsField(text, among: names, asked: asked) {
                TextField("", text: $text, prompt: Text(prompt))
                    .textFieldStyle(.roundedBorder)
                    .labelsHidden()
                    .multilineTextAlignment(.leading)
                    .accessibilityLabel("A jump host that is not one of yours")
            }
        }
    }

    private var choice: Binding<JumpChoice> {
        Binding(
            get: {
                let now = JumpChoice.of(text, among: names)
                return now == .none && asked ? .other : now
            },
            set: { now in
                switch now {
                case .none:
                    asked = false
                    text = ""
                case let .host(name):
                    asked = false
                    text = name
                case .other:
                    // What was typed is kept: picking Other… after a host
                    // then changing your mind should not have cleared it.
                    asked = true
                    if JumpChoice.of(text, among: names) != .other { text = "" }
                }
            })
    }
}

/// The hosts a jump host can be picked from, beside its field.
struct JumpHostMenu: View {
    @Binding var text: String
    /// The hosts it could name, the one being edited left out.
    let hosts: [Host]

    var body: some View {
        Menu {
            Button("None") { text = "" }
            Divider()
            ForEach(hosts) { other in
                Button(other.name) { text = other.name }
            }
        } label: {
            Image(systemName: "list.bullet")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel("One of your hosts")
        .help("One of your hosts")
    }
}

/// The room the editors' field menus stand in at the ends of their rows —
/// the jump host's, the tags' and the user's identities — as wide as the
/// widest, unseen, so that every field before one, or before its room, ends
/// at one edge. Each at its own width, the Tags box ended 2pt short of the
/// jump host's field.
enum FieldMenu {
    static var room: some View {
        ZStack {
            JumpHostMenu(text: .constant(""), hosts: [])
            ForEach(["tag", UserField.symbol], id: \.self) { glyph in
                Menu {} label: { Image(systemName: glyph) }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
            }
        }
        .hidden()
    }
}

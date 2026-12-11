import SwiftUI

// `JumpHostField` and `JumpHostPicker` were here until 2026-12-11, when both
// editors' jump rows became buttons onto `JumpHostSheet`. **`JumpChoice` is
// kept whole**: `of` is what the dialog reads a stored value with, while
// `title` and `showsField` are now named only by `JumpChoiceTests` — the
// narrow sweep's "declared here, mentioned only in Tests/" — and are left
// for a sweep of their own rather than torn out in a pass about something
// else, since they are the written form of the three-case rule the dialog
// still keeps.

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

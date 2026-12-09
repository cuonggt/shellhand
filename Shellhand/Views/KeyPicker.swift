import SwiftUI

/// Which of the three a key path is: nothing, one of the keys on this Mac, or
/// a path of its own.
///
/// `JumpChoice`'s shape, and for the same reason — the rule these editors
/// keep is that what chooses from a list is a pop-up and what takes text is a
/// field, so a value that is not in the list needs a third case to live in.
///
/// **Matched with both sides settled** (`HostEditorSheet.settledKey`): a path
/// is spelled however it was typed, so `~/.ssh/id_ed25519`,
/// `/Users/me/.ssh/id_ed25519` and `~/.ssh/id_ed25519.pub` are one key and
/// comparing the strings would make them three.
nonisolated enum KeyChoice: Hashable {
    case none
    case key(String)
    case other

    static func of(_ typed: String, among keys: [String]) -> KeyChoice {
        let wanted = HostEditorSheet.settledKey(typed)
        guard !wanted.isEmpty else { return .none }
        if let found = keys.first(where: { HostEditorSheet.settledKey($0) == wanted }) {
            return .key(found)
        }
        return .other
    }

    /// What the pop-up shows as its value.
    var title: String {
        switch self {
        case .none: "None"
        case let .key(path): path
        case .other: "Other…"
        }
    }

    /// Whether the field under the pop-up is drawn: for a key that is not one
    /// of these, or because Other… was just chosen and there is nothing typed
    /// yet for `of` to read.
    static func showsField(_ typed: String, among keys: [String], asked: Bool) -> Bool {
        asked || of(typed, among: keys) == .other
    }
}

/// A key picked from the ones on this Mac, or typed where it is kept
/// somewhere else.
///
/// The field under the pop-up rather than a file panel, which is what
/// `JumpHostPicker` does and what the Group row does for New group…: a path
/// is text, a key may live on a volume that is not mounted, and the panel
/// would be a second way of saying the same thing.
struct KeyPicker: View {
    @Binding var path: String
    /// The keys found in `~/.ssh`, read once by whatever draws this rather
    /// than on every redraw.
    let found: [String]
    /// The inherited value or an example, never `—`.
    let prompt: String

    /// Whether Other… was chosen. Held, because choosing it before anything
    /// is typed leaves nothing for `KeyChoice` to read.
    @State private var asked = false

    var body: some View {
        // **Leading, where this form's controls start** — not trailing, which
        // is what `JumpHostPicker` does and what copying it gave this row at
        // first. The host editor's fields end on a common right edge, so a
        // pop-up hung at the trailing edge lines up with them; this form's
        // "Logs in with" two rows above had to be told `alignment: .leading`
        // for exactly this reason, and photographed before the fix this
        // pop-up sat at the far right against fields that start at the left,
        // lined up with nothing.
        VStack(alignment: .leading, spacing: 6) {
            Picker("", selection: choice) {
                Text(KeyChoice.none.title).tag(KeyChoice.none)
                if !found.isEmpty {
                    Divider()
                    ForEach(found, id: \.self) { key in
                        Text(key).tag(KeyChoice.key(key))
                    }
                }
                Divider()
                Text(KeyChoice.other.title).tag(KeyChoice.other)
            }
            .labelsHidden()
            // A pop-up will not stretch, so `maxWidth` alone would centre it
            // in the room it does not use — the same trap the segmented
            // control above fell into.
            .fixedSize()
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(found.isEmpty
                ? "No keys with a .pub beside them in ~/.ssh — Other… takes a path"
                : "The keys in ~/.ssh, or Other… for one kept elsewhere")
            if KeyChoice.showsField(path, among: found, asked: asked) {
                TextField("", text: $path, prompt: Text(prompt))
                    .textFieldStyle(.roundedBorder)
                    .labelsHidden()
                    .multilineTextAlignment(.leading)
                    .accessibilityLabel("A key that is not in ~/.ssh")
            }
        }
    }

    private var choice: Binding<KeyChoice> {
        Binding(
            get: {
                let now = KeyChoice.of(path, among: found)
                return now == .none && asked ? .other : now
            },
            set: { now in
                switch now {
                case .none:
                    asked = false
                    path = ""
                case let .key(picked):
                    asked = false
                    path = picked
                case .other:
                    // What was typed is kept: picking Other… after a key and
                    // then changing your mind should not have cleared it.
                    asked = true
                    if KeyChoice.of(path, among: found) != .other { path = "" }
                }
            })
    }
}

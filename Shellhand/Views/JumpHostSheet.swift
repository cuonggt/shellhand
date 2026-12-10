import SwiftUI

/// Picking a jump host from the list, in a dialog.
///
/// **At the owner's word (2026-12-10)**, where the row was a pop-up with
/// Other… under it. A pop-up names a host and nothing else; here each row can
/// say where the machine actually is, which is what tells two hosts of
/// similar names apart — and the list is where somebody looks for a machine
/// anyway.
///
/// **A machine only ssh knows is still reachable**, which is the rule this
/// row has kept since the pop-up replaced a bare field: the resolver stops
/// its walk at a name it does not recognise and hands it to ssh, so
/// `user@bastion.example.com`, or a name out of your own `~/.ssh/config`, is
/// a working jump host this app has never heard of. It is the last row here,
/// with a field of its own, rather than being taken away.
///
/// It takes a binding and writes it on Choose alone, so Escape leaves the
/// row as it was — a dialog has two answers and no middle, which is the shape
/// the two manager windows settled on.
struct JumpHostSheet: View {
    @Binding var text: String

    /// The hosts to offer, in the order they should be read.
    let hosts: [Host]

    @Environment(\.dismiss) private var dismiss

    /// Which row is picked: `Self.none` for none, a host's name, or
    /// `Self.other` for a machine that is not one of yours.
    @State private var chosen: String

    /// What is typed under Other…, kept apart from `text` until Choose.
    @State private var typed: String

    /// Not names a host could have: a name is somebody's words, and these
    /// two are not typeable.
    private static let none = "\u{1}none"
    private static let other = "\u{1}other"

    init(text: Binding<String>, hosts: [Host]) {
        _text = text
        self.hosts = hosts
        let value = text.wrappedValue
        switch JumpChoice.of(value, among: hosts.map(\.name)) {
        case .none:
            _chosen = State(initialValue: Self.none)
            _typed = State(initialValue: "")
        case let .host(name):
            _chosen = State(initialValue: name)
            _typed = State(initialValue: "")
        case .other:
            _chosen = State(initialValue: Self.other)
            _typed = State(initialValue: value)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            List(selection: $chosen) {
                Text("None")
                    .tag(Self.none)
                if !hosts.isEmpty {
                    Section("Your hosts") {
                        ForEach(hosts, id: \.id) { host in
                            VStack(alignment: .leading, spacing: 1) {
                                Text(host.name)
                                Text(host.destinationLine)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .tag(host.name)
                        }
                    }
                }
                Section("A machine only ssh knows") {
                    TextField("", text: $typed, prompt: Text("user@bastion.example.com"))
                        .textFieldStyle(.roundedBorder)
                        // Typing here is choosing it, or the field would
                        // take a machine the dialog then threw away.
                        .onChange(of: typed) { _, _ in chosen = Self.other }
                        .tag(Self.other)
                }
            }
            Divider()
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Choose") {
                    text = picked
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(chosen == Self.other
                          && typed.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .frame(width: DialogSize.medium, height: 420)
    }

    /// What Choose would write.
    private var picked: String {
        switch chosen {
        case Self.none: ""
        case Self.other: typed.trimmingCharacters(in: .whitespaces)
        default: chosen
        }
    }
}

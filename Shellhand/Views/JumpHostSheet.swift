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
/// a working jump host this app has never heard of.
///
/// **It is a band of its own above the footer, not a row in the list**: as a
/// `TextField` inside a selectable `List` it scrolled away behind a long host
/// list and shared the arrow keys with the selection it sat in. Out of the
/// list it also takes the dialog's height out of play — the list is the only
/// part that scrolls now, so a height measured short shortens the list rather
/// than hiding the one way to reach a machine that is not yours.
///
/// It takes a binding and writes it on Choose alone, so Escape leaves the
/// row as it was — a dialog has two answers and no middle, which is the shape
/// the two manager windows settled on.
struct JumpHostSheet: View {
    @Binding var text: String

    /// The hosts to offer, in the order they should be read.
    let hosts: [Host]

    /// Where each host is filed, for its row's second line. Nothing else is
    /// asked of the store, and nothing here writes to it.
    let store: HostStore

    /// What the record being edited is called, for the title. Empty titles
    /// the dialog without naming anything, which is what a record nobody has
    /// named yet has to show.
    let subject: String

    /// One line saying what picking here does, in the caller's words: a
    /// group's hosts all go through it, where a host's own would not say
    /// that.
    let about: String

    /// What inheriting gives this record, and which group supplies it.
    let inheriting: String
    let inheritingFrom: String

    @Environment(\.dismiss) private var dismiss

    /// Which row is picked: `Self.none` for the first row, a host's name, or
    /// `Self.other` for a machine that is not one of yours — which no row
    /// carries, so typing below clears the list's own highlight.
    @State private var chosen: String

    /// What is typed under the list, kept apart from `text` until Choose.
    @State private var typed: String

    @State private var search = ""
    @FocusState private var focus: Focus?

    private enum Focus: Hashable { case list, search, other }

    /// Not names a host could have: a name is somebody's words, and these
    /// two are not typeable.
    private static let none = "\u{1}none"
    private static let other = "\u{1}other"

    /// What it opens at. The list takes the slack, so this is the height the
    /// bands around it want rather than a cap on what can be reached —
    /// `DialogSize` records what guessing a height cost twice, and the shape
    /// that made that possible is gone from this one.
    private static let opening: CGFloat = 520

    init(
        text: Binding<String>,
        hosts: [Host],
        store: HostStore,
        subject: String = "",
        about: String = "",
        inheriting: String = "",
        inheritingFrom: String = ""
    ) {
        _text = text
        self.hosts = hosts
        self.store = store
        self.subject = subject
        self.about = about
        self.inheriting = inheriting
        self.inheritingFrom = inheritingFrom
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
            header
            Divider()
            list
            Divider()
            elsewhere
            Divider()
            footer
        }
        .frame(width: DialogSize.medium, height: Self.opening)
        // The list, not the field: left alone AppKit gives a window's
        // keyboard to its first text field, where ↓ and ⏎ reach nothing —
        // the fault the SFTP window and the host window each record.
        .onAppear { focus = .list }
    }

    // MARK: the bands

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(JumpHostList.title(for: subject))
                .font(.headline)
            if !about.isEmpty {
                Text(about)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            searchField
                .padding(.top, 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 12)
    }

    /// The same field the sidebar draws, and the same rule behind it
    /// (`SidebarRows.matches`): name, address, tag or user. `.searchable`
    /// goes where it likes rather than where you put it, which is why this
    /// is a plain field there and here.
    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Name, address or tag", text: $search)
                .textFieldStyle(.plain)
                .focused($focus, equals: .search)
            if !search.isEmpty {
                Button { search = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Clear the search")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
    }

    private var list: some View {
        List(selection: $chosen) {
            Section {
                VStack(alignment: .leading, spacing: 1) {
                    Text(firstRow.title)
                    Text(firstRow.caption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .tag(Self.none)
            }
            if !shown.isEmpty {
                Section {
                    ForEach(shown, id: \.id) { host in
                        row(for: host).tag(host.name)
                    }
                } header: {
                    HStack(spacing: 6) {
                        Text("Your hosts")
                        Spacer(minLength: 8)
                        // As All Hosts, every group and Ungrouped count in
                        // the sidebar: a way into a list says what it holds.
                        // It counts what is on screen, so a search narrows it.
                        Text("\(shown.count)")
                            .monospacedDigit()
                    }
                }
            } else if let say = nothingToShow {
                // Untagged, so the list cannot select it: a dead end under a
                // search field says neither that the search found nothing nor
                // that there is nothing to find.
                Section {
                    Text(say)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxHeight: .infinity)
        .focused($focus, equals: .list)
        // The native hook rather than a `TapGesture(count: 2)`, which made
        // every single click wait — the rule the host list already keeps.
        .contextMenu(forSelectionType: String.self) { _ in
        } primaryAction: { picked in
            guard let first = picked.first else { return }
            chosen = first
            choose()
        }
    }

    /// A host's row: its operating system's mark, as every other host row in
    /// this app draws it, then its name, then where the machine is and where
    /// it is filed.
    private func row(for host: Host) -> some View {
        HStack(spacing: 8) {
            HostIcon(os: host.os, named: host.osLabel)
            VStack(alignment: .leading, spacing: 1) {
                Text(host.name)
                Text(host.line(filedIn: path(of: host)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// A machine that is not one of yours, in a band of its own.
    private var elsewhere: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("A machine only ssh knows")
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
            // **`verbatim:`, and it is not decoration.** `Text("…")` takes a
            // `LocalizedStringKey`, which SwiftUI parses as inline Markdown,
            // and Markdown autolinks a bare email address — so this example
            // was drawn as a live `mailto:` link, in the accent colour, where
            // every other placeholder in the app is grey. Photographed, then
            // put to the parser: `AttributedString(markdown:)` hands the same
            // string back carrying `mailto:user@bastion.example.com`. The
            // font sample in Settings was asked the same question and comes
            // back untouched, so it keeps its literal.
            TextField("", text: $typed, prompt: Text(verbatim: "user@bastion.example.com"))
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.leading)
                .focused($focus, equals: .other)
                // Typing here is choosing it, or the field would take a
                // machine the dialog then threw away. No row carries this
                // tag, so the list's highlight clears as you type.
                .onChange(of: typed) { _, _ in chosen = Self.other }
                .accessibilityLabel("A jump host that is not one of yours")
            Text("A name from your own ~/.ssh/config works here too.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Spacer(minLength: 8)
            Button("Cancel", role: .cancel) { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button("Choose") { choose() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(chosen == Self.other
                          && typed.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(16)
    }

    // MARK: what it is showing

    /// The hosts on screen, through the sidebar's own narrowing rule.
    private var shown: [Host] {
        SidebarRows.matches(in: hosts, search: search, tags: [])
    }

    private var firstRow: (title: String, caption: String) {
        JumpHostList.firstRow(inheriting: inheriting, from: inheritingFrom)
    }

    private var nothingToShow: String? {
        JumpHostList.nothingToShow(hosts: hosts.count, shown: shown.count, search: search)
    }

    private func path(of host: Host) -> String {
        guard let group = store.group(host.groupId) else { return "" }
        return store.path(of: group)
    }

    // MARK: answering

    private func choose() {
        text = picked
        dismiss()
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

/// What the jump host dialog says, apart from the view that says it.
///
/// The shape `Browsing`, `Panes` and `QuickConnect` keep, and for the reason
/// recorded there: a rule in a view can only be tested by driving the view,
/// and this app's dialogs do not answer to `click at`.
nonisolated enum JumpHostList {
    /// The dialog's title: what is being picked, and for which record.
    static func title(for subject: String) -> String {
        let who = subject.trimmingCharacters(in: .whitespaces)
        return who.isEmpty ? "Jump host" : "Jump host for \(who)"
    }

    /// What the **row that opens this dialog** shows: the record's own
    /// value, or in grey what it inherits, or None where there is neither.
    ///
    /// Here rather than in the editor so that it and `firstRow` below can be
    /// held to agreeing. They are two sentences about one value, and they
    /// disagreed: this one named the inherited host while that one said the
    /// record connects to nothing.
    static func rowValue(own: String, inherited: String) -> String {
        let mine = own.trimmingCharacters(in: .whitespaces)
        guard mine.isEmpty else { return mine }
        let above = inherited.trimmingCharacters(in: .whitespaces)
        return above.isEmpty ? "None" : above
    }

    /// What the first row says — which is what an **empty** value means in
    /// the record being edited, and not the same question as whether
    /// anything is set here.
    ///
    /// **This is the row that was wrong.** Empty means "ask above", so the
    /// group editor's own row drew `bastion` in grey while the dialog it
    /// opened highlighted a row reading "None": one value, two readings, and
    /// the dialog's was the false one — a group that inherits a jump host
    /// does not connect to anything directly. The two agree where nothing is
    /// inherited, which is why a top-level group never showed it.
    ///
    /// There is still no way to say "nothing, whatever the group above says"
    /// — empty is the only spelling of inherit, as it was before this. That
    /// is the third state agent forwarding keeps two positions for and the
    /// startup snippet spells `Snippets.nothing`, and it is a decision
    /// nobody has asked for here.
    static func firstRow(inheriting: String, from: String) -> (title: String, caption: String) {
        let value = inheriting.trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty else {
            return (title: "None", caption: "Connect to each host directly")
        }
        let whose = from.trimmingCharacters(in: .whitespaces)
        return (
            title: "Inherit — \(value)",
            caption: whose.isEmpty ? "Inherited" : "from \(whose)")
    }

    /// What stands in place of the hosts where there are none to show, or
    /// nil where there are.
    static func nothingToShow(hosts: Int, shown: Int, search: String) -> String? {
        guard shown == 0 else { return nil }
        guard hosts > 0 else {
            return "No hosts in your list yet — a machine only ssh knows still works below."
        }
        let wanted = search.trimmingCharacters(in: .whitespaces)
        guard !wanted.isEmpty else { return nil }
        return "No host matches “\(wanted)”."
    }
}

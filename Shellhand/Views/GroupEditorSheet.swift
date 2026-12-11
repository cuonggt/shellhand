import SwiftUI

/// Editing a group.
///
/// A group is not a folder: what is written here reaches every host beneath
/// it that leaves the same field empty, which is the whole reason the tree
/// exists. So the sheet says how many hosts that is, and deleting one hands
/// them to the group above rather than taking them with it.
///
/// Two tabs, the way the host editor has them — but the line between them is
/// the group's own, because a group is never reached. General is what the
/// group **is** and who the hosts under it log in as; Advanced is what
/// happens once you are on one of them. Copying the host editor's line
/// outright would put everything a group has on one side of it.
///
/// Advanced carries a mark when something is wrong over there and a dot when
/// something is merely set, which the `DisclosureGroup` this replaced could
/// not say: it opened itself for the ssh options and the agent and never
/// looked at the palette, so a group that painted its hosts opened with the
/// palette shut and nothing to hint at it — and a palette is the one thing
/// groups are most used for.
struct GroupEditorSheet: View {
    let store: HostStore
    @State private var group: Group
    @State private var saving = false
    @State private var confirmingDelete = false
    @State private var optionsText: String
    /// A password typed for the group, kept in the keychain on Save.
    @State private var passwordTyped = ""
    /// Whether Save forgets the one the group keeps.
    @State private var forgettingPassword = false
    /// Why the store refused the last Save, said in the editor it refused,
    /// as the host editor says it.
    @State private var saveFailure: String?
    @State private var tab: Tab = .general
    /// Whether the jump host's dialog is up.
    @State private var pickingJump = false
    /// Whether the startup snippet's dialog is up.
    @State private var pickingStartup = false

    @FocusState private var nameFocused: Bool
    @Environment(\.dismiss) private var dismiss

    private enum Tab: Hashable { case general, advanced }

    /// The room below the toolbar of the window this opens over, which it
    /// fits in — `SheetHeight`, the form scrolling in what is left.
    let room: SheetRoom

    init(store: HostStore, group: Group, room: SheetRoom = SheetRoom()) {
        self.store = store
        self.room = room
        _group = State(initialValue: group)
        _optionsText = State(initialValue: group.sshOptions.joined(separator: "\n"))
    }

    private var isNew: Bool { group.id.isEmpty }

    /// The name field's example, never a group already in the list: in New
    /// Group Inside Production, "Production" sat right above "Inside:
    /// Production" and read as the name already chosen.
    nonisolated static func nameExample(avoiding names: [String]) -> String {
        let taken = Set(names.map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
        return ["Production", "Staging", "Lab", "Home"].first { !taken.contains($0.lowercased()) }
            ?? "Servers"
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            tabs
            Divider()
            // SwiftUI's Group: the model has one of its own.
            SwiftUI.Group {
                switch tab {
                case .general: general
                case .advanced: advanced
                }
            }
            Divider()
            footer
        }
        // Measured on screen, not reasoned. 500/490 was measured against a
        // **new** group and still scrolled both tabs: the thumbs covered 305
        // of 328 and 303 of 318, so roughly 25 and 15pt were cut. Editing
        // needs more again — a Delete in the footer costs the form about
        // 23pt, as it does in the host editor — so these are sized for an
        // edit, and a new group sits with slack rather than a scroll bar.
        //
        // Both measured on screen in the end: editing a group gives the
        // form 421 and 406pt with no scroll bar, against a new one's 396 and
        // 381. The 23pt an edit costs is the Delete its footer gains.
        //
        // General's 570 on both tabs, where Advanced was 555: a sheet is
        // centred on its window, so the tab control moved 7pt under the
        // pointer each time the tab changed.
        //
        // And 486 since: its rows had gone, and at 570 General ended 137pt
        // above the footer and Advanced 160pt, an empty band under every
        // form. What takes room now is the footer's line saying what is
        // wrong, about 25pt, which comes out of the form: this leaves
        // General a margin under its last row with that line up, and both
        // tabs unscrolled.
        //
        // **516 since, and measured**: the Identity row at the head of what
        // is passed down is one grouped-form row more than 486 was measured
        // with. Driven from outside, Production's General and Advanced both
        // fit at 516 with 46pt under the last row — a margin, not the band
        // of nothing that 570 left — and neither tab scrolls.
        //
        // **476 since, measured before and after the same way**: the
        // Identity row went into the User row (2026-11-09), and its 40pt
        // with it. Driven from outside, Edge — picking an identity — and Lab
        // — a user typed — had 46.5pt under General's last row at 516 in
        // the build before, and 86.5 after, Advanced 108 in both: General is
        // still the taller tab, and 476 gives it its margin back.
        //
        // **517 since**: the Password row under the key (2026-11-10), 41pt.
        // Driven from outside at 516, Edge — a password of its own — and Lab
        // — none — both had 45.5pt under General's last row, a point short
        // of that margin, and Advanced 108: one more point gives it back.
        //
        // **585 since 2026-12-07, and Advanced is the taller tab now.** The
        // Startup snippet row came first (2026-12-07), which 517 still held,
        // and then a `FieldHelp` line under it and under agent forwarding,
        // each wrapping to two lines in a 560pt form. Driven from outside,
        // Advanced came back `SCROLLS short by 62` — the shortfall read off
        // the scroll bar's thumb against its bar, which is what makes this
        // one measurement rather than two runs of guessing — so 517 + 62 is
        // 579, and 585 leaves six points against the rounding in that read.
        //
        // **629 since 2026-12-09, and General is the taller tab again.** A
        // row whose pop-up has Other… under it is drawn **two controls
        // tall**, and this form has two such rows: the jump host since
        // 2026-12-07 and the Key row since today. With a jump host only ssh
        // knows and a key kept off `~/.ssh`, General came back `form 440
        // SCROLLS short by 38` at 585 — so 585 + 38 is 623, and 629 leaves
        // six against the rounding in that read.
        //
        // **585 held only because nothing had ever opened the worst case.**
        // `window-check.sh` seeded two groups with no jump host at all and
        // no key of their own, so its fit arm measured the **shortest**
        // shape this form takes and reported that it fits. It seeds both on
        // every record now, so the 38 above is that arm's own reading.
        //
        // **A sheet is drawn at its taller tab's height on both**: one that
        // changed height with the tab would move the tab control under the
        // pointer, 7pt here. So the height follows whichever tab needs
        // more, and which tab that is has now changed twice — Advanced when
        // it gained two help lines on 2026-12-07, and General again today,
        // its jump and Key rows having learned to double. Advanced fits at
        // 440 and sits in 478, as General's 368 sat in 436 then: the slack
        // belongs to the shorter tab and is not a band of nothing in
        // either.
        .frame(width: DialogSize.medium, height: SheetHeight.fitted(629, in: room.height))
        .onAppear { nameFocused = isNew }
        .sheet(isPresented: $pickingJump) {
            // What inheriting gives goes in, so the dialog's first row can
            // say what empty means here. Without it that row read "None"
            // while the row that opened it read the inherited host in grey.
            JumpHostSheet(
                text: $group.proxyJump,
                hosts: sortedHosts,
                store: store,
                subject: group.name,
                about: "Every host under this group connects through it.",
                inheriting: fromAbove.proxyJump,
                inheritingFrom: fromAbove.proxyJumpFrom)
        }
        .sheet(isPresented: $pickingStartup) {
            StartupSnippetSheet(
                choice: $group.startupId,
                snippets: store.snippetsByName,
                subject: group.name,
                about: "Typed as soon as a host under this group connects.",
                inherited: fromAbove.startup,
                inheritedFrom: fromAbove.startupFrom,
                inheritedOptsOut: Snippets.optsOut(fromAbove.startupId))
        }
        .confirmationDialog(
            "Delete \(group.name)?", isPresented: $confirmingDelete, titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                Task {
                    await store.delete(group)
                    dismiss()
                }
            }
        } message: {
            Text(store.deletionWarning(for: group))
        }
    }

    // MARK: the parts

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(isNew ? "New group" : group.name.isEmpty ? "Group" : group.name)
                .font(.headline)
            Text(describeContents)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var tabs: some View {
        Picker("", selection: $tab) {
            Text("General").tag(Tab.general)
            advancedLabel.tag(Tab.advanced)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }

    /// What the Advanced tab says about itself. Wrong beats set: a mark that
    /// something needs fixing is worth more than one saying something is
    /// there, and showing both at once would say neither clearly.
    ///
    /// Plain characters, not SF Symbols. A segment of a `.segmented` picker
    /// takes a label **string**, so an `Image` interpolated into the `Text`
    /// has nowhere to go: it collapses to U+FFFC, which accessibility dutifully
    /// reports as "Advanced ￼" while the screen shows "Advanced" and no mark
    /// at all. A bullet has a glyph, so it draws.
    /// **The dot went on 2026-12-11, at the owner's word.** It said only
    /// that *something* over there was set, which on a group is the ordinary
    /// case rather than news — a palette or an agent switch is why somebody
    /// opened the tab — so it marked most groups permanently and told nobody
    /// anything. The `!` stays: it is the only thing that says **which tab**
    /// a problem is on, where the footer says what is wrong without saying
    /// where, and a greyed Save with nothing visible to explain it is what
    /// tabs cost if you leave it out.
    private var advancedLabel: Text {
        if optionsProblem { return Text("Advanced !") }
        return Text("Advanced")
    }

    /// What the group is called, where it sits, and how the hosts under it
    /// log in.
    private var general: some View {
        let above = fromAbove
        return Form {
            // No header: a name and where it sits are what the dialog is
            // about, and a title above them would only name the thing you
            // are already looking at.
            Section {
                LabeledContent {
                    TextField("", text: $group.name, prompt: Text(
                        Self.nameExample(avoiding: store.snapshot.groups.map(\.name))))
                        .editorField()
                        .focused($nameFocused)
                } label: {
                    // No asterisk, at the owner's word (2026-12-10): Add is
                    // greyed until there is a name, which says the same
                    // thing where somebody is looking.
                    Text("Name")
                }
                LabeledContent("Group") {
                    Picker("", selection: $group.parentId) {
                        Text("None").tag("")
                        ForEach(possibleParents) { other in
                            Text(store.path(of: other)).tag(other.id)
                        }
                    }
                    .labelsHidden()
                }
            }

            Section("Authentication") {
                // First, on a line of its own above the key, as in the host
                // editor: who the hosts beneath log in as, typed or an
                // identity picked, which fills the key in too.
                // First, because it fills in the rows under it.
                LabeledContent("Identity") {
                    IdentityRow(
                        identityId: $group.identityId, user: $group.user,
                        identities: store.identitiesByName)
                }
                // **An identity picked above fills these three in, so they
                // are not typed into while one is**, at the owner's word
                // (2026-12-10): the identity is the login written once, and
                // a row that still took a value beside it was two answers
                // to one question. Clearing the identity gives them back,
                // with whatever was typed in them still there.
                SwiftUI.Group {
                    userRow(above)
                    logsInWithRow
                    // One or the other, as the host editor has it: the
                    // hidden row keeps what was typed in it, and only the
                    // chosen one reaches the hosts beneath — and **which of
                    // the two is drawn follows the identity** where one is
                    // picked, since the identity is what logs in then. A
                    // group whose own answer was "a password" showed a
                    // Password row, dead, beside an identity that logs in
                    // with a key: a row nobody could type into for a
                    // password nothing would have used.
                    if shownKind == .key {
                        let key = passedKey(above)
                        row("Key", value: key.value, from: key.from,
                            example: HostEditorView.keyExample(avoiding: keysInList),
                            // The identity's own key stands in the pop-up
                            // while one is picked, where the group's — empty,
                            // since the identity is what fills it — read
                            // "None" beside a caption crediting the identity
                            // for a key it was not showing.
                            text: picked.map { .constant($0.keyGiven) } ?? $group.keyPath,
                            keys: SSHKeys.found())
                    } else {
                        passwordRow(above)
                    }
                }
                .disabled(picked != nil)
                jumpRow(above)
            }
        }
        .formStyle(.grouped)
        .labeledContentStyle(EditorRowStyle())
    }

    /// What happens once you are on a host beneath it.
    private var advanced: some View {
        let above = fromAbove
        return Form {
            Section("Once connected") {
                // Chosen by looking at it, as everywhere a palette is.
                LabeledContent("Colours") {
                    PaletteChoice(
                        chosen: group.theme, inherited: inheritedTheme(above),
                        inheritedPalette: TerminalSession.palette(named: above.theme),
                        onChoose: { group.theme = $0 })
                }
                LabeledContent("Agent forwarding") {
                    AgentSwitch(choice: $group.forwardAgent,
                                inherited: above.forwardAgent,
                                from: above.forwardAgentFrom)
                }
                FieldHelp(FieldHelpText.agentForwarding)
                // What every host beneath this group types on connecting,
                // unless it says otherwise — including saying it runs
                // nothing, which is what Nothing is for.
                startupRow(above)
                FieldHelp(FieldHelpText.startupSnippet)
            }

            // No section header: the field writes its own label, and two of
            // them stacked reads as a mistake.
            Section {
                SSHOptionsField(text: $optionsText)
            }
        }
        .formStyle(.grouped)
        .labeledContentStyle(EditorRowStyle())
    }

    private var footer: some View {
        VStack(spacing: 10) {
            if let saveFailure {
                Label(saveFailure, systemImage: "xmark.octagon")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            // **Only what is wrong**, at the owner's word (2026-12-10), as
            // the host editor has said since earlier that day: a name that
            // is merely missing is said by the greyed Save beside the empty
            // row, where "A group needs a name." repeated what you could
            // see. A name already taken, a group inside itself or an ssh
            // option that will not parse are still said, in orange.
            if let shownProblem {
                Label(shownProblem, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(Color.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                if !isNew {
                    Button("Delete", role: .destructive) { confirmingDelete = true }
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") { save() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(problem != nil || saving)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: what the form says

    private var possibleParents: [Group] {
        Validation.possibleParents(for: group, among: store.snapshot.groups)
    }

    private var hostCount: Int { group.id.isEmpty ? 0 : store.hostsBeneath(group.id).count }

    private var describeContents: String {
        guard !isNew else {
            return "What is written here reaches every host filed under it."
        }
        switch hostCount {
        case 0: return "Nothing is filed under it yet."
        case 1: return "One host takes what is written here, where it says nothing itself."
        default:
            return "\(hostCount) hosts take what is written here, where they say nothing themselves."
        }
    }

    /// A field, with where its value came from beside it.
    ///
    /// The placeholder is what this group would take from the one it sits
    /// inside, and an example of what belongs there when it would take
    /// nothing — a dash sat in the field reading like a value somebody had
    /// chosen. Where it came from is said beside the field rather than folded
    /// into that grey text, which is the shape the host editor settled on.
    ///
    /// The jump host is not one of these any more: it opens a dialog of its
    /// own (`jumpRow`), so the `picking` parameter this used to take, and the
    /// `JumpHostPicker` it drew, went with it.
    @ViewBuilder
    private func row(
        _ title: String, value: String, from: String,
        example: String, text: Binding<String>, keys: [String]? = nil
    ) -> some View {
        LabeledContent(title) {
            // On the field's baseline, as the host editor's rows are: centred,
            // the label stood 1.5pt above the field's words.
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                // The field and the jump host's menu, or the menu's room, so
                // every field in these rows ends at one edge.
                // The menu's room is kept only where a menu stands in it,
                // as the host editor's rows keep it — and nothing in this
                // editor's rows does since the jump host left them, so the
                // Key pop-up ends where every other control here ends.
                HStack(spacing: 6) {
                    if let keys {
                        // A pop-up of the keys on this Mac, as the host
                        // editor and the Identities dialog have it. A group
                        // needs it as much as a host — Production handing
                        // one key to everything beneath it is the common
                        // case — which is the argument the jump host's own
                        // pop-up already won here.
                        KeyPicker(
                            path: text, found: keys,
                            prompt: value.isEmpty ? example : value,
                            aligned: .trailing)
                    } else {
                        TextField("", text: text, prompt: Text(value.isEmpty ? example : value))
                            .editorField()
                    }
                }
                if let from = Self.shownFrom(from, set: text.wrappedValue) {
                    FromCaption(from: from, among: shownFroms,
                                help: "Inherited from \(from). Type here to set it "
                                    + "for everything under this group.")
                }
            }
        }
    }

    /// Your hosts, sorted as they are read.
    private var sortedHosts: [Host] {
        store.snapshot.hosts.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    /// The jump host, picked from a dialog listing your hosts
    /// (`JumpHostSheet`) rather than from a pop-up, at the owner's word
    /// (2026-12-10).
    ///
    /// **It is drawn as the Colours row is**, at the owner's word: the words
    /// with `MenuArrows` beside them in a round bezel, on a plain button —
    /// the same control `PaletteChoice` uses to open the palette picker, and
    /// for the same reason, since both are a value you choose in a dialog
    /// rather than from a menu. Reusing that view rather than drawing a near
    /// copy also keeps the 3.5 points it holds in from the row's end, which
    /// is where the bezel beside Colours sits.
    ///
    /// The words say what the group would go through — its own in black, or
    /// in grey what it inherits, as every other row here says where a value
    /// came from.
    private func jumpRow(_ above: FromAbove) -> some View {
        let own = group.proxyJump.trimmingCharacters(in: .whitespaces)
        let shown = JumpHostList.rowValue(own: group.proxyJump, inherited: above.proxyJump)
        return LabeledContent("Jump host") {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Button { pickingJump = true } label: {
                    HStack(spacing: 7) {
                        Text(shown)
                            .foregroundStyle(own.isEmpty ? Color.secondary : Color.primary)
                        MenuArrows()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Pick one of your hosts, or a machine only ssh knows")
                .accessibilityLabel("Jump host: \(shown)")
                if let from = Self.shownFrom(above.proxyJumpFrom, set: group.proxyJump) {
                    FromCaption(from: from, among: shownFroms,
                                help: "Inherited from \(from). Pick one here to set it "
                                    + "for everything under this group.")
                }
            }
        }
    }

    /// What the hosts beneath type on connecting, picked from a dialog
    /// (`StartupSnippetSheet`) rather than from a menu, at the owner's word
    /// (2026-12-11).
    ///
    /// **Drawn as the jump host's row is**, which is the Colours row's
    /// button: the words with `MenuArrows` beside them on a plain button.
    /// Three rows in this form now open a dialog and all three look alike.
    private func startupRow(_ above: FromAbove) -> some View {
        let shown = StartupList.shown(
            choice: group.startupId, snippets: store.snippetsByName,
            inherited: above.startup, inheritedFrom: above.startupFrom,
            inheritedOptsOut: Snippets.optsOut(above.startupId))
        return LabeledContent("Startup snippet") {
            Button { pickingStartup = true } label: {
                HStack(spacing: 7) {
                    Text(shown)
                        .foregroundStyle(
                            group.startupId.isEmpty ? Color.secondary : Color.primary)
                    MenuArrows()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .help("Pick one of your snippets, or say this group's hosts run nothing")
            .accessibilityLabel("Startup snippet: \(shown)")
        }
    }

    /// How the hosts beneath prove who they are, where they say nothing
    /// themselves: a key on disk or a password, never both. Segmented and
    /// leading, as the host editor's is and for the reason recorded there.
    private var logsInWithRow: some View {
        LabeledContent("Credential") {
            Picker("", selection: shownKindChoice) {
                ForEach(Identity.Kind.allCases, id: \.self) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            // A segmented control will not stretch, so `maxWidth` alone
            // centres it in the room it does not use — `KeyPicker`'s trap,
            // and the reason this asked for `.leading` until 2026-12-10.
            // **It hangs at the trailing edge now**, at the owner's word,
            // which is where every other control in these rows ends.
            .fixedSize()
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    /// How the hosts beneath prove who they are **as the form stands**: the
    /// identity's answer where one is picked, since that is what logs in
    /// then, and the group's own otherwise.
    private var shownKind: Identity.Kind { picked?.kind ?? group.logsInWith }

    /// The same as a binding, so the segmented control draws the identity's
    /// answer without writing it into the group: the rows an identity fills
    /// are disabled, and a disabled control still needs something to show.
    private var shownKindChoice: Binding<Identity.Kind> {
        picked.map { identity in .constant(identity.kind) } ?? $group.logsInWith
    }

    /// Who the hosts beneath log in as, on a line of its own above the key:
    /// typed, or an identity picked in the field (`UserField`), as the host
    /// editor has it, with where an inherited user comes from beside it.
    private func userRow(_ above: FromAbove) -> some View {
        let user = passedUser(above)
        return LabeledContent("Username") {
            // On the field's baseline, as `row` sets its rows.
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                UserField(
                    user: $group.user,
                    prompt: user.value.isEmpty
                        ? HostEditorView.userExample(avoiding: usersInList) : user.value)
                if let from = userFrom(above) {
                    FromCaption(from: from, among: shownFroms,
                                help: "Inherited from \(from). Type a user or pick an identity "
                                    + "to set it for everything under this group.")
                }
            }
        }
    }

    /// The identity this group picks, where its id answers to one.
    private var picked: Identity? { store.identity(group.identityId) }

    /// What a user left empty here gives the hosts beneath, and where from.
    private func passedUser(_ above: FromAbove) -> (value: String, from: String) {
        Self.passedDown(
            picked: picked?.user ?? "", pickedFrom: picked?.source ?? "",
            above: above.user, aboveFrom: above.userFrom)
    }

    /// What a key left empty here gives the hosts beneath, and where from.
    private func passedKey(_ above: FromAbove) -> (value: String, from: String) {
        Self.passedKey(picked: picked, above: above)
    }

    /// The same, apart from the view, so that a test can hold it to reading
    /// `keyGiven` — as `passedPassword` beside it takes only a password
    /// identity's password.
    ///
    /// A group picking a password identity that still carried a key path
    /// showed that path as what it passes down, promising its hosts a key
    /// they never log in with. Told only to agree with the resolver, this
    /// row would have gone on agreeing while both were wrong, so the test
    /// pins the value too.
    nonisolated static func passedKey(
        picked: Identity?, above: FromAbove
    ) -> (value: String, from: String) {
        passedDown(
            picked: picked?.keyGiven ?? "", pickedFrom: picked?.source ?? "",
            above: above.keyPath, aboveFrom: above.keyPathFrom)
    }

    /// What the User row says its user is from (`UserField.caption`).
    private func userFrom(_ above: FromAbove) -> String? {
        UserField.caption(typed: group.user, picked: picked, from: passedUser(above).from)
    }

    /// The group's own password (`PasswordField`), for every host beneath
    /// that keeps none, with whose would reach them otherwise said beside it.
    private func passwordRow(_ above: FromAbove) -> some View {
        LabeledContent("Password") {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                PasswordField(
                    typed: $passwordTyped, forgetting: $forgettingPassword,
                    keeps: group.hasPassword,
                    inherited: !Self.passedPassword(picked: picked, above: above).isEmpty)
                if let from = passwordFrom(above) {
                    FromCaption(from: from, among: shownFroms,
                                help: "Kept for \(from) in this Mac's keychain. Type one here "
                                    + "to keep this group's own.")
                }
            }
        }
    }

    /// The Password row's caption, while the group has none of its own in
    /// play (`PasswordField.namesSource`).
    private func passwordFrom(_ above: FromAbove) -> String? {
        guard PasswordField.namesSource(typed: passwordTyped, keeps: group.hasPassword)
        else { return nil }
        let from = Self.passedPassword(picked: picked, above: above)
        return from.isEmpty ? nil : from
    }

    /// Whose password the hosts beneath a group take where the group keeps
    /// none of its own: the identity it picks, where that is a password
    /// one, and otherwise the groups above — the resolver's order. Empty
    /// where none would. The editor's caption and the inspector's row both
    /// read it, so the two cannot say different things.
    nonisolated static func passedPassword(picked: Identity?, above: FromAbove) -> String {
        if let picked, picked.kind == .password, !picked.id.isEmpty { return picked.source }
        return above.passwordAccount.isEmpty ? "" : above.passwordFrom
    }

    /// What a field left empty in a group gives the hosts beneath it, and
    /// where from: what the identity the group picks fills in, and otherwise
    /// what the groups above give — the resolver's order, a group's own
    /// pointer before its parents. Read off the parents alone, a group
    /// picking the deploy identity showed "ubuntu" and "~/.ssh/id_rsa",
    /// examples, where its hosts log in as deploy with ~/.ssh/id_ed25519.
    nonisolated static func passedDown(
        picked: String, pickedFrom: String, above: String, aboveFrom: String
    ) -> (value: String, from: String) {
        let own = picked.trimmingCharacters(in: .whitespaces)
        return own.isEmpty ? (above, aboveFrom) : (own, pickedFrom)
    }

    /// Where a row's value comes from, said beside it only while this group
    /// sets nothing there itself.
    private static func shownFrom(_ from: String, set: String) -> String? {
        set.trimmingCharacters(in: .whitespaces).isEmpty && !from.isEmpty ? from : nil
    }

    /// What this group's parents give it. Read off the groups above, never
    /// off the group itself, which is what its own fields are for.
    private var fromAbove: FromAbove {
            // **`snippets:` is not optional in practice.** Left out, it
            // defaults to empty, `Snippets.pointed(at:in:)` finds nothing,
            // and `startup` comes back "" with `startupId` set — which the
            // row then draws as **Nothing**. So a record inheriting a
            // startup snippet said it runs nothing, in both editors, from
            // the day snippets landed. Found 2026-12-11 by photographing the
            // group editor: the store had the pointer and the screen said
            // Nothing.
        FromAbove(
            of: group, among: store.snapshot.groups, identities: store.snapshot.identities,
            snippets: store.snapshot.snippets)
    }

    /// Every user and key the list already names, identities included, so an
    /// example names none of them.
    private var usersInList: [String] {
        store.snapshot.hosts.map(\.user) + store.snapshot.groups.map(\.user)
            + store.snapshot.identities.map(\.user)
    }

    private var keysInList: [String] {
        store.snapshot.hosts.map(\.keyPath) + store.snapshot.groups.map(\.keyPath)
            + store.snapshot.identities.map(\.keyPath)
    }

    /// What the captions beside the fields say, every row's, for the column
    /// they stand in.
    private var shownFroms: [String] {
        let above = fromAbove
        return [
            userFrom(above),
            Self.shownFrom(passedKey(above).from, set: group.keyPath),
            passwordFrom(above),
            Self.shownFrom(above.proxyJumpFrom, set: group.proxyJump),
        ].compactMap { $0 }
    }

    /// What the hosts under this group would come up in if it chose nothing.
    private func inheritedTheme(_ above: FromAbove) -> String {
        let (name, from) = above.paletteParts
        return Effective.inherited(name, from: from)
    }

    /// What the groups above this one say about the agent.
    /// Whether what is wrong is on the Advanced tab. The ssh options are the
    /// only thing over there that can be refused, so there is nothing to
    /// subtract — unlike the host editor, which has to ask whether its
    /// problem survives clearing them.
    private var optionsProblem: Bool {
        Validation.problem(withOptions: SSHOptionsField.parse(optionsText)) != nil
    }

    /// Whether anything on Advanced has been set, which is what the dot says.
    private var advancedCarriesSomething: Bool {
        !group.theme.isEmpty || group.forwardAgent != nil
            || !group.startupId.isEmpty
            || !SSHOptionsField.parse(optionsText).isEmpty
    }

    /// What the footer says, which is **only what is wrong**: a name
    /// already taken, a group inside itself, an ssh option that will not
    /// parse. A name that is simply not typed yet is not said at all — the
    /// row is on screen beside a greyed Save — which is the rule the host
    /// editor took the same day.
    private var shownProblem: String? {
        guard !group.name.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return problem
    }

    private var problem: String? {
        var asSaved = group
        asSaved.sshOptions = SSHOptionsField.parse(optionsText)
        return Validation.problem(with: asSaved, among: store.snapshot.groups)
    }

    private func save() {
        saving = true
        saveFailure = nil
        group.name = group.name.trimmingCharacters(in: .whitespaces)
        group.sshOptions = SSHOptionsField.parse(optionsText)
        Task {
            // A refusal keeps the editor open with what was typed and says
            // why here, as the host editor does — the keychain's above all,
            // since a password typed and lost would be found only at the
            // next connection, as a refusal.
            guard await store.save(group, password: PasswordField.change(
                typed: passwordTyped, forgetting: forgettingPassword)) != nil
            else {
                saveFailure = store.lastError ?? "This group could not be saved."
                store.clearError()
                saving = false
                return
            }
            saving = false
            dismiss()
        }
    }
}

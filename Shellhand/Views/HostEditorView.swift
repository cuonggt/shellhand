import SwiftUI

/// Editing what is written on a host.
///
/// Two tabs, and the line between them is what the fields are **for**, not
/// what ssh calls them: General is what you call the host, how to reach it and
/// where you file it; Advanced is what happens once you are on it. A name is
/// not a fact about the machine, which is why it does not sit with the
/// address.
///
/// A field left empty takes its value from the group above, and the row says
/// where from — worked out again whenever the group changes,
/// so it describes the host being typed rather than the one that was opened.
/// **Beside the form** is the command the whole of it adds up to, which is the
/// only honest way to show what a form full of inherited values will actually
/// do.
///
/// **The command moved out of the foot on 2026-12-07.** Under the form it was
/// in a fixed-height sheet competing with the form for points, and the
/// rationing that took — `commandRoom`, `leastCommand`, `formSpare`,
/// `footLine`, two `commandCap` overloads, `commandShown`, a `formRoom`
/// dictionary fed by an `onScrollGeometryChange` — is all gone. Beside it,
/// the command has the sheet's whole height, so a jump chain's seventh line
/// is no longer a layout problem to solve.
///
/// **It is a window of its own since 2026-12-10**, where it was a sheet over
/// the host window. At the height this form needs no window this app opens
/// has the room to give it as a sheet, so General scrolled wherever you
/// opened it; `HostEditorWindowController` holds that reasoning, and the
/// measurements are on the body below.
///
/// **The form column does not change width.** It stays at
/// `DialogSize.medium`, exactly the width every field in it was measured at
/// — the captions' column, the room kept for a field's menu, where the
/// fields end — and the command's pane takes whatever is beside it, which is
/// `DialogSize.large` less the form when the window opens and more wherever
/// somebody has widened it.
struct HostEditorView: View {
    let store: HostStore
    @State private var host: Host
    @State private var tagText: String
    /// What is in the tag field and not yet a tag. Held here rather than in
    /// the field so that Save can count it: it was dropped.
    @State private var tagTyping = ""
    @State private var preview = HostPreview()
    @State private var saving = false
    /// Why the store refused the last Save, said in the editor it refused.
    @State private var saveFailure: String?
    @State private var confirmingDelete = false
    /// The name for a group being made here. Until now groups could only
    /// arrive by import, so a host could not be filed anywhere new.
    @State private var newGroupName = ""
    /// Where that group goes: where the host was filed when New group… was
    /// chosen, so the host keeps what that group gives it. It went to the
    /// top of the list unsaid, the host's inherited user, key and jump host
    /// going with the move.
    @State private var newGroupParent = ""
    @State private var optionsText: String
    /// A password typed for the host, kept in the keychain on Save.
    @State private var passwordTyped = ""
    /// Whether Save forgets the one the host keeps.
    @State private var forgettingPassword = false
    /// Which pane the sidebar has, optional because that is the shape a
    /// `List`'s selection takes; `pane` reads it with a fallback, as the
    /// Settings window's does.
    @State private var picked: Pane? = .general

    /// Whether the pane list is showing. Real state rather than a constant,
    /// so the toggle macOS puts in the titlebar does what it says: a control
    /// that looks live and does nothing is the one thing this app does not
    /// draw, and the toggle cannot be removed without taking the title's
    /// position with it (see `body`).
    @State private var columns: NavigationSplitViewVisibility = .all
    /// Whether the test's answer is opened out.
    @State private var showingVerdict = false
    /// What this host is called if nobody names it. **Minted once, here**,
    /// never in `body`: this form rebuilds its preview on every keystroke,
    /// so a name drawn at draw time would change under the person reading
    /// it (`Naming`).
    @State private var suggestedName: String
    /// Whether a test is running, and what the last one came to. Cleared
    /// whenever the form changes, since a verdict about settings somebody
    /// has since edited is a verdict about nothing.
    @State private var testing = false
    @State private var tested: ConnectionTest?
    /// Whether the jump host's dialog is up.
    @State private var pickingJump = false
    /// Whether the startup snippet's dialog is up.
    @State private var pickingStartup = false

    @FocusState private var focus: Field?

    private enum Field: Hashable { case name, address, port }

    /// The two panes. **A sidebar since 2026-12-10**, at the owner's word,
    /// where these were a segmented control over the form.
    private enum Pane: String, Hashable, Identifiable, CaseIterable {
        case general, advanced
        var id: String { rawValue }
        var title: String { self == .general ? "General" : "Advanced" }
        /// What each pane is about, not what ssh calls it.
        var symbol: String { self == .general ? "desktopcomputer" : "slider.horizontal.3" }
    }

    /// Closes the window this editor is in — what Cancel, a save and a
    /// delete all end with. A sheet had `dismiss` for this; a window made by
    /// a controller of its own does not answer to it.
    let close: () -> Void

    init(store: HostStore, host: Host, close: @escaping () -> Void) {
        self.store = store
        self.close = close
        _host = State(initialValue: host)
        _suggestedName = State(initialValue: Naming.suggest(
            avoiding: store.snapshot.hosts.map(\.name) + store.allTags))
        _tagText = State(initialValue: Tags.text(host.tags))
        _optionsText = State(initialValue: host.sshOptions.joined(separator: "\n"))
    }

    private var isNew: Bool { host.id.isEmpty }

    /// Which pane is up.
    private var pane: Pane { picked ?? .general }

    /// How wide the pane list is. Two rows do not need more, and the form
    /// beside it is what the window's width is for.
    nonisolated static let sidebar: CGFloat = 180

    /// Whether the pane shows the command: once there is an address to put
    /// in it, since `ssh ''` for an empty form says nothing anyone needs.
    private var showsCommand: Bool {
        !preview.argv.isEmpty && !host.addr.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Where the user this host logs in as comes from, said beside the User
    /// row as the key's is beside its own (`UserField.caption`).
    private var userFrom: String? {
        UserField.caption(
            typed: host.user, picked: store.identity(host.identityId),
            from: preview.effective.userFrom)
    }

    /// What the window opens at.
    ///
    /// **650 since 2026-12-10, at the owner's word that the window was too
    /// big** — and it is the first number here that is deliberately *not*
    /// the worst case. 770 was measured as a sheet, with the worst case
    /// seeded: a jump host only ssh knows beside a key kept off `~/.ssh`,
    /// both rows drawn two controls tall, which `window-check.sh` reads at
    /// about 52 points over an ordinary host's General. Everything since has
    /// cancelled out — a sidebar costs no height where the segmented control
    /// cost 38, one section fewer saves about 37, the title left the content
    /// for the bar and the bar took its band back as a safe area — so the
    /// arithmetic still lands on about 700 for the worst case, and 650 is
    /// that less the worst case's own allowance.
    ///
    /// **676 since 2026-12-11**, where it was 650. The destination became
    /// two rows that day at the owner's word — Address, and Port under it —
    /// and the fit arm answered `General form 516 SCROLLS short by 20 pane
    /// 549` against the worst-case seeding, Advanced still fitting because
    /// the new row is on General. 650 + 20 is 670, and 676 leaves the six
    /// this project allows against the thumb reading's own rounding. **A row
    /// cost 26 points here, not the ~41 a row was taken to cost**, which is
    /// one more reason not to price one by arithmetic.
    ///
    /// **This replaces a claim the arm had already falsified.** It used to
    /// say that a host with both of the two-control rows open scrolls, that
    /// this was "the trade the owner asked for", and that the fit arm "has
    /// never been driven against any of this". It was driven on 2026-12-10
    /// and twice on 2026-12-11: at 650 both panes read `fits` on the worst
    /// case — a jump host only ssh knows beside a key kept off `~/.ssh` —
    /// so no trade was ever spent, and the standing rule that neither pane
    /// scrolls held until the extra row broke it. It holds again at 676,
    /// driven rather than argued.
    nonisolated static let opening: CGFloat = 676

    /// Stands for "one that does not exist yet" in the group picker. Not an
    /// id anything could have: ids are hex.
    private static let newGroup = "\u{1}new-group"
    private var makingGroup: Bool { host.groupId == Self.newGroup }

    /// The host as it would be filed: a group still to be made passes
    /// nothing down of its own, so what reaches the host is its parent's.
    private var filed: Host {
        var filed = host
        if makingGroup { filed.groupId = newGroupParent }
        return filed
    }

    /// The host as Add would write it: a **new** host nobody named takes the
    /// name the field is showing. Only a new one — clearing the name of a
    /// host that has one leaves Save greyed with "A host needs a name.",
    /// where renaming db-01 to `amber-otter` because somebody selected all
    /// and pressed delete would be a surprise nobody asked for.
    private var named: Host {
        var named = filed
        if isNew, named.name.trimmingCharacters(in: .whitespaces).isEmpty {
            named.name = suggestedName
        }
        return named
    }

    var body: some View {
        VStack(spacing: 0) {
            // **A `NavigationSplitView` rather than an `HStack`, so the
            // window's title stands over the form** (2026-12-11, at the
            // owner's word). macOS draws a window title at the leading edge
            // of the titlebar, and with `.fullSizeContentView` that edge is
            // this editor's 180pt pane list — so "New Host" sat over the
            // panes while the form's own top band stood empty.
            //
            // **Measured in a probe of this window's exact shape**, since
            // where macOS puts a title is not something to reason about: as
            // an `HStack` it draws at **x=82**, inside the 0–180 the sidebar
            // holds, and as a split view with the title on the detail column
            // at **x=198**, past the divider. What moves it is the tracking
            // separator in the toolbar SwiftUI gives a split view, and that
            // is also where the sidebar toggle comes from — `.toolbar(
            // removing: .sidebarToggle)` takes the whole toolbar with it and
            // the title goes back to **x=157**, over the panes again. So the
            // toggle is the price of the title's position, and it is the
            // platform's own: the way back from a collapsed sidebar is the
            // same button, in the titlebar, as it is in Mail and Finder.
            NavigationSplitView(columnVisibility: $columns) {
                panes
            } detail: {
                VStack(spacing: 0) {
                    header
                    // SwiftUI's Group: the model has one of its own.
                    SwiftUI.Group {
                        switch pane {
                        case .general: general
                        case .advanced: advanced
                        }
                    }
                }
                // **At least what it always was.** Every field in here was
                // measured in a 560pt form — the captions' column, the room
                // kept for a field's menu, where the fields end — so that is
                // the floor, and a wider window gives the room to the form
                // rather than to anything else.
                .frame(minWidth: DialogSize.medium, maxWidth: .infinity, maxHeight: .infinity)
                // **The title goes on the detail column, not on the root.**
                // On the root it is still the window's title and still drawn
                // over the sidebar; the column it is attached to is what the
                // separator reads to place it. It is the window's title
                // either way — an `NSHostingController` bridges it, so
                // SwiftUI owns it and anything the controller assigns is
                // wiped to nothing, which is why this window drew no title
                // at all for one build — and it names the record, following
                // the Name field, since what the window is about is whatever
                // is being typed into it.
                .navigationTitle(host.name.isEmpty ? (isNew ? "New Host" : "Host") : host.name)
            }
            .navigationSplitViewStyle(.balanced)
            Divider()
            footer
        }
        // **One height for both tabs, and it is the window's.** As a sheet
        // this was drawn at the taller tab's height on both, because a sheet
        // is centred on its window and one that changed height with the tab
        // moved the tab control under the pointer. In a window the height is
        // the window's own, so a tab cannot move anything — what the taller
        // tab needs is what the window **opens** at (`opening`, above).
        //
        // **770 since 2026-12-09, measured against the worst case for the
        // first time.** A row whose pop-up has Other… under it is drawn
        // **two controls tall**, and this form has two such rows: the jump
        // host since 2026-12-07 and the Key row since 2026-12-09. With a
        // jump host only ssh knows and a key kept off `~/.ssh`, General came
        // back `form 573 SCROLLS short by 46` at 718 — so 718 + 46 is 764,
        // and 770 leaves six against the rounding in that read. Advanced is
        // unaffected, fitting at the same 573: neither of its rows can
        // double.
        //
        // **718 held only because nothing had ever opened the worst case.**
        // `window-check.sh` seeded three hosts with no jump host at all and
        // one key that `~/.ssh` really holds, so its fit arm measured the
        // **shortest** shape this form takes and reported that it fits —
        // through the jump pop-up of 2026-12-07, which cost 23pt, and the
        // Key pop-up of 2026-12-09, which took it to 46. It seeds both on
        // every record now, so the number above is that arm's own reading
        // rather than a hand measurement.
        //
        // 718 was itself 765 less the 124 the command's box and its spacing
        // took at `commandRoom` — the room the form was **guaranteed** under
        // the old layout, 492, which it fit in with about 28pt to spare. So
        // the form keeps exactly the tuning six months of measurement bought
        // it, and the points the box used went to the pane beside rather
        // than being handed to the form as a band of nothing. The history of
        // 600 → 650 → 736 → 741 → 724 → 765 → 718 → 770, and of the
        // rationing that went with it, is in `docs/notes/window.md`.
        //
        // **And no sheet could be given 770.** 1106×720, the host window's
        // own default, leaves 668 below its toolbar and the README's
        // 1220×798 leaves 746, so in the worst case General scrolled
        // wherever it was opened — against the rule that neither tab of
        // either editor ever scrolls. That is what took this editor out of
        // the sheet. **So there is no frame here any more**: the window's
        // size is the form's room, it opens at what the form needs, and
        // shrinking it past that scrolls the form, which has a scroll bar to
        // say so.
        .onChange(of: previewKey) { tested = nil }
        .task(id: previewKey) {
            // Its own palette left out, so what the preview inherits is what
            // inheriting would give — `HostDetailView.inheriting`.
            var asTyped = HostDetailView.inheriting(filed)
            asTyped.sshOptions = SSHOptionsField.parse(optionsText)
            // Its own password left out too, so the preview says whose would
            // reach it from above — for the Password row's caption.
            asTyped.hasPassword = false
            preview = await store.preview(of: asTyped)
        }
        .onAppear { if isNew { focus = .name } }
        // **Escape leaves, and this is the belt beside the braces.** Cancel
        // carries `.cancelAction`, which is Escape, and in a sheet that is
        // the whole of it; in a window it depends on the key equivalent
        // reaching `performKeyEquivalent` before anything else wants it.
        // Both do the same thing, so whichever fires first is the right
        // answer — the hazard the app records about two controls holding one
        // key is two *different* actions, not one action twice. Which of the
        // two actually fires here has not been read off a running copy.
        .onExitCommand { close() }
        // The same two dialogs the group editor opens, so one row behaves
        // one way wherever it is drawn. `preview.effective` is what the
        // resolver gives this host as typed, which is where the inherited
        // value and its source come from.
        .sheet(isPresented: $pickingJump) {
            JumpHostSheet(
                text: $host.proxyJump,
                hosts: otherHosts,
                store: store,
                subject: host.name,
                about: "This host connects through it.",
                inheriting: preview.effective.proxyJump,
                inheritingFrom: preview.effective.proxyJumpFrom)
        }
        .sheet(isPresented: $pickingStartup) {
            StartupSnippetSheet(
                choice: $host.startupId,
                snippets: store.snippetsByName,
                subject: host.name,
                about: "Typed as soon as this host connects.",
                inherited: fromAbove.startup,
                inheritedFrom: fromAbove.startupFrom,
                inheritedOptsOut: Snippets.optsOut(fromAbove.startupId))
        }
        .confirmationDialog(
            "Delete \(host.name)?", isPresented: $confirmingDelete, titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                Task {
                    await store.delete(host)
                    close()
                }
            }
        } message: {
            Text(store.deletionWarning(for: host))
        }
    }

    // MARK: the parts

    /// The two panes, as a list beside the form — the Settings window's own
    /// shape, pinned to a width rather than draggable, since there is nothing
    /// here worth resizing.
    ///
    /// **Nothing marks Advanced any more**, at the owner's word
    /// (2026-12-11), as nothing marks the group editor's. The footer already
    /// says what is wrong, in orange, whichever pane is shown, so the mark
    /// said a second time what was never hidden. The history is worth
    /// keeping for its own sake: as a *segment* that mark had to be a
    /// **character**, since a segmented picker takes a label string and an
    /// interpolated `Image` collapses to U+FFFC — which drew nothing for a
    /// year — and a list row could draw a real symbol, which it did for a
    /// day.
    private var panes: some View {
        List(selection: $picked) {
            ForEach(Pane.allCases) { pane in
                Label(pane.title, systemImage: pane.symbol)
                    .tag(pane)
            }
        }
        .listStyle(.sidebar)
        // **The column's width, not a frame on the list.** Inside a split
        // view a frame sizes the view and leaves the column sizing itself,
        // and it is the column the toolbar's separator tracks — pinned this
        // way the probe read the sidebar at exactly 180 with the divider at
        // 179.5, which is what puts the title at 198.
        .navigationSplitViewColumnWidth(Self.sidebar)
    }

    /// What you call it, how to reach it, and where you file it.
    private var general: some View {
        Form {
            // No header: these two are what the dialog is about, and a title
            // above them would only name the thing you are already looking at.
            Section {
                LabeledContent {
                    // A **proposal**, not an example: left empty, this is
                    // what the host is called (`Naming`). On a host that
                    // already has a name there is nothing to propose, so
                    // the field shows no placeholder and Save says it needs
                    // one.
                    TextField("", text: $host.name,
                              prompt: isNew ? Text(suggestedName) : nil)
                        .editorField()
                        .focused($focus, equals: .name)
                } label: {
                    Text("Name")
                }
                LabeledContent {
                    TextField("", text: $host.addr, prompt: Text("10.0.0.1"))
                        .editorField()
                        .focused($focus, equals: .address)
                } label: {
                    Text("Address")
                }
                LabeledContent {
                    // Empty rather than 0 for "whatever ssh does", which is
                    // 22: a port of nought is not a port, and showing one
                    // invites somebody to correct it.
                    TextField("", text: portText, prompt: Text("22"))
                        .editorField()
                        .focused($focus, equals: .port)
                } label: {
                    Text("Port")
                }
            LabeledContent("Group") {
                VStack(alignment: .trailing, spacing: 6) {
                    Picker("", selection: $host.groupId) {
                        Text("Ungrouped").tag("")
                        ForEach(store.snapshot.groups) { group in
                            Text(store.path(of: group)).tag(group.id)
                        }
                        Divider()
                        Text(newGroupTitle).tag(Self.newGroup)
                    }
                    .labelsHidden()
                    .onChange(of: host.groupId) { was, now in
                        if now == Self.newGroup, was != Self.newGroup { newGroupParent = was }
                    }
                    // The new group's name under the menu naming where it
                    // goes, in the row, not one of its own: a Called row
                    // scrolled the form at the window's default size.
                    // The group editor's example, never a group already
                    // there: "Production" sat under a menu listing it.
                    if makingGroup {
                        TextField("", text: $newGroupName, prompt: Text(
                            GroupEditorSheet.nameExample(
                                avoiding: store.snapshot.groups.map(\.name))))
                            .editorField()
                            .frame(maxWidth: .infinity)
                            .accessibilityLabel("Name of the new group")
                    }
                }
            }
            LabeledContent("Tags") {
                TagField(text: $tagText, typing: $tagTyping, known: store.allTags)
            }
            }

            Section("Connect with") {
                // First, because it fills in the three rows under it.
                identityRow
                // Then who logs in, which an identity supplies where this is
                // left empty.
                userRow
                logsInWithRow
                // One or the other, at the owner's word (2026-12-07), where
                // both reached a connection and ssh tried them in turn. The
                // hidden one keeps what was typed in it.
                if host.logsInWith == .key {
                    row("Key", from: preview.effective.keyPathFrom, set: host.keyPath) {
                        // A pop-up of the keys on this Mac with Other… under
                        // it, as the Identities dialog has it and for the
                        // same reason: the field it replaced had a *guess*
                        // for a placeholder — `~/.ssh/id_ed25519` and two
                        // more by name — where nothing here had ever looked
                        // at what this Mac actually holds. Other… keeps a
                        // path this app cannot discover, which is the third
                        // case `JumpHostPicker` exists for.
                        KeyPicker(
                            path: $host.keyPath, found: SSHKeys.found(),
                            prompt: shown(preview.effective.keyPath,
                                          Self.keyExample(avoiding: keysInList)),
                            aligned: .trailing)
                    }
                } else {
                    passwordRow
                }
                row("Jump host", from: preview.effective.proxyJumpFrom,
                    set: host.proxyJump) {
                    jumpField
                }
            }

        }
        .formStyle(.grouped)
        .labeledContentStyle(EditorRowStyle())
    }

    /// What happens once you are on the host.
    private var advanced: some View {
        let above = fromAbove
        return Form {
            Section("Once connected") {
                // Chosen by looking at it, as everywhere a palette is.
                LabeledContent("Colours") {
                    PaletteChoice(
                        chosen: host.theme, inherited: inheritedTheme,
                        inheritedPalette: TerminalSession.palette(named: preview.effective.theme),
                        onChoose: { host.theme = $0 })
                }
                LabeledContent("Agent forwarding") {
                    AgentSwitch(choice: $host.forwardAgent,
                                inherited: above.forwardAgent,
                                from: above.forwardAgentFrom)
                }
                FieldHelp(FieldHelpText.agentForwarding)
                // On Advanced rather than General, by this tab's own line:
                // General is what you call the host, how to reach it and
                // where you file it, and a script that runs once you are on
                // it is the other thing.
                startupRow(above)
                FieldHelp(FieldHelpText.startupSnippet)
            }

            // No section header: the field writes its own label, and the two
            // stacked read "ssh options" twice — as the group editor learned.
            Section {
                SSHOptionsField(text: $optionsText)
            }
        }
        .formStyle(.grouped)
        .labeledContentStyle(EditorRowStyle())
    }

    /// Which identity it logs in as, above the three rows it fills in.
    private var identityRow: some View {
        LabeledContent("Identity") {
            IdentityRow(
                identityId: $host.identityId, user: $host.user,
                identities: store.identitiesByName)
        }
    }

    /// Who it logs in as, on a line of its own above the key, with where an
    /// inherited user comes from beside it, as the key's says. An identity
    /// picked in the row above fills this in, and says so in that caption.
    /// How it proves who it is: a key on disk or a password, never both.
    ///
    /// **Segmented, and hanging at the trailing edge.** Two named answers
    /// get a segmented control here — the shape agent forwarding was given up
    /// for — and it is pinned with `.fixedSize()` before the frame, because a
    /// segmented control will not stretch and `maxWidth: .infinity` alone
    /// centres it, which is what left the Identities window's own copy of
    /// this row lined up with nothing. It asked for `.leading` until
    /// 2026-12-10, where every other control in these rows ends at the
    /// right; it is **Credential** now, one word, at the owner's word the
    /// same day.
    ///
    /// The row it hides keeps what was typed in it, so switching back
    /// restores it; what changes is only what reaches a connection
    /// (`Host.keyGiven`).
    private var logsInWithRow: some View {
        LabeledContent("Credential") {
            Picker("", selection: $host.logsInWith) {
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

    private var userRow: some View {
        LabeledContent("Username") {
            // On the field's baseline, as `row` sets its rows.
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                UserField(
                    user: $host.user,
                    prompt: shown(preview.effective.user, Self.userExample(avoiding: usersInList)))
                if let userFrom {
                    FromCaption(
                        from: userFrom, among: shownFroms,
                        help: "Inherited from \(userFrom). Type a user or pick an identity "
                            + "to set it on this host.")
                }
            }
        }
    }

    /// The host's own password (`PasswordField`), with whose reaches it
    /// from above said beside it — a group's, or an identity's — as the key's
    /// is said beside the key.
    private var passwordRow: some View {
        LabeledContent("Password") {
            // On the field's baseline, as `row` sets its rows.
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                PasswordField(
                    typed: $passwordTyped, forgetting: $forgettingPassword,
                    keeps: host.hasPassword, inherited: preview.effective.hasPassword)
                if let passwordFrom {
                    FromCaption(
                        from: passwordFrom, among: shownFroms,
                        help: "Kept for \(passwordFrom) in this Mac's keychain. Type one here to "
                            + "keep this host's own.")
                }
            }
        }
    }

    /// Where the password that would reach this host comes from, while it
    /// has none of its own in play (`PasswordField.namesSource`).
    private var passwordFrom: String? {
        guard PasswordField.namesSource(typed: passwordTyped, keeps: host.hasPassword),
              preview.effective.hasPassword else { return nil }
        return Self.shownFrom(preview.effective.passwordFrom, set: "")
    }

    /// A field with where its value came from beside it.
    ///
    /// Only when this host sets nothing itself: then what is on screen belongs
    /// to a group, and saying so out loud beats leaving it to a grey
    /// placeholder nobody reads.
    @ViewBuilder
    private func row(
        _ title: String, from: String, set: String, picking jump: Binding<String>? = nil,
        @ViewBuilder content: () -> some View
    ) -> some View {
        LabeledContent(title) {
            // On the field's baseline, which is where the form sets the
            // label: centred, the stack's baseline was the caption's, and
            // the label stood 1.5pt above the field's words.
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                // **The menu's room is kept only where a menu stands in
                // it**, since 2026-12-10 and at the owner's word. It used to
                // be kept beside every field in these rows, on the reasoning
                // that the *fields* then ended at one edge with the menus
                // beyond them — and what that did was leave the rows with no
                // menu, the Key row here, ending 42 points short of every
                // other control in the form: a pop-up or a field in a row
                // the helper does not draw ends at the trailing edge, and
                // this one stopped a menu's width before it. One edge is the
                // row's trailing edge, and the last thing in a row reaches
                // it, menu or not.
                HStack(spacing: 6) {
                    content()
                    if let jump {
                        FieldMenu.room.overlay(alignment: .trailing) {
                            JumpHostMenu(text: jump, hosts: otherHosts)
                        }
                    }
                }
                if let from = Self.shownFrom(from, set: set) {
                    // "from Production", as the group editor and the
                    // inspector say it: the name alone read as a value.
                    FromCaption(from: from, among: shownFroms,
                                help: "Inherited from \(from). Type here to set it on this host.")
                }
            }
        }
    }

    /// Where a row's value comes from, said beside it only while this host
    /// sets nothing there itself.
    private static func shownFrom(_ from: String, set: String) -> String? {
        set.trimmingCharacters(in: .whitespaces).isEmpty && !from.isEmpty && from != "itself"
            ? from : nil
    }

    /// What the captions beside the fields say, every row's, for the column
    /// they stand in.
    private var shownFroms: [String] {
        [
            userFrom,
            Self.shownFrom(preview.effective.keyPathFrom, set: host.keyPath),
            passwordFrom,
            Self.shownFrom(preview.effective.proxyJumpFrom, set: host.proxyJump),
        ].compactMap { $0 }
    }

    /// What a field would be if left empty.
    ///
    /// The inherited value when there is one, and otherwise an example of what
    /// belongs there. A dash sat in the field looking like a value somebody
    /// had chosen.
    private func shown(_ value: String, _ example: String) -> String {
        value.isEmpty ? example : value
    }

    /// The jump field's example — here and in the group editor — never a
    /// host in the list, its own name included: on bastion's own editor
    /// "bastion" read as bastion going through itself, which saving refuses,
    /// and in Production's group editor, bastion filed there, as Production
    /// going through it.
    nonisolated static func jumpExample(avoiding names: [String]) -> String {
        let taken = Set(names.map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
        return ["bastion", "gateway", "jumpbox"].first { !taken.contains($0) } ?? "jumphost"
    }

    /// The name field's example, never a host's name or a tag the list
    /// already has: "web" sat in New Host's name over a list with three
    /// hosts tagged web, the one example nothing checked.
    /// The user field's example — here and in the group editor — never a
    /// user the list already logs in as: "deploy", Production's, sat grey in
    /// a field that inherits nothing, as if it came from somewhere.
    nonisolated static func userExample(avoiding users: [String]) -> String {
        let taken = Set(users.map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
        return ["deploy", "ubuntu", "admin"].first { !taken.contains($0) } ?? "you"
    }

    /// The key field's example — here and in the group editor — never a key
    /// the list already logs in with, however it was spelled: "~/.ssh/
    /// id_ed25519", Production's, sat grey in a new host's field that
    /// inherited nothing, as if it came from somewhere. A path is settled
    /// before it is compared, tilde expanded and `.pub` dropped.
    nonisolated static func keyExample(avoiding keys: [String]) -> String {
        let taken = Set(keys.map(settledKey))
        return ["~/.ssh/id_ed25519", "~/.ssh/id_ecdsa", "~/.ssh/id_rsa"]
            .first { !taken.contains(settledKey($0)) } ?? "~/.ssh/key"
    }

    /// A key path as it is meant, for comparing: tilde expanded, `.pub`
    /// dropped, spaces trimmed.
    nonisolated static func settledKey(_ path: String) -> String {
        var settled = path.trimmingCharacters(in: .whitespaces)
        if settled == "~" || settled.hasPrefix("~/") {
            settled = NSHomeDirectory() + settled.dropFirst()
        }
        if settled.hasSuffix(".pub") { settled.removeLast(4) }
        return settled
    }

    /// Every key the list names, hosts' and groups', for `keyExample`.
    private var keysInList: [String] {
        store.snapshot.hosts.map(\.keyPath) + store.snapshot.groups.map(\.keyPath)
            + store.snapshot.identities.map(\.keyPath)
    }

    /// Every user the list names, hosts' and groups', for `userExample`.
    private var usersInList: [String] {
        store.snapshot.hosts.map(\.user) + store.snapshot.groups.map(\.user)
            + store.snapshot.identities.map(\.user)
    }


    /// The line above the form saying where empty fields get their values.
    ///
    /// **The record's name is not drawn here**, since 2026-12-10 and at the
    /// owner's word: it is the **window's title**, drawn by macOS in the bar
    /// as the Settings window's is. It was in the content for a few hours
    /// that day and went through three sizes there — a headline, then a
    /// 22-point pane title — and what settled it is that a window title is
    /// what macOS already draws, in one place, at the size this platform
    /// draws titles at.
    ///
    /// So what is left is the sentence, which is about the **form** rather
    /// than about the record, and reads as its first line.
    private var header: some View {
        Text(isNew
            ? "Anything left empty is taken from the group it is filed under."
            : "Empty fields come from the group above; the hints say which.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 8)
    }

    /// The jump host is one of your own hosts by name, so the names are
    /// offered — but it stays a field, because `user@bastion.example.com` is
    /// something ssh understands and the list cannot.
    /// **A dialog since 2026-12-11**, at the owner's word, where it was a
    /// pop-up with Other… under it: the group editor took one on 2026-12-10
    /// and the two editors are one shape again. Drawn as the Colours row is —
    /// the words with `MenuArrows` on a plain button — which is also what
    /// takes this row from two controls tall to one, since Other… moved
    /// inside the dialog.
    private var jumpField: some View {
        let shownJump = JumpHostList.rowValue(
            own: host.proxyJump, inherited: preview.effective.proxyJump)
        return Button { pickingJump = true } label: {
            HStack(spacing: 7) {
                Text(shownJump)
                    .foregroundStyle(
                        host.proxyJump.trimmingCharacters(in: .whitespaces).isEmpty
                            ? Color.secondary : Color.primary)
                MenuArrows()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .help("Pick one of your hosts, or a machine only ssh knows")
        .accessibilityLabel("Jump host: \(shownJump)")
    }

    /// What this host types on connecting, picked from the same dialog the
    /// group editor opens.
    private func startupRow(_ above: FromAbove) -> some View {
        let shownStartup = StartupList.shown(
            choice: host.startupId, snippets: store.snippetsByName,
            inherited: above.startup, inheritedFrom: above.startupFrom,
            inheritedOptsOut: Snippets.optsOut(above.startupId))
        return LabeledContent("Startup snippet") {
            Button { pickingStartup = true } label: {
                HStack(spacing: 7) {
                    Text(shownStartup)
                        .foregroundStyle(
                            host.startupId.isEmpty ? Color.secondary : Color.primary)
                    MenuArrows()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .help("Pick one of your snippets, or say this host runs nothing")
            .accessibilityLabel("Startup snippet: \(shownStartup)")
        }
    }

    /// Runs one, against the host as the form has it.    /// Runs one, against the host as the form has it.
    private func test() {
        testing = true
        tested = nil
        Task {
            let out = await store.test(filed)
            testing = false
            tested = out
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let saveFailure {
                Label(saveFailure, systemImage: "xmark.octagon")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            // Both, not one or the other. The command used to be replaced by
            // the problem, which took the thing away exactly when you wanted
            // to look at what was wrong with it. Said quietly on a new host
            // nobody has typed into, where it used to be left out: Add sat
            // greyed with no reason given, while New Group gave one.
            if let shownProblem {
                Label(shownProblem, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(Color.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            // A rename takes the jump fields that name the host along, which
            // is worth knowing before Save rather than finding them changed.
            if let renameNote = store.renameNote(for: host) {
                Label(renameNote, systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 8) {
                moreMenu
                Button("Test connection") { test() }
                    .disabled(!showsCommand || testing)
                if testing { ProgressView().controlSize(.small) }
                verdict
                Spacer(minLength: 8)
                Button("Cancel") { close() }
                    .keyboardShortcut(.cancelAction)
                Button(isNew ? "Add" : "Save") { save() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(problem != nil || saving)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    /// What the footer holds besides committing and abandoning, at the
    /// owner's word (2026-12-10): the command, which the pane beside the
    /// form used to show, and Delete, which stood beside Cancel.
    ///
    /// **It says More rather than drawing an ellipsis**, and its Delete has
    /// no ellipsis of its own, because that is what the Identities and
    /// Snippets footers already say — one shape in the app, decided there.
    private var moreMenu: some View {
        Menu("More") {
            Button("Copy as ssh Command") { copyCommand() }
                .disabled(!showsCommand)
            if !isNew {
                Divider()
                Button("Delete", role: .destructive) { confirmingDelete = true }
            }
        }
        .menuStyle(.automatic)
        .fixedSize()
        .help("More actions")
    }

    /// What the last test came to, beside the button that ran it.
    ///
    /// **Short here, whole in the popover.** The line is
    /// `ConnectionTest.headline`, the same words the pane drew, held to one
    /// line because a footer is a row; what it means and what ssh actually
    /// said are behind the info button, which is the expansion the
    /// truncation rule asks for rather than a tooltip nobody finds.
    @ViewBuilder private var verdict: some View {
        if let tested {
            HStack(spacing: 5) {
                Image(systemName: tested.outcome == .reached
                    ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(Self.tint(of: tested.outcome))
                Text(tested.headline(host: named.name))
                    .lineLimit(1)
                Button { showingVerdict = true } label: {
                    Image(systemName: "info.circle")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("What happened")
                .popover(isPresented: $showingVerdict, arrowEdge: .top) { verdictDetail }
            }
            .font(.callout)
        }
    }

    /// Red for a refusal, orange for the one that wants a person, green for
    /// a connection reached — and never colour alone: each carries its own
    /// symbol above, and the words say it too.
    nonisolated static func tint(of outcome: ConnectionTest.Outcome) -> Color {
        switch outcome {
        case .reached: return .green
        case .needsTerminal: return .orange
        case .refused, .failed: return .red
        }
    }

    private var verdictDetail: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let tested {
                Text(tested.headline(host: named.name))
                    .font(.callout)
                    .fontWeight(.semibold)
                    .foregroundStyle(tested.outcome == .reached ? Color.primary
                        : Self.tint(of: tested.outcome))
                if let detail = tested.detail {
                    Text(detail).font(.callout)
                }
                // ssh's own words, always, as every other card in this app
                // shows them: what it meant is this app's reading, and the
                // line is the thing somebody can search for.
                if !tested.said.isEmpty {
                    Text(tested.said)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(14)
        .frame(width: 320)
    }

    /// The line the window would run, onto the pasteboard — the quoted one,
    /// as the inspector's own Copy gives it.
    private func copyCommand() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(preview.command, forType: .string)
    }

    // MARK: what the form says

    /// The port as text, because the field has to be able to be empty — which
    /// a number cannot be.
    private var portText: Binding<String> {
        Binding(
            get: { host.port == 0 ? "" : String(host.port) },
            set: { typed in
                let digits = typed.filter(\.isNumber)
                host.port = Int(digits) ?? 0
            })
    }

    private var otherHosts: [Host] {
        store.snapshot.hosts
            .filter { $0.id != host.id }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Recomputed whenever something that could change what is inherited
    /// changes — the group, and the fields that stop a value
    /// being inherited at all.
    private var previewKey: String {
        [host.groupId, newGroupParent, host.user, host.keyPath, host.identityId,
         host.proxyJump, host.addr, String(host.port), optionsText,
         host.forwardAgent.map(String.init) ?? "-"].joined(separator: "\u{2}")
    }

    /// A new host nobody has typed into yet, which is told what it needs but
    /// not warned: a warning that a host needs a name, before anyone has had
    /// the chance to give it one, is nagging.
    /// What the footer says, which is **only what is wrong**: a name already
    /// taken, a port out of range, an ssh option that will not parse.
    ///
    /// **What is merely not filled in is not said**, at the owner's word
    /// (2026-12-10). "A host needs an address." was a sentence about a row
    /// you are looking at, next to an Add that is already greyed; the name
    /// cannot be missing at all now, since an empty one takes the one the
    /// field proposes. That reverses "a greyed Add says why from the start"
    /// **for this editor only** — the group editor and the two manager
    /// dialogs keep it, a dialog of one field with nothing under it being
    /// a greyed button and no reason anywhere.
    private var shownProblem: String? {
        guard let problem else { return nil }
        if makingGroup, newGroupName.trimmingCharacters(in: .whitespaces).isEmpty {
            return nil
        }
        return Validation.needs(named) == nil ? problem : nil
    }

    /// The Group menu's last item, saying where a group made there lands —
    /// where the host is filed — as File's New Group Inside Production…
    /// says where its own does; chosen, the menu goes on saying it. A
    /// caption under the name said it too, and cost the form a line it did
    /// not have at the window's default size.
    private var newGroupTitle: String {
        guard let parent = store.group(makingGroup ? newGroupParent : host.groupId)
        else { return "New group…" }
        return "New group inside \(store.path(of: parent))…"
    }

    /// What stops this being saved, in one line. The rules are the engine's:
    /// they are about the host, not about this dialog.
    private var problem: String? {
        if makingGroup {
            if let said = Validation.problem(
                with: Group(name: newGroupName, parentId: newGroupParent),
                among: store.snapshot.groups) {
                return said
            }
        }
        var asSaved = named
        asSaved.sshOptions = SSHOptionsField.parse(optionsText)
        return Validation.problem(with: asSaved, among: store.snapshot.hosts)
    }

    /// What the groups above say about the agent, for the "leave it to them"
    /// row — so choosing it is a decision rather than a shrug. Read off the
    /// groups, not the preview, which has this host's own choice in it.
    /// What this host's groups give it, read off the groups rather than off
    /// the preview, which has the host's own choices folded into it: an
    /// inherit row read off that names the host's own.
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
            of: filed, among: store.snapshot.groups, identities: store.snapshot.identities,
            snippets: store.snapshot.snippets)
    }

    /// What the terminal would come up in if this host chose nothing: the
    /// nearest group that names a palette, or the one in Settings.
    private var inheritedTheme: String { preview.effective.inheritedPalette }


    private func save() {
        saving = true
        saveFailure = nil
        host.name = host.name.trimmingCharacters(in: .whitespaces)
        host.addr = host.addr.trimmingCharacters(in: .whitespaces)
        if isNew, host.name.trimmingCharacters(in: .whitespaces).isEmpty {
            host.name = suggestedName
        }
        host.sshOptions = SSHOptionsField.parse(optionsText)
        host.tags = Tags.saved(tagText, typing: tagTyping)
        Task {
            // The group first, so the host has somewhere to be filed.
            if makingGroup {
                guard let group = await store.save(
                    Group(name: newGroupName, parentId: newGroupParent)) else {
                    return refused()
                }
                host.groupId = group.id
            }
            guard await store.save(host, password: PasswordField.change(
                typed: passwordTyped, forgetting: forgettingPassword)) != nil
            else { return refused() }
            saving = false
            close()
        }
    }

    /// A save the store refused keeps the editor open with what was typed,
    /// and says why here. It used to close regardless, and the edits went with
    /// it. The window's own alert is cleared, or it would say the same thing
    /// again once the editor closes.
    private func refused() {
        saveFailure = store.lastError ?? "This host could not be saved."
        store.clearError()
        saving = false
    }
}

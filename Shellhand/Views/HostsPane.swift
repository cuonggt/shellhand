import SwiftUI

/// The pane beside the sidebar with nothing picked, and with a group picked.
///
/// The sidebar is narrow: a row there has room for a name and a destination,
/// middle-truncated. This is the same list with room to breathe — the groups
/// with what is filed under each, and the hosts with their destination, their
/// group and their tags beside one another.
///
/// Picking anything here selects it in the sidebar rather than navigating
/// somewhere of its own, so there are never two ideas about what is selected.
/// A group picked here is only selected — the pane stays, so the arrows walk
/// past it — and two clicks or ⏎ open it, the same view one level down. It
/// used to open on any pick, which replaced the list under the highlight.
struct HostsPane: View {
    let store: HostStore
    /// The mark each host's sessions earn it, by host id
    /// (`Panes.liveMarks`). Worked out once for the list rather than per row.
    var live: [String: SessionStatus] = [:]
    /// Whose contents to show, or nil for the whole list.
    let group: Group?
    /// What is selected, so a row can look it. The pane used to be replaced
    /// by the selected host's details, so nothing here ever had to show a
    /// selection; now the list stays and the highlight is the only thing
    /// saying which host the inspector is describing.
    let selection: Selection?
    let onPick: (Selection) -> Void
    let onConnect: (Host) -> Void
    let onEditGroup: (Group) -> Void
    /// For the row menu, which is the sidebar's — see `Views/RowMenu.swift`.
    let actions: AppActions
    /// What the sidebar's search field and tag bar hold. They narrow this
    /// list as well as the sidebar's: they used to narrow the sidebar alone,
    /// and the pane beside it went on listing every host.
    let search: String
    let tags: Set<String>
    /// Goes to a place: the whole list for "", a group otherwise.
    let onBrowse: (String) -> Void
    let onClearFilter: () -> Void

    private var narrowing: Bool { Browsing.narrowing(search: search, tags: tags) }

    /// How you like to read the list, so `@AppStorage` rather than
    /// `@SceneStorage`: it is about you, not about this window.
    ///
    /// **The key stays `libraryLayout`** though nothing is called Library any
    /// more: it is what every existing preference is stored under, and
    /// renaming it would quietly reset everybody's choice. Same reason
    /// `setFrameAutosaveName("FilesWindow")` must not change.
    ///
    /// For anything automated: `@AppStorage` is keyed by the bundle id and
    /// not by `--db`, so a run against a scratch store writes the real
    /// preference. Read it first and put it back.
    @AppStorage("libraryLayout") private var layout = HostsLayout.list

    /// How many cards `.adaptive` has settled on across the grid, which the
    /// arrow keys need and SwiftUI does not publish. Measured rather than
    /// assumed — see `gridWidth`.
    @State private var columns = 1

    /// How wide a host's row is in the list, every row alike, which decides
    /// the shape they all take (`Browsing.rowShape`).
    @State private var rowWidth: CGFloat = 0

    /// How far the pane's title and grid stand in: the inset list's own
    /// margin, so all three start on one edge.
    static let inset: CGFloat = 16

    /// The inset list's own margin above its first heading, measured, which
    /// the grid starts at too.
    static let listTop: CGFloat = 6.5

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Pinned rather than scrolling away with the rows: it carries the
            // layout picker and says which place this is, and both are wanted
            // while you are part-way down a long list.
            // 16pt in, where the inset list starts its headings and rows, so
            // the title, the list and the grid share one left edge. At 24 the
            // list stood 8pt left of "All Hosts", and padding the list in to
            // meet it took the rule under its first heading 8pt in from the
            // pane's edges with it.
            header
                .padding(.horizontal, Self.inset)
                .padding(.top, 24)
                .padding(.bottom, 14)

            if groups.isEmpty && hosts.isEmpty {
                empty
            } else if layout == .list {
                rows
            } else {
                grid
            }
        }
    }

    /// The selection as a binding, for `List`.
    ///
    /// A nil write — ⌘-clicking the selected row — is dropped rather than
    /// passed on: the inspector beside this has to be describing *something*,
    /// and "nothing selected" is a state you can only reach by deselecting,
    /// which nobody does on purpose. Writing an unchanged value through a
    /// `List` binding fires nothing at all, which is a trap recorded twice
    /// elsewhere in this app; nothing here leans on it, because the highlight
    /// is drawn from `selection` rather than from a change to it.
    private var picked: Binding<Selection?> {
        Binding(get: { selection }, set: { if let now = $0 { onPick(now) } })
    }

    /// List mode is a real `List(selection:)` rather than a column of
    /// buttons, which is what "selectable" has to mean: the highlight follows
    /// the selection, ↑ and ↓ walk the rows, and ⏎ connects. The buttons it
    /// replaces could be clicked and nothing else — no keyboard anywhere, and
    /// a row drew the same whether or not it was the one selected.
    private var rows: some View {
        let hosts = self.hosts
        // One shape for every row, from all of them, scrolled into sight or
        // not; before the rows are measured, the most a row can hold. And
        // one name column, as wide as the widest name (`Browsing.nameColumn`).
        let widths = hosts.map(measured)
        let column = Browsing.nameColumn(rows: widths)
        let shape = rowWidth > 0
            ? Browsing.rowShape(width: rowWidth, rows: widths)
            : .everything
        return List(selection: picked) {
            if !groups.isEmpty {
                // Groups inside a group as at the top. Inside is where a group
                // sits — its editor's row — and said of a group's children
                // here it meant the opposite.
                Section("Groups") {
                    ForEach(groups) { folder in
                        row(for: folder).tag(Selection.group(folder.id))
                    }
                }
            }
            if !hosts.isEmpty {
                Section("Hosts") {
                    ForEach(hosts) { host in
                        row(for: host, shape: shape, column: column)
                            .tag(Selection.host(host.id))
                            // **No double-click to connect here**, and
                            // the reason is worth the loss: a two-tap gesture
                            // has to wait out the system's double-click
                            // interval before it can tell one click from the
                            // first of a pair, so **every** selection pays
                            // that delay before the row lights up. Selecting
                            // is what this pane is for, and a convenience is
                            // not worth making the main gesture feel slow.
                            // Connecting is ⏎ here, ⌘↩ in the Host menu, and
                            // the Connect button in the inspector.
                    }
                }
            }
        }
        .listStyle(.inset)
        // **Double-click connects, and this is the way that does not cost
        // anything.** `primaryAction` is AppKit's own double-click action, so
        // the first click still selects immediately. A `TapGesture(count: 2)`
        // here instead made *every* single click wait out the system's
        // double-click interval before the row lit up — it shipped, a user
        // felt it at once, and it came straight back out.
        .contextMenu(forSelectionType: Selection.self) { items in
            rowMenu(for: items.first)
        } primaryAction: { items in
            open(items.first)
        }
        .focusEffectDisabled()
        // ⏎ as well as the Host menu's ⌘↩: in a list you have arrowed down,
        // Return is the key the hand reaches for, and the menu item is across
        // the screen. On a group it opens the group, which picking no longer
        // does.
        .onKeyPress(.return) { open(selection) }
    }

    /// What two clicks or ⏎ do: connect to a host, open a group.
    @discardableResult
    private func open(_ item: Selection?) -> KeyPress.Result {
        switch item {
        case let .host(id):
            guard let host = hosts.first(where: { $0.id == id }) else { return .ignored }
            onConnect(host)
        case let .group(id):
            onBrowse(id)
        // The pane tags no row with the root, so this is unreachable from
        // here; it is the sidebar's row.
        case .allHosts, nil:
            return .ignored
        }
        return .handled
    }

    /// Grid mode keeps its buttons — a `LazyVGrid` has no selection of its
    /// own — so the highlight is drawn by hand and the keyboard belongs to
    /// the list.
    private var grid: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if !groups.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        heading("Groups")
                        LazyVGrid(columns: cards, alignment: .leading, spacing: 10) {
                            ForEach(groups) { folder in
                                card(for: folder)
                            }
                        }
                    }
                }
                if !hosts.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        heading("Hosts")
                        LazyVGrid(columns: cards, alignment: .leading, spacing: 10) {
                            ForEach(hosts) { host in
                                card(for: host)
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { gridWidth }
            .padding(.horizontal, Self.inset)
            // Where the inset list puts its first heading, so it stays put as
            // the layout changes: it rose 6.5pt into the grid.
            .padding(.top, Self.listTop)
            .padding(.bottom, 24)
        }
        // A `LazyVGrid` has no selection and no keyboard of its own, so both
        // are hand-wired. Keys do reach it — that was worth checking before
        // writing any of this, since the alternative was a rule nothing could
        // use. Focus has to get here first, which a click does and Tab does.
        // Focusable for the keys, **not** to be outlined: a ring around the
        // whole pane is a lot of chrome for "the arrows will go here", and
        // the selected card already says where they will land.
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) { move(.left) }
        .onKeyPress(.rightArrow) { move(.right) }
        .onKeyPress(.upArrow) { move(.up) }
        .onKeyPress(.downArrow) { move(.down) }
        .onKeyPress(.return) { open(selection) }
    }

    /// A section's name in the grid, drawn as the list draws its sections':
    /// the grid's were bold headlines over the list's small grey ones, the
    /// same two sections looking like two different things.
    private func heading(_ title: String) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
    }

    /// The width the grids are actually given, measured **inside** the frame
    /// and **outside** the padding, which is exactly the width `.adaptive`
    /// divides up. Asking the `ScrollView` instead would be 32pt too wide and
    /// would put the column count one out at some sizes.
    private var gridWidth: some View {
        GeometryReader { proxy in
            Color.clear.onChange(of: proxy.size.width, initial: true) { _, width in
                columns = Browsing.cardColumns(width: width)
            }
        }
    }

    /// The cards in the order they are drawn: every group, then every host.
    private var cardOrder: [Selection] {
        groups.map { Selection.group($0.id) } + hosts.map { Selection.host($0.id) }
    }

    private func move(_ direction: GridMove.Direction) -> KeyPress.Result {
        let order = cardOrder
        guard let at = selection.flatMap({ order.firstIndex(of: $0) }) else {
            // An arrow with nothing picked starts at the first card rather
            // than doing nothing, which is what the list does too.
            guard let first = order.first else { return .ignored }
            onPick(first)
            return .handled
        }
        guard let landed = GridMove.next(
            direction, from: at,
            sections: [groups.count, hosts.count], columns: columns)
        else { return .ignored }
        onPick(order[landed])
        return .handled
    }

    @ViewBuilder
    private var empty: some View {
        if narrowing {
            ContentUnavailableView {
                Label("No hosts match", systemImage: "magnifyingglass")
            } description: {
                Text(summary)
            } actions: {
                Button("Show All", action: onClearFilter)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ContentUnavailableView {
                Label("Nothing filed here yet", systemImage: "tray")
            } description: {
                Text(group == nil
                    ? "Press ⌘N to add a host."
                    : "Drag a host onto \(group?.name ?? "") to file it here.")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// Whether this is the one selected, for the cards to draw.
    private func selected(_ what: Selection) -> Bool { selection == what }

    /// The same menu a sidebar row carries, on the same items.
    private func rowMenu(for item: Selection?) -> some View {
        RowMenu(item: item, store: store, actions: actions, onConnect: onConnect)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                if let group, !narrowing { breadcrumb(to: group) }
                Text(narrowing ? "Matching" : group?.name ?? "All Hosts").font(.title2).bold()
                HStack(spacing: 8) {
                    Text(summary).font(.callout).foregroundStyle(.secondary)
                    if narrowing {
                        Button("Show All", action: onClearFilter)
                            .buttonStyle(.link)
                            .font(.callout)
                    }
                }
            }
            Spacer()
            if let group, !narrowing {
                Button("Edit") { onEditGroup(group) }
            }
            // Images as the segments' own content, not interpolated into a
            // `Text`: that collapses to U+FFFC and draws nothing, which the
            // host editor's tab mark learned the hard way.
            Picker("Layout", selection: $layout) {
                Image(systemName: "list.bullet")
                    .accessibilityLabel("List")
                    .tag(HostsLayout.list)
                Image(systemName: "square.grid.2x2")
                    .accessibilityLabel("Grid")
                    .tag(HostsLayout.grid)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            // At its own width, its right edge on the pane's: in a frame of
            // 84 it was centred, 16pt short of the rows and cards below it.
            .fixedSize()
            .help("Show as a list or a grid")
        }
    }

    /// Wide enough for a name and a destination without wrapping, and as many
    /// across as the pane has room for. Where only one fits it takes the
    /// pane's width: held to 340, it left a third of a narrow pane empty
    /// beside a single column.
    private var cards: [GridItem] {
        columns == 1
            ? [GridItem(.flexible(), spacing: Browsing.cardGap, alignment: .topLeading)]
            : [GridItem(.adaptive(minimum: Browsing.cardMinimum, maximum: 340),
                        spacing: Browsing.cardGap, alignment: .topLeading)]
    }

    /// The way back, which there was none of: once a group was open, nothing
    /// led to the whole list again short of picking a host filed nowhere.
    /// Every group above this one is a place to go back to as well, and the
    /// line says where a name like "prod" sits, which the summary used to.
    private func breadcrumb(to group: Group) -> some View {
        HStack(spacing: 4) {
            Button("All Hosts") { onBrowse("") }
            ForEach(store.tree.lineage(of: group.id).dropLast()) { above in
                Image(systemName: "chevron.right")
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
                Button(above.name) { onBrowse(above.id) }
            }
            Image(systemName: "chevron.right")
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            Text(group.name).foregroundStyle(.secondary)
        }
        .buttonStyle(.link)
        .font(.caption)
    }

    /// What is here, counted. A group counts everything beneath it, its own
    /// groups' hosts included; a narrowed list says what narrowed it.
    private var summary: String {
        if narrowing {
            return Browsing.narrowed(
                shown: hosts.count, of: store.snapshot.hosts.count, search: search, tags: tags)
        }
        guard let group else {
            // Counted off the very list it heads, so the two cannot drift
            // apart again: at the root `groups` is every group, which is
            // what this always counted.
            return Browsing.whole(hosts: hosts.count, groups: groups.count)
        }
        return Browsing.summary(
            inAll: store.tree.hostsBeneath(group.id).count, here: hosts.count,
            groups: groups.count)
    }

    // MARK: rows

    /// Plain content, not a button: the `List` above draws the row and its
    /// selection, so a button inside one would take the click the selection
    /// needs and paint a background over the highlight.
    private func row(for folder: Group) -> some View {
        HStack(spacing: Browsing.rowSpacing) {
            // In a host's mark's slot, as the plain server is, so the names
            // start together: at its own width, 17.5, a group's name stood
            // 1.5pt right of the hosts' under it.
            Image(systemName: "folder")
                .resizable()
                .scaledToFit()
                // `rowMark` for the reason All Hosts' mark has it: this is a
                // selected `List` row's ground, which macOS fills with the
                // accent.
                .rowMark()
                .frame(width: Browsing.rowMark, height: Browsing.rowMark)
            // Cut as every other row's words are, and for a reason the name
            // alone never had: a path is as long as the tree is deep, and
            // without a limit it wrapped to a second line, standing a group's
            // row taller than the host rows under it.
            Text(label(for: folder))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 12)
            Text(counted(folder)).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityLabel("\(label(for: folder)), \(counted(folder))")
    }

    /// A host's row in the list's `shape`, the one every row takes: as much as
    /// the pane has room for — everything; then without its tags; then
    /// without its group too; and last a narrower name. Squeezed into a
    /// narrow pane instead, the tags wrapped a letter to a line, group names
    /// hyphenated and destinations were cut to "d…2"; and left to choose each
    /// for itself, the rows of one list showed different columns. The shapes
    /// after it are there for a row the measuring got a point wrong.
    private func row(for host: Host, shape: Browsing.RowShape, column: CGFloat) -> some View {
        ViewThatFits(in: .horizontal) {
            line(for: host, shape, column: column)
            line(for: host, shape.fallback, column: column)
            line(for: host, shape.fallback.fallback, column: column)
            line(for: host, .narrowName, column: column)
        }
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: {
            if rowWidth != $0 { rowWidth = $0 }
        }
        .accessibilityLabel("\(host.name), \(destination(of: host))")
    }

    /// What `host`'s row would hold, measured in the fonts the row draws it
    /// in, for `Browsing.rowShape`.
    private func measured(_ host: Host) -> Browsing.RowWidths {
        let body = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let caption = NSFont.preferredFont(forTextStyle: .caption1)
        func width(_ text: String, _ font: NSFont) -> CGFloat {
            (text as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
        }
        let folder = group == nil ? store.group(host.groupId) : nil
        return Browsing.RowWidths(
            destination: width(destination(of: host), body),
            group: folder.map { width($0.name, caption) } ?? 0,
            tags: host.tags.map { width($0, caption) },
            name: width(host.name, body))
    }

    private func line(for host: Host, _ shape: Browsing.RowShape, column: CGFloat) -> some View {
        HStack(spacing: Browsing.rowSpacing) {
            HostIcon(os: host.os, named: host.osLabel, size: Browsing.rowMark)
            // A set width, not a minimum: with a minimum the destination
            // starts wherever the name happens to end, so the second
            // column is ragged down the page and cannot be scanned. The
            // list's widest name sets it, not a constant.
            Text(host.name)
                .frame(width: shape.nameWidth(in: column), alignment: .leading)
                .lineLimit(1)
                .truncationMode(.middle)
            Text(destination(of: host))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: Browsing.rowGap)
            // Only when it is not already the answer: inside a group,
            // every row would say the same thing.
            if shape.showsGroup, group == nil, let folder = store.group(host.groupId) {
                Text(folder.name).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
            }
            if shape.showsTags {
                ForEach(host.tags, id: \.self) { tag in
                    Text(tag)
                        .font(.caption)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, Browsing.chipPadding)
                        .padding(.vertical, 2)
                        .background(.quaternary, in: Capsule())
                }
            }
            // Last, so it keeps its place as the row drops its tags and then
            // its group: a mark saying you are on this machine is the one
            // thing on the row that should never give way.
            if let mark = live[host.id] {
                StatusMark(status: mark)
                    .accessibilityElement()
                    .accessibilityLabel(mark.spoken)
                    .help(mark.spoken)
            }
        }
    }

    private func card(for folder: Group) -> some View {
        Button {
            // Two clicks go in, which is what two clicks on a folder mean; one
            // selects it and the pane stays, as the host cards beside it do.
            if (NSApp.currentEvent?.clickCount ?? 1) >= 2 {
                onBrowse(folder.id)
            } else {
                onPick(.group(folder.id))
            }
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                // In a host card's mark's slot, as the list's rows have it:
                // at its own 16.5pt in .title3 it stood 2pt right of the
                // marks in the column under it.
                Image(systemName: "folder")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.tint)
                    .frame(width: 22, height: 22)
                Text(label(for: folder)).lineLimit(1).truncationMode(.middle)
                Text(counted(folder)).font(.caption).foregroundStyle(.secondary)
            }
            .padding(12)
            // As tall as what it holds, 12 above and below as a host card:
            // held to 96, it stood 13.5pt over its folder and 30 under its
            // count. Every card in a row of groups is the same.
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(skin(for: .group(folder.id)), in: RoundedRectangle(cornerRadius: 8))
            .overlay(ring(for: .group(folder.id)))
        }
        .buttonStyle(.plain)
        .contextMenu { rowMenu(for: .group(folder.id)) }
        .accessibilityLabel("\(label(for: folder)), \(counted(folder))")
    }

    private func card(for host: Host) -> some View {
        Button {
            // **The button already fires once per click**, so the second
            // click of a double arrives here carrying `clickCount == 2`.
            // Reading the triggering event is all it takes: no gesture to
            // disambiguate, so the first click still selects at once.
            //
            // Two earlier attempts are worth not repeating. A
            // `TapGesture(count: 2)` made every single click wait out the
            // double-click interval. An `NSClickGestureRecognizer` on the
            // card's superview never fired at all — the button consumes the
            // clicks before an AppKit recogniser above it sees them.
            if (NSApp.currentEvent?.clickCount ?? 1) >= 2 {
                onConnect(host)
            } else {
                onPick(.host(host.id))
            }
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                // Beside the operating system's mark rather than under it:
                // the card is as tall as what it holds, and a line of its
                // own would make every card taller for the few that have a
                // session open.
                HStack(spacing: 4) {
                    HostIcon(os: host.os, named: host.osLabel, size: 22)
                    Spacer(minLength: 4)
                    if let mark = live[host.id] {
                        StatusMark(status: mark)
                            .accessibilityElement()
                            .accessibilityLabel(mark.spoken)
                            .help(mark.spoken)
                    }
                }
                Text(host.name).lineLimit(1).truncationMode(.middle)
                Text(destination(of: host))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                // A line whether or not anything is on it, as tall as a
                // tag: a host with no group shown and no tags lost the line,
                // and its card stood 13pt shorter than a tagged one beside
                // it — the minimum height below held only the short cards,
                // 96 against 109. What is on it is laid over a blank line
                // as wide as the card, which hands it the card's width: in
                // a ZStack beside the blank, each tag was handed next to
                // none and read "…".
                Text(" ").font(.caption2).padding(.vertical, 1).hidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .leading) {
                        HStack(spacing: 4) {
                            if group == nil, let folder = store.group(host.groupId) {
                                Text(folder.name).font(.caption2).foregroundStyle(.secondary)
                            }
                            ForEach(host.tags, id: \.self) { tag in
                                Text(tag)
                                    .font(.caption2)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(.quaternary, in: Capsule())
                            }
                        }
                        .lineLimit(1)
                    }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
            .background(skin(for: .host(host.id)), in: RoundedRectangle(cornerRadius: 8))
            .overlay(ring(for: .host(host.id)))
            // No double-click here either, for the reason the row gives:
            // it costs every single click the double-click interval.
        }
        .buttonStyle(.plain)
        .contextMenu { rowMenu(for: .host(host.id)) }
        .accessibilityLabel("\(host.name), \(destination(of: host))")
    }

    /// A card's fill, and the ring that makes the selection unmistakable at a
    /// glance across a grid — a tint wash alone reads as a hover on a dense
    /// page of cards.
    private func skin(for what: Selection) -> AnyShapeStyle {
        selected(what)
            ? AnyShapeStyle(.tint.opacity(0.18))
            : AnyShapeStyle(.quaternary.opacity(0.4))
    }

    @ViewBuilder
    private func ring(for what: Selection) -> some View {
        if selected(what) {
            RoundedRectangle(cornerRadius: 8).strokeBorder(.tint, lineWidth: 2)
        }
    }

    // MARK: what is shown

    /// Every group with nothing picked, the children of the one picked
    /// otherwise — `Tree.listed`, which is where the walk and the ordering
    /// are held and tested.
    private var groups: [Group] {
        guard !narrowing else { return [] }
        return store.tree.listed(in: scope)
    }

    /// The group the pane is looking at, as `Tree` and `Browsing` take it:
    /// empty for the whole list.
    private var scope: String { group?.id ?? "" }

    /// What a group's row and card call it: its path at the whole list, its
    /// own name inside a group.
    private func label(for folder: Group) -> String {
        Browsing.groupLabel(
            name: folder.name, path: store.tree.path(of: folder), scope: scope)
    }

    /// Every host with nothing picked — the point of this pane is the whole
    /// list at a width that fits it — and a group's own hosts otherwise. With
    /// the sidebar narrowed, what it narrowed to, from the whole list, as the
    /// sidebar's own matches are.
    private var hosts: [Host] {
        let shown = narrowing
            ? SidebarRows.matches(in: store.snapshot.hosts, search: search, tags: tags)
            : store.snapshot.hosts.filter { group == nil || $0.groupId == group?.id }
        return shown.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Everything beneath the group, however deep: Production read "1 host"
    /// with seven in it.
    private func counted(_ folder: Group) -> String {
        Browsing.counted(store.tree.hostsBeneath(folder.id).count)
    }

    private func destination(of host: Host) -> String { host.destinationLine }
}

/// Whether the list reads as rows or as a grid of cards.
enum HostsLayout: String {
    case list, grid
}

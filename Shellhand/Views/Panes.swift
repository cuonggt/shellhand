import Foundation

/// What picking a tab, splitting, and closing one do to the two panes.
///
/// Out here rather than inside `ContentView` for the reason `Validation` and
/// `TransferQueue` are where they are: a rule that lives in a view can only be
/// checked by driving the view, and this app's window does not answer to
/// `click at`. These earn the move more than most — every one of them has
/// been wrong in a way somebody noticed and reported, twice in the case of the
/// strip, and the trade in `picking` reads as a bug until you meet the case it
/// is for.
///
/// `ContentView` holds the state and obeys these; they hold no state of their
/// own, so the whole of the behaviour is reachable from a test with two
/// values and a list.
nonisolated enum Panes {
    /// Picking a tab: what ends up in front, and what ends up beside it.
    ///
    /// Picking the tab already shown **beside** this one trades the two
    /// places rather than drawing the same thing twice. A terminal is one
    /// view and can only be in one place, so without the trade the second
    /// pane drew nothing at all.
    ///
    /// **The hosts are never a side**, as `splitting` never offers them: with
    /// the hosts in front the tab that was beside comes in front alone. The
    /// trade put the host list beside the terminal.
    static func picking(
        _ tab: PaneTab, front: PaneTab, beside: PaneTab?
    ) -> (front: PaneTab, beside: PaneTab?) {
        guard beside == tab else { return (front: tab, beside: beside) }
        return (front: tab, beside: front == .hosts ? nil : front)
    }

    /// What is beside the tab in front **on screen**: nothing while the
    /// hosts are in front, which are drawn alone. The split waits behind
    /// them, to come back with the next session picked, but its tab was
    /// outlined and ⌘D read Hide Beside over a host list with nothing beside.
    static func shownBeside(front: PaneTab, beside: PaneTab?) -> PaneTab? {
        front == .hosts ? nil : beside
    }

    /// Reconnecting: the new session goes wherever the one it replaces was,
    /// in front or beside, and nothing else moves.
    static func replacing(
        _ old: UUID, with new: UUID, front: PaneTab, beside: PaneTab?
    ) -> (front: PaneTab, beside: PaneTab?) {
        let swap = { (tab: PaneTab) in tab == .session(old) ? PaneTab.session(new) : tab }
        return (front: swap(front), beside: beside.map(swap))
    }

    /// ⌘D: open the split on the first open tab that is not already in front,
    /// or close it if it is open. The hosts are never offered as a side — the
    /// sidebar is already the list, so they are not one of the two things you
    /// would want to watch at once.
    static func splitting(front: PaneTab, beside: PaneTab?, open: [PaneTab]) -> PaneTab? {
        beside == nil ? open.first { $0 != front } : nil
    }

    /// ⌘D's item, named for what it would do: Hide Beside while a tab is
    /// shown beside, since that is when it closes the split. It said Show
    /// Beside either way.
    static func splitTitle(besideOpen: Bool) -> String {
        besideOpen ? "Hide Beside" : "Show Beside"
    }

    /// ⌥⌘I's item and the toolbar button's, named for what they would do and
    /// for what the inspector is: it read Toggle Host Details over a group, a
    /// local shell and a machine typed into ⌘K as well as a host, and Toggle
    /// beside ⌘D's Show Beside.
    static func inspectorTitle(showing: Bool) -> String {
        showing ? "Hide Inspector" : "Show Inspector"
    }

    /// ⌃⌘S's item, named the same way. The system's own drew this too, while
    /// accessibility read Show Sidebar however the sidebar stood.
    static func sidebarTitle(shown: Bool) -> String {
        shown ? "Hide Sidebar" : "Show Sidebar"
    }

    /// Whether ⌘D is worth offering: not while the hosts are in front, and
    /// not with a single session, because there would be nothing to put
    /// beside it.
    static func canSplit(front: PaneTab, open: [PaneTab]) -> Bool {
        front != .hosts && open.count > 1
    }

    /// ⌘⇧] and ⌘⇧[, and ⌃⇥ and ⌃⇧⇥: the tab after or before the one in
    /// front, in the order the strip draws them — the hosts, then each
    /// session as it was opened — and round from the last to the first, the
    /// way Terminal.app and Safari go. Nil when the strip holds nothing else
    /// to go to, which is what greys the menu items out.
    ///
    /// **The hosts are a stop, unlike in `splitting`.** They lead the strip
    /// and cannot be closed, so stepping that skipped them would leave a tab
    /// on screen that the keys could not reach.
    ///
    /// A front the strip no longer holds — a session closed under it — counts
    /// as the hosts, where the strip begins.
    static func stepping(by offset: Int, from front: PaneTab, sessions: [PaneTab]) -> PaneTab? {
        let strip = [PaneTab.hosts] + sessions
        guard strip.count > 1 else { return nil }
        let here = strip.firstIndex(of: front) ?? 0
        let count = strip.count
        return strip[((here + offset) % count + count) % count]
    }

    /// What a session is a session of — a host, by id, one typed into ⌘K
    /// and saved nowhere, or this Mac — which is also what ⌘T opens another
    /// of.
    nonisolated enum Opening: Equatable {
        case host(String)
        /// Carried whole, since there is no list to look it up in.
        case unsaved(Host)
        case localShell

        /// What a session on this host is a session of: a local shell for
        /// none, the machine itself for one saved nowhere — its id is empty —
        /// and the list's entry for the rest.
        static func of(_ host: Host?) -> Opening {
            guard let host else { return .localShell }
            return host.id.isEmpty ? .unsaved(host) : .host(host.id)
        }
    }

    /// Which saved host a tab's SFTP opens on: the one its session is on,
    /// while the list still has it. A local shell is this Mac, which the SFTP
    /// window's left side already is, and a machine typed into ⌘K has no
    /// list entry for a file session to be opened from — so neither offers
    /// it.
    static func sftp(for opening: Opening, isListed: (String) -> Bool) -> String? {
        guard case let .host(id) = opening, isListed(id) else { return nil }
        return id
    }

    /// ⌘T: another session like the one in front — to the same host, or
    /// another local shell for a local shell — and with the hosts in front,
    /// the host the list has selected. Nil when there is nothing to open,
    /// which greys the item out.
    ///
    /// **The session in front wins over the selection.** ⌘T used to open
    /// whatever the list had selected, whatever was in front, and the two
    /// need not be the same machine: connect to `db` through ⌘K with `web`
    /// picked in the list and ⌘T opened `web`, and with a group picked it was
    /// greyed out with a terminal right there. In every terminal app ⌘T
    /// means another of this one.
    ///
    /// A session on a host since deleted opens **nothing** rather than
    /// falling back to the selection: the argv is built from the list, and
    /// quietly opening some other machine is the surprise this is here to
    /// end.
    static func newTab(
        inFront: Opening?, selected: String?, isListed: (String) -> Bool
    ) -> Opening? {
        switch inFront {
        case let .host(id)?: isListed(id) ? .host(id) : nil
        case let .unsaved(host)?: .unsaved(host)
        case .localShell?: .localShell
        case nil: selected.flatMap { isListed($0) ? .host($0) : nil }
        }
    }

    /// Which listed host the Host menu, ⌘B and the toolbar's SFTP act on:
    /// **the one the tab in front is about**, by `newTab`'s rule. With a
    /// session in front they acted on the sidebar's selection, while the
    /// title and the inspector named the session's host — so ⌘B could open
    /// SFTP on a different machine from the one on screen. A local shell, a
    /// machine typed into ⌘K, or a host since deleted has no entry in the
    /// list, and the menu greys out rather than reaching for the selection.
    static func subject(
        inFront: Opening?, selected: String?, isListed: (String) -> Bool
    ) -> String? {
        switch inFront {
        case let .host(id)?: isListed(id) ? id : nil
        case .unsaved?, .localShell?: nil
        case nil: selected.flatMap { isListed($0) ? $0 : nil }
        }
    }

    /// What the inspector describes.
    nonisolated enum Inspected: Equatable {
        /// A listed host, by id, looked up live so an edit shows at once.
        case host(String)
        case group(String)
        /// The whole list, the sidebar's root row.
        case allHosts
        /// A machine typed into ⌘K, carried whole: it is in no list.
        case unsaved(Host)
        case localShell
        case nothing
    }

    /// What the inspector describes, given the tab in front and the
    /// selection: what the tab is about, or with the hosts in front whatever
    /// is picked. It said "Nothing selected" beside a group picked in the list
    /// — with Edit Group live in the menu — beside a terminal on this Mac,
    /// and beside a machine typed into ⌘K that there was then no way to save.
    /// `selectedAll` is the sidebar's root row being the one picked, which
    /// is neither a host nor a group: without it the inspector said "Nothing
    /// selected" beside a row drawn as selected, which is the same lie this
    /// rule was written to end.
    static func inspected(
        inFront: Opening?, selectedHost: String?, selectedGroup: String?,
        selectedAll: Bool = false,
        isListed: (String) -> Bool
    ) -> Inspected {
        switch inFront {
        case let .host(id)?: return isListed(id) ? .host(id) : .nothing
        case let .unsaved(host)?: return .unsaved(host)
        case .localShell?: return .localShell
        case nil:
            if let id = selectedHost, isListed(id) { return .host(id) }
            if let id = selectedGroup { return .group(id) }
            return selectedAll ? .allHosts : .nothing
        }
    }

    /// Whether the window meets somebody with the welcome instead of a
    /// host list.
    ///
    /// **It replaces the hosts tab, not the window.** It used to replace
    /// everything whenever the list was empty, and a local shell opened on a
    /// fresh install really started — a `-zsh` with a pid — behind a welcome
    /// screen, with the tab strip hidden too, so there was no way to see it,
    /// reach it or close it. The reason the welcome exists is that "All
    /// hosts, 0 hosts" is not what to meet; that reason says nothing about a
    /// terminal somebody has just asked for.
    static func welcoming(hosts: Int, loading: Bool, front: PaneTab) -> Bool {
        guard case .hosts = front else { return false }
        return hosts == 0 && !loading
    }

    /// Whether the strip of tabs is drawn: once something is open, and not
    /// before.
    ///
    /// It was drawn whenever there was a list, so the hosts tab was there to
    /// come back to — which with nothing open meant a strip of one tab you
    /// were already on, the clutter this rule had been waiting to be judged
    /// by. A session still has the strip the moment it exists, list or no
    /// list.
    /// One open session, as a host's **row** cares about it: which machine
    /// it is on and what it is doing.
    ///
    /// A pair rather than the session itself, for the reason
    /// `Sessions.shortTitle` has a pure overload: a `TerminalSession` builds
    /// a 900×560 terminal view and registers a notification observer, which
    /// is a great deal of machinery to stand up to check which of two marks a
    /// row shows.
    nonisolated struct Live: Equatable, Sendable {
        var hostID: String
        var status: SessionStatus

        init(hostID: String, status: SessionStatus) {
            self.hostID = hostID
            self.status = status
        }
    }

    /// The mark each host's row shows, by host id — nothing for a host with
    /// no session worth marking.
    ///
    /// **It answers "where am I", not "what happened".** A tab that ended,
    /// was stopped, was lost or never connected leaves no mark: the strip
    /// already shows it, the person already knows, and a red dot down the
    /// host list for a failure they have seen makes the list alarming about
    /// the past instead of useful about the present.
    ///
    /// **The exception is a tab that wants somebody** — a host-key question
    /// or a password turned down — which is exactly the thing that happens in
    /// a tab you are not looking at, and the far end gives up on it. So that
    /// outranks everything, then connecting, then connected.
    ///
    /// A local shell has no host and is skipped, as is anything whose host is
    /// no longer in the list.
    static func liveMarks(_ sessions: [Live]) -> [String: SessionStatus] {
        var out: [String: SessionStatus] = [:]
        for session in sessions where !session.hostID.isEmpty {
            guard let rank = markRank(session.status) else { continue }
            if let had = out[session.hostID], let before = markRank(had), before <= rank {
                continue
            }
            out[session.hostID] = session.status
        }
        return out
    }

    /// Which of a host's sessions speaks for it, lower being louder. Nil for
    /// the ones a row says nothing about.
    private static func markRank(_ status: SessionStatus) -> Int? {
        if status.needsYou { return 0 }
        switch status {
        case .connecting: return 1
        case .connected: return 2
        default: return nil
        }
    }

    /// What a row's mark is read out as, since `StatusMark` is hidden from
    /// accessibility — it sits beside a tab's own name in the strip, where
    /// the name says it. On a host's row it is the only thing there, so the
    /// row has to say it itself.
    static func liveSpoken(_ status: SessionStatus?) -> String? {
        status.map { $0.spoken }
    }

    static func showsTabs(sessions: Int) -> Bool {
        sessions > 0
    }

    /// The Window menu's names for the open sessions, told apart: a second
    /// of one name carries its number among them — "refuser", "refuser (2)".
    /// SwiftUI matches a menu's items by title, so two sessions on one host
    /// came out as one item twice over, both on ⌘2 and nothing on ⌘4.
    static func menuTitles(_ titles: [String]) -> [String] {
        var taken = Set<String>()
        return titles.map { title in
            var told = title
            var number = 1
            while taken.contains(told) {
                number += 1
                told = "\(title) (\(number))"
            }
            taken.insert(told)
            return told
        }
    }

    /// A told-apart title as a tab cuts it: the name, which gives way in its
    /// middle, and the number after it, " (2)", which never does. Cut as one,
    /// "root@127.0.0.1:2 (2)" read "root…(2)", its port gone and the space
    /// with it. A title ending in no number is all name.
    static func tabTitleParts(_ title: String) -> (name: String, number: String) {
        guard title.hasSuffix(")"), let open = title.range(of: " (", options: .backwards) else {
            return (title, "")
        }
        let digits = title[open.upperBound..<title.index(before: title.endIndex)]
        guard !digits.isEmpty, digits.allSatisfy(\.isASCII), digits.allSatisfy(\.isNumber) else {
            return (title, "")
        }
        return (String(title[..<open.lowerBound]), String(title[open.lowerBound...]))
    }

    /// A typed machine's name without its user, for a tab with no room for
    /// both: "root@127.0.0.1:2" cut in the middle read "root@….0.1:2". Nil
    /// where there is no user to drop.
    static func tabTitleWithoutUser(_ name: String) -> String? {
        guard let at = name.firstIndex(of: "@") else { return nil }
        let address = name[name.index(after: at)...]
        return address.isEmpty ? nil : String(address)
    }

    /// The spellings a tab may draw its name in, longest first: the name
    /// whole; a machine typed into ⌘K without its user; the machine's
    /// address or name without whole parts from between its dots
    /// (`tabTitlePartCuts`), where the shell is on it still after it; and
    /// then cut in its middle by characters (`middleCuts`), never beside a
    /// dot. Cut in its middle anywhere, "127.0.0.1:2" read "127….1:2", the
    /// cut beside a dot — four in a row.
    static func tabTitleCuts(_ name: String, typed: Bool) -> [String] {
        // The machine, and where the shell is on it, as
        // `Sessions.shortTitle` writes them: "web — ~/app".
        let place = name.range(of: " — ")?.lowerBound ?? name.endIndex
        let machine = String(name[..<place]), rest = String(name[place...])
        let address = (typed ? tabTitleWithoutUser(machine) : nil) ?? machine
        var cuts = [name, address + rest]
        cuts += tabTitlePartCuts(address).map { $0 + rest }
        cuts += middleCuts(address + rest)
        var seen = Set<String>()
        return cuts.filter { seen.insert($0).inserted }
    }

    /// A tab's spellings (`tabTitleCuts`) with what each measures by
    /// `width`, its number after it — only those narrower than every one
    /// before them, since the tab draws the first that fits: one that put
    /// "…" in place of narrower letters is no narrower, and would never be
    /// drawn in the room the strip gave it for its width. The spelling and
    /// the number are measured apart, as the tab draws them side by side:
    /// measured as one, "…1:2 (2)" was given 49pt where its two parts,
    /// 27.6 and 21.1, each drawn to the half point, took 49.5, and the tab
    /// drew "1…2 (2)".
    static func tabTitleSteps(_ cuts: [String], number: String,
                              width: (String) -> CGFloat) -> (cuts: [String], widths: [CGFloat]) {
        let after = number.isEmpty ? 0 : width(number)
        var steps: (cuts: [String], widths: [CGFloat]) = ([], [])
        for cut in cuts {
            let measured = width(cut) + after
            guard measured < steps.widths.last ?? .infinity else { continue }
            steps.cuts.append(cut)
            steps.widths.append(measured)
        }
        return steps
    }

    /// A machine's address or name without whole parts from between its
    /// dots, one more each time from its middle, its two ends as near one
    /// length as they go — "127…0.1:2", "127…1:2" — and at last one part
    /// alone: an IPv4 address's last, with its port, as the part that tells
    /// machines on one network apart, and a name's first, "db-01…". Nothing
    /// for a name with no part to spare, or with a space in it.
    static func tabTitlePartCuts(_ machine: String) -> [String] {
        let parts = machine.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts.count > 1, !parts.contains(where: \.isEmpty),
              !machine.contains(where: \.isWhitespace) else { return [] }
        func joined(_ range: Range<Int>) -> String { parts[range].joined(separator: ".") }
        // How far apart the two ends' lengths stand, `kept` parts kept and
        // `head` of them before the cut.
        func uneven(_ head: Int, _ kept: Int) -> Int {
            abs(joined(0..<head).count - joined(parts.count - kept + head..<parts.count).count)
        }
        var cuts: [String] = []
        for kept in stride(from: parts.count - 1, through: 2, by: -1) {
            // Ties go to the end, which an address's port is on.
            let head = (1..<kept).min { uneven($0, kept) < uneven($1, kept) } ?? 1
            cuts.append(joined(0..<head) + "…" + joined(parts.count - kept + head..<parts.count))
        }
        let numbered = parts.count == 4 && parts.indices.allSatisfy { index in
            let number = index == 3 ? parts[index].prefix { $0 != ":" } : parts[index][...]
            return !number.isEmpty && number.allSatisfy { $0.isASCII && $0.isNumber }
        }
        cuts.append(numbered ? "…" + parts[3] : parts[0] + "…")
        return cuts
    }

    /// `text` cut in its middle by characters, longest first, its two ends
    /// as near one length as they go — a dot or a space beside the cut going
    /// with it, so that none stands beside "…", as SwiftUI's own cut leaves
    /// no space there: "This…c — ~".
    static func middleCuts(_ text: String) -> [String] {
        let characters = Array(text)
        let dropped = { (character: Character) in character == "." || character.isWhitespace }
        return stride(from: characters.count - 2, through: 1, by: -1).map { kept in
            var head = characters[..<((kept + 1) / 2)]
            var tail = characters[(characters.count - kept / 2)...]
            while let last = head.last, dropped(last) { head.removeLast() }
            while let first = tail.first, dropped(first) { tail.removeFirst() }
            return String(head) + "…" + String(tail)
        }
    }

    /// Narrower than this a side beside another stops being worth reading.
    static let besideMinimum: CGFloat = 320

    /// A session tab's parts besides its title, which `TabButton` is drawn
    /// with: the padding at each end, the gap between each part, its status
    /// mark (`StatusMark`'s width) and its ×.
    static let tabPadding: CGFloat = 10
    static let tabGap: CGFloat = 6
    static let tabMark: CGFloat = 12
    static let tabClose: CGFloat = 10

    /// Room a session tab takes besides its title. It was a round 50, the
    /// ×'s width a guess, about 3pt short of what a tab drew: four tabs ran
    /// 12pt past the strip, and it scrolled — the first tab under its fade,
    /// its mark a sliver — with every name still above 60.
    static let tabChrome: CGFloat = 2 * tabPadding + tabMark + 2 * tabGap + tabClose

    /// Between two tabs in the strip.
    static let tabSpacing: CGFloat = 4

    /// A session tab's title at its widest, and at its narrowest before the
    /// strip scrolls.
    static let tabTitleMost: CGFloat = 180
    static let tabTitleLeast: CGFloat = 60

    /// How wide each session tab's title may be, in a strip `room` wide,
    /// given what each title needs (`needs`, measured): a short name gives
    /// what it does not use to a long one, each up to 180, and where even so
    /// they do not fit the rest share what is left, down to 60 — past which
    /// the strip scrolls. An even share cut "This Mac — ~" to "This…c — ~"
    /// with 65pt of the strip empty beside it; held at 180 each, a full
    /// strip scrolled the Hosts tab half away. `extras` is what a tab draws
    /// past its chrome — a Needs you badge, with its gap — which comes out of
    /// the room before it is shared.
    ///
    /// `cuts` is what each title measures in each spelling its tab may draw
    /// (`tabTitleSteps`), widest first: a tab cut short takes only the widest
    /// within what it was given, and what that leaves goes a step at a time
    /// to whichever tab it lets draw a wider one, the cheapest step first.
    /// Given its share whole, a name cut at its dots or without its user
    /// stood with the rest of it empty before its ×: 19.5pt after
    /// "127.0.0.1:2" at 1220pt, and 14 after "db-01…" at 1106.
    static func tabTitleWidths(room: CGFloat, needs: [CGFloat], extras: [CGFloat] = [],
                               cuts: [[CGFloat]] = []) -> [CGFloat] {
        var widths = needs.map { min($0, tabTitleMost) }
        guard room > 0 else { return needs.map { _ in tabTitleMost } }
        var left = room - tabSpacing * CGFloat(max(0, needs.count - 1))
            - tabChrome * CGFloat(needs.count) - extras.reduce(0, +)
        var open = needs.indices.sorted { needs[$0] < needs[$1] }
        while let first = open.first {
            let share = left / CGFloat(open.count)
            guard widths[first] > share else {
                left -= widths[first]
                open.removeFirst()
                continue
            }
            for index in open { widths[index] = min(tabTitleMost, max(tabTitleLeast, share)) }
            break
        }
        guard cuts.count == needs.count else { return widths }
        var spare: CGFloat = 0
        for index in widths.indices where widths[index] < needs[index] {
            guard let drawn = cuts[index].first(where: { $0 <= widths[index] }) else { continue }
            spare += widths[index] - drawn
            widths[index] = drawn
        }
        while let step = widths.indices.compactMap({ index -> (index: Int, to: CGFloat)? in
            cuts[index].last { $0 > widths[index] && $0 <= tabTitleMost }.map { (index, $0) }
        }).min(by: { $0.to - widths[$0.index] < $1.to - widths[$1.index] }),
              step.to - widths[step.index] <= spare {
            spare -= step.to - widths[step.index]
            widths[step.index] = step.to
        }
        return widths
    }

    /// A session tab's tooltip: its name whole, which the strip may have cut,
    /// and under it what the shell itself sent where that says more. It was
    /// the shell's alone — "refuser" for the tab named "refuser (2)".
    static func tabHelp(title: String, sent: String) -> String {
        sent.isEmpty || title.contains(sent) ? title : "\(title)\n\(sent)"
    }

    /// The strip's edges with tabs past them, which fade.
    struct HiddenEdges: Equatable {
        var leading = false
        var trailing = false
    }

    /// Which edges of the strip have tabs past them, scrolled `offset` along
    /// with `shown` of its `content` in sight. Those fade, so a tab cut there
    /// reads as more beyond rather than broken: at the window's default size
    /// four tabs fill the strip, and the first was shown sheared, its edge
    /// square against Hosts, with nothing to say the strip scrolled.
    static func hiddenEdges(offset: CGFloat, shown: CGFloat, content: CGFloat) -> HiddenEdges {
        HiddenEdges(leading: offset > 0.5, trailing: offset + shown < content - 0.5)
    }

    /// The least the middle column's content is given, whatever it shows —
    /// fixed, so that no selection moves the column. Left to its content it
    /// moved: picking a group raised it 34pt, so a window already at its
    /// narrowest had to widen inside a layout pass, and AppKit ends that by
    /// throwing. 0.1.7 crashed there.
    ///
    /// Measured against this at nought, the content asked for 140 with nothing
    /// or a host picked, 174 with a group and 180 on the welcome; the column
    /// keeps about 300 of its own besides, so the window's narrowest is this
    /// plus the sidebar, the inspector and that. 500 put it at 1532 beside a
    /// 432pt sidebar, wider than a 13-inch screen.
    static let paneMinimum: CGFloat = 200

    /// The sidebar's column: its least, what it opens at, and **its most**.
    ///
    /// The cap is the point of these being here. With no maximum **nothing**
    /// bounded the column — not even `paneMinimum`, which a drag went
    /// straight past: driven with a real mouse drag at the window's default
    /// 1106×720, a 600pt pull took the sidebar from the 391 it opens at to
    /// 990.5, leaving the pane and the inspector about 115pt between them.
    /// And there is nothing out there to see. The sidebar's widest row is a
    /// search result's `deploy@203.0.113.22:22 · Production / EU`, which
    /// measures 207pt in the caption it is drawn in, about 250 with the mark,
    /// the gaps and the list's own insets; a 27-character name at depth 3,
    /// where the indent is already 58pt, comes to about 280. The column opens
    /// at 391 — wider than `sidebarIdeal`, which AppKit does not hold it to —
    /// so by then every name in a normal list is drawn whole and each further
    /// point is gap taken off the pane.
    ///
    /// `sidebarMost` is set above that opening width on purpose, so capping
    /// moves nobody's divider and leaves the drag somewhere to go for a deep
    /// tree or an unusually long name: a level of nesting costs 14pt, so it
    /// holds the list it opens with and six levels more. At the window's
    /// default size it still leaves the pane about 326, above `paneMinimum`.
    static let sidebarLeast: CGFloat = 220
    static let sidebarIdeal: CGFloat = 280
    static let sidebarMost: CGFloat = 480

    /// The front side's width, for the share of the split's width it has
    /// been dragged to: each side keeps `besideMinimum` while the whole has
    /// room for two of it, and the two halve what there is where it has not.
    /// Out of the window it is given and never more — see `SideBySide`.
    static func frontWidth(share: CGFloat, of width: CGFloat) -> CGFloat {
        let width = max(0, width)
        let floor = min(besideMinimum, width / 2)
        return min(max(width * share, floor), width - floor)
    }

    /// Where the front pane lands when the current terminal moves under it,
    /// which is what closing a tab does — to another session, or to nothing
    /// when that was the last one.
    ///
    /// A pane showing the hosts stays where it is: the list is not a session
    /// and nothing about it changed. That guard is the whole reason this is
    /// safe to drive from an `onChange` when setting the old `browsing` flag
    /// was not — closing really does move the value, every time.
    static func following(selected: UUID?, front: PaneTab) -> PaneTab {
        guard case .session = front else { return front }
        return selected.map(PaneTab.session) ?? .hosts
    }
}

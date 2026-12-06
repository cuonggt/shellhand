import Testing
@testable import Shellhand

/// The sidebar as one flat list, and what the search field narrows it to.
///
/// No `import Foundation`: it would make `Host` ambiguous with
/// `Foundation.Host`.
@Suite("Sidebar rows")
nonisolated struct SidebarRowsTests {
    ///     Production            hosts: web
    ///       └ EU                hosts: edge
    ///     Staging               (no hosts)
    ///     (ungrouped)           hosts: laptop
    private static let snapshot = Snapshot(
        groups: [
            Group(id: "prod", name: "Production"),
            Group(id: "eu", name: "EU", parentId: "prod"),
            Group(id: "stg", name: "Staging"),
        ],
        hosts: [
            Host(id: "h1", name: "web", addr: "198.51.100.1", groupId: "prod"),
            Host(id: "h2", name: "edge", addr: "198.51.100.2", groupId: "eu", tags: ["eu"]),
            Host(id: "h3", name: "laptop", addr: "192.0.2.9"),
        ])

    private let tree = Tree(snapshot)

    /// Rows as `id` plus depth, which is all the ordering and nesting a test
    /// needs to pin.
    private func shape(collapsed: Set<String> = [], matching: [Host]? = nil) -> [String] {
        SidebarRows.build(tree: tree, collapsed: collapsed, matching: matching)
            .map { "\($0.depth):\($0.id)" }
    }

    // MARK: the tree

    @Test("groups come before hosts at every level, each indented one further")
    func order() {
        #expect(shape() == [
            "0:label:hosts",
            "0:row:all-hosts",
            "1:group:prod",
            "2:group:eu",
            "3:host:h2",
            "2:host:h1",
            "1:group:stg",
            "1:label:ungrouped",
            "1:host:h3",
        ])
    }

    @Test("a folded group keeps its own row and loses everything beneath it")
    func folded() {
        #expect(shape(collapsed: ["prod"]) == [
            "0:label:hosts",
            "0:row:all-hosts",
            "1:group:prod",
            "1:group:stg",
            "1:label:ungrouped",
            "1:host:h3",
        ])
    }

    @Test("folding one level down leaves the level above intact")
    func foldedInner() {
        #expect(shape(collapsed: ["eu"]) == [
            "0:label:hosts",
            "0:row:all-hosts",
            "1:group:prod",
            "2:group:eu",
            "2:host:h1",
            "1:group:stg",
            "1:label:ungrouped",
            "1:host:h3",
        ])
    }

    @Test("a group says whether it is open, so its row can draw the triangle")
    func expandedFlag() {
        let open = SidebarRows.build(tree: tree, collapsed: [], matching: nil)
        #expect(open.contains {
            $0.kind == .group(Group(id: "prod", name: "Production"), expanded: true, count: 2)
        })

        let shut = SidebarRows.build(tree: tree, collapsed: ["prod"], matching: nil)
        #expect(shut.contains {
            $0.kind == .group(Group(id: "prod", name: "Production"), expanded: false, count: 2)
        })
    }

    /// **Every way into the list says what it holds.** The sidebar put a
    /// count on All Hosts alone, so Production stood bare beside a pane that
    /// said "3 hosts" of it one click away. A group counts everything
    /// beneath it, its own groups' hosts included, as the pane counts it:
    /// Production holds one host itself and one more inside EU.
    @Test("a group says how many hosts are beneath it, nested ones included")
    func groupCounts() {
        let counts = SidebarRows.build(tree: tree, collapsed: [], matching: nil)
            .compactMap { row -> (String, Int)? in
                guard case let .group(group, _, count) = row.kind else { return nil }
                return (group.name, count)
            }
        #expect(counts.map(\.0) == ["Production", "EU", "Staging"])
        #expect(counts.map(\.1) == [2, 1, 0])
    }

    /// Folding a group hides its hosts; it does not change how many it has.
    @Test("a folded group counts what it holds all the same")
    func foldedStillCounts() {
        let shut = SidebarRows.build(tree: tree, collapsed: ["prod"], matching: nil)
            .compactMap { row -> Int? in
                guard case let .group(group, _, count) = row.kind, group.id == "prod"
                else { return nil }
                return count
            }
        #expect(shut == [2])
    }

    @Test("the Ungrouped label appears only where something is unfiled")
    func ungroupedLabel() {
        // Inside All Hosts, beside the groups.
        #expect(shape().contains("1:label:ungrouped"))
        let filed = Tree(Snapshot(
            groups: [Group(id: "prod", name: "Production")],
            hosts: [Host(id: "h1", name: "web", groupId: "prod")]))
        let rows = SidebarRows.build(tree: filed, collapsed: [], matching: nil).map(\.id)
        #expect(!rows.contains("label:ungrouped"))
    }

    /// **Every way into the list says what it holds**, and Ungrouped is a way
    /// in: a host dropped there is taken out of its group, so it is where an
    /// unfiled one lands. It was the one row of the three that stood bare,
    /// because it was built as a `header` — the case "Hosts" and "Matching"
    /// use, and neither of those is a place.
    @Test("Ungrouped says how many hosts are filed nowhere")
    func ungroupedCount() {
        // Three hosts in the list, one of them filed nowhere.
        let rows = SidebarRows.build(tree: tree, collapsed: [], matching: nil)
        #expect(rows.contains { $0.kind == .ungrouped(count: 1) })

        // The run beneath it, counted — **not** what the tree holds at `""`,
        // which is the parent id of every top-level group as well as the
        // group id of a host filed nowhere, and so answers with the lot.
        let several = Tree(Snapshot(
            groups: [Group(id: "prod", name: "Production")],
            hosts: [
                Host(id: "h1", name: "web", groupId: "prod"),
                Host(id: "h2", name: "laptop"),
                Host(id: "h3", name: "desk"),
            ]))
        let built = SidebarRows.build(tree: several, collapsed: [], matching: nil)
        #expect(built.contains { $0.kind == .ungrouped(count: 2) })
        // And the labels that are not places stay plain headers.
        #expect(built.contains { $0.kind == .header("Hosts") })
        #expect(SidebarRows.build(tree: tree, collapsed: [], matching: [Self.snapshot.hosts[0]])
            .contains { $0.kind == .header("Matching") })
    }

    /// **Hosts heads the tree, All Hosts is the row under it, and the groups
    /// are inside All Hosts**, at the owner's word. It headed these rows
    /// Groups, because Hosts as a peer of Ungrouped read as the name of the
    /// groups beneath it; All Hosts standing over them is what answers that,
    /// since the heading then heads the ways into the list rather than the
    /// groups alone.
    @Test("Hosts heads the tree, and the groups are one level inside All Hosts")
    func hostsHeading() {
        #expect(Array(shape().prefix(3)) == ["0:label:hosts", "0:row:all-hosts", "1:group:prod"])
        // And with nothing filed in a group, where there is no tree to head:
        // Ungrouped is inside All Hosts too, beside where the groups would be.
        let loose = Tree(Snapshot(groups: [], hosts: [Host(id: "h1", name: "web")]))
        #expect(SidebarRows.build(tree: loose, collapsed: [], matching: nil)
            .map { "\($0.depth):\($0.id)" }
            == ["0:label:hosts", "0:row:all-hosts", "1:label:ungrouped", "1:host:h1"])
    }

    /// The row says how many, as the button above the list did.
    @Test("All Hosts carries the whole list's count")
    func allHostsCount() {
        let rows = SidebarRows.build(tree: tree, collapsed: [], matching: nil)
        #expect(rows.contains { $0.kind == .allHosts(count: 3) })
    }

    /// A header above nothing is worse than no header, and the empty case has
    /// its own panel.
    @Test("an empty list has no header over it")
    func emptyList() {
        let nothing = Tree(Snapshot())
        #expect(SidebarRows.build(tree: nothing, collapsed: [], matching: nil).isEmpty)
    }

    @Test("a group that is its own ancestor stops the branch, not the app")
    func cycle() {
        let looped = Tree(Snapshot(
            groups: [
                Group(id: "a", name: "A", parentId: "b"),
                Group(id: "b", name: "B", parentId: "a"),
            ],
            hosts: []))
        // Reachable from no root, so nothing is drawn — and crucially it
        // returns at all.
        #expect(SidebarRows.build(tree: looped, collapsed: [], matching: nil).map(\.id)
            == ["label:hosts", "row:all-hosts"])
    }

    // MARK: searching

    /// The results replace the tree outright. Two shapes in one list is what
    /// left the dropped shape's rows drawn over the new ones.
    @Test("matching replaces the tree rather than being added to it")
    func matchingReplaces() {
        let found = [Self.snapshot.hosts[0]]
        #expect(shape(matching: found) == ["0:label:matching", "0:host:h1"])
    }

    @Test("matching nothing is a list of nothing, not the tree back")
    func matchedNothing() {
        #expect(shape(matching: []).isEmpty)
    }

    @Test("a matched host shows its path, since the tree is not there to say")
    func showsPath() {
        let rows = SidebarRows.build(tree: tree, collapsed: [], matching: [Self.snapshot.hosts[1]])
        #expect(rows.contains { $0.kind == .host(Self.snapshot.hosts[1], showPath: true) })
    }

    // MARK: what the search field finds

    private func found(_ search: String, tags: Set<String> = []) -> [String] {
        SidebarRows.matches(in: Self.snapshot.hosts, search: search, tags: tags).map(\.name)
    }

    @Test("a name, an address or a tag all find a host")
    func findsBy() {
        #expect(found("web") == ["web"])
        #expect(found("192.0.2") == ["laptop"])
        #expect(found("eu") == ["edge"])
    }

    @Test("searching ignores case")
    func caseBlind() {
        #expect(found("WEB") == ["web"])
        #expect(found("LaPtOp") == ["laptop"])
    }

    @Test("an empty search is everything, by name")
    func everything() {
        #expect(found("") == ["edge", "laptop", "web"])
    }

    @Test("nothing matching is nothing, not everything")
    func nothing() {
        #expect(found("zzzz").isEmpty)
    }

    /// Two chips mean both, not either: `web` and `eu` asks for the European
    /// web servers. Widening is what the search field is for.
    @Test("chosen tags narrow together")
    func tagsNarrow() {
        #expect(found("", tags: ["eu"]) == ["edge"])
        #expect(found("", tags: ["eu", "nope"]).isEmpty)
    }

    @Test("a tag and a search narrow together too")
    func tagAndSearch() {
        #expect(found("edge", tags: ["eu"]) == ["edge"])
        #expect(found("web", tags: ["eu"]).isEmpty)
    }
}

/// The tag bar's wrapping: as many chips to a row as fit, the rest below.
@Suite("The tag bar")
nonisolated struct TagFlowTests {
    @Test("chips fill a row and wrap onto the next, rather than running off the edge")
    func wraps() {
        #expect(TagFlow.rows([40, 50, 30, 60], spacing: 6, room: 100) == [[0, 1], [2, 3]])
        // Exactly full is not over.
        #expect(TagFlow.rows([47, 47], spacing: 6, room: 100) == [[0, 1]])
        #expect(TagFlow.rows([48, 47], spacing: 6, room: 100) == [[0], [1]])
    }

    @Test("a chip wider than the bar has a row to itself, and nothing makes no rows")
    func edges() {
        #expect(TagFlow.rows([30, 140, 30], spacing: 6, room: 100) == [[0], [1], [2]])
        #expect(TagFlow.rows([], spacing: 6, room: 100).isEmpty)
    }
}

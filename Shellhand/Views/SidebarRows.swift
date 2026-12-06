import Foundation

/// One row of the sidebar, whether it stands for a group, a host, the whole
/// list, or the label over a run of them.
nonisolated struct SidebarRow: Identifiable, Equatable {
    enum Kind: Equatable {
        case header(String)
        /// The way back to the whole list, and how many hosts that is.
        case allHosts(count: Int)
        /// A group, how it is folded, and **how many hosts are beneath it,
        /// counted as the pane counts them** — its own groups' hosts
        /// included. The sidebar said nothing here while the pane, one click
        /// away, said "Production · 3 hosts" of the very same group.
        case group(Group, expanded: Bool, count: Int)
        /// The hosts filed nowhere, and how many that is.
        ///
        /// Its own case rather than a `header`, which is what it was: it is a
        /// **place** — a host dropped on it is taken out of its group, so it
        /// is the way one is unfiled by hand — where "Hosts" heads the tree
        /// and "Matching" labels a search, and neither of those is anywhere.
        /// Being a header is why it was the one way into the list that said
        /// nothing of what it holds, and why the view had to match on its id
        /// to know it took a drop.
        case ungrouped(count: Int)
        case host(Host, showPath: Bool)
    }
    let id: String
    let kind: Kind
    let depth: Int
}

/// The whole sidebar as **one flat list**, and what the search field narrows
/// it to.
///
/// Flat is the point, not an implementation detail. The list holds a single
/// `ForEach` over one array, tree and search results alike, because two shapes
/// in one list left the rows of the shape it had just dropped still drawn over
/// the new ones. Keeping both shapes in one function is what makes that
/// mistake hard to make again — and testable, which it was not while the rows
/// were built inside the view.
nonisolated enum SidebarRows {
    /// The whole sidebar, in order.
    ///
    /// `matching` is `nil` when nothing is being searched for, and the tree is
    /// walked. When it is non-nil the search results replace the tree
    /// entirely — including when they are empty, which is a list of nothing
    /// rather than a tree.
    static func build(
        tree: Tree, collapsed: Set<String>, matching found: [Host]?
    ) -> [SidebarRow] {
        if let found {
            guard !found.isEmpty else { return [] }
            return [SidebarRow(id: "label:matching", kind: .header("Matching"), depth: 0)]
                + found.map {
                    SidebarRow(id: "host:\($0.id)", kind: .host($0, showPath: true), depth: 0)
                }
        }

        var out: [SidebarRow] = []
        // **Hosts heads the tree, All Hosts is the row under it, and
        // everything the list holds is inside All Hosts**, at the owner's
        // word (2026-12-04). It headed these rows Groups, because Hosts as a
        // peer of Ungrouped read as the name of Production and Staging; All
        // Hosts standing over them is what answers that — the heading heads
        // the ways into the list rather than the groups alone, which is why
        // All Hosts moved in here from a button above the list. The groups
        // and Ungrouped are **one level in** from it, as a group's own hosts
        // are one level in from the group: All Hosts is where the tree
        // starts, not the first of its branches. A header above nothing is
        // still worse than no header, and the empty case has its own panel.
        guard !tree.snapshot.hosts.isEmpty || !tree.snapshot.groups.isEmpty else { return [] }
        out.append(SidebarRow(id: "label:hosts", kind: .header("Hosts"), depth: 0))
        out.append(SidebarRow(
            id: "row:all-hosts", kind: .allHosts(count: tree.snapshot.hosts.count), depth: 0))
        walk(tree: tree, under: "", depth: 1, seen: [], collapsed: collapsed, into: &out)

        // Ungrouped is a place a host can be put, so it stands beside the
        // groups rather than above them: inside All Hosts, at their depth.
        let loose = tree.ungrouped
        if !loose.isEmpty {
            // Everything beneath it, as a group counts what is beneath it and
            // All Hosts the whole list — which here is the run of rows under
            // it, nothing being filed inside Ungrouped. Taken from the hosts
            // themselves, not from the tree at `""`: that is the parent id of
            // every top-level group as well as the group id of a host filed
            // nowhere, so asking the tree what is beneath it answers with the
            // whole list.
            out.append(SidebarRow(
                id: "label:ungrouped", kind: .ungrouped(count: loose.count), depth: 1))
            out += loose.map {
                SidebarRow(id: "host:\($0.id)", kind: .host($0, showPath: false), depth: 1)
            }
        }
        return out
    }

    /// Name, address, tags and the user a host ends up with, matched loosely
    /// enough that half a name finds it and strictly enough that the list
    /// stays short. Chosen tags narrow **together** — two mean both, not
    /// either.
    static func matches(in hosts: [Host], search: String, tags: Set<String>) -> [Host] {
        hosts
            .filter { host in
                guard tags.allSatisfy({ Tags.has($0, host) }) else { return false }
                guard !search.isEmpty else { return true }
                let needle = search.lowercased()
                return host.name.lowercased().contains(needle)
                    || host.addr.lowercased().contains(needle)
                    || host.tags.contains { $0.lowercased().contains(needle) }
                    || host.effective.user.lowercased().contains(needle)
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Groups before hosts at every level, each level indented one further.
    ///
    /// `seen` carries down the branch rather than across the whole walk: a
    /// group that became its own ancestor stops this branch instead of the
    /// app. A folded group contributes its own row and nothing beneath it.
    private static func walk(
        tree: Tree, under parent: String, depth: Int,
        seen: Set<String>, collapsed: Set<String>, into out: inout [SidebarRow]
    ) {
        for group in tree.children(of: parent) where !seen.contains(group.id) {
            let open = !collapsed.contains(group.id)
            out.append(SidebarRow(
                id: "group:\(group.id)",
                kind: .group(group, expanded: open, count: tree.hostsBeneath(group.id).count),
                depth: depth))
            guard open else { continue }
            walk(
                tree: tree, under: group.id, depth: depth + 1,
                seen: seen.union([group.id]), collapsed: collapsed, into: &out)
            out += tree.hosts(in: group.id).map {
                SidebarRow(id: "host:\($0.id)", kind: .host($0, showPath: false), depth: depth + 1)
            }
        }
    }
}

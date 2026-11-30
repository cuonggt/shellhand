// No `import Foundation` here: it makes `Host` ambiguous, since Foundation
// has one of its own. Nothing in this file needs it.
import Testing
@testable import Shellhand

/// The fold, which is the whole of sync that can be got wrong quietly.
///
/// Nothing here touches a disk, a store or a window: `Syncing.fold` takes
/// both sides and says what it would do, which is the shape `TransferQueue`
/// and `Replacing` have. A rule that decides whether somebody's host list
/// loses a machine should be checkable without a file.
@Suite("Syncing")
nonisolated struct SyncingTests {
    // MARK: building both sides

    private func host(
        _ id: String, _ name: String, addr: String = "10.0.0.1", revised: Int,
        group: String = "", identity: String = "", user: String = ""
    ) -> Host {
        var out = Host()
        out.id = id
        out.name = name
        out.addr = addr
        out.revised = revised
        out.groupId = group
        out.identityId = identity
        out.user = user
        return out
    }

    private func group(
        _ id: String, _ name: String, revised: Int, parent: String = "", identity: String = "",
        user: String = ""
    ) -> Group {
        var out = Group()
        out.id = id
        out.name = name
        out.revised = revised
        out.parentId = parent
        out.identityId = identity
        out.user = user
        return out
    }

    private func identity(
        _ id: String, _ name: String, revised: Int, user: String = "deploy",
        kind: Identity.Kind = .key
    ) -> Identity {
        var out = Identity()
        out.id = id
        out.name = name
        out.revised = revised
        out.user = user
        out.kind = kind
        return out
    }

    /// The file as the other Mac would have written it, through the real
    /// writer and the real parser — never a document built by hand, or the
    /// test would prove the fold against a shape nothing writes.
    private func file(
        groups: [Group] = [], hosts: [Host] = [], identities: [Identity] = [],
        deleted: [Deletion] = []
    ) throws -> Portable.Document {
        let text = try Portable.export(
            groups: groups, hosts: hosts, identities: identities, deletions: deleted,
            syncing: true)
        return try Portable.parse(text)
    }

    // MARK: what crosses

    @Test("a host only the file has arrives")
    func arrives() throws {
        let plan = try Syncing.fold(
            try file(hosts: [host("h1", "web", revised: 100)]),
            into: Snapshot(), deleted: [], at: 200)
        #expect(plan.write.hosts.count == 1)
        #expect(plan.write.hosts.first?.id == "h1")
        #expect(plan.write.hosts.first?.name == "web")
        // The stamp comes across as it stands: it is the other Mac's word for
        // when somebody last touched this host, and re-stamping it here would
        // make this Mac look like the one that changed it.
        #expect(plan.write.hosts.first?.revised == 100)
        #expect(plan.remove.isEmpty)
    }

    @Test("a host only this Mac has is left alone")
    func kept() throws {
        var mine = Snapshot()
        mine.hosts = [host("h1", "web", revised: 100)]
        let plan = try Syncing.fold(try file(), into: mine, deleted: [], at: 200)
        #expect(plan.isEmpty)
    }

    @Test("the newer copy wins, whichever Mac has it")
    func newer() throws {
        var mine = Snapshot()
        mine.hosts = [host("h1", "web", addr: "10.0.0.1", revised: 100)]

        let theirsNewer = try Syncing.fold(
            try file(hosts: [host("h1", "web", addr: "10.0.0.9", revised: 200)]),
            into: mine, deleted: [], at: 300)
        #expect(theirsNewer.write.hosts.first?.addr == "10.0.0.9")

        let mineNewer = try Syncing.fold(
            try file(hosts: [host("h1", "web", addr: "10.0.0.9", revised: 50)]),
            into: mine, deleted: [], at: 300)
        #expect(mineNewer.write.hosts.isEmpty)
    }

    /// **The rule that makes two Macs agree.** Seconds' resolution means a
    /// tie happens, and "keep mine" on both sides would never converge: each
    /// would hand its own copy back and the file would flip between them for
    /// ever.
    @Test("a tie goes to the file, so the two settle in one round")
    func tie() throws {
        var mine = Snapshot()
        mine.hosts = [host("h1", "web", addr: "10.0.0.1", revised: 100)]
        let plan = try Syncing.fold(
            try file(hosts: [host("h1", "web", addr: "10.0.0.9", revised: 100)]),
            into: mine, deleted: [], at: 300)
        #expect(plan.write.hosts.first?.addr == "10.0.0.9")
    }

    /// Identical content and a later stamp still writes, or this Mac would
    /// keep the older stamp, hand it back on the next write, and the two
    /// would trade stamps for ever with nothing changing.
    @Test("a later stamp is itself worth writing")
    func stampAlone() throws {
        var mine = Snapshot()
        mine.hosts = [host("h1", "web", revised: 100)]
        let plan = try Syncing.fold(
            try file(hosts: [host("h1", "web", revised: 200)]),
            into: mine, deleted: [], at: 300)
        #expect(plan.write.hosts.count == 1)
        #expect(plan.write.hosts.first?.revised == 200)
    }

    // MARK: deletions

    @Test("a deletion on the other Mac takes the host here")
    func deletes() throws {
        var mine = Snapshot()
        mine.hosts = [host("h1", "web", revised: 100)]
        let plan = try Syncing.fold(
            try file(deleted: [Deletion(id: "h1", kind: .host, name: "web", at: 150)]),
            into: mine, deleted: [], at: 300)
        #expect(plan.remove.map(\.id) == ["h1"])
        #expect(plan.write.hosts.isEmpty)
        // Carried on, so a third Mac that has not folded yet still hears.
        #expect(plan.remember.map(\.id) == ["h1"])
    }

    /// A deletion does not beat a later edit, or the last word would go to
    /// whoever deleted rather than whoever acted last.
    @Test("a host edited after the other Mac deleted it stays")
    func deleteLosesToLaterEdit() throws {
        var mine = Snapshot()
        mine.hosts = [host("h1", "web", revised: 200)]
        let plan = try Syncing.fold(
            try file(deleted: [Deletion(id: "h1", kind: .host, name: "web", at: 150)]),
            into: mine, deleted: [], at: 300)
        #expect(plan.remove.isEmpty)
        #expect(plan.write.hosts.isEmpty)
    }

    @Test("this Mac's deletion stands against an older copy in the file")
    func myDeletionStands() throws {
        let plan = try Syncing.fold(
            try file(hosts: [host("h1", "web", revised: 100)]),
            into: Snapshot(),
            deleted: [Deletion(id: "h1", kind: .host, name: "web", at: 150)], at: 300)
        #expect(plan.write.hosts.isEmpty)
        #expect(plan.forget.isEmpty)
    }

    @Test("a host changed elsewhere after this Mac deleted it comes back")
    func resurrects() throws {
        let plan = try Syncing.fold(
            try file(hosts: [host("h1", "web", revised: 200)]),
            into: Snapshot(),
            deleted: [Deletion(id: "h1", kind: .host, name: "web", at: 150)], at: 300)
        #expect(plan.write.hosts.map(\.id) == ["h1"])
        // The tombstone has to go, or the next fold would delete it again.
        #expect(plan.forget == ["h1"])
        #expect(plan.remember.isEmpty)
    }

    // MARK: the first fold

    /// Two Macs that each built a list of their own share no ids, so a host
    /// both call `db-01` is two records. The file's id wins — once — and
    /// after that the two agree.
    @Test("the same name under two ids becomes one record, the file's")
    func adopts() throws {
        var mine = Snapshot()
        var ours = host("local1", "db-01", addr: "10.0.0.1", revised: 100)
        ours.hasPassword = true
        mine.hosts = [ours]
        let plan = try Syncing.fold(
            try file(hosts: [host("theirs1", "db-01", addr: "10.0.0.1", revised: 100)]),
            into: mine, deleted: [], at: 300)
        #expect(plan.adopt.count == 1)
        #expect(plan.adopt.first?.from == "local1")
        #expect(plan.adopt.first?.to == "theirs1")
        // So whatever applies this knows there is a keychain item to move.
        #expect(plan.adopt.first?.hasPassword == true)
        // One record, not two: nothing is added for the file's copy.
        #expect(plan.write.hosts.count(where: { $0.id == "theirs1" }) <= 1)
    }

    @Test("two hosts of one name here cannot say which the file means")
    func adoptsNothingAmbiguous() throws {
        var mine = Snapshot()
        mine.hosts = [
            host("a", "web", revised: 100), host("b", "web", revised: 100),
        ]
        let plan = try Syncing.fold(
            try file(hosts: [host("theirs", "web", revised: 100)]),
            into: mine, deleted: [], at: 300)
        #expect(plan.adopt.isEmpty)
        #expect(plan.write.hosts.map(\.id) == ["theirs"])
    }

    /// A local id the file already lists is a record of its own, so the name
    /// matching alone must not claim it.
    @Test("a name match whose own id is in the file is not the same record")
    func adoptsNothingWhenBothListed() throws {
        var mine = Snapshot()
        mine.hosts = [host("h1", "web", revised: 100)]
        let plan = try Syncing.fold(
            try file(hosts: [
                host("h1", "web", revised: 100), host("h2", "web-01", revised: 100),
            ]),
            into: mine, deleted: [], at: 300)
        #expect(plan.adopt.isEmpty)
    }

    @Test("a group and an identity are adopted the same way")
    func adoptsEveryKind() throws {
        var mine = Snapshot()
        mine.groups = [group("g-local", "Production", revised: 100)]
        mine.identities = [identity("i-local", "deploy", revised: 100, kind: .password)]
        let plan = try Syncing.fold(
            try file(
                groups: [group("g-theirs", "Production", revised: 100)],
                identities: [identity("i-theirs", "deploy", revised: 100, kind: .password)]),
            into: mine, deleted: [], at: 300)
        #expect(plan.adopt.count == 2)
        #expect(plan.adopt.contains { $0.kind == .group && $0.to == "g-theirs" })
        // A password identity keeps its password under its bare id, so this
        // one has an item to move too.
        #expect(plan.adopt.contains { $0.kind == .identity && $0.hasPassword })
    }

    // MARK: what belongs to this Mac alone

    /// Nothing about a password travels, not even that there is one. A record
    /// arriving from the file must not claim one: the resolver reads this
    /// flag to say whose password reaches a host, and a true it cannot back
    /// with a keychain item is the one thing it must never say.
    @Test("a password, and what a machine said it is, stay this Mac's")
    func local() throws {
        var mine = Snapshot()
        var ours = host("h1", "web", addr: "10.0.0.1", revised: 100)
        ours.hasPassword = true
        ours.os = "ubuntu"
        ours.osName = "Ubuntu 22.04.3 LTS"
        ours.osSeen = 1_800_000_000
        mine.hosts = [ours]

        let plan = try Syncing.fold(
            try file(hosts: [host("h1", "web", addr: "10.0.0.9", revised: 200)]),
            into: mine, deleted: [], at: 300)
        let written = try #require(plan.write.hosts.first)
        #expect(written.addr == "10.0.0.9")
        #expect(written.hasPassword)
        #expect(written.os == "ubuntu")
        #expect(written.osName == "Ubuntu 22.04.3 LTS")
        #expect(written.osSeen == 1_800_000_000)
    }

    @Test("a group's password stays this Mac's too")
    func localGroup() throws {
        var mine = Snapshot()
        var ours = group("g1", "Production", revised: 100, user: "ubuntu")
        ours.hasPassword = true
        mine.groups = [ours]
        let plan = try Syncing.fold(
            try file(groups: [group("g1", "Production", revised: 200, user: "deploy")]),
            into: mine, deleted: [], at: 300)
        let written = try #require(plan.write.groups.first)
        #expect(written.user == "deploy")
        #expect(written.hasPassword)
    }

    @Test("what counts as an edit leaves out the stamp, the OS and the password")
    func edits() {
        var a = host("h1", "web", revised: 100)
        var b = a
        b.revised = 999
        b.os = "debian"
        b.osName = "Debian 12"
        b.osSeen = 1
        b.hasPassword = true
        #expect(!Syncing.edited(a, from: b))
        a.addr = "10.0.0.9"
        #expect(Syncing.edited(a, from: b))
    }

    // MARK: nothing left dangling

    @Test("a host whose group the other Mac deleted loses the group, not the host")
    func danglingGroup() throws {
        var mine = Snapshot()
        mine.groups = [group("g1", "Production", revised: 100)]
        mine.hosts = [host("h1", "web", revised: 100, group: "g1")]
        let plan = try Syncing.fold(
            try file(deleted: [Deletion(id: "g1", kind: .group, name: "Production", at: 150)]),
            into: mine, deleted: [], at: 300)
        #expect(plan.remove.map(\.id) == ["g1"])
        #expect(plan.write.hosts.first?.id == "h1")
        #expect(plan.write.hosts.first?.groupId == "")
    }

    @Test("a record naming an identity that is gone loses the pointer")
    func danglingIdentity() throws {
        var mine = Snapshot()
        mine.identities = [identity("i1", "deploy", revised: 100)]
        mine.groups = [group("g1", "Production", revised: 100, identity: "i1")]
        mine.hosts = [host("h1", "web", revised: 100, identity: "i1")]
        let plan = try Syncing.fold(
            try file(deleted: [Deletion(id: "i1", kind: .identity, name: "deploy", at: 150)]),
            into: mine, deleted: [], at: 300)
        #expect(plan.write.groups.first?.identityId == "")
        #expect(plan.write.hosts.first?.identityId == "")
    }

    @Test("a group whose parent is gone goes to the top")
    func danglingParent() throws {
        var mine = Snapshot()
        mine.groups = [
            group("g1", "Production", revised: 100),
            group("g2", "EU", revised: 100, parent: "g1"),
        ]
        let plan = try Syncing.fold(
            try file(deleted: [Deletion(id: "g1", kind: .group, name: "Production", at: 150)]),
            into: mine, deleted: [], at: 300)
        #expect(plan.write.groups.first { $0.id == "g2" }?.parentId == "")
    }

    /// The loop guard every walk over the tree carries, at the one place two
    /// Macs can build a loop neither of them has: A under B here, B under A
    /// there. A rotted guard hangs the window.
    @Test("a loop the two Macs build between them is refused")
    func loop() throws {
        var mine = Snapshot()
        mine.groups = [
            group("g1", "Production", revised: 100),
            group("g2", "EU", revised: 100, parent: "g1"),
        ]
        // The other Mac filed Production inside EU.
        #expect(throws: PortableError.self) {
            try Syncing.fold(
                try file(groups: [
                    group("g1", "Production", revised: 200, parent: "g2"),
                    group("g2", "EU", revised: 100, parent: "g1"),
                ]),
                into: mine, deleted: [], at: 300)
        }
    }

    // MARK: the file itself

    @Test("the writer and the reader agree about ids, stamps and deletions")
    func roundTrip() throws {
        let document = try file(
            groups: [group("g1", "Production", revised: 111, user: "ubuntu")],
            hosts: [host("h1", "web", revised: 222, group: "g1")],
            identities: [identity("i1", "deploy", revised: 333)],
            deleted: [Deletion(id: "gone", kind: .host, name: "old", at: 444)])
        #expect(document.version == Portable.syncFrom)
        #expect(document.hosts.first?.id == "h1")
        #expect(document.hosts.first?.revised == 222)
        #expect(document.groups.first?.id == "g1")
        #expect(document.identities.first?.revised == 333)
        #expect(document.deleted.first?.id == "gone")
        #expect(document.deleted.first?.kind == .host)
        #expect(document.deleted.first?.at == 444)
    }

    /// An export is names and no ids, so that every copy of this app can read
    /// it. Only the sync file carries the bookkeeping.
    @Test("an export carries no ids, no stamps and no deletions")
    func exportIsNotASyncFile() throws {
        let text = try Portable.export(
            groups: [group("g1", "Production", revised: 111)],
            hosts: [host("h1", "web", revised: 222, group: "g1")],
            deletions: [Deletion(id: "gone", kind: .host, name: "old", at: 444)])
        #expect(!text.contains("revised"))
        #expect(!text.contains("deleted"))
        #expect(!text.contains("h1"))
        #expect(try Portable.parse(text).version < Portable.syncFrom)
    }

    @Test("a file older than sync is not folded")
    func refusesAnExport() throws {
        let text = try Portable.export(
            groups: [], hosts: [host("h1", "web", revised: 1)], identities: [])
        #expect(throws: PortableError.self) {
            try Syncing.fold(try Portable.parse(text), into: Snapshot(), deleted: [], at: 1)
        }
    }

    @Test("ids and stamps are refused below version 6")
    func refusesIdsInAnOlderFile() throws {
        #expect(throws: PortableError.self) {
            try Portable.parse("""
                version: 5
                hosts:
                  - id: h1
                    name: web
                    addr: 10.0.0.1
                """)
        }
        #expect(throws: PortableError.self) {
            try Portable.parse("""
                version: 5
                deleted:
                  - id: h1
                    kind: host
                """)
        }
    }

    @Test("a file that contradicts itself is refused whole")
    func refusesNonsense() throws {
        // A host filed in a group the file does not declare.
        #expect(throws: PortableError.self) {
            try Syncing.fold(
                try Portable.parse("""
                    version: 6
                    hosts:
                      - id: h1
                        revised: 1
                        name: web
                        addr: 10.0.0.1
                        group: Nowhere
                    """),
                into: Snapshot(), deleted: [], at: 2)
        }
        // Two hosts under one id would make one record of two.
        #expect(throws: PortableError.self) {
            try Syncing.fold(
                try Portable.parse("""
                    version: 6
                    hosts:
                      - id: h1
                        revised: 1
                        name: web
                        addr: 10.0.0.1
                      - id: h1
                        revised: 1
                        name: db
                        addr: 10.0.0.2
                    """),
                into: Snapshot(), deleted: [], at: 2)
        }
    }

    // MARK: two Macs over one file

    /// What the whole thing is for, driven end to end as a rule: two lists
    /// and one file, folded each way until both hold the same thing.
    ///
    /// Only the fold and the document are exercised — no store, no watcher —
    /// which is exactly the point: if this converges, the rest is plumbing.
    @Test("two Macs folding one file arrive at the same list")
    func twoMacs() throws {
        /// One Mac: its list, and the tombstones it holds.
        struct Mac {
            var snapshot = Snapshot()
            var deleted: [Deletion] = []

            /// The file this Mac would write.
            func writes() throws -> Portable.Document {
                try Portable.parse(
                    try Portable.export(
                        groups: snapshot.groups, hosts: snapshot.hosts,
                        identities: snapshot.identities, deletions: deleted, syncing: true))
            }

            /// Folding a file in, applied the way the store would apply it.
            mutating func folds(_ file: Portable.Document, at now: Int) throws -> Syncing.Plan {
                let plan = try Syncing.fold(
                    file, into: snapshot, deleted: deleted, at: now)
                for move in plan.adopt {
                    switch move.kind {
                    case .host:
                        for at in snapshot.hosts.indices where snapshot.hosts[at].id == move.from {
                            snapshot.hosts[at].id = move.to
                        }
                        for at in snapshot.hosts.indices
                        where snapshot.hosts[at].groupId == move.from {
                            snapshot.hosts[at].groupId = move.to
                        }
                    case .group:
                        for at in snapshot.groups.indices
                        where snapshot.groups[at].id == move.from {
                            snapshot.groups[at].id = move.to
                        }
                        for at in snapshot.hosts.indices
                        where snapshot.hosts[at].groupId == move.from {
                            snapshot.hosts[at].groupId = move.to
                        }
                        for at in snapshot.groups.indices
                        where snapshot.groups[at].parentId == move.from {
                            snapshot.groups[at].parentId = move.to
                        }
                    case .identity:
                        for at in snapshot.identities.indices
                        where snapshot.identities[at].id == move.from {
                            snapshot.identities[at].id = move.to
                        }
                        for at in snapshot.hosts.indices
                        where snapshot.hosts[at].identityId == move.from {
                            snapshot.hosts[at].identityId = move.to
                        }
                        for at in snapshot.groups.indices
                        where snapshot.groups[at].identityId == move.from {
                            snapshot.groups[at].identityId = move.to
                        }
                    }
                }
                for host in plan.write.hosts { put(host, into: &snapshot.hosts) }
                for group in plan.write.groups { put(group, into: &snapshot.groups) }
                for identity in plan.write.identities { put(identity, into: &snapshot.identities) }
                for gone in plan.remove {
                    snapshot.hosts.removeAll { $0.id == gone.id && gone.kind == .host }
                    snapshot.groups.removeAll { $0.id == gone.id && gone.kind == .group }
                    snapshot.identities.removeAll { $0.id == gone.id && gone.kind == .identity }
                    deleted.append(gone)
                }
                deleted.append(contentsOf: plan.remember)
                deleted.removeAll { plan.forget.contains($0.id) }
                return plan
            }

            private func put<T: Syncable>(_ record: T, into list: inout [T]) {
                if let at = list.firstIndex(where: { $0.id == record.id }) {
                    list[at] = record
                } else {
                    list.append(record)
                }
            }
        }

        var a = Mac()
        var b = Mac()
        a.snapshot.groups = [group("ag", "Production", revised: 100, user: "ubuntu")]
        a.snapshot.hosts = [
            host("ah1", "web", addr: "10.0.0.1", revised: 100, group: "ag"),
            host("ah2", "db-01", addr: "10.0.0.2", revised: 100),
        ]
        // B built its own list, and calls one of the same machines the same
        // thing under an id of its own.
        b.snapshot.hosts = [
            host("bh1", "db-01", addr: "10.0.0.2", revised: 100),
            host("bh2", "cache", addr: "10.0.0.3", revised: 100),
        ]

        // A publishes; B folds it in.
        _ = try b.folds(try a.writes(), at: 200)
        #expect(b.snapshot.hosts.count == 3)
        #expect(b.snapshot.hosts.contains { $0.id == "ah2" })
        #expect(!b.snapshot.hosts.contains { $0.id == "bh1" })
        #expect(b.snapshot.groups.map(\.id) == ["ag"])
        #expect(b.snapshot.hosts.first { $0.id == "ah1" }?.groupId == "ag")

        // B writes back; A folds, and now holds everything.
        _ = try a.folds(try b.writes(), at: 300)
        #expect(a.snapshot.hosts.count == 3)
        #expect(Set(a.snapshot.hosts.map(\.id)) == Set(b.snapshot.hosts.map(\.id)))

        // A renames a host and deletes another; both reach B as what they are.
        for at in a.snapshot.hosts.indices where a.snapshot.hosts[at].id == "ah1" {
            a.snapshot.hosts[at].name = "web-01"
            a.snapshot.hosts[at].revised = 400
        }
        a.snapshot.hosts.removeAll { $0.id == "bh2" }
        a.deleted.append(Deletion(id: "bh2", kind: .host, name: "cache", at: 400))

        _ = try b.folds(try a.writes(), at: 500)
        #expect(b.snapshot.hosts.count == 2)
        #expect(b.snapshot.hosts.contains { $0.name == "web-01" })
        // The rename did not arrive as a second host.
        #expect(!b.snapshot.hosts.contains { $0.name == "web" })
        #expect(!b.snapshot.hosts.contains { $0.id == "bh2" })

        // And it has settled: folding either way again changes nothing.
        #expect(try b.folds(try a.writes(), at: 600).isEmpty)
        #expect(try a.folds(try b.writes(), at: 700).isEmpty)
    }
}

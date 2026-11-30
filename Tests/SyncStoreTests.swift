import Foundation
import Testing
@testable import Shellhand

/// `Foundation.Host` exists, so the app's own has to be named.
private typealias AppHost = Shellhand.Host

/// What a fold does to a real store: the stamps, the tombstones, and the id
/// rewrite that makes two Macs agree.
///
/// Driven against a scratch database through the same code path the app runs,
/// as `HostStoreTests` is — the fold's own rules are held in `SyncingTests`,
/// which needs no disk at all. What is here is the half that can corrupt a
/// list quietly: a referrer left pointing at an id nothing answers to.
@MainActor
@Suite("Syncing the store")
struct SyncStoreTests {
    private func scratch() -> HostStore {
        HostStore(dbPath: TestScratch.database())
    }

    /// The file one Mac would write from the records given, through the real
    /// writer — never a document typed out here.
    private func file(
        groups: [Group] = [], hosts: [AppHost] = [], identities: [Identity] = [],
        deleted: [Deletion] = []
    ) throws -> String {
        try Portable.export(
            groups: groups, hosts: hosts, identities: identities, deletions: deleted,
            syncing: true)
    }

    // MARK: stamps

    @Test("saving stamps a record, and the OS question does not")
    func stamps() async throws {
        let store = scratch()
        await store.refresh()
        let saved = try #require(await store.save(AppHost(name: "web", addr: "10.0.0.1")))
        #expect(saved.revised > 0)

        // Learning what the machine is saves the host again. Counted as an
        // edit, every host would be re-stamped every day, win every fold and
        // rewrite the file each morning for nothing.
        var learned = saved
        learned.os = "ubuntu"
        learned.osName = "Ubuntu 22.04.3 LTS"
        learned.osSeen = 1_800_000_000
        let after = try #require(await store.save(learned))
        #expect(after.revised == saved.revised)

        // Something somebody typed does stamp it.
        var edited = after
        edited.addr = "10.0.0.9"
        let moved = try #require(await store.save(edited))
        #expect(moved.revised >= saved.revised)
        #expect(moved.os == "ubuntu", "learning was undone")
    }

    @Test("deleting leaves a tombstone, and deleting a group stamps what it held")
    func tombstones() async throws {
        let store = scratch()
        await store.refresh()
        let prod = try #require(await store.save(Group(name: "Production")))
        let host = try #require(
            await store.save(AppHost(name: "web", addr: "10.0.0.1", groupId: prod.id)))

        await store.delete(prod)
        let gone = try await Core.shared.deletions(db: store.dbPath)
        #expect(gone.map(\.id) == [prod.id])
        #expect(gone.first?.kind == .group)
        #expect(gone.first?.name == "Production")

        // The host was re-filed rather than deleted, and that re-filing is an
        // edit of its own: a Mac told only that the group is gone would leave
        // its hosts pointing at nothing.
        await store.refresh()
        let after = try #require(store.snapshot.hosts.first { $0.id == host.id })
        #expect(after.groupId == "")
        #expect(after.revised >= host.revised)
    }

    // MARK: folding

    @Test("a fold writes the file's records and takes away what it says is gone")
    func folds() async throws {
        let store = scratch()
        await store.refresh()
        let mine = try #require(await store.save(AppHost(name: "old", addr: "10.0.0.8")))

        // Stamps are real epoch seconds, so the other Mac's have to be too:
        // a 9,000 reads as 1970 and loses to everything the store writes.
        let later = Store.now() + 60
        let text = try file(
            hosts: [hostRecord("h1", "web", addr: "10.0.0.1", revised: later)],
            deleted: [Deletion(id: mine.id, kind: .host, name: "old", at: later)])
        let report = try await Core.shared.foldSyncFile(db: store.dbPath, text: text)
        #expect(!report.isEmpty)
        await store.refresh()
        #expect(store.snapshot.hosts.map(\.name) == ["web"])
        #expect(store.snapshot.hosts.first?.id == "h1")

        // The file's tombstone is kept, so the next write carries it to a
        // third Mac that has not folded yet.
        let gone = try await Core.shared.deletions(db: store.dbPath)
        #expect(gone.contains { $0.id == mine.id })
    }

    /// The rewrite that makes the first fold work, and the one that can wreck
    /// a list: everything pointing at the old id has to move with it.
    @Test("adopting the file's id takes every pointer along")
    func adopts() async throws {
        let store = scratch()
        await store.refresh()
        let prod = try #require(await store.save(Group(name: "Production")))
        let deploy = try #require(await store.save(Identity(name: "deploy", user: "ubuntu")))
        let eu = try #require(await store.save(Group(name: "EU", parentId: prod.id)))
        try #require(await store.save(
            AppHost(name: "web", addr: "10.0.0.1", identityId: deploy.id, groupId: prod.id)))

        // The other Mac holds the same three under ids of its own, and its
        // copies are **older** — so nothing of the file's is written and the
        // ids move on their own. That is the case that found the bug: the
        // pointers were put right by the adoption and then cleared again by
        // a settle that had only rewritten each record's own id.
        let earlier = Store.now() - 60
        let text = try file(
            groups: [
                groupRecord("g-prod", "Production", revised: earlier),
                groupRecord("g-eu", "EU", revised: earlier, parent: "Production"),
            ],
            hosts: [
                hostRecord(
                    "h-web", "web", addr: "10.0.0.1", revised: earlier, group: "Production",
                    identity: "deploy")
            ],
            identities: [identityRecord("i-deploy", "deploy", revised: earlier, user: "ubuntu")])
        _ = try await Core.shared.foldSyncFile(db: store.dbPath, text: text)
        await store.refresh()

        // One of each, under the file's ids.
        #expect(store.snapshot.groups.count == 2)
        #expect(Set(store.snapshot.groups.map(\.id)) == ["g-prod", "g-eu"])
        #expect(store.snapshot.identities.map(\.id) == ["i-deploy"])
        #expect(store.snapshot.hosts.map(\.id) == ["h-web"])

        // And nothing is left pointing at an id that is gone.
        let host = try #require(store.snapshot.hosts.first)
        #expect(host.groupId == "g-prod")
        #expect(host.identityId == "i-deploy")
        #expect(store.snapshot.groups.first { $0.id == "g-eu" }?.parentId == "g-prod")
        #expect(!store.snapshot.groups.contains { $0.id == prod.id })
        #expect(!store.snapshot.groups.contains { $0.id == eu.id })
    }

    /// A host's password is filed under its **id**, so an adoption has to
    /// move the keychain item as well as the row — and the flag must never
    /// outlive the item.
    @Test("an adopted host's password moves with it")
    func adoptsAPassword() async throws {
        let store = scratch()
        // A service of the test's own, or this writes the user's keychain.
        let service = "Shellhand test \(UUID().uuidString)"
        store.keychainService = service
        let sync = SyncFile.shared(for: store.dbPath)
        sync.keychainService = service
        defer {
            try? Keychain.remove(Keychain.account(host: "h-web"), service: service)
        }
        await store.refresh()
        let mine = try #require(
            await store.save(
                AppHost(name: "web", addr: "10.0.0.1"), password: .set("hunter2")))
        #expect(mine.hasPassword)
        #expect(Keychain.has(Keychain.account(host: mine.id), service: service))

        let folder = TestScratch.directory("sync-password")
        sync.place = .folder(folder)
        sync.reload = { [store] in await store.refresh() }
        let text = try file(
            hosts: [
                hostRecord("h-web", "web", addr: "10.0.0.1", revised: Store.now() - 60)
            ])
        try text.write(
            toFile: (folder as NSString).appendingPathComponent(SyncFile.filename),
            atomically: true, encoding: .utf8)
        let looked = try await Core.shared.syncPlan(db: store.dbPath, text: text)
        #expect(looked.adopted.count == 1)
        #expect(looked.adopted.first?.hasPassword == true)

        await sync.fold()
        await store.refresh()
        let after = try #require(store.snapshot.hosts.first)
        #expect(after.id == "h-web")
        #expect(after.hasPassword, "the list stopped claiming a password it still has")
        #expect(Keychain.has(Keychain.account(host: "h-web"), service: service))
        #expect(
            try Keychain.password(for: Keychain.account(host: "h-web"), service: service)
                == "hunter2")
        #expect(!Keychain.has(Keychain.account(host: mine.id), service: service))
    }

    /// Nothing about a password travels. A record arriving from the file must
    /// not bring a flag with it: the resolver reads it to say whose password
    /// reaches a host, and one it cannot back with a keychain item is the
    /// single thing it must never claim.
    @Test("a password on the other Mac does not arrive as one here")
    func noPasswordTravels() async throws {
        let store = scratch()
        await store.refresh()
        var theirs = hostRecord("h1", "web", addr: "10.0.0.1", revised: Store.now())
        theirs.hasPassword = true
        _ = try await Core.shared.foldSyncFile(db: store.dbPath, text: try file(hosts: [theirs]))
        await store.refresh()
        #expect(store.snapshot.hosts.first?.hasPassword == false)
    }

    @Test("the file this Mac writes folds back into it as nothing")
    func roundTrips() async throws {
        let store = scratch()
        await store.refresh()
        let prod = try #require(await store.save(Group(name: "Production")))
        try #require(await store.save(
            AppHost(name: "web", addr: "10.0.0.1", groupId: prod.id, tags: ["eu", "edge"])))
        try #require(await store.save(Identity(name: "deploy", user: "ubuntu")))

        let text = try await Core.shared.syncFile(db: store.dbPath)
        let report = try await Core.shared.foldSyncFile(db: store.dbPath, text: text)
        #expect(report.isEmpty, "a Mac folding its own file changed something")
        await store.refresh()
        #expect(store.snapshot.hosts.count == 1)
        #expect(store.snapshot.hosts.first?.tags == ["eu", "edge"])
        #expect(store.snapshot.groups.count == 1)
        #expect(store.snapshot.identities.count == 1)
    }

    // MARK: the file on disk

    @Test("a chosen folder is written, read back and folded")
    func throughAFolder() async throws {
        let store = scratch()
        await store.refresh()
        try #require(await store.save(AppHost(name: "web", addr: "10.0.0.1")))

        let folder = TestScratch.directory("sync")
        let sync = SyncFile.shared(for: store.dbPath)
        sync.reload = { [store] in await store.refresh() }
        sync.place = .folder(folder)
        await sync.write()

        let written = try String(
            contentsOfFile: (folder as NSString).appendingPathComponent(SyncFile.filename),
            encoding: .utf8)
        #expect(written.contains("name: web"))
        #expect(written.contains("version: 6"))
        // A sync file says what it is and where not to put it.
        #expect(written.contains("Shellhand sync file"))

        // Another Mac adds a host to the same file; this one folds it in.
        let theirs = try file(hosts: [
            hostRecord("h1", "web", addr: "10.0.0.1", revised: Store.now() - 60),
            hostRecord("h2", "db-01", addr: "10.0.0.2", revised: Store.now() - 60),
        ])
        try theirs.write(
            toFile: (folder as NSString).appendingPathComponent(SyncFile.filename),
            atomically: true, encoding: .utf8)
        await sync.fold()
        await store.refresh()
        #expect(Set(store.snapshot.hosts.map(\.name)) == ["web", "db-01"])
    }

    /// A folder whatever syncs it has half written reads as broken YAML. Said
    /// rather than dropped, and the list is left as it was.
    @Test("a file that cannot be read is said, and changes nothing")
    func brokenFile() async throws {
        let store = scratch()
        await store.refresh()
        try #require(await store.save(AppHost(name: "web", addr: "10.0.0.1")))

        let folder = TestScratch.directory("sync-broken")
        let sync = SyncFile.shared(for: store.dbPath)
        sync.reload = { [store] in await store.refresh() }
        sync.place = .folder(folder)
        try "version: 6\nhosts: [{".write(
            toFile: (folder as NSString).appendingPathComponent(SyncFile.filename),
            atomically: true, encoding: .utf8)
        await sync.fold()
        #expect(sync.lastError != nil)
        await store.refresh()
        #expect(store.snapshot.hosts.map(\.name) == ["web"])
    }

    // MARK: records as the other Mac would hold them

    private func hostRecord(
        _ id: String, _ name: String, addr: String, revised: Int, group: String = "",
        identity: String = ""
    ) -> AppHost {
        var out = AppHost()
        out.id = id
        out.name = name
        out.addr = addr
        out.revised = revised
        out.groupId = group
        out.identityId = identity
        return out
    }

    private func groupRecord(
        _ id: String, _ name: String, revised: Int, parent: String = ""
    ) -> Group {
        var out = Group()
        out.id = id
        out.name = name
        out.revised = revised
        out.parentId = parent
        return out
    }

    private func identityRecord(
        _ id: String, _ name: String, revised: Int, user: String
    ) -> Identity {
        var out = Identity()
        out.id = id
        out.name = name
        out.revised = revised
        out.user = user
        return out
    }
}

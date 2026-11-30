import Foundation
import Testing

@testable import Shellhand

private typealias AppHost = Shellhand.Host

/// Keeping the sync file on one of your own hosts, over a real `ssh`.
///
/// The same shape `LearnOSTests` has, and for the same reason: every piece
/// below this has tests of its own — the fold, the document, the store, the
/// SFTP conversation against OpenSSH's own server — and what had none was
/// them joined up. Connecting, writing a file, reading it back and folding it
/// is one breath, and a join nobody drives is where this project keeps
/// finding its bugs.
///
/// It connects to macOS's own `sshd`, started for this test on a loopback
/// port with keys made in `TestScratch`, and **off the user's `~/.ssh`** the
/// way every connection in this suite is. **Every path is absolute and under
/// `TestScratch`**: the server runs as you, with your real home for a working
/// directory, so a relative path here would put the file in it.
@Suite("Syncing through a host", .timeLimit(.minutes(1)))
nonisolated struct SyncHostTests {
    /// A store holding one host pointing at `server`, and that host's id.
    @MainActor
    private func store(_ named: String, for server: LocalSSHD) async -> (String, String) {
        let store = HostStore(dbPath: TestScratch.database("\(named).sqlite"))
        await store.refresh()
        var host = AppHost(name: "local-sshd", addr: "127.0.0.1", port: server.port)
        host.user = server.user
        host.keyPath = server.clientKey
        let saved = await store.save(host)
        return (store.dbPath, saved?.id ?? "")
    }

    // MARK: where a path lands

    /// `~` is the **shell's** doing and there is no shell on an sftp
    /// subsystem, so a path beginning `~/` handed over reaches a folder of
    /// that name — the kind of thing somebody finds months later.
    @Test("a path is taken as given when absolute and under home otherwise")
    func wherePathsLand() {
        #expect(Core.remote("/srv/list.yml", under: "/Users/sam") == "/srv/list.yml")
        #expect(Core.remote(".shellhand/list.yml", under: "/Users/sam")
            == "/Users/sam/.shellhand/list.yml")
        #expect(Core.remote("~/.shellhand/list.yml", under: "/Users/sam")
            == "/Users/sam/.shellhand/list.yml")
        #expect(Core.remote("  list.yml  ", under: "/Users/sam") == "/Users/sam/list.yml")
        // A far end that said nothing about home still gives a usable path
        // rather than one beginning with a slash it did not ask for.
        #expect(Core.remote("list.yml", under: "") == "./list.yml")
    }

    // MARK: the file, on a real host

    @Test("the file is written to a host and read back whole")
    func writesAndReads() async throws {
        let server = try LocalSSHD(writable: true)
        defer { server.stop() }
        let folder = try LocalSSHD.settled(TestScratch.directory("sync-host"))
        let at = folder + "/deep/" + SyncFile.filename

        let (db, id) = await store("sync-host", for: server)
        // Nothing there yet is not a failure: this Mac may be the first.
        #expect(try await Core.shared.syncFileOn(
            db: db, hostID: id, path: at, fixed: server.isolation()) == nil)

        let mine = try await Core.shared.syncFile(db: db)
        // The folder it goes in is made on the way.
        try await Core.shared.putSyncFileOn(
            db: db, hostID: id, path: at, text: mine, fixed: server.isolation())

        let back = try await Core.shared.syncFileOn(
            db: db, hostID: id, path: at, fixed: server.isolation())
        #expect(back == mine)
        #expect(back?.contains("local-sshd") == true)
        // Written beside the name and moved onto it, so nothing is left over.
        #expect(!FileManager.default.fileExists(atPath: at + ".new"))
    }

    @Test("writing again replaces what is there, leaving nothing beside it")
    func replaces() async throws {
        let server = try LocalSSHD(writable: true)
        defer { server.stop() }
        let at = try LocalSSHD.settled(TestScratch.directory("sync-host-again"))
            + "/" + SyncFile.filename
        let (db, id) = await store("sync-host-again", for: server)

        try await Core.shared.putSyncFileOn(
            db: db, hostID: id, path: at, text: "version: 6\n", fixed: server.isolation())
        // SFTP 3 has no rename that replaces — OpenSSH refuses one onto a
        // path that exists — so the second write is the one that proves the
        // name is taken away first.
        try await Core.shared.putSyncFileOn(
            db: db, hostID: id, path: at, text: "version: 6\nhosts: []\n",
            fixed: server.isolation())

        let back = try await Core.shared.syncFileOn(
            db: db, hostID: id, path: at, fixed: server.isolation())
        #expect(back == "version: 6\nhosts: []\n")
        #expect(!FileManager.default.fileExists(atPath: at + ".new"))
    }

    // MARK: two Macs, one host

    /// What the whole thing is for. Two stores, one machine holding the file
    /// between them, driven through `SyncFile` rather than through `Core` —
    /// so the read, the fold, the keychain step and the write back are all
    /// the ones the app runs.
    @Test("two Macs keep one list through a host")
    @MainActor
    func twoMacsThroughAHost() async throws {
        let server = try LocalSSHD(writable: true)
        defer { server.stop() }
        let at = try LocalSSHD.settled(TestScratch.directory("sync-host-pair"))
            + "/" + SyncFile.filename

        /// A Mac: its own store, pointed at the same path on the same host.
        func mac(_ named: String) async -> (store: HostStore, sync: SyncFile, hostID: String) {
            let store = HostStore(dbPath: TestScratch.database("\(named).sqlite"))
            await store.refresh()
            var box = AppHost(name: "local-sshd", addr: "127.0.0.1", port: server.port)
            box.user = server.user
            box.keyPath = server.clientKey
            let saved = await store.save(box)
            let sync = SyncFile.shared(for: store.dbPath)
            sync.fixed = server.isolation()
            sync.reload = { [store] in await store.refresh() }
            sync.place = .host(id: saved?.id ?? "", path: at)
            return (store, sync, saved?.id ?? "")
        }

        let a = await mac("mac-a")
        let b = await mac("mac-b")
        defer {
            a.sync.turnOff()
            b.sync.turnOff()
        }

        // A puts its list on the host. Both Macs already hold the host they
        // sync through, under ids of their own, so this is also the first
        // fold's adoption over a real connection.
        try #require(await a.store.save(AppHost(name: "web", addr: "10.0.0.1")) != nil)
        await a.sync.syncNow()
        #expect(a.sync.lastError == nil)

        // B reads it, folds it, and writes back whatever it had of its own.
        try #require(await b.store.save(AppHost(name: "db-01", addr: "10.0.0.2")) != nil)
        await b.sync.syncNow()
        #expect(b.sync.lastError == nil)
        #expect(Set(b.store.snapshot.hosts.map(\.name)) == ["local-sshd", "web", "db-01"])
        // **The host it syncs through was in the list it just folded**, and
        // the first fold gave that host A's id. B has to follow it, or every
        // sync from here on goes to a record that is gone.
        #expect(b.sync.host?.id != b.hostID)
        #expect(b.store.snapshot.hosts.contains { $0.id == b.sync.host?.id })

        // And A picks up B's.
        await a.sync.syncNow()
        #expect(a.sync.lastError == nil)
        #expect(Set(a.store.snapshot.hosts.map(\.name)) == ["local-sshd", "web", "db-01"])

        // A rename crosses as a rename, which is the whole reason the file
        // carries ids: by name it is a deletion and an addition at once.
        var web = try #require(a.store.snapshot.hosts.first { $0.name == "web" })
        web.name = "web-01"
        try #require(await a.store.save(web) != nil)
        await a.sync.syncNow()
        await b.sync.syncNow()
        #expect(Set(b.store.snapshot.hosts.map(\.name)) == ["local-sshd", "web-01", "db-01"])

        // A deletion crosses too, which needs the tombstone: without one B
        // reads the host as something of its own and hands it straight back.
        let gone = try #require(a.store.snapshot.hosts.first { $0.name == "db-01" })
        await a.store.delete(gone)
        await a.sync.syncNow()
        await b.sync.syncNow()
        #expect(Set(b.store.snapshot.hosts.map(\.name)) == ["local-sshd", "web-01"])

        // And it has settled: neither Mac has anything left to say.
        let settled = try #require(try? String(contentsOfFile: at, encoding: .utf8))
        await a.sync.syncNow()
        await b.sync.syncNow()
        let after = try #require(try? String(contentsOfFile: at, encoding: .utf8))
        #expect(settled == after, "the two Macs are still rewriting the file at each other")
    }

    /// A host that cannot be reached is said, and the list is left alone.
    @Test("a host that refuses is reported, and changes nothing")
    @MainActor
    func refused() async throws {
        let store = HostStore(dbPath: TestScratch.database("sync-host-refused.sqlite"))
        await store.refresh()
        // Port 1, which fails at once and reaches nothing.
        var box = AppHost(name: "nowhere", addr: "127.0.0.1", port: 1)
        box.user = "nobody"
        let saved = try #require(await store.save(box))
        try #require(await store.save(AppHost(name: "web", addr: "10.0.0.1")) != nil)

        let sync = SyncFile.shared(for: store.dbPath)
        sync.reload = { [store] in await store.refresh() }
        sync.place = .host(id: saved.id, path: "/tmp/nothing-here.yml")
        defer { sync.turnOff() }

        await sync.syncNow()
        #expect(sync.lastError != nil)
        await store.refresh()
        #expect(Set(store.snapshot.hosts.map(\.name)) == ["nowhere", "web"])
    }
}

import Foundation
import Testing
@testable import Shellhand

/// `Foundation.Host` exists, so the app's own has to be named.
private typealias AppHost = Shellhand.Host

/// Two lists and one folder, driven as two Macs: a real file on a real disk,
/// a real watcher, and the debounce between them.
///
/// Everything below this is already held — the fold as a rule in
/// `SyncingTests`, the store's side in `SyncStoreTests`, both of which call
/// `fold()` and `write()` themselves. **What only this can say is that the
/// two ever talk**: that a change on one Mac wakes the other without anybody
/// asking it to, and that the pair then stops rather than handing the file
/// back and forth for ever. A documented capability with nothing calling it
/// reads as working code, which is the trap `FilesModel.close()` and
/// `withAliases` both sat in.
///
/// Timed out rather than polled for ever, and with a minute over the suite:
/// a loop guard that failed would otherwise spin writing files.
@MainActor
@Suite("Two Macs over one folder", .timeLimit(.minutes(1)))
struct SyncFolderTests {
    /// A Mac: its own store, its own `SyncFolder`, pointed at the folder
    /// given and wired the way the window wires them.
    private func mac(in folder: String) async -> (store: HostStore, sync: SyncFolder) {
        let store = HostStore(dbPath: TestScratch.database())
        await store.refresh()
        let sync = SyncFolder.shared(for: store.dbPath)
        sync.reload = { [store] in await store.refresh() }
        store.listChanged = { sync.listChanged() }
        sync.folder = folder
        // Awaited, so the watcher is up before anything is changed: started
        // as a detached task there is a window between folding and watching
        // in which the other Mac's write is simply missed.
        await sync.start()
        return (store, sync)
    }

    /// Waits for something to become true, or says what never did.
    ///
    /// Polled, which this repository otherwise avoids — but a file-system
    /// event has no continuation to hang off, and the thing being tested is
    /// precisely that one arrives. The deadline is what keeps a failure a
    /// failure rather than a hang.
    private func settles(
        _ what: String, within seconds: Double = 15,
        _ ready: @MainActor () -> Bool
    ) async -> Bool {
        let until = Date().addingTimeInterval(seconds)
        while Date() < until {
            if ready() { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        Issue.record("never settled: \(what)")
        return false
    }

    @Test("adding, renaming and deleting on one Mac all reach the other")
    func crosses() async throws {
        let folder = TestScratch.directory("two-macs")
        let a = await mac(in: folder)
        let b = await mac(in: folder)
        defer {
            a.sync.turnOff()
            b.sync.turnOff()
        }

        // **Added.** Nothing is called on B: its watcher sees the folder
        // change and folds of its own accord.
        try #require(await a.store.save(AppHost(name: "web", addr: "10.0.0.1")) != nil)
        #expect(await settles("web reaching the other Mac") {
            b.store.snapshot.hosts.contains { $0.name == "web" }
        })
        #expect(b.store.snapshot.hosts.count == 1)

        // **Renamed**, which is the whole reason the file carries ids: by
        // name this is a deletion and an addition at once, and B would end
        // with two hosts.
        var host = try #require(a.store.snapshot.hosts.first)
        host.name = "web-01"
        try #require(await a.store.save(host) != nil)
        #expect(await settles("the rename reaching the other Mac") {
            b.store.snapshot.hosts.map(\.name) == ["web-01"]
        })

        // **Deleted**, which needs the tombstone: without one B reads the
        // host as something of its own and hands it straight back.
        let gone = try #require(a.store.snapshot.hosts.first)
        await a.store.delete(gone)
        #expect(await settles("the deletion reaching the other Mac") {
            b.store.snapshot.hosts.isEmpty
        })
        #expect(a.sync.lastError == nil)
        #expect(b.sync.lastError == nil)
    }

    /// **The loop guard, end to end.** Each Mac's own write wakes its own
    /// watcher, and a fold of what it just wrote would write again. Worse,
    /// two Macs whose files differ by so much as a byte would hand the file
    /// back and forth for ever, each folding and rewriting, for as long as
    /// the app is open.
    ///
    /// So the file is read twice with a gap: once the two have agreed, it
    /// must stop changing.
    @Test("once the two agree, the file stops changing")
    func settlesAndStays() async throws {
        let folder = TestScratch.directory("two-macs-quiet")
        let a = await mac(in: folder)
        let b = await mac(in: folder)
        defer {
            a.sync.turnOff()
            b.sync.turnOff()
        }

        let prod = try #require(await a.store.save(Group(name: "Production")))
        try #require(
            await a.store.save(AppHost(name: "web", addr: "10.0.0.1", groupId: prod.id)) != nil)
        try #require(await b.store.save(AppHost(name: "db-01", addr: "10.0.0.2")) != nil)

        #expect(await settles("both Macs holding both hosts") {
            Set(a.store.snapshot.hosts.map(\.name)) == ["web", "db-01"]
                && Set(b.store.snapshot.hosts.map(\.name)) == ["web", "db-01"]
        })

        let path = (folder as NSString).appendingPathComponent(SyncFolder.filename)
        let settled = try String(contentsOfFile: path, encoding: .utf8)
        try await Task.sleep(for: .seconds(3))
        let after = try String(contentsOfFile: path, encoding: .utf8)
        #expect(settled == after, "the two Macs are still rewriting the file at each other")

        // And both hold the same thing, filing included: a host that came
        // across with its group still in it.
        #expect(b.store.snapshot.groups.map(\.name) == ["Production"])
        let web = try #require(b.store.snapshot.hosts.first { $0.name == "web" })
        #expect(b.store.group(web.groupId)?.name == "Production")
    }
}

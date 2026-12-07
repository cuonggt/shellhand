import Foundation
import Testing
@testable import Shellhand

private typealias AppHost = Shellhand.Host

/// Trying a host's settings without opening a tab on it.
///
/// The verdict is a rule and is driven as one; the connection itself is held
/// against macOS's own `sshd`, through the same `ssh` and the same argv the
/// app builds, as every other ssh test here is. Every connection is kept off
/// its user's own `~/.ssh` by `LocalSSHD.isolation`, which leads every hop.
@Suite("Testing a connection", .timeLimit(.minutes(1)))
nonisolated struct ConnectionTestTests {
    // MARK: what ssh's status and words come to

    @Test("exit 0 is a host reached")
    func reached() {
        let out = ConnectionTest.of(code: 0, said: "", seconds: 0.4)
        #expect(out.outcome == .reached)
        #expect(out.headline(host: "db-01") == "Reached db-01 in 0.4 s.")
        // Nothing to add: it worked, and a sentence under that would be
        // filling space.
        #expect(out.detail == nil)
    }

    @Test("a status that is neither 0 nor 255 is the far side's, so it was reached")
    func farSideStatus() {
        // 255 is ssh's own failure and everything else is the command's, so
        // a ForceCommand or a shell that will not run one still means the
        // login worked — which is what was being asked.
        let out = ConnectionTest.of(code: 127, said: "", seconds: 1)
        #expect(out.outcome == .reached)
    }

    @Test("a host key never seen needs somebody at a terminal")
    func needsTerminal() {
        let said = "Host key verification failed."
        let out = ConnectionTest.of(code: 255, said: said, seconds: 0.2)
        #expect(out.outcome == .needsTerminal)
        #expect(out.headline(host: "db-01") == "db-01 needs you at a terminal.")
        // What went wrong comes from the terminal's own reader, so the two
        // cannot explain the same sentence differently.
        let why = try! #require(SessionEnding.reason(said))
        let detail = try! #require(out.detail)
        #expect(detail.hasPrefix(why))
        // And the way forward, which is this one's own: a test has nowhere
        // to put a fingerprint.
        #expect(detail.contains("tab"))
    }

    @Test("a changed host key is the same answer, since neither can be answered here")
    func changedKey() {
        let out = ConnectionTest.of(
            code: 255, said: "@ WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED! @", seconds: 0.2)
        #expect(out.outcome == .needsTerminal)
    }

    @Test("a refused login says so, and says a password not yet saved is not tried")
    func refused() {
        let out = ConnectionTest.of(
            code: 255, said: "deploy@db-01: Permission denied (publickey).", seconds: 0.6)
        #expect(out.outcome == .refused)
        #expect(out.headline(host: "db-01") == "db-01 turned the login away.")
        // The trap worth naming: the keychain files a password under the id
        // a host only gets when it is written, so one typed into the form
        // cannot be tried yet — and "Permission denied" is exactly what that
        // looks like.
        #expect(try! #require(out.detail).contains("not tried until it is saved"))
    }

    @Test("anything else is a host not reached, explained in the terminal's own words")
    func failed() {
        let said = "ssh: connect to host 10.0.0.9 port 22: Connection refused"
        let out = ConnectionTest.of(code: 255, said: said, seconds: 0.3)
        #expect(out.outcome == .failed)
        #expect(out.headline(host: "db-01") == "Couldn't reach db-01.")
        #expect(out.detail == SessionEnding.reason(said))
    }

    @Test("ssh's own line is kept whole, trimmed, whatever the verdict")
    func keepsWhatSSHSaid() {
        let out = ConnectionTest.of(
            code: 255, said: "\n  Permission denied (publickey).  \n", seconds: 1)
        #expect(out.said == "Permission denied (publickey).")
    }

    @Test("a host with no name still reads as a sentence")
    func unnamed() {
        #expect(ConnectionTest.of(code: 0, said: "", seconds: 1).headline(host: "  ")
            == "Reached the host in 1.0 s.")
    }

    @Test("how long it took is spelled to a tenth under ten seconds and whole past it")
    func spelling() {
        #expect(ConnectionTest.spell(0.44) == "0.4 s")
        #expect(ConnectionTest.spell(9.95) == "10 s")
        #expect(ConnectionTest.spell(12.4) == "12 s")
        // Never a crash and never nonsense from a clock that went backwards.
        #expect(ConnectionTest.spell(-1) == "no time")
        #expect(ConnectionTest.spell(.infinity) == "no time")
    }

    // MARK: against a real sshd

    @MainActor
    private func store(for server: LocalSSHD) async -> String {
        let store = HostStore(dbPath: TestScratch.database("connection-test.sqlite"))
        await store.refresh()
        return store.dbPath
    }

    @Test("a test reaches a real sshd and says it did")
    func reachesARealServer() async throws {
        let server = try LocalSSHD()
        defer { server.stop() }
        let db = await store(for: server)

        var host = AppHost(name: "local-sshd", addr: "127.0.0.1", port: server.port)
        host.user = server.user
        host.keyPath = server.clientKey

        let out = await Core.shared.test(db: db, host: host, fixed: server.isolation())
        #expect(out.outcome == .reached, "ssh said: \(out.said)")
        // The host is **not in the store**: a test asks about the form in
        // front of somebody, which for a new host is not saved anywhere.
        #expect(host.id.isEmpty)
        #expect(out.seconds > 0)
    }

    @Test("a test of a host taking a key it does not have is refused, not hung")
    func refusedByARealServer() async throws {
        let server = try LocalSSHD()
        defer { server.stop() }
        let db = await store(for: server)

        // A key the server does not know. Nothing may prompt: the editor is
        // a sheet with nowhere to answer ssh, so this has to come back.
        var host = AppHost(name: "local-sshd", addr: "127.0.0.1", port: server.port)
        host.user = server.user
        host.keyPath = try LocalSSHD.key(in: TestScratch.directory("not-known"), named: "other")

        let out = await Core.shared.test(db: db, host: host, fixed: server.isolation())
        #expect(out.outcome == .refused, "ssh said: \(out.said)")
        #expect(out.said.lowercased().contains("permission denied"))
    }

    @Test("a test of a port with nothing on it comes back rather than waiting")
    func nothingListening() async throws {
        let server = try LocalSSHD()
        defer { server.stop() }
        let db = await store(for: server)

        // The same loopback address, a port nothing is on: ssh answers at
        // once, and the point is that it answers at all.
        var host = AppHost(name: "nowhere", addr: "127.0.0.1", port: 1)
        host.user = server.user
        host.keyPath = server.clientKey

        let out = await Core.shared.test(db: db, host: host, fixed: server.isolation())
        #expect(out.outcome == .failed, "ssh said: \(out.said)")
        #expect(out.detail != nil)
    }
}

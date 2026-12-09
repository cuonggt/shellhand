import Foundation
import Testing

@testable import Shellhand

/// Where this app records host keys: a file of its own, never the one your
/// shell writes.
///
/// Three of these are rules and two are **measurements**, against macOS's own
/// `sshd`, because only a real `ssh` can say which file a key lands in and
/// whether a quoted path holding a space is one path or two — and this app's
/// own path holds `Application Support`, so that second answer decides whether
/// keys are recorded anywhere at all.
@Suite("Shellhand's own known_hosts", .timeLimit(.minutes(1)))
nonisolated struct KnownHostsTests {
    // MARK: what the setting spells

    /// ssh splits the value on whitespace, so unquoted this is two paths, the
    /// second of them relative. `ssh -G` prints the list space-separated and
    /// cannot tell you which you got; counted by overflowing its cap of 32,
    /// seventeen quoted paths each holding a space are seventeen entries and
    /// the same seventeen unquoted are thirty-four, which ssh refuses.
    @Test("the path is quoted, so a folder with a space in its name is one path")
    func quoted() {
        #expect(KnownHosts.setting(path: "/Shellhand files/known_hosts")
            == "UserKnownHostsFile=\"/Shellhand files/known_hosts\"")
        // Which matters because the real one holds `Application Support`.
        #expect(KnownHosts.defaultPath.contains("Application Support"))
    }

    @Test("it is this app's own file, beside the store, and not the one your shell writes")
    func ownFile() {
        #expect(KnownHosts.defaultPath
            .hasSuffix("/Library/Application Support/Shellhand/known_hosts"))
        #expect(KnownHosts.yoursPath.hasSuffix("/.ssh/known_hosts"))
        #expect(KnownHosts.defaultPath != KnownHosts.yoursPath)
    }

    /// **The keys follow the list**, at the owner's word (2026-12-09). The
    /// walk after 0.8.0 found a copy driven on a store of its own recording
    /// host keys in the user's real file, with Settings naming two scratch
    /// paths and one of theirs under one heading.
    ///
    /// Driven on arguments rather than on this process's own, because the
    /// suite's are fixed and `pathInUse` is redirected under test anyway: it
    /// is `path(given:)` that holds the rule.
    @Test("the host keys go beside the store --db names")
    func besideTheStoreGiven() {
        #expect(KnownHosts.path(given: ["Shellhand", "--db", "/tmp/walk/walk.sqlite"])
            == "/tmp/walk/known_hosts")
        // The last `--db` wins, as the launch options take it.
        #expect(KnownHosts.path(given: ["--db", "/tmp/one/a.sqlite", "--db", "/tmp/two/b.sqlite"])
            == "/tmp/two/known_hosts")
    }

    /// Every way of naming no folder falls back, rather than writing
    /// `known_hosts` into the process's working directory — which for an app
    /// launched by LaunchServices is `/`.
    @Test("a --db that names no folder leaves the keys where they were")
    func givenNoFolder() {
        #expect(KnownHosts.path(given: []) == KnownHosts.defaultPath)
        #expect(KnownHosts.path(given: ["--config", "/tmp/c.yml"]) == KnownHosts.defaultPath)
        // Nothing after it names no store.
        #expect(KnownHosts.path(given: ["--db"]) == KnownHosts.defaultPath)
        // A bare filename, and the root, each name no folder to sit beside.
        #expect(KnownHosts.path(given: ["--db", "hosts.sqlite"]) == KnownHosts.defaultPath)
        #expect(KnownHosts.path(given: ["--db", "/hosts.sqlite"]) == KnownHosts.defaultPath)
    }

    /// One reading of the command line, because `KnownHosts` and the launch
    /// options both take `--db` from it and two readings would drift — the
    /// one that drifted putting the keys beside a store the window never
    /// opened.
    @Test("the flag reading is the last value, and nil where there is none")
    func flags() {
        #expect(LaunchFlags.value(of: "--db", in: ["--db", "/tmp/a"]) == "/tmp/a")
        #expect(LaunchFlags.value(of: "--db", in: ["--db", "/tmp/a", "--db", "/tmp/b"]) == "/tmp/b")
        #expect(LaunchFlags.value(of: "--db", in: ["--config", "/tmp/a"]) == nil)
        #expect(LaunchFlags.value(of: "--db", in: ["--db"]) == nil)
        #expect(LaunchFlags.value(of: "--db", in: []) == nil)
    }

    @Test("a run of the suite records keys in scratch, never in the real file")
    func underTestItMoves() {
        #expect(TestRun.active, "this is a test run, so the redirect must be on")
        #expect(KnownHosts.pathInUse == TestRun.knownHosts)
        #expect(KnownHosts.pathInUse != KnownHosts.defaultPath)
    }

    /// Naming the file turns ssh's own off — *"enabled by default if the user
    /// has not overridden the default UserKnownHostsFile setting"* — and it is
    /// what learns a server's replacement keys before the old ones go. Left
    /// off, a rotation every other client took quietly would be this app's own
    /// alarm about a key that changed.
    @Test("rotation is asked for by name, because naming the file turns it off")
    func rotation() {
        #expect(KnownHosts.options == [
            "-o", KnownHosts.setting(path: KnownHosts.pathInUse), "-o", "UpdateHostKeys=yes",
        ])
    }

    @Test("the seed is the file itself, copied")
    func seedCopies() throws {
        let dir = TestScratch.directory("seeding")
        let yours = dir + "/theirs"
        let ours = dir + "/ours"
        try "[127.0.0.1]:22 ssh-ed25519 AAAA\n".write(toFile: yours, atomically: true,
                                                      encoding: .utf8)
        #expect(KnownHosts.seed(from: yours, to: ours))
        #expect(try String(contentsOfFile: ours, encoding: .utf8)
            == (try String(contentsOfFile: yours, encoding: .utf8)))
        // And it is a one-off: a second copy onto a file already there fails,
        // which is why `seeds` asks before it is called at all.
        #expect(!KnownHosts.seed(from: yours, to: ours))
    }

    @Test("ours is seeded from yours once, and never by a test run")
    func seeding() {
        #expect(KnownHosts.seeds(ours: false, yours: true, underTest: false))
        // Already ours, so the two have gone their own ways since.
        #expect(!KnownHosts.seeds(ours: true, yours: true, underTest: false))
        #expect(!KnownHosts.seeds(ours: false, yours: false, underTest: false))
        // The user's own file is not this suite's to read.
        #expect(!KnownHosts.seeds(ours: false, yours: true, underTest: true))
    }

    // MARK: where it lands on the command line

    private func host(_ addr: String) -> Resolved {
        Resolved(host: Shellhand.Host(name: "web", addr: addr))
    }

    /// ssh reads the command line before every config, so the app's own file
    /// would beat the line written for that very machine —
    /// `UserKnownHostsFile /dev/null` beside `StrictHostKeyChecking no`, for
    /// a box rebuilt every afternoon, being the one people really write.
    @Test("where ssh's own config says where the keys go, the app adds nothing")
    func configSaysWhere() {
        SSHArgs.setGlobalOptions([])
        var resolved = host("10.0.0.1")
        resolved.configNamesKnownHosts = true
        let args = SSHArgs.build(resolved)
        // Something was built for this machine, or the two lines below are
        // `contains` over an empty argv and hold whatever happened.
        #expect(args.joined(separator: " ").contains("10.0.0.1"),
                "no argv naming the machine was built")
        #expect(!args.contains { $0.hasPrefix("UserKnownHostsFile") })
        // Its `UpdateHostKeys` goes with it: ssh turns that off by itself for
        // anyone writing that line, and pressing it back would be this app
        // overriding a setting the user has overridden on purpose.
        #expect(!args.contains { $0.hasPrefix("UpdateHostKeys") })
    }

    /// Each `ssh` in a chain checks the key of the machine **it** reaches and
    /// writes down what it learns. Given to the host's alone, the hops went on
    /// recording keys in `~/.ssh/known_hosts`.
    @Test("every hop records its keys in this app's file too")
    func everyHop() {
        SSHArgs.setGlobalOptions([])
        var resolved = host("10.0.2.5")
        resolved.jumps = [Hop(name: "bastion", addr: "10.0.0.9")]
        let proxy = SSHArgs.build(resolved).first { $0.hasPrefix("ProxyCommand=") } ?? ""
        #expect(proxy.contains(SSHArgs.shellQuote(KnownHosts.setting(path: KnownHosts.pathInUse))))
        #expect(proxy.contains("UpdateHostKeys=yes"))
    }

    /// Which is what keeps this suite's own isolation in charge: it goes to
    /// every connection as `fixed`, and ssh keeps the first value it is given.
    @Test("a caller that cannot let it be overridden still leads")
    func fixedLeads() {
        SSHArgs.setGlobalOptions([])
        let args = SSHArgs.build(
            host("10.0.0.1"), fixed: ["-o", "UserKnownHostsFile=/scratch/known_hosts"])
        #expect(args.first { $0.hasPrefix("UserKnownHostsFile") }
            == "UserKnownHostsFile=/scratch/known_hosts")
    }

    // MARK: measured against macOS's own sshd

    /// The one thing no rule here can settle: which file a real `ssh` writes
    /// a key it has just been told to trust into — and whether it finds that
    /// file at all when its path holds a space.
    ///
    /// `accept-new` stands in for the person answering, since an sftp child
    /// has nobody in front of it; the setting handed over is the very string
    /// `KnownHosts.setting` spells.
    @Test("a key lands in the file this app names, its path holding a space")
    func keysLandInOurs() async throws {
        let server = try LocalSSHD()
        defer { server.stop() }
        let file = TestScratch.directory("known hosts with a space") + "/known_hosts"
        #expect(file.contains(" "), "the point of this test is a path with a space in it")

        let option = KnownHosts.setting(path: file)
        let isolation = server.isolation(knownHosts: "\"" + file + "\"")
        #expect(isolation.contains(option), "the server is handed what this app would spell")

        let yours = KnownHosts.yoursPath
        let before = SSHTransportTests.fingerprint(yours)
        try await server.session(
            server.resolved(),
            fixed: ["-o", "StrictHostKeyChecking=accept-new"] + isolation
        ) { client in
            _ = try await client.list(server.root)
        }

        let written = (try? String(contentsOfFile: file, encoding: .utf8)) ?? ""
        #expect(written.contains("[127.0.0.1]:\(server.port)"),
                "the key went somewhere else, or nowhere: \(written)")
        #expect(SSHTransportTests.fingerprint(yours) == before, "your own known_hosts changed")
    }

    /// The other half: every file in the list is read, which is what lets a
    /// seeded file go on being enough once this app has one of its own.
    @Test("a key already in the file this app names is enough to get in")
    func knownIsEnough() async throws {
        let server = try LocalSSHD()
        defer { server.stop() }
        // `LocalSSHD.knownHosts` already holds this server's key and nothing
        // else, and isolation refuses anything it does not know.
        try await server.session { client in
            _ = try await client.list(server.root)
        }
    }
}

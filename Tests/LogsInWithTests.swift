import Testing
@testable import Shellhand

// No `import Foundation`: it makes `Host` ambiguous. Where one is needed,
// spell the type `Shellhand.Host`.

/// Whether a host or a group proves who it is with its key or its password.
///
/// **Both used to reach a connection** and ssh tried them in turn, which
/// `SSHArgs.answering` still builds the argv for. Since 2026-12-07 a record
/// chooses, at the owner's word — the same choice an identity has had since
/// v12, in the same words.
@Suite("Logging in with a key or a password")
nonisolated struct LogsInWithTests {
    // MARK: what a record gives

    @Test("a record that logs in with a password hands on no key")
    func passwordHandsOnNoKey() {
        var host = Shellhand.Host(id: "h", name: "db-01", addr: "10.0.0.1")
        host.keyPath = "~/.ssh/id_ed25519"
        // The premise: it really does carry one, and gives it while it says
        // key — so the absence below is held over something.
        #expect(host.keyGiven == "~/.ssh/id_ed25519")

        host.logsInWith = .password
        #expect(host.keyGiven == "")
        // And the field keeps it, so switching back restores it rather than
        // asking somebody to type a path again.
        #expect(host.keyPath == "~/.ssh/id_ed25519")
        host.logsInWith = .key
        #expect(host.keyGiven == "~/.ssh/id_ed25519")
    }

    @Test("a record that logs in with a key hands on no password")
    func keyHandsOnNoPassword() {
        var group = Group(id: "g", name: "Production")
        group.hasPassword = true
        group.logsInWith = .password
        #expect(group.passwordGiven)

        group.logsInWith = .key
        #expect(!group.passwordGiven)
        // The keychain still holds it: `hasPassword` records that one is
        // kept, not that it is in use.
        #expect(group.hasPassword)
    }

    @Test("a record with no password gives none, whatever it says")
    func nothingKeptGivesNothing() {
        var host = Shellhand.Host(id: "h", name: "db-01", addr: "10.0.0.1")
        host.logsInWith = .password
        #expect(!host.passwordGiven)
    }

    @Test("a record written before this reads as a key, which is what it meant")
    func theDefault() {
        #expect(Shellhand.Host().logsInWith == .key)
        #expect(Group().logsInWith == .key)
    }

    // MARK: what the resolver does with it

    @Test("a host's own key stops reaching it when it logs in with a password")
    func resolverReadsTheHost() {
        var host = Shellhand.Host(id: "h", name: "db-01", addr: "10.0.0.1")
        host.keyPath = "~/.ssh/id_ed25519"
        let withKey = Resolver(groups: [], hosts: [host]).resolve(host)
        #expect(withKey.keyPath == "~/.ssh/id_ed25519")

        host.logsInWith = .password
        let withPassword = Resolver(groups: [], hosts: [host]).resolve(host)
        #expect(withPassword.keyPath == "")
    }

    @Test("a group's key stops reaching the hosts beneath it the same way")
    func resolverReadsTheGroup() {
        var production = Group(id: "g1", name: "Production")
        production.keyPath = "~/.ssh/id_ed25519"
        let host = Shellhand.Host(id: "h", name: "db-01", addr: "10.0.0.1", groupId: "g1")

        let withKey = Resolver(groups: [production], hosts: [host]).resolve(host)
        #expect(withKey.keyPath == "~/.ssh/id_ed25519")
        #expect(withKey.keyPathFrom == "Production")

        production.logsInWith = .password
        let withPassword = Resolver(groups: [production], hosts: [host]).resolve(host)
        #expect(withPassword.keyPath == "")
        // Nothing supplied it, so nothing is credited for it.
        #expect(withPassword.keyPathFrom == "")
    }

    @Test("a group that logs in with a key passes no password down")
    func groupPasswordFollowsTheChoice() {
        var production = Group(id: "g1", name: "Production")
        production.hasPassword = true
        production.logsInWith = .password
        let host = Shellhand.Host(id: "h", name: "db-01", addr: "10.0.0.1", groupId: "g1")

        #expect(!Resolver(groups: [production], hosts: [host]).resolve(host)
            .passwordAccount.isEmpty)

        production.logsInWith = .key
        #expect(Resolver(groups: [production], hosts: [host]).resolve(host)
            .passwordAccount.isEmpty)
    }

    @Test("an editor's inherit row reads it too")
    func fromAboveReadsIt() {
        var production = Group(id: "g1", name: "Production")
        production.keyPath = "~/.ssh/id_ed25519"
        let host = Shellhand.Host(id: "h", name: "db-01", addr: "10.0.0.1", groupId: "g1")

        #expect(FromAbove(of: host, among: [production]).keyPath == "~/.ssh/id_ed25519")
        production.logsInWith = .password
        #expect(FromAbove(of: host, among: [production]).keyPath == "")
    }

    @Test("deleting a group says it loses the password only where one reaches them")
    func deletionSaysWhatIsGiven() {
        var production = Group(id: "g1", name: "Production")
        production.hasPassword = true
        production.logsInWith = .password
        let host = Shellhand.Host(id: "h", name: "db-01", addr: "10.0.0.1", groupId: "g1")

        // Lowercased before matching: with one thing to lose the sentence
        // starts with it, so it reads "The password it gives that host…".
        let said = Validation.deletionWarning(
            for: production, groups: [production], hosts: [host]).lowercased()
        #expect(said.contains("the password"))

        production.logsInWith = .key
        let now = Validation.deletionWarning(
            for: production, groups: [production], hosts: [host]).lowercased()
        #expect(!now.contains("the password"), "said it of a group that gives none: \(now)")
    }

    // MARK: the file

    @Test("a list where everything logs in with a key is the file it always was")
    func versionUnchangedForKeys() throws {
        let host = Shellhand.Host(id: "h", name: "db-01", addr: "10.0.0.1")
        let text = try Portable.export(groups: [], hosts: [host])
        #expect(text.contains("version: 1"))
        #expect(!text.contains("logs_in_with"))
    }

    @Test("a record that chooses the password takes the file to version 7")
    func versionSeven() throws {
        var host = Shellhand.Host(id: "h", name: "db-01", addr: "10.0.0.1")
        host.logsInWith = .password
        let text = try Portable.export(groups: [], hosts: [host])
        #expect(text.contains("version: \(Portable.logsInWithFrom)"))
        #expect(text.contains("logs_in_with: password"))
        #expect(Portable.logsInWithFrom == 7)

        let document = try Portable.parse(text)
        #expect(document.hosts.first?.logsInWith == .password)
    }

    @Test("the version is still the highest of what the list uses")
    func versionIsTheHighest() {
        #expect(Portable.version() == 1)
        #expect(Portable.version(logins: true) == 7)
        #expect(Portable.version(identities: true, logins: true) == 7)
        #expect(Portable.version(identities: true) == 5)
    }

    @Test("a file claiming less than 7 may not carry the word")
    func gatedOnTheVersion() {
        // The parser refuses a key it cannot account for, which is exactly
        // why this needed a version of its own.
        #expect(throws: PortableError.self) {
            try Portable.parse("""
                version: 5
                hosts:
                  - name: db-01
                    addr: 10.0.0.1
                    logs_in_with: password
                """)
        }
    }

    @Test("a word that is neither is refused rather than read as a key")
    func refusesAnUnknownWord() {
        #expect(throws: PortableError.self) {
            try Portable.parse("""
                version: 7
                hosts:
                  - name: db-01
                    addr: 10.0.0.1
                    logs_in_with: agent
                """)
        }
    }

    @Test("a file that says nothing keeps what the store already holds")
    func importNeverBlanks() throws {
        var was = Shellhand.Host(id: "h", name: "db-01", addr: "10.0.0.1")
        was.logsInWith = .password
        let document = try Portable.parse("""
            version: 1
            hosts:
              - name: db-01
                addr: 10.0.0.1
            """)
        let plan = try Portable.merge(
            document, into: Snapshot(groups: [], hosts: [was]))
        // Unchanged, so nothing is written at all — which is the same thing
        // said twice and the stronger of the two.
        #expect(plan.hosts.isEmpty)
        #expect(plan.unchanged == 1)
    }

    @Test("changing it counts as an edit, so an import reports it")
    func editedSeesIt() {
        var was = Shellhand.Host(id: "h", name: "db-01", addr: "10.0.0.1")
        var now = was
        now.logsInWith = .password
        #expect(Portable.edited(now, from: was))

        var wasGroup = Group(id: "g", name: "Production")
        var nowGroup = wasGroup
        nowGroup.logsInWith = .password
        #expect(Portable.edited(nowGroup, from: wasGroup))

        was.logsInWith = .password
        wasGroup.logsInWith = .password
        #expect(!Portable.edited(now, from: was))
        #expect(!Portable.edited(nowGroup, from: wasGroup))
    }

    // MARK: the store

    @Test("it is written and read back, on both records")
    func roundTrip() throws {
        let store = try Store(path: TestScratch.database())
        var host = Shellhand.Host(name: "db-01", addr: "10.0.0.1")
        host.logsInWith = .password
        let savedHost = try store.save(host)
        var group = Group(name: "Production")
        group.logsInWith = .password
        let savedGroup = try store.save(group)

        // The third edit: miss the row mapping and it reads and writes as
        // its default for ever, with no error anywhere.
        let snapshot = try store.snapshot()
        #expect(snapshot.hosts.first { $0.id == savedHost.id }?.logsInWith == .password)
        #expect(snapshot.groups.first { $0.id == savedGroup.id }?.logsInWith == .password)
    }

    @Test("a record saved without saying reads back as a key")
    func storeDefault() throws {
        let store = try Store(path: TestScratch.database())
        let saved = try store.save(Shellhand.Host(name: "db-01", addr: "10.0.0.1"))
        #expect(try store.snapshot().hosts.first { $0.id == saved.id }?.logsInWith == .key)
    }
}

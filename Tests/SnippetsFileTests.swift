import Testing
@testable import Shellhand

// No `import Foundation`: it makes `Host` ambiguous. Where one is needed,
// spell the type `Shellhand.Host`.

/// Snippets in the file and in the store.
///
/// **The version is the subtlety.** The snippet section came in at 3 and the
/// number was never reused while snippets were cut, so a list with snippets
/// in it is still a 3 — which is what it would have been in 0.0.x, and is why
/// the files written then import now.
@Suite("Snippets in the file")
nonisolated struct SnippetsFileTests {
    private let tmux = Snippet(id: "s1", name: "attach to tmux", script: "tmux attach -t main")

    // MARK: reading

    @Test("a file's snippets are read, and a host's startup names one of them")
    func readsThem() throws {
        let document = try Portable.parse("""
            version: 3
            snippets:
              - name: attach to tmux
                script: tmux attach -t main
            hosts:
              - name: db-01
                addr: 10.0.0.1
                startup: attach to tmux
            """)
        #expect(document.snippets.count == 1)
        #expect(document.snippets[0].name == "attach to tmux")
        #expect(document.snippets[0].script == "tmux attach -t main")
        #expect(document.hosts[0].startup == "attach to tmux")
        // **No longer passed over.** They came back at the owner's word on
        // 2026-12-07, and until then both of these were accepted and dropped
        // with a note — so this is the line that says the note is gone.
        #expect(document.passedOver.isEmpty)
    }

    @Test("a group's startup is read too")
    func readsAGroups() throws {
        let document = try Portable.parse("""
            version: 3
            snippets:
              - name: checks
                script: uptime
            groups:
              - name: Production
                startup: checks
            """)
        #expect(document.groups[0].startup == "checks")
    }

    @Test("a snippet with no script is read rather than refused")
    func readsOneWithNoScript() throws {
        let document = try Portable.parse("""
            version: 3
            snippets:
              - name: started
            """)
        #expect(document.snippets.count == 1)
        #expect(document.snippets[0].script == "")
    }

    @Test("two snippets of one name are refused")
    func refusesDuplicates() throws {
        #expect(throws: PortableError.self) {
            try Portable.parse("""
                version: 3
                snippets:
                  - name: checks
                    script: uptime
                  - name: CHECKS
                    script: df -h
                """)
        }
    }

    @Test("a key a snippet cannot account for is refused, as everywhere else here")
    func refusesUnknownKeys() throws {
        #expect(throws: PortableError.self) {
            try Portable.parse("""
                version: 3
                snippets:
                  - name: checks
                    scripts: uptime
                """)
        }
    }

    // MARK: writing

    @Test("a list with snippets is written as a 3, which is what it always was")
    func versionThree() throws {
        let text = try Portable.export(
            groups: [], hosts: [Shellhand.Host(id: "h", name: "db-01", addr: "10.0.0.1")],
            snippets: [tmux])
        #expect(text.contains("version: 3"))
        #expect(Portable.snippetsFrom == 3)
    }

    @Test("the version is the highest of what the list uses, not the newest idea")
    func versionIsTheHighest() {
        #expect(Portable.version() == 1)
        #expect(Portable.version(snippets: true) == 3)
        // A list with no snippets is still a 1 or a 4, so nothing that could
        // read it before stops being able to.
        #expect(Portable.version(settings: true) == 4)
        #expect(Portable.version(settings: true, snippets: true) == 4)
        #expect(Portable.version(identities: true) == 5)
        #expect(Portable.version(identities: true, snippets: true) == 5)
    }

    @Test("a snippet and the host that runs it survive a round trip")
    func roundTrip() throws {
        var host = Shellhand.Host(id: "h", name: "db-01", addr: "10.0.0.1")
        host.startupId = "s1"
        let text = try Portable.export(groups: [], hosts: [host], snippets: [tmux])

        let document = try Portable.parse(text)
        #expect(document.snippets.map(\.name) == ["attach to tmux"])
        #expect(document.snippets[0].script == "tmux attach -t main")
        // By **name**, since a file names things rather than carrying ids.
        #expect(document.hosts[0].startup == "attach to tmux")
    }

    @Test("a record that runs nothing says so in the file")
    func optOutTravels() throws {
        var host = Shellhand.Host(id: "h", name: "db-01", addr: "10.0.0.1")
        host.startupId = Snippets.nothing
        let text = try Portable.export(groups: [], hosts: [host], snippets: [tmux])
        #expect(text.contains("startup: '-'") || text.contains("startup: \"-\"")
            || text.contains("startup: -"))

        // And comes back as the opt-out rather than as a name.
        let document = try Portable.parse(text)
        #expect(document.hosts[0].startup == Snippets.nothing)
    }

    @Test("a pointer to a snippet the list no longer has writes no startup at all")
    func danglingWritesNothing() throws {
        var host = Shellhand.Host(id: "h", name: "db-01", addr: "10.0.0.1")
        host.startupId = "gone"
        let text = try Portable.export(groups: [], hosts: [host], snippets: [tmux])
        // The premise: the export really did write this host, so the absence
        // below is held over something.
        #expect(text.contains("name: db-01"))
        #expect(!text.contains("startup:"))
    }

    // MARK: folding one in

    @Test("importing adds a snippet and points the host at the id it was given")
    func mergeAdds() throws {
        let document = try Portable.parse("""
            version: 3
            snippets:
              - name: attach to tmux
                script: tmux attach -t main
            hosts:
              - name: db-01
                addr: 10.0.0.1
                startup: attach to tmux
            """)
        let plan = try Portable.merge(document, into: Snapshot())
        let snippet = try #require(plan.snippets.first)
        #expect(!snippet.id.isEmpty)
        #expect(snippet.script == "tmux attach -t main")
        #expect(plan.hosts.first?.startupId == snippet.id)
        #expect(plan.changes.contains { $0.kind == "snippet" && $0.action == "add" })
    }

    @Test("a host naming a snippet nothing has heard of is refused")
    func refusesUnknownStartup() throws {
        let document = try Portable.parse("""
            version: 3
            hosts:
              - name: db-01
                addr: 10.0.0.1
                startup: attach to tmux
            """)
        // Refused rather than turned into an empty snippet: inventing one
        // would leave the host running nothing while the import reported
        // success — the rule an unknown identity already set.
        #expect(throws: PortableError.self) {
            try Portable.merge(document, into: Snapshot())
        }
    }

    @Test("the opt-out imports without naming a snippet")
    func mergeOptOut() throws {
        let document = try Portable.parse("""
            version: 3
            hosts:
              - name: db-01
                addr: 10.0.0.1
                startup: '-'
            """)
        let plan = try Portable.merge(document, into: Snapshot())
        #expect(plan.hosts.first?.startupId == Snippets.nothing)
    }

    @Test("importing the same file twice points at the same snippet and adds nothing")
    func mergeTwice() throws {
        let text = """
            version: 3
            snippets:
              - name: attach to tmux
                script: tmux attach -t main
            hosts:
              - name: db-01
                addr: 10.0.0.1
                startup: attach to tmux
            """
        let first = try Portable.merge(try Portable.parse(text), into: Snapshot())
        let snippet = try #require(first.snippets.first)
        let host = try #require(first.hosts.first)
        let snapshot = Snapshot(groups: [], hosts: [host], identities: [], snippets: [snippet])

        let again = try Portable.merge(try Portable.parse(text), into: snapshot)
        #expect(again.snippets.isEmpty, "made a second snippet: \(again.snippets)")
        #expect(again.hosts.isEmpty, "wrote the host again: \(again.hosts)")
        #expect(again.unchanged == 2)
    }

    @Test("a file that says nothing about a script keeps the one already here")
    func mergeNeverBlanks() throws {
        let document = try Portable.parse("""
            version: 3
            snippets:
              - name: attach to tmux
            """)
        let snapshot = Snapshot(
            groups: [], hosts: [], identities: [], snippets: [tmux])
        let plan = try Portable.merge(document, into: snapshot)
        // Import fills in and corrects; it does not blank things.
        #expect(plan.snippets.isEmpty)
        #expect(plan.unchanged == 1)
    }

    @Test("a startup snippet changed by hand counts as an edit")
    func editedSeesIt() {
        var was = Shellhand.Host(id: "h", name: "db-01", addr: "10.0.0.1")
        var now = was
        now.startupId = "s1"
        #expect(Portable.edited(now, from: was))

        var wasGroup = Group(id: "g", name: "Production")
        var nowGroup = wasGroup
        nowGroup.startupId = "s1"
        #expect(Portable.edited(nowGroup, from: wasGroup))

        // And the control: two records that differ in nothing are not an edit.
        was.startupId = "s1"
        wasGroup.startupId = "s1"
        #expect(!Portable.edited(now, from: was))
        #expect(!Portable.edited(nowGroup, from: wasGroup))
    }
}


/// The store's own writes, against a scratch database.
@Suite("Snippets in the store")
nonisolated struct SnippetsStoreTests {
    private func scratch() throws -> Store {
        try Store(path: TestScratch.database())
    }

    @Test("a snippet saved without an id is given one and reads back whole")
    func roundTrip() throws {
        let store = try scratch()
        let saved = try store.save(Snippet(name: "  checks  ", script: "uptime\ndf -h"))
        #expect(!saved.id.isEmpty)
        #expect(saved.name == "checks")

        let read = try #require(try store.snapshot().snippets.first)
        #expect(read.id == saved.id)
        #expect(read.name == "checks")
        // A script with newlines in it survives the column, which is the one
        // thing about this field that is not like every other.
        #expect(read.script == "uptime\ndf -h")
    }

    @Test("a host's and a group's startup pointer is written and read back")
    func pointersPersist() throws {
        let store = try scratch()
        let snippet = try store.save(Snippet(name: "checks", script: "uptime"))
        var host = Shellhand.Host(name: "db-01", addr: "10.0.0.1")
        host.startupId = snippet.id
        let savedHost = try store.save(host)
        var group = Group(name: "Production")
        group.startupId = snippet.id
        let savedGroup = try store.save(group)

        // The third edit: miss the row mapping and the field reads and writes
        // as its default for ever, with no error anywhere.
        let snapshot = try store.snapshot()
        #expect(snapshot.hosts.first { $0.id == savedHost.id }?.startupId == snippet.id)
        #expect(snapshot.groups.first { $0.id == savedGroup.id }?.startupId == snippet.id)
    }

    @Test("deleting a snippet clears every pointer at it, in one transaction")
    func deleteClearsPointers() throws {
        let store = try scratch()
        let snippet = try store.save(Snippet(name: "checks", script: "uptime"))
        var host = Shellhand.Host(name: "db-01", addr: "10.0.0.1")
        host.startupId = snippet.id
        host = try store.save(host)
        var group = Group(name: "Production")
        group.startupId = snippet.id
        group = try store.save(group)

        // The premise, so the clearing below is held over something.
        #expect(try store.snapshot().hosts.first?.startupId == snippet.id)

        try store.deleteSnippet(id: snippet.id)
        let after = try store.snapshot()
        #expect(after.snippets.isEmpty)
        #expect(after.hosts.first?.startupId == "")
        #expect(after.groups.first?.startupId == "")
    }

    @Test("deleting a snippet leaves a record that says it runs nothing alone")
    func deleteLeavesTheOptOut() throws {
        let store = try scratch()
        let snippet = try store.save(Snippet(name: "checks", script: "uptime"))
        var opted = Shellhand.Host(name: "db-01", addr: "10.0.0.1")
        opted.startupId = Snippets.nothing
        opted = try store.save(opted)
        var pointing = Shellhand.Host(name: "db-02", addr: "10.0.0.2")
        pointing.startupId = snippet.id
        pointing = try store.save(pointing)

        try store.deleteSnippet(id: snippet.id)
        let after = try store.snapshot()
        // The opt-out is not an id and names no snippet, so a host that says
        // it runs nothing goes on saying it: matching on the id being deleted
        // rather than on "anything set" is what keeps the two apart.
        #expect(after.hosts.first { $0.id == opted.id }?.startupId == Snippets.nothing)
        #expect(after.hosts.first { $0.id == pointing.id }?.startupId == "")
    }

    @Test("an import writes its snippets before the records that point at them")
    func applyOrder() throws {
        let store = try scratch()
        let document = try Portable.parse("""
            version: 3
            snippets:
              - name: checks
                script: uptime
            hosts:
              - name: db-01
                addr: 10.0.0.1
                startup: checks
            """)
        let plan = try Portable.merge(document, into: try store.snapshot())
        try store.apply(plan)

        let snapshot = try store.snapshot()
        let snippet = try #require(snapshot.snippets.first)
        #expect(snapshot.hosts.first?.startupId == snippet.id)
    }
}

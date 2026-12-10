import Testing
@testable import Shellhand

@Suite("Validation")
nonisolated struct ValidationTests {
    private let existing = [
        Host(id: "a", name: "web", addr: "10.0.0.1"),
        Host(id: "b", name: "DB", addr: "10.0.0.2"),
    ]

    @Test("a host needs a name and an address")
    func needs() {
        #expect(Validation.problem(with: Host(addr: "10.0.0.9"), among: []) != nil)
        #expect(Validation.problem(with: Host(name: "new"), among: []) != nil)
        #expect(Validation.problem(with: Host(name: "  ", addr: "10.0.0.9"), among: []) != nil)
        #expect(Validation.problem(with: Host(name: "new", addr: "10.0.0.9"), among: []) == nil)
    }

    /// What is missing told from what is wrong, which is what lets the host
    /// editor say the second and keep quiet about the first. The premise is
    /// the pair: a conflict must be a problem and **not** a need, or the
    /// editor would go silent about the one thing you cannot see.
    @Test("an empty field is a need; a clash is a problem and not a need")
    func needsAgainstProblems() {
        let blank = Host(addr: "10.0.0.9")
        #expect(Validation.needs(blank) == "A host needs a name.")
        #expect(Validation.problem(with: blank, among: []) == Validation.needs(blank))

        let noAddress = Host(name: "new")
        #expect(Validation.needs(noAddress) == "A host needs an address.")
        #expect(Validation.problem(with: noAddress, among: []) == Validation.needs(noAddress))

        // Whitespace is nothing, here as everywhere else a name is read.
        #expect(Validation.needs(Host(name: "  ", addr: "10.0.0.9")) != nil)

        // Filled in, and clashing: a problem with nothing missing.
        let taken = Host(id: "z", name: "web", addr: "10.0.0.9")
        #expect(Validation.needs(taken) == nil)
        #expect(Validation.problem(with: taken, among: existing) != nil)

        // And filled in with nothing wrong.
        let fine = Host(name: "new", addr: "10.0.0.9")
        #expect(Validation.needs(fine) == nil)
        #expect(Validation.problem(with: fine, among: existing) == nil)
    }

    @Test("nought is not a port but a way of saying ssh's own")
    func ports() {
        func host(_ port: Int) -> Host { Host(name: "new", addr: "10.0.0.9", port: port) }
        #expect(Validation.problem(with: host(0), among: []) == nil)
        #expect(Validation.problem(with: host(22), among: []) == nil)
        #expect(Validation.problem(with: host(65535), among: []) == nil)
        #expect(Validation.problem(with: host(65536), among: []) != nil)
        #expect(Validation.problem(with: host(-1), among: []) != nil)
    }

    @Test("two hosts cannot share a name, however it is cased")
    func duplicates() {
        #expect(Validation.problem(
            with: Host(id: "c", name: "WEB", addr: "10.0.0.9"), among: existing) != nil)
        #expect(Validation.problem(
            with: Host(id: "c", name: " db ", addr: "10.0.0.9"), among: existing) != nil)
        #expect(Validation.problem(
            with: Host(id: "c", name: "cache", addr: "10.0.0.9"), among: existing) == nil)
    }

    @Test("a host saved under the name it already has is not a clash with itself")
    func itself() {
        #expect(Validation.problem(
            with: Host(id: "a", name: "web", addr: "10.0.0.5"), among: existing) == nil)
    }

    @Test("a host cannot be its own jump host")
    func ownJumpHost() {
        #expect(Validation.problem(
            with: Host(id: "c", name: "edge", addr: "10.0.0.9", proxyJump: "EDGE"),
            among: existing) != nil)
        #expect(Validation.problem(
            with: Host(id: "c", name: "edge", addr: "10.0.0.9", proxyJump: "web"),
            among: existing) == nil)
    }

    /// The editors' example for an empty jump field is never a host in the
    /// list: bastion's own editor suggested the loop the rule above refuses,
    /// and Production's group editor, with bastion filed in it, read as
    /// Production going through bastion.
    @Test("the jump field's example is never a host in the list")
    func jumpExample() {
        #expect(HostEditorView.jumpExample(avoiding: ["web"]) == "bastion")
        #expect(HostEditorView.jumpExample(avoiding: ["web", " Bastion "]) == "gateway")
        #expect(HostEditorView.jumpExample(avoiding: ["bastion", "gateway"]) == "jumpbox")
        #expect(Validation.problem(
            with: Host(id: "c", name: "bastion", addr: "10.0.0.9",
                       proxyJump: HostEditorView.jumpExample(avoiding: ["bastion"])),
            among: existing) == nil)
    }

    /// New Host's key read "~/.ssh/id_ed25519" in grey over a list whose
    /// Production logs in with exactly that, as if it were inherited. A key
    /// is the same key however the list spelled it.
    @Test("the key field's example is no key the list uses, however spelled")
    func keyExample() {
        #expect(HostEditorView.keyExample(avoiding: []) == "~/.ssh/id_ed25519")
        #expect(HostEditorView.keyExample(avoiding: ["~/.ssh/id_ed25519"]) == "~/.ssh/id_ecdsa")
        #expect(HostEditorView.keyExample(avoiding: ["~/.ssh/id_ed25519.pub", " ~/.ssh/id_ecdsa "])
            == "~/.ssh/id_rsa")
        #expect(HostEditorView.keyExample(avoiding: [HostEditorView.settledKey("~/.ssh/id_ed25519")])
            == "~/.ssh/id_ecdsa")
        #expect(HostEditorView.keyExample(avoiding: ["~/.ssh/id_ed25519", "~/.ssh/id_ecdsa", "~/.ssh/id_rsa"])
            == "~/.ssh/key")
    }

    /// "deploy", Production's user, sat grey in a field that inherits
    /// nothing, as if it came from somewhere.
    @Test("the user field's example is never a user the list logs in as")
    func userExample() {
        #expect(HostEditorView.userExample(avoiding: ["", "pi"]) == "deploy")
        #expect(HostEditorView.userExample(avoiding: [" Deploy ", "ci"]) == "ubuntu")
        #expect(HostEditorView.userExample(avoiding: ["deploy", "ubuntu", "admin"]) == "you")
    }

    /// New Group Inside Production offered "Production" for the name, right
    /// above "Inside: Production", where it read as the name already chosen.
    @Test("the group name's example is never a group in the list")
    func groupNameExample() {
        #expect(GroupEditorSheet.nameExample(avoiding: []) == "Production")
        #expect(GroupEditorSheet.nameExample(avoiding: ["production", "Staging"]) == "Lab")
    }

    /// The third of these, and the one that had no test: the Identities
    /// sheet avoids the identities **and** the groups, since "deploy" over a
    /// list holding a deploy identity reads as the one already there, and
    /// "Production" reads as the group.
    @Test("an identity name's example is never an identity or a group in the list")
    func identityNameExample() {
        #expect(IdentitiesView.nameExample(avoiding: []) == "deploy")
        #expect(IdentitiesView.nameExample(avoiding: [" Deploy ", "Production"]) == "operator")
        #expect(IdentitiesView.nameExample(avoiding: ["deploy", "operator"]) == "readonly")
        #expect(
            IdentitiesView.nameExample(avoiding: ["deploy", "operator", "readonly"]) == "login")
    }

    @Test("a group needs a name of its own, and cannot be inside itself")
    func groups() {
        let groups = [Group(id: "g", name: "Production")]
        #expect(Validation.problem(with: Group(name: ""), among: groups) != nil)
        #expect(Validation.problem(with: Group(id: "h", name: "production"), among: groups) != nil)
        #expect(Validation.problem(with: Group(id: "h", name: "Staging"), among: groups) == nil)
        #expect(Validation.problem(
            with: Group(id: "h", name: "Staging", parentId: "h"), among: groups) != nil)
    }
}

@Suite("Where a group can go")
nonisolated struct GroupParentTests {
    /// Production › EU › Frankfurt, and a Staging of its own.
    private let groups = [
        Group(id: "p", name: "Production"),
        Group(id: "e", name: "EU", parentId: "p"),
        Group(id: "f", name: "Frankfurt", parentId: "e"),
        Group(id: "s", name: "Staging"),
    ]

    @Test("a group is never offered itself")
    func notItself() {
        let offered = Validation.possibleParents(for: groups[0], among: groups).map(\.id)
        #expect(!offered.contains("p"))
    }

    @Test("nor anything already beneath it, however deep")
    func notItsOwnChildren() {
        let offered = Validation.possibleParents(for: groups[0], among: groups).map(\.id)
        #expect(offered == ["s"])
    }

    @Test("a group deeper in can still move anywhere above it")
    func deeperOne() {
        let offered = Validation.possibleParents(for: groups[2], among: groups).map(\.id).sorted()
        #expect(offered == ["e", "p", "s"])
    }

    @Test("a group that does not exist yet can go anywhere")
    func newOne() {
        let offered = Validation.possibleParents(for: Group(name: "New"), among: groups)
        #expect(offered.count == groups.count)
    }

    @Test("a tree that somehow loops does not hang the walk")
    func looping() {
        let looped = [
            Group(id: "a", name: "A", parentId: "b"),
            Group(id: "b", name: "B", parentId: "a"),
            Group(id: "c", name: "C"),
        ]
        let offered = Validation.possibleParents(for: looped[0], among: looped).map(\.id)
        #expect(offered == ["c"])
    }
}

@Suite("What deleting takes with it")
nonisolated struct DeletionWarningTests {
    private let host = Host(id: "h", name: "web", addr: "10.0.0.1")

    /// The sentence every deletion question ends on stands whole: "Delete
    /// EU?" broke before its last word and left "undone." alone on a line.
    @Test("the sentence a deletion question ends on is never broken")
    func cannotBeUndoneHoldsTogether() {
        let spoken = String(Validation.cannotBeUndone.map { $0 == "\u{00A0}" ? " " : $0 })
        #expect(spoken == "This cannot be undone.")
        #expect(!Validation.cannotBeUndone.contains(" "))
    }

    @Test("a host with no rules says only that it cannot be undone")
    func noRules() {
        #expect(Validation.deletionWarning(for: host) == Validation.cannotBeUndone)
    }

    /// Their jump field names it, and once it is gone ssh is left to find a
    /// machine by that name on its own — which deleting never said.
    @Test("a host others jump through says how many, and that ssh is left the name")
    func jumpedThrough() {
        let bastion = Host(id: "b", name: "bastion", addr: "192.0.2.10")
        let hosts = [
            bastion,
            Host(id: "1", name: "db-01", addr: "10.0.0.1", proxyJump: "bastion"),
            Host(id: "2", name: "db-02", addr: "10.0.0.2", proxyJump: "BASTION"),
            Host(id: "3", name: "web", addr: "10.0.0.3", proxyJump: "edge"),
        ]
        let groups = [Group(id: "p", name: "Production", proxyJump: "bastion"), Group(id: "s", name: "Staging")]
        let said = Validation.deletionWarning(for: bastion, hosts: hosts, groups: groups)
        #expect(said.hasPrefix("bastion is the jump host for 2 hosts and the group Production."))
        #expect(said.contains("find a machine called bastion by itself"))
        #expect(said.hasSuffix(Validation.cannotBeUndone))
        // One that nothing goes through is as before.
        #expect(Validation.deletionWarning(for: hosts[3], hosts: hosts, groups: groups)
            == Validation.cannotBeUndone)
    }

    /// A group's jump host is every host's beneath it that names none of its
    /// own, which `effective` says: "the jump host for 2 groups" said
    /// nothing of the six hosts in them.
    @Test("hosts that have it from a group are counted, and the groups named")
    func jumpedThroughFromAbove() {
        let bastion = Host(id: "b", name: "bastion", addr: "192.0.2.10")
        var inherits = Host(id: "1", name: "api-eu-1", addr: "198.51.100.21", groupId: "e")
        inherits.effective.proxyJump = "bastion"
        var ownWay = Host(id: "2", name: "db-01", addr: "192.0.2.21", proxyJump: "edge", groupId: "u")
        ownWay.effective.proxyJump = "edge"
        let groups = [
            Group(id: "u", name: "US", proxyJump: "bastion"),
            Group(id: "e", name: "EU", proxyJump: "bastion"),
        ]
        #expect(Validation.deletionWarning(for: bastion, hosts: [bastion, inherits, ownWay], groups: groups)
            .hasPrefix("bastion is the jump host for 1 host and the groups EU and US."))
        let more = groups + [
            Group(id: "a", name: "Asia", proxyJump: "bastion"),
            Group(id: "o", name: "Oceania", proxyJump: "Bastion"),
        ]
        #expect(Validation.deletionWarning(for: bastion, groups: Array(more.prefix(3)))
            .hasPrefix("bastion is the jump host for the groups Asia, EU and US."))
        #expect(Validation.deletionWarning(for: bastion, groups: more)
            .hasPrefix("bastion is the jump host for 4 groups."))
    }

    // Production › EU, with two hosts in EU and one in Production.
    private var groups: [Group] {
        [Group(id: "p", name: "Production"), Group(id: "e", name: "EU", parentId: "p")]
    }

    private var hosts: [Host] {
        [
            Host(id: "a", name: "a", addr: "10.0.0.1", groupId: "p"),
            Host(id: "b", name: "b", addr: "10.0.0.2", groupId: "e"),
            Host(id: "c", name: "c", addr: "10.0.0.3", groupId: "e"),
        ]
    }

    @Test("an empty group says nothing is filed under it")
    func emptyGroup() {
        let said = Validation.deletionWarning(
            for: Group(id: "x", name: "Empty"), groups: [Group(id: "x", name: "Empty")],
            hosts: [])
        #expect(said == "Nothing is filed under it. " + Validation.cannotBeUndone)
    }

    /// What moves is what the store moves: the host filed in it, and the
    /// group inside it with its own two, which stay in it. It said all three
    /// moved to the top of the list.
    @Test("a group says what moves: its own hosts, and the groups inside with theirs")
    func saysWhatMoves() {
        let said = Validation.deletionWarning(
            for: groups[0], groups: groups, hosts: hosts)
        #expect(said == "Its one host moves to Ungrouped, and the group inside it becomes a "
            + "group of its own, with its 2 hosts. Nothing is deleted but the group itself. "
            + Validation.cannotBeUndone)
        // Nothing filed in it directly, only a group inside.
        let onlyInside = Validation.deletionWarning(
            for: groups[0], groups: groups, hosts: Array(hosts.dropFirst()))
        #expect(onlyInside.hasPrefix("The group inside it becomes a group of its own, with its 2 hosts."))
    }

    /// Where they land, named as the sidebar and the editors name each
    /// place: "the top of the list" named both, and hosts with no group
    /// land at its foot, under Ungrouped. With a group above, everything
    /// goes into it.
    @Test("hosts land under Ungrouped and groups on their own, or all in the group above")
    func whereTheyLand() {
        // Production › EU › Frankfurt, a host in Frankfurt as well.
        let deeper = groups + [Group(id: "f", name: "Frankfurt", parentId: "e")]
        let filed = hosts + [Host(id: "d", name: "d", addr: "10.0.0.4", groupId: "f")]
        #expect(Validation.deletionWarning(for: deeper[1], groups: deeper, hosts: filed)
            .hasPrefix("Its 2 hosts move to Production, and so does the group inside it, with its 1 host."))
        let emptied = Validation.deletionWarning(
            for: deeper[1], groups: deeper, hosts: [filed[0], filed[3]])
        #expect(emptied.hasPrefix("The group inside it moves to Production, with its 1 host."))
        // Two groups with nothing above them.
        let top = [
            Group(id: "t", name: "Top"), Group(id: "a", name: "A", parentId: "t"),
            Group(id: "b", name: "B", parentId: "t"),
        ]
        let two = Validation.deletionWarning(for: top[0], groups: top, hosts: [
            Host(id: "1", name: "one", addr: "10.0.0.5", groupId: "a"),
            Host(id: "2", name: "two", addr: "10.0.0.6", groupId: "b"),
        ])
        #expect(two.hasPrefix("The 2 groups inside it become groups of their own, with their 2 hosts."))
    }

    /// Deleting Production took the user, the key and the palette from
    /// every host beneath it, and the question never said so.
    @Test("a group says that what it gives the hosts beneath it goes with it")
    func saysWhatItGives() {
        var production = Group(id: "p", name: "Production", user: "deploy", keyPath: "~/.ssh/id_ed25519")
        production.theme = "Nord"
        let said = Validation.deletionWarning(
            for: production, groups: [production, groups[1]], hosts: hosts)
        #expect(said.contains("The user, the key and the palette it gives those 3 hosts go with it."))
        // And closes as every deletion question does, which "Delete EU?" did not.
        #expect(said.hasSuffix("Nothing is deleted but the group itself. " + Validation.cannotBeUndone))
        var nordOnly = Group(id: "p", name: "Production")
        nordOnly.theme = "Nord"
        let one = Validation.deletionWarning(
            for: nordOnly, groups: [nordOnly], hosts: [hosts[0]])
        #expect(one.contains("The palette it gives that host goes with it."))
        // A group that sets nothing has nothing to say about it.
        #expect(!Validation.deletionWarning(for: groups[0], groups: groups, hosts: hosts)
            .contains("it gives"))
    }

    @Test("a group inside another says which one its hosts move to")
    func namesTheParent() {
        let said = Validation.deletionWarning(for: groups[1], groups: groups, hosts: hosts)
        #expect(said.contains("Its 2 hosts move to Production"))
        #expect(!said.contains("groups inside it"))
    }

    @Test("one host reads as one")
    func singleHost() {
        let said = Validation.deletionWarning(
            for: groups[1], groups: groups,
            hosts: [Host(id: "b", name: "b", addr: "10.0.0.2", groupId: "e")])
        #expect(said.contains("Its one host moves to Production"))
    }
}

@Suite("Options a host can carry")
nonisolated struct OptionValidationTests {
    @Test("an option ssh would refuse is refused here")
    func badOption() {
        let host = Host(id: "h", name: "web", addr: "10.0.0.1", sshOptions: ["BatchMode"])
        #expect(Validation.problem(with: host, among: []) != nil)
        let group = Group(id: "g", name: "Production", sshOptions: ["=yes"])
        #expect(Validation.problem(with: group, among: []) != nil)
    }

    @Test("real ones pass, on either")
    func goodOptions() {
        let host = Host(id: "h", name: "web", addr: "10.0.0.1",
                        sshOptions: ["ServerAliveInterval=30", "SetEnv FOO=bar"])
        #expect(Validation.problem(with: host, among: []) == nil)
        let group = Group(id: "g", name: "Production", sshOptions: ["Compression=yes"])
        #expect(Validation.problem(with: group, among: []) == nil)
    }
}

/// The fields a rename takes along, and what the editor says beforehand.
@Suite("What renaming a host takes with it")
nonisolated struct RenamingTests {
    // bastion, renamed gateway: db-01 names it itself, cased and padded
    // differently, api-eu-1 has it from EU, and web goes through edge.
    private let renamed = Host(id: "b", name: "gateway", addr: "192.0.2.10")
    private var hosts: [Host] {
        var inherits = Host(id: "1", name: "api-eu-1", addr: "198.51.100.21", groupId: "e")
        inherits.effective.proxyJump = "bastion"
        var own = Host(id: "2", name: "db-01", addr: "192.0.2.21", proxyJump: " BASTION ")
        own.effective.proxyJump = " BASTION "
        return [
            Host(id: "b", name: "bastion", addr: "192.0.2.10"),
            inherits, own,
            Host(id: "3", name: "web", addr: "10.0.0.3", proxyJump: "edge"),
        ]
    }
    private let groups = [
        Group(id: "e", name: "EU", proxyJump: "bastion"),
        Group(id: "u", name: "US", proxyJump: "edge"),
    ]

    /// Every field that named it, a host's own or a group's, names the new
    /// name, and nothing else is touched: api-eu-1 follows through EU.
    @Test("a rename takes the jump fields that named the host along")
    func follows() {
        let following = Validation.renaming(renamed, from: "bastion", hosts: hosts, groups: groups)
        #expect(following.hosts.map(\.id) == ["2"])
        #expect(following.hosts.map(\.proxyJump) == ["gateway"])
        #expect(following.groups.map(\.id) == ["e"])
        #expect(following.groups.map(\.proxyJump) == ["gateway"])
    }

    @Test("an unchanged name takes nothing, and a change of case settles the spelling")
    func unchangedOrRecased() {
        let same = Host(id: "b", name: "bastion", addr: "192.0.2.10")
        let none = Validation.renaming(same, from: "bastion", hosts: hosts, groups: groups)
        #expect(none.hosts.isEmpty && none.groups.isEmpty)
        let recased = Host(id: "b", name: "Bastion", addr: "192.0.2.10")
        let settled = Validation.renaming(recased, from: "bastion", hosts: hosts, groups: groups)
        #expect(settled.hosts.map(\.proxyJump) == ["Bastion"])
        #expect(settled.groups.map(\.proxyJump) == ["Bastion"])
    }

    /// A list from before names had to differ can hold two hosts by one
    /// name. The fields naming it still reach the other, so none of them is
    /// rewritten onto this one.
    @Test("nothing follows while another host still answers to the old name")
    func anotherAnswers() {
        let twice = hosts + [Host(id: "4", name: "Bastion", addr: "192.0.2.99")]
        let following = Validation.renaming(renamed, from: "bastion", hosts: twice, groups: groups)
        #expect(following.hosts.isEmpty && following.groups.isEmpty)
        #expect(Validation.renameNote(for: renamed, from: "bastion", hosts: twice, groups: groups) == nil)
    }

    @Test("the editor says what will follow, before Save")
    func note() {
        #expect(Validation.renameNote(for: renamed, from: "bastion", hosts: hosts, groups: groups)
            == "2 hosts and the group EU go through bastion, and will follow the new name.")
        let alone = [Group(id: "e", name: "EU", proxyJump: "bastion")]
        #expect(Validation.renameNote(for: renamed, from: "bastion", hosts: [hosts[0]], groups: alone)
            == "The group EU goes through bastion, and will follow the new name.")
        // Nothing goes through web, so renaming it says nothing.
        let www = Host(id: "3", name: "www", addr: "10.0.0.3", proxyJump: "edge")
        #expect(Validation.renameNote(for: www, from: "web", hosts: hosts, groups: groups) == nil)
    }

    // MARK: copying a host

    @Test("a copy carries what was typed on the host")
    func copyCarries() {
        var web = Shellhand.Host(
            id: "h1", name: "web-1", addr: "10.0.0.1", port: 2222, user: "deploy",
            keyPath: "~/.ssh/id_ed25519", identityId: "i1")
        web.proxyJump = "bastion"
        web.groupId = "g1"
        web.tags = ["edge", "eu"]
        web.sshOptions = ["Compression=yes"]
        web.forwardAgent = true
        web.theme = "Gruvbox Dark"
        web.startupId = "s1"

        let copy = Validation.copy(of: web, among: [web])
        #expect(copy.addr == "10.0.0.1")
        #expect(copy.port == 2222)
        #expect(copy.user == "deploy")
        #expect(copy.keyPath == "~/.ssh/id_ed25519")
        #expect(copy.identityId == "i1")
        #expect(copy.proxyJump == "bastion")
        #expect(copy.groupId == "g1")
        #expect(copy.tags == ["edge", "eu"])
        #expect(copy.sshOptions == ["Compression=yes"])
        #expect(copy.forwardAgent == true)
        #expect(copy.theme == "Gruvbox Dark")
        #expect(copy.startupId == "s1")
    }

    @Test("a copy drops the id, the password, and what the machine said it was")
    func copyDrops() {
        var web = Shellhand.Host(id: "h1", name: "web-1", addr: "10.0.0.1")
        web.hasPassword = true
        web.os = "ubuntu"
        web.osName = "Ubuntu 22.04.3 LTS"
        web.osSeen = 1_700_000_000
        web.revised = 42

        // The premise: the original really does carry all four, so the
        // absences below are held over something.
        #expect(!web.id.isEmpty && web.hasPassword && !web.os.isEmpty && web.revised != 0)

        let copy = Validation.copy(of: web, among: [web])
        // No id, so the store mints one — and the keychain files a password
        // under the id a record is written with, so a copy cannot reach the
        // original's.
        #expect(copy.id.isEmpty)
        #expect(!copy.hasPassword)
        // Learned about one machine, and a copy is nearly always pointed at
        // another: cleared, it is a host that has not been asked yet.
        #expect(copy.os == "")
        #expect(copy.osName == "")
        #expect(copy.osSeen == 0)
        #expect(copy.revised == 0)
    }

    @Test("a copy is renamed, because two hosts cannot share a name")
    func copyIsRenamed() {
        let web = Shellhand.Host(id: "h1", name: "web-1", addr: "10.0.0.1")
        let copy = Validation.copy(of: web, among: [web])
        #expect(copy.name == "web-1 copy")
        // And the name it gets is one the list would accept, which is the
        // point of renaming it at all.
        #expect(Validation.problem(with: copy, among: [web]) == nil)
    }

    @Test("copying the same host again counts up from the original, not from the copy")
    func copiesCountUp() {
        let taken = ["web-1", "web-1 copy"]
        #expect(Validation.copyName(of: "web-1", among: taken) == "web-1 copy 2")
        #expect(Validation.copyName(of: "web-1", among: taken + ["web-1 copy 2"])
            == "web-1 copy 3")
        // Never a copy of a copy of a copy: the name is built from the
        // original's every time.
        #expect(Validation.copyName(of: "web-1 copy", among: taken) == "web-1 copy copy")
    }

    @Test("names are matched without regard to case or stray spaces, as everywhere else")
    func copyNameMatching() {
        #expect(Validation.copyName(of: "web-1", among: ["  WEB-1 COPY "]) == "web-1 copy 2")
        #expect(Validation.copyName(of: "  web-1  ", among: []) == "web-1 copy")
        // A host with no name still gets something a form can show.
        #expect(Validation.copyName(of: "   ", among: []) == "copy")
    }
}

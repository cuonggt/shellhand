import Testing
@testable import Shellhand

// No `import Foundation`: it makes `Host` ambiguous. Where one is needed,
// spell the type `Shellhand.Host`.

/// Snippets: a script kept by name, run in a session or typed by a tab as
/// soon as it connects.
@Suite("Snippets")
nonisolated struct SnippetsTests {
    private let tmux = Snippet(id: "s1", name: "attach to tmux", script: "tmux attach -t main")
    private let checks = Snippet(
        id: "s2", name: "checks", script: "df -h\nfree -m\nuptime")

    // MARK: what goes down the pty

    @Test("running a script ends it with exactly one return")
    func runEndsIt() {
        #expect(Snippets.forSending("uptime", run: true) == "uptime\n")
        // Whatever the editor left behind: a text box nearly always leaves
        // one, and two returns would run an empty command after it.
        #expect(Snippets.forSending("uptime\n", run: true) == "uptime\n")
        #expect(Snippets.forSending("uptime\n\n\n", run: true) == "uptime\n")
    }

    @Test("pasting a script leaves the last line on the prompt")
    func pasteLeavesIt() {
        #expect(Snippets.forSending("uptime", run: false) == "uptime")
        // The whole point of pasting: a script stored with a trailing newline
        // would otherwise run itself when it was only meant to be looked at.
        #expect(Snippets.forSending("uptime\n", run: false) == "uptime")
    }

    @Test("a script ending in CRLF has it stripped, which Swift reads as one Character")
    func crlf() {
        // `"\r\n"` is a single grapheme cluster, so a rule matching "\n" and
        // "\r" separately matches neither and the newline survives — which
        // for `run: false` would run the script somebody meant to look at.
        #expect(Snippets.forSending("uptime\r\n", run: false) == "uptime")
        #expect(Snippets.forSending("uptime\r\n", run: true) == "uptime\n")
        #expect("uptime\r\n".count == 7)
    }

    @Test("a script with nothing in it is nothing to send")
    func nothingToSend() {
        #expect(Snippets.forSending("", run: true) == "")
        #expect(Snippets.forSending("\n\n", run: true) == "")
        // Whitespace is nothing too, which `Snippet.saysNothing` already
        // said of the same script while this sent three spaces and a return.
        #expect(Snippets.forSending("   \n", run: true) == "")
        #expect(Snippets.forSending("  \t ", run: false) == "")
        #expect(Snippet(name: "started", script: "   \n").saysNothing)
        // And the control: indentation inside a real script is kept, since a
        // heredoc needs it.
        #expect(Snippets.forSending("  echo hi", run: true) == "  echo hi\n")
    }

    @Test("pasting more than one line runs all but the last, and says so")
    func pasteRunsSomeOfIt() {
        #expect(Snippets.pasteRunsSomeOfIt(checks.script))
        #expect(!Snippets.pasteRunsSomeOfIt(tmux.script))
        // A trailing newline is stripped before the question is asked, so a
        // one-line script the editor added one to does not claim this.
        #expect(!Snippets.pasteRunsSomeOfIt("uptime\n"))
    }

    // MARK: what a row shows

    @Test("a row shows the first line, and says how many there are")
    func summary() {
        #expect(Snippets.summary(tmux.script) == "tmux attach -t main")
        #expect(Snippets.summary(checks.script) == "df -h … (3 lines)")
        #expect(Snippets.summary("") == "")
        #expect(checks.summary == Snippets.summary(checks.script))
    }

    @Test("searching reads the script as well as the name")
    func matching() {
        let all = [tmux, checks]
        #expect(Snippets.matching(all, "tmux").map(\.id) == ["s1"])
        // Half the time what is remembered is what the script does rather
        // than what the snippet was called.
        #expect(Snippets.matching(all, "uptime").map(\.id) == ["s2"])
        #expect(Snippets.matching(all, "DF -H").map(\.id) == ["s2"])
        // Nothing typed narrows nothing, and the order is kept.
        #expect(Snippets.matching(all, "  ").map(\.id) == ["s1", "s2"])
        #expect(Snippets.matching(all, "nothing here").isEmpty)
    }

    // MARK: which snippet a record points at

    @Test("a pointer reaches its snippet, and three other answers reach none")
    func pointed() {
        let all = [tmux, checks]
        #expect(Snippets.pointed(at: "s1", in: all)?.name == "attach to tmux")
        // Nothing set, the opt-out, and an id nothing answers to. The last is
        // not an error: the store clears every pointer when a snippet goes,
        // so it only happens to a list edited from outside.
        #expect(Snippets.pointed(at: "", in: all) == nil)
        #expect(Snippets.pointed(at: Snippets.nothing, in: all) == nil)
        #expect(Snippets.pointed(at: "gone", in: all) == nil)
    }

    @Test("the opt-out is told from nothing set and from a snippet")
    func optsOut() {
        #expect(Snippets.optsOut(Snippets.nothing))
        #expect(Snippets.optsOut("  -  "))
        #expect(!Snippets.optsOut(""))
        #expect(!Snippets.optsOut("s1"))
    }

    @Test("the opt-out cannot collide with an id the store would mint")
    func sentinelIsSafe() {
        // Sixteen hex characters, so nothing the store writes is "-".
        let id = Store.newID()
        #expect(id.count == 16)
        #expect(id != Snippets.nothing)
        #expect(id.allSatisfy { $0.isHexDigit })
    }

    @Test("a file names a snippet, however it is cased")
    func named() {
        let all = [tmux, checks]
        #expect(Snippets.named("Attach To Tmux", in: all)?.id == "s1")
        #expect(Snippets.named("  checks ", in: all)?.id == "s2")
        #expect(Snippets.named("", in: all) == nil)
        // The opt-out is not a name, wherever it is read.
        #expect(Snippets.named(Snippets.nothing, in: all) == nil)
    }

    // MARK: off the old column

    @Test("an old startup name translates to the snippet's id")
    func translates() {
        let all = [tmux, checks]
        #expect(Snippets.translate(startup: "attach to tmux", among: all) == "s1")
        #expect(Snippets.translate(startup: "  CHECKS  ", among: all) == "s2")
        // The opt-out carries as itself: no snippet may be called it, so
        // looking one up would always come back empty.
        #expect(Snippets.translate(startup: Snippets.nothing, among: all) == Snippets.nothing)
        // Nothing to carry across leaves the record inheriting, as it would
        // if nobody had ever set one — never a dangling pointer.
        #expect(Snippets.translate(startup: "", among: all) == "")
        #expect(Snippets.translate(startup: "gone", among: all) == "")
    }

    // MARK: what the draft took with it
    //
    // **`untitled`, `isUntitled` and `abandoned` are gone**, with the three
    // tests that held them: the Snippets window became a table whose `+`
    // opens a dialog on 2026-12-09, so there is no row written before
    // somebody has typed anything and nothing to name on their behalf or to
    // drop afterwards. They are in this file's history.

    @Test("a snippet with no script says so, and one with a script does not")
    func saysNothing() {
        #expect(Snippet(name: "started").saysNothing)
        #expect(Snippet(name: "started", script: "  \n ").saysNothing)
        #expect(!tmux.saysNothing)
    }

    /// The same rule the identities dialog keeps, for the same reason: what
    /// the sheet draws while it dismisses is the record it was editing, not
    /// a blank one. → `IdentityTests.shownOutlivesEditing`.
    @MainActor
    @Test("what the snippet dialog draws survives the record being let go")
    func shownOutlivesEditing() {
        let model = SnippetsModel(
            store: HostStore(dbPath: TestScratch.database("snippets-shown.sqlite")))
        let snippet = Snippet(id: "s1", name: "attach tmux", script: "tmux attach")
        model.editing = snippet
        #expect(model.shown == snippet)
        model.cancel()
        #expect(model.editing == nil)
        #expect(model.shown == snippet, "a blank here is the form emptying on screen")
    }

    @Test("the footer names the same three keys the Identities footer does")
    func keyHintsMatchIdentities() {
        // **The two windows have the same three actions now**, so they have
        // the same line — written out once each, and this is what would
        // catch one drifting from the other.
        #expect(SnippetsModel.keyHints == IdentitiesModel.keyHints)
        #expect(SnippetsModel.keyHints.contains("⌘N"))
        #expect(SnippetsModel.keyHints.contains("⌘↩"))
        #expect(SnippetsModel.keyHints.contains("⌘⌫"))
        // ⌫ unmodified is named nowhere, since nothing is bound to it any
        // more: `onDeleteCommand` came off the table the same day.
        #expect(!SnippetsModel.keyHints.contains("Delete: ⌫"))
        // One verb, and no second one: a draft could be Discarded where a
        // saved snippet is Deleted, and with no draft there is one word.
        #expect(SnippetsModel.lessTitle == "Delete this snippet")
        #expect(SnippetsModel.lessMenuTitle.hasPrefix("Delete"))
        #expect(SnippetsModel.lessMenuTitle.hasSuffix("…"))
    }

    @Test("the Script column says the first line, or that there is none")
    func scriptColumn() {
        #expect(SnippetsView.script(tmux) == tmux.summary)
        #expect(SnippetsView.script(Snippet(name: "started")) == "No script yet")
        #expect(SnippetsView.script(Snippet(name: "blank", script: " \n ")) == "No script yet")
    }

    @Test("a deleted row leaves the one under it picked, and the last leaves none")
    func nextAfterDelete() {
        let a = Snippet(id: "a", name: "alpha")
        let b = Snippet(id: "b", name: "beta")
        let c = Snippet(id: "c", name: "gamma")
        #expect(SnippetsModel.next(after: "a", in: [a, b, c])?.id == "b")
        // The last row has nothing under it, so the one above takes it.
        #expect(SnippetsModel.next(after: "c", in: [a, b, c])?.id == "b")
        #expect(SnippetsModel.next(after: "a", in: [a]) == nil)
        // A row that is not there leaves the selection alone rather than
        // picking something at random.
        #expect(SnippetsModel.next(after: "gone", in: [a, b]) == nil)
    }

    // MARK: the words a row uses

    @Test("the inherit choice reads value-then-source, as a palette does")
    func inheritedTitle() {
        #expect(
            Snippets.inheritedTitle("checks", from: "Production", optsOut: false)
                == "checks from Production")
        // The two ways of running nothing are worded apart: a group that says
        // its hosts run nothing is a decision somebody made.
        #expect(
            Snippets.inheritedTitle("", from: "Production", optsOut: true)
                == "Nothing from Production")
        #expect(Snippets.inheritedTitle("", from: "", optsOut: false) == "Nothing")
    }

    @Test("with nothing above, inheriting and the opt-out would read the same word")
    func theDuplicateNothing() {
        // **The bug, pinned.** Where no group above names a snippet, what
        // inheriting gives reads "Nothing" — and so does the opt-out. The
        // group editor drew both, one above the other, with nothing to tell
        // them apart.
        #expect(Snippets.inheritedTitle("", from: "", optsOut: false) == Snippets.nothingTitle)
        // So the opt-out is not offered there.
        #expect(!Snippets.offersTheOptOut(inherited: ""))
    }

    @Test("the opt-out is offered only where inheriting would run something")
    func offersTheOptOut() {
        #expect(Snippets.offersTheOptOut(inherited: "capi"))
        #expect(!Snippets.offersTheOptOut(inherited: ""))
        #expect(!Snippets.offersTheOptOut(inherited: "   "))
        // And where it is offered, the two read differently — which is what
        // makes offering both honest rather than the same word twice.
        #expect(Snippets.inheritedTitle("capi", from: "Production", optsOut: false)
            != Snippets.nothingTitle)
    }

    @Test("a group above that runs nothing is not a reason to offer the opt-out again")
    func optOutAboveOffersNothing() {
        // What reaches a record under a group that opted out is **no
        // snippet**, so inheriting already runs nothing and pinning it would
        // only stop the record following that group if it changed its mind.
        // The words differ here, so this is not the duplicate above — it is
        // the same reason, which is that one of the two choices is strictly
        // better.
        #expect(Snippets.inheritedTitle("", from: "Production", optsOut: true)
            == "Nothing from Production")
        #expect(!Snippets.offersTheOptOut(inherited: ""))
    }

    @Test("what runs a snippet is counted in one line")
    func runBy() {
        #expect(Snippets.runBy(hosts: 0, groups: []) == "Nothing runs it on connecting yet.")
        #expect(Snippets.runBy(hosts: 1, groups: []) == "1 host runs it on connecting.")
        #expect(Snippets.runBy(hosts: 4, groups: []) == "4 hosts run it on connecting.")
        #expect(
            Snippets.runBy(hosts: 0, groups: ["Production"])
                == "The group Production runs it on connecting.")
        #expect(
            Snippets.runBy(hosts: 6, groups: ["EU", "US"])
                == "6 hosts and the groups EU and US run it on connecting.")
    }
}


/// Where a startup snippet sits in the resolver's walk, and what a deletion
/// says.
@Suite("A startup snippet")
nonisolated struct StartupSnippetInheritanceTests {
    private let tmux = Snippet(id: "s1", name: "attach to tmux", script: "tmux attach")
    private let checks = Snippet(id: "s2", name: "checks", script: "uptime")

    private func resolver(
        groups: [Group] = [], hosts: [Shellhand.Host] = [], snippets: [Snippet] = []
    ) -> Resolver {
        Resolver(groups: groups, hosts: hosts, snippets: snippets)
    }

    @Test("a host's own startup snippet reaches it, credited to nothing")
    func ownWins() {
        let host = Shellhand.Host(id: "h", name: "db-01", addr: "10.0.0.1", startupId: "s1")
        let out = resolver(hosts: [host], snippets: [tmux, checks]).resolve(host)
        #expect(out.startup == "attach to tmux")
        #expect(out.startupScript == "tmux attach")
        // The host names it itself, so nothing is credited — as `userFrom` is
        // empty when the host sets its own user.
        #expect(out.startupFrom == "")
    }

    @Test("a group's reaches the hosts beneath it, credited to the group")
    func fromAGroup() {
        let production = Group(id: "g1", name: "Production", startupId: "s2")
        let host = Shellhand.Host(id: "h", name: "db-01", addr: "10.0.0.1", groupId: "g1")
        let out = resolver(
            groups: [production], hosts: [host], snippets: [tmux, checks]).resolve(host)
        #expect(out.startup == "checks")
        #expect(out.startupScript == "uptime")
        #expect(out.startupFrom == "Production")
    }

    @Test("the host's own beats its group's")
    func ownBeatsGroup() {
        let production = Group(id: "g1", name: "Production", startupId: "s2")
        let host = Shellhand.Host(
            id: "h", name: "db-01", addr: "10.0.0.1", groupId: "g1", startupId: "s1")
        let out = resolver(
            groups: [production], hosts: [host], snippets: [tmux, checks]).resolve(host)
        #expect(out.startup == "attach to tmux")
        #expect(out.startupFrom == "")
    }

    @Test("the nearest group that says anything wins")
    func nearestGroup() {
        let top = Group(id: "g1", name: "Production", startupId: "s1")
        let inner = Group(id: "g2", name: "EU", parentId: "g1", startupId: "s2")
        let host = Shellhand.Host(id: "h", name: "db-01", addr: "10.0.0.1", groupId: "g2")
        let out = resolver(
            groups: [top, inner], hosts: [host], snippets: [tmux, checks]).resolve(host)
        #expect(out.startup == "checks")
        #expect(out.startupFrom == "EU")
    }

    @Test("a host that opts out runs nothing under a group that runs something")
    func hostOptsOut() {
        let production = Group(id: "g1", name: "Production", startupId: "s2")
        let opted = Shellhand.Host(
            id: "h1", name: "db-01", addr: "10.0.0.1", groupId: "g1",
            startupId: Snippets.nothing)
        let plain = Shellhand.Host(id: "h2", name: "db-02", addr: "10.0.0.2", groupId: "g1")
        let resolver = resolver(
            groups: [production], hosts: [opted, plain], snippets: [tmux, checks])

        // The control, so the absence below is held over something: the group
        // really does pass one down to the host beside it.
        let sibling = resolver.resolve(plain)
        #expect(sibling.startup == "checks")

        let out = resolver.resolve(opted)
        #expect(out.startup == "")
        #expect(out.startupScript == "")
        // Nothing runs, so nothing is credited: a source beside no value
        // would read as a group having supplied one.
        #expect(out.startupFrom == "")
    }

    @Test("a group that opts out stops one from the group above it")
    func groupOptsOut() {
        let top = Group(id: "g1", name: "Production", startupId: "s1")
        let inner = Group(id: "g2", name: "EU", parentId: "g1", startupId: Snippets.nothing)
        let under = Shellhand.Host(id: "h1", name: "db-01", addr: "10.0.0.1", groupId: "g2")
        let above = Shellhand.Host(id: "h2", name: "db-02", addr: "10.0.0.2", groupId: "g1")
        let resolver = resolver(
            groups: [top, inner], hosts: [under, above], snippets: [tmux, checks])

        // The control again: Production does pass one down.
        #expect(resolver.resolve(above).startup == "attach to tmux")
        #expect(resolver.resolve(under).startup == "")
        #expect(resolver.resolve(under).startupFrom == "")
    }

    @Test("an id nothing answers to runs nothing and credits nobody")
    func danglingID() {
        let host = Shellhand.Host(id: "h", name: "db-01", addr: "10.0.0.1", startupId: "gone")
        let out = resolver(hosts: [host], snippets: [tmux]).resolve(host)
        #expect(out.startup == "")
        #expect(out.startupScript == "")
        #expect(out.startupFrom == "")
    }

    @Test("a dangling pointer on a group does not stop the group above it")
    func danglingOnAGroup() {
        // A pointer nothing answers to is not an answer: it falls through, as
        // an unknown identity does, rather than resolving to nothing.
        let top = Group(id: "g1", name: "Production", startupId: "s1")
        let inner = Group(id: "g2", name: "EU", parentId: "g1", startupId: "gone")
        let host = Shellhand.Host(id: "h", name: "db-01", addr: "10.0.0.1", groupId: "g2")
        let out = resolver(groups: [top, inner], hosts: [host], snippets: [tmux]).resolve(host)
        #expect(out.startup == "")
        #expect(out.startupFrom == "")
    }

    @Test("what a host would inherit is read off its groups, not off itself")
    func fromAbove() {
        let production = Group(id: "g1", name: "Production", startupId: "s2")
        let host = Shellhand.Host(
            id: "h", name: "db-01", addr: "10.0.0.1", groupId: "g1", startupId: "s1")
        let above = FromAbove(
            of: host, among: [production], identities: [], snippets: [tmux, checks])
        // The host's own choice is not in it: an inherit row read off what the
        // host resolves to would be named after the host's own snippet.
        #expect(above.startup == "checks")
        #expect(above.startupFrom == "Production")
        #expect(above.startupId == "s2")
    }

    @Test("a group's inherit row reads the groups above it and never itself")
    func fromAboveForAGroup() {
        let top = Group(id: "g1", name: "Production", startupId: "s1")
        let inner = Group(id: "g2", name: "EU", parentId: "g1", startupId: "s2")
        let above = FromAbove(
            of: inner, among: [top, inner], identities: [], snippets: [tmux, checks])
        #expect(above.startup == "attach to tmux")
        #expect(above.startupFrom == "Production")
    }

    @Test("an opt-out above comes through as the opt-out, not as nothing said")
    func optOutAbove() {
        let production = Group(id: "g1", name: "Production", startupId: Snippets.nothing)
        let host = Shellhand.Host(id: "h", name: "db-01", addr: "10.0.0.1", groupId: "g1")
        let above = FromAbove(of: host, among: [production], identities: [], snippets: [tmux])
        // The editor tells "nothing said" from "a group said nothing runs"
        // by this, and words the two apart.
        #expect(above.startupId == Snippets.nothing)
        #expect(above.startup == "")
        #expect(above.startupFrom == "Production")
    }

    // MARK: what stops one being saved, and what deleting one says

    @Test("a snippet needs a name, and cannot be called the opt-out")
    func problems() {
        #expect(Validation.problem(with: Snippet(), among: []) == "A snippet needs a name.")
        let dash = Snippet(name: Snippets.nothing)
        // The export writes the opt-out in the very field that otherwise
        // names a snippet, so one called "-" could not be told from it.
        #expect(Validation.problem(with: dash, among: [])?.contains("runs nothing") == true)
        // A script is not required: a record somebody has started is not a
        // mistake, and the window says so quietly instead.
        #expect(Validation.problem(with: Snippet(name: "checks"), among: []) == nil)
    }

    @Test("two snippets cannot share a name, however they are cased")
    func duplicateNames() {
        let existing = [Snippet(id: "s1", name: "checks")]
        let second = Snippet(id: "s2", name: "  CHECKS ")
        #expect(
            Validation.problem(with: second, among: existing)
                == "There is already a snippet called CHECKS.")
        // Itself, renamed only in case: the spelling is being settled.
        let itself = Snippet(id: "s1", name: "Checks")
        #expect(Validation.problem(with: itself, among: existing) == nil)
    }

    @Test("deleting a snippet says which hosts stop running it")
    func deletionWarning() {
        var host = Shellhand.Host(id: "h1", name: "db-01", addr: "10.0.0.1")
        host.effective.startup = "checks"
        let said = Validation.deletionWarning(for: checks, hosts: [host], groups: [])
        #expect(said.hasPrefix("1 host runs it on connecting, and stops."))
        #expect(said.contains("Nothing is deleted but the snippet itself."))
        #expect(said.contains(Validation.cannotBeUndone))
    }

    @Test("it counts the hosts a group reaches, and names the group")
    func deletionCountsReach() {
        let production = Group(id: "g1", name: "Production", startupId: "s2")
        var one = Shellhand.Host(id: "h1", name: "db-01", addr: "10.0.0.1", groupId: "g1")
        one.effective.startup = "checks"
        var two = Shellhand.Host(id: "h2", name: "db-02", addr: "10.0.0.2", groupId: "g1")
        two.effective.startup = "checks"
        let said = Validation.deletionWarning(
            for: checks, hosts: [one, two], groups: [production])
        #expect(said.hasPrefix("2 hosts and the group Production run it on connecting"))
    }

    @Test("a snippet nothing runs says so")
    func deletionWithNoReach() {
        let said = Validation.deletionWarning(for: checks, hosts: [], groups: [])
        #expect(said == "Nothing runs it. \(Validation.cannotBeUndone)")
    }
}

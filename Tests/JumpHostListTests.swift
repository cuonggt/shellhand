import Testing

@testable import Shellhand

// No `import Foundation`: it makes `Host` ambiguous.

/// What the jump host dialog says.
///
/// **The suite is here for one defect**: the row that opens the dialog and
/// the dialog's own first row are two sentences about one value, and they
/// disagreed. A group that inherits `bastion` had its editor row draw
/// "bastion" in grey and the dialog highlight a row reading "None" — which
/// claims the group connects to nothing, and is false. They agree where
/// nothing is inherited, which is why it survived on a top-level group.
@Suite("What the jump host dialog says")
nonisolated struct JumpHostListTests {

    // MARK: the two sentences about one value

    /// **The control.** With nothing above, "None" is the right answer in
    /// both places — so a test asserting the other case is not merely
    /// asserting that the word None never appears.
    @Test("with nothing above, both the row and the dialog say None")
    func nothingAbove() {
        #expect(JumpHostList.rowValue(own: "", inherited: "") == "None")

        let first = JumpHostList.firstRow(inheriting: "", from: "")
        #expect(first.title == "None")
        #expect(first.caption == "Connect to each host directly")
    }

    /// The defect itself, from both sides at once.
    @Test("with a jump host above, neither says None and both name it")
    func somethingAbove() {
        let row = JumpHostList.rowValue(own: "", inherited: "bastion")
        let first = JumpHostList.firstRow(inheriting: "bastion", from: "Production")

        #expect(row == "bastion")
        #expect(first.title != "None", "the dialog claims the record connects directly")
        #expect(first.title.contains("bastion"), "the dialog does not name what is inherited")
        #expect(first.caption == "from Production")
    }

    @Test("a value of the record's own wins over anything above it")
    func ownWins() {
        #expect(JumpHostList.rowValue(own: "edge-1", inherited: "bastion") == "edge-1")
        // Trimmed as names are matched everywhere else here.
        #expect(JumpHostList.rowValue(own: "  edge-1 ", inherited: "bastion") == "edge-1")
    }

    @Test("whitespace is nothing, on either side of the walk")
    func blanks() {
        #expect(JumpHostList.rowValue(own: "   ", inherited: "   ") == "None")
        #expect(JumpHostList.rowValue(own: "   ", inherited: "bastion") == "bastion")
        #expect(JumpHostList.firstRow(inheriting: "   ", from: "Production").title == "None")
    }

    @Test("inheriting from nowhere named still does not read as None")
    func noSourceNamed() {
        let first = JumpHostList.firstRow(inheriting: "bastion", from: "")
        #expect(first.title.contains("bastion"))
        #expect(first.caption == "Inherited")
    }

    // MARK: the title

    @Test("the title names the record where it has a name")
    func title() {
        #expect(JumpHostList.title(for: "Production") == "Jump host for Production")
        // A group nobody has named yet is still titled, naming nothing.
        #expect(JumpHostList.title(for: "") == "Jump host")
        #expect(JumpHostList.title(for: "  ") == "Jump host")
    }

    // MARK: nothing to show

    @Test("a search matching nothing says so, and names what was typed")
    func noMatch() {
        let say = JumpHostList.nothingToShow(hosts: 12, shown: 0, search: "zzz")
        #expect(say != nil, "a blank table under a search field is a dead end")
        #expect(say?.contains("zzz") == true)
    }

    @Test("an empty list blames the list, not the search")
    func noHostsAtAll() {
        #expect(JumpHostList.nothingToShow(hosts: 0, shown: 0, search: "")?
            .contains("No hosts") == true)
        // And still the list, with something typed: searching an empty list
        // finds nothing for a reason that has nothing to do with the search.
        #expect(JumpHostList.nothingToShow(hosts: 0, shown: 0, search: "web")?
            .contains("No hosts") == true)
    }

    @Test("with something to show it says nothing")
    func somethingToShow() {
        #expect(JumpHostList.nothingToShow(hosts: 12, shown: 3, search: "we") == nil)
        #expect(JumpHostList.nothingToShow(hosts: 12, shown: 12, search: "") == nil)
    }

    // MARK: a row's second line

    @Test("a row says where the machine is and where it is filed")
    func filed() {
        var host = Host(name: "web-1", addr: "198.51.100.21")
        host.effective.user = "deploy"
        host.effective.port = 22
        // The premise: this is built from the one spelling the rest of the
        // window uses, not a second one written here.
        #expect(host.destinationLine == "deploy@198.51.100.21")
        #expect(host.line(filedIn: "Production / EU")
                == "deploy@198.51.100.21 · Production / EU")
    }

    @Test("a host filed nowhere says its destination alone")
    func unfiled() {
        var host = Host(name: "waiter", addr: "198.51.100.77")
        host.effective.user = "cuonggt"
        host.effective.port = 22
        #expect(host.destinationLine == "cuonggt@198.51.100.77")
        #expect(host.line(filedIn: "") == host.destinationLine)
        #expect(host.line(filedIn: "   ") == host.destinationLine)
    }

    // MARK: what the list narrows by

    /// Not a second narrowing rule: the dialog hands the sidebar's own
    /// `matches` the hosts it was given. Pinned here because "the dialog
    /// searches" is the claim, and a rule tested elsewhere is still the
    /// thing this one has to be using.
    @Test("the dialog narrows by the sidebar's rule: name, address, tag or user")
    func narrowing() {
        var web = Host(name: "web-1", addr: "198.51.100.21")
        web.tags = ["eu"]
        web.effective.user = "deploy"
        var db = Host(name: "db-01", addr: "203.0.113.22")
        db.effective.user = "root"
        let all = [web, db]

        #expect(SidebarRows.matches(in: all, search: "", tags: []).count == 2)
        #expect(SidebarRows.matches(in: all, search: "web", tags: []).map(\.name) == ["web-1"])
        #expect(SidebarRows.matches(in: all, search: "203.0", tags: []).map(\.name) == ["db-01"])
        #expect(SidebarRows.matches(in: all, search: "eu", tags: []).map(\.name) == ["web-1"])
        #expect(SidebarRows.matches(in: all, search: "root", tags: []).map(\.name) == ["db-01"])
        #expect(SidebarRows.matches(in: all, search: "zzz", tags: []).isEmpty)
    }
}

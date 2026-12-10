import Testing
@testable import Shellhand

// No `import Foundation`: it makes `Host` ambiguous. Where one is needed,
// spell the type `Shellhand.Host`.

/// Identities: a login written once and pointed at from many hosts and groups.
///
/// The whole of Phase 1 is checkable without a connection, which is most of
/// the reason it is a phase of its own — the resolver's precedence, what a
/// deletion says, what the file carries, and the store's own writes.
@Suite("Identities")
nonisolated struct IdentityTests {
    /// **The dialog outlives `editing` by one animation.** Cancel sets it to
    /// nil and the sheet begins to dismiss, but SwiftUI goes on drawing the
    /// sheet's content until the animation ends — so a form bound to
    /// `editing ?? Identity()` emptied itself on screen and only then slid
    /// away, which reads as Cancel having wiped the record before closing.
    /// Reported by the owner, 2026-12-10.
    ///
    /// It is pinned here rather than driven, because the frame it is about
    /// is shorter than anything that can photograph it: the accessibility
    /// tree reports the sheet gone the instant Cancel lands, and a
    /// `screencapture` started beside the click arrives after the animation
    /// either way — eight frames in a burst came back byte for byte the
    /// same. What can be held is the rule the drawing reads.
    @MainActor
    @Test("what the dialog draws survives the record being let go")
    func shownOutlivesEditing() {
        let model = IdentitiesModel(
            store: HostStore(dbPath: TestScratch.database("identities-shown.sqlite")))
        model.editing = deploy
        #expect(model.shown == deploy)
        // Every keystroke writes through `editing`, and the last one is what
        // the dismissal draws.
        var typed = deploy
        typed.name = "deployed"
        model.editing = typed
        #expect(model.shown == typed)
        // Cancel. The record is let go — and the dialog still has something
        // to draw while it goes away.
        model.cancel()
        #expect(model.editing == nil)
        #expect(model.shown == typed, "a blank here is the form emptying on screen")
    }

    private let deploy = Identity(
        id: "i1", name: "deploy", user: "deploy", keyPath: "~/.ssh/id_ed25519")
    private let operatorID = Identity(id: "i2", name: "operator", user: "ops")
    private let empty = Identity(id: "i3", name: "started")

    private func resolver(
        groups: [Group] = [], hosts: [Shellhand.Host] = [], identities: [Identity] = []
    ) -> Resolver {
        Resolver(groups: groups, hosts: hosts, identities: identities)
    }

    // MARK: where an identity sits in the chain

    @Test("an identity fills in what the host leaves empty, and names itself as the source")
    func fillsIn() {
        let host = Shellhand.Host(id: "h", name: "db-01", addr: "10.0.0.1", identityId: "i1")
        let out = resolver(hosts: [host], identities: [deploy]).resolve(host)
        #expect(out.user == "deploy")
        #expect(out.keyPath == "~/.ssh/id_ed25519")
        // The identity, never the group that pointed at it: the group is
        // where the pointer is and the identity is where the value is.
        #expect(out.userFrom == "the deploy identity")
        #expect(out.keyPathFrom == "the deploy identity")
        // Pointed at by the host itself, so nothing is credited for the
        // pointer — as `userFrom` is empty when the host sets its own user.
        #expect(out.identity == "deploy")
        #expect(out.identityFrom == "")
    }

    @Test("a host's own field beats the identity it points at")
    func hostBeatsItsIdentity() {
        let host = Shellhand.Host(
            id: "h", name: "db-01", addr: "10.0.0.1", user: "root", identityId: "i1")
        let out = resolver(hosts: [host], identities: [deploy]).resolve(host)
        #expect(out.user == "root")
        #expect(out.userFrom == "")
        // The key it says nothing about still comes from the identity.
        #expect(out.keyPath == "~/.ssh/id_ed25519")
        #expect(out.keyPathFrom == "the deploy identity")
    }

    @Test("the identity a host points at beats a group above it")
    func hostIdentityBeatsGroup() {
        let group = Group(id: "g", name: "Production", user: "ubuntu", keyPath: "/keys/prod")
        let host = Shellhand.Host(
            id: "h", name: "db-01", addr: "10.0.0.1", identityId: "i1", groupId: "g")
        let out = resolver(groups: [group], hosts: [host], identities: [deploy]).resolve(host)
        #expect(out.user == "deploy")
        #expect(out.keyPath == "~/.ssh/id_ed25519")
        #expect(out.userFrom == "the deploy identity")
    }

    @Test("a group's own field beats the identity that same group points at")
    func groupBeatsItsIdentity() {
        let group = Group(
            id: "g", name: "Production", user: "ubuntu", identityId: "i1")
        let host = Shellhand.Host(id: "h", name: "db-01", addr: "10.0.0.1", groupId: "g")
        let out = resolver(groups: [group], hosts: [host], identities: [deploy]).resolve(host)
        #expect(out.user == "ubuntu")
        #expect(out.userFrom == "Production")
        // The key the group says nothing about comes from what it points at.
        #expect(out.keyPath == "~/.ssh/id_ed25519")
        #expect(out.keyPathFrom == "the deploy identity")
    }

    @Test("a group's identity reaches a host, and the group is credited for the pointer")
    func groupPointsAtOne() {
        let group = Group(id: "g", name: "Production", identityId: "i1")
        let host = Shellhand.Host(id: "h", name: "db-01", addr: "10.0.0.1", groupId: "g")
        let out = resolver(groups: [group], hosts: [host], identities: [deploy]).resolve(host)
        #expect(out.user == "deploy")
        #expect(out.userFrom == "the deploy identity")
        // Which group pointed at it, for the inspector's Identity row.
        #expect(out.identity == "deploy")
        #expect(out.identityFrom == "Production")
    }

    @Test("a nearer group's identity beats one further up")
    func nearestPointerWins() {
        let parent = Group(id: "p", name: "Production", identityId: "i1")
        let child = Group(id: "c", name: "EU", parentId: "p", identityId: "i2")
        let host = Shellhand.Host(id: "h", name: "web", addr: "10.0.0.1", groupId: "c")
        let out = resolver(
            groups: [parent, child], hosts: [host], identities: [deploy, operatorID]
        ).resolve(host)
        #expect(out.identity == "operator")
        #expect(out.identityFrom == "EU")
        #expect(out.user == "ops")
        // EU's identity says nothing about a key, so Production's is reached
        // — the fields are inherited one at a time, as everything else is.
        #expect(out.keyPath == "~/.ssh/id_ed25519")
        #expect(out.keyPathFrom == "the deploy identity")
    }

    @Test("an identity that says nothing blocks nothing")
    func saysNothing() {
        let group = Group(id: "g", name: "Production", user: "ubuntu", keyPath: "/keys/prod")
        let host = Shellhand.Host(
            id: "h", name: "db-01", addr: "10.0.0.1", identityId: "i3", groupId: "g")
        let out = resolver(groups: [group], hosts: [host], identities: [empty]).resolve(host)
        // It is still what the host points at, and it is still named.
        #expect(out.identity == "started")
        // But it fills nothing in, so the group is reached as before.
        #expect(out.user == "ubuntu")
        #expect(out.userFrom == "Production")
        #expect(out.keyPath == "/keys/prod")
    }

    @Test("an id nothing answers to falls through rather than resolving to nothing")
    func danglingPointer() {
        let group = Group(id: "g", name: "Production", user: "ubuntu")
        let host = Shellhand.Host(
            id: "h", name: "db-01", addr: "10.0.0.1", identityId: "gone", groupId: "g")
        let out = resolver(groups: [group], hosts: [host], identities: [deploy]).resolve(host)
        #expect(out.identity == "")
        #expect(out.user == "ubuntu")
        #expect(out.userFrom == "Production")
    }

    @Test("a jump host takes its own identity along")
    func hopsGetIdentities() {
        let bastion = Shellhand.Host(
            id: "b", name: "bastion", addr: "1.2.3.4", identityId: "i1")
        let host = Shellhand.Host(
            id: "h", name: "db-01", addr: "10.0.0.1", proxyJump: "bastion")
        let out = resolver(hosts: [bastion, host], identities: [deploy]).resolve(host)
        let hop = try! #require(out.jumps.first)
        #expect(hop.user == "deploy")
        #expect(hop.keyPath == "~/.ssh/id_ed25519")
    }

    @Test("the argv carries the key an identity supplies")
    func argv() {
        let host = Shellhand.Host(id: "h", name: "db-01", addr: "10.0.0.1", identityId: "i1")
        let out = resolver(hosts: [host], identities: [deploy]).resolve(host)
        #expect(SSHArgs.build(out) == KnownHosts.options
            + ["-o", "ServerAliveInterval=30", "-i", "~/.ssh/id_ed25519", "deploy@10.0.0.1"])
    }

    // MARK: what a record would inherit, for the editors' rows

    @Test("FromAbove reports a group's identity and what it fills in")
    func fromAbove() {
        let parent = Group(id: "p", name: "Production", identityId: "i1")
        let child = Group(id: "c", name: "EU", parentId: "p")
        let above = FromAbove(of: child, among: [parent, child], identities: [deploy])
        #expect(above.identity == "deploy")
        #expect(above.identityFrom == "Production")
        #expect(above.user == "deploy")
        #expect(above.userFrom == "the deploy identity")
    }

    @Test("FromAbove for a host reads its groups, not its own pointer")
    func fromAboveOfHost() {
        let group = Group(id: "g", name: "Production", identityId: "i1")
        // The host points at another one; the inherit rows must show what the
        // groups give, not what the host has already chosen.
        let host = Shellhand.Host(
            id: "h", name: "web", addr: "10.0.0.1", identityId: "i2", groupId: "g")
        let above = FromAbove(
            of: host, among: [group], identities: [deploy, operatorID])
        #expect(above.identity == "deploy")
        #expect(above.identityFrom == "Production")
    }

    // MARK: the record's own words

    @Test("an identity says where a value came from in words a caption can use")
    func source() {
        #expect(deploy.source == "the deploy identity")
        #expect(Effective.inherited("deploy", from: deploy.source)
            == "deploy from the deploy identity")
    }

    @Test("a row says what an identity fills in, and when it fills in nothing")
    func summary() {
        #expect(deploy.summary == "deploy · ~/.ssh/id_ed25519")
        #expect(operatorID.summary == "ops")
        #expect(empty.summary == "Says nothing yet")
        #expect(empty.saysNothing)
        #expect(!operatorID.saysNothing)
        // Whitespace is not a value.
        #expect(Identity(name: "x", user: "  ", keyPath: " ").saysNothing)
    }

    // MARK: what stops one being saved

    @Test("an identity needs a name, and not one another identity has")
    func problem() {
        #expect(Validation.problem(with: Identity(name: " "), among: []) != nil)
        #expect(Validation.problem(with: deploy, among: [deploy]) == nil)
        let clash = Identity(id: "other", name: "DEPLOY")
        #expect(Validation.problem(with: clash, among: [deploy])
            == "There is already an identity called DEPLOY.")
        // One that says nothing is a record somebody has started, not a
        // problem: the name has to be typeable before the rest.
        #expect(Validation.problem(with: empty, among: []) == nil)
    }

    // MARK: what deleting one says

    @Test("deleting an identity nothing points at says so")
    func deletingUnused() {
        #expect(Validation.deletionWarning(for: deploy)
            == "Nothing points at it. \(Validation.cannotBeUndone)")
    }

    @Test("deleting one says how many hosts lose what, and agrees with itself")
    func deletingUsed() {
        var one = Shellhand.Host(id: "h", name: "db-01", addr: "10.0.0.1")
        one.effective = Effective(identity: "deploy")
        let said = Validation.deletionWarning(for: deploy, hosts: [one])
        #expect(said == "1 host points at it, and loses the user and the key. "
            + "Nothing is deleted but the identity itself. \(Validation.cannotBeUndone)")

        var two = one
        two.id = "h2"
        two.name = "web"
        let many = Validation.deletionWarning(for: deploy, hosts: [one, two])
        #expect(many.hasPrefix("2 hosts point at it, and lose the user and the key."))
    }

    @Test("the groups that point at it are named, and the hosts beneath them counted")
    func deletingNamesGroups() {
        // Counted by what reaches them, so a host under a pointing group is
        // included: "the jump host for 2 groups" said nothing of the six
        // hosts in them, and this is the same mistake.
        let production = Group(id: "p", name: "Production", identityId: "i1")
        let eu = Group(id: "e", name: "EU", identityId: "i1")
        var host = Shellhand.Host(id: "h", name: "db-01", addr: "10.0.0.1", groupId: "p")
        host.effective = Effective(identity: "deploy")
        let said = Validation.deletionWarning(
            for: deploy, hosts: [host], groups: [production, eu])
        #expect(said.hasPrefix("1 host and the groups EU and Production point at it"))
    }

    @Test("an identity that fills nothing in says only who points at it")
    func deletingOneThatSaysNothing() {
        var host = Shellhand.Host(id: "h", name: "db-01", addr: "10.0.0.1")
        host.effective = Effective(identity: "started")
        let said = Validation.deletionWarning(for: empty, hosts: [host])
        #expect(said == "1 host points at it. Nothing is deleted but the identity itself. "
            + Validation.cannotBeUndone)
    }

    @Test("only the user's name is mentioned when that is all it gives")
    func deletingUserOnly() {
        var host = Shellhand.Host(id: "h", name: "db-01", addr: "10.0.0.1")
        host.effective = Effective(identity: "operator")
        let said = Validation.deletionWarning(for: operatorID, hosts: [host])
        #expect(said.hasPrefix("1 host points at it, and loses the user."))
    }

    // MARK: what kind it is

    @Test("a password identity says the password goes with it")
    func deletingAPasswordOne() {
        let switches = Identity(id: "i4", name: "switches", kind: .password, user: "root")
        var host = Shellhand.Host(id: "h", name: "sw-1", addr: "10.0.9.2")
        host.effective = Effective(identity: "switches")
        let said = Validation.deletionWarning(for: switches, hosts: [host])
        #expect(said.hasPrefix("1 host points at it, and loses the user and the password."))
    }

    @Test("a password identity is never 'says nothing', whatever is typed on it")
    func passwordIsNeverEmpty() {
        // What it carries is in the keychain, which the model cannot see and
        // must not read: a property that touched it would do so per row, per
        // redraw.
        #expect(Identity(name: "switches", kind: .password).saysNothing == false)
        #expect(Identity(name: "started", kind: .key).saysNothing)
    }

    @Test("a row says what kind it is without asking the keychain")
    func kindInTheSummary() {
        #expect(Identity(name: "x", kind: .password, user: "root").summary == "root · password")
        #expect(Identity(name: "x", kind: .password).summary == "password")
        #expect(deploy.summary == "deploy · ~/.ssh/id_ed25519")
    }

    @Test("a password identity fills in the user, and gives no key where it holds none")
    func passwordFillsTheUser() {
        let switches = Identity(id: "i4", name: "switches", kind: .password, user: "root")
        let host = Shellhand.Host(id: "h", name: "sw-1", addr: "10.0.9.2", identityId: "i4")
        let out = resolver(hosts: [host], identities: [switches]).resolve(host)
        #expect(out.user == "root")
        #expect(out.userFrom == "the switches identity")
        // **What this holds over**: an identity carrying no key path, which
        // is the premise and not the kind. This read "leaves the key alone"
        // and asserted the same empty string over an identity that had no
        // key to give — an absence over nothing. What `kind` keeps out is
        // `passwordGivesNoKey`, which pins the path.
        #expect(switches.keyPath == "")
        #expect(out.keyPath == "")
        // And nothing of it reaches the command line yet: wiring a password
        // into a connection is the phase after this one.
        #expect(SSHArgs.build(out) == KnownHosts.options
            + ["-o", "ServerAliveInterval=30", "root@10.0.9.2"])
    }

    @Test("a password identity hands no key down, however much is left in its field")
    func passwordGivesNoKey() {
        // **The premise, said out loud**: it really does carry a key path,
        // so the absence below holds over something. Written the other way,
        // over an identity with no path at all, this passed while the
        // resolver handed the key down — and the sheet hid the Key row for
        // one, `saysNothing` ignored the path and the deletion warning
        // never named it, so nothing on screen said the key was in play.
        let switches = Identity(
            id: "i4", name: "switches", kind: .password, user: "root",
            keyPath: "~/.ssh/left-over")
        #expect(switches.keyPath == "~/.ssh/left-over")
        #expect(switches.keyGiven == "")

        let host = Shellhand.Host(id: "h", name: "sw-1", addr: "10.0.9.2", identityId: "i4")
        let out = resolver(hosts: [host], identities: [switches]).resolve(host)
        #expect(out.user == "root")
        #expect(out.keyPath == "")
        #expect(out.keyPathFrom == "")
        // And none of it reaches the command line, which is the point of
        // the field being inert rather than merely hidden.
        #expect(!SSHArgs.build(out).contains("-i"))
        // What deleting it costs, which is what said the key was not in
        // play while it was.
        var reached = host
        reached.effective = Effective(identity: "switches")
        #expect(
            Validation.deletionWarning(for: switches, hosts: [reached])
                .contains("the user and the password"))

        // **The control**: the same path on a key identity does reach, so
        // it is the kind that keeps it out and not the path being unusable
        // or the resolver having stopped carrying keys at all.
        var asAKey = switches
        asAKey.kind = .key
        let through = resolver(hosts: [host], identities: [asAKey]).resolve(host)
        #expect(through.keyPath == "~/.ssh/left-over")
        #expect(through.keyPathFrom == "the switches identity")
        #expect(SSHArgs.build(through).contains("-i"))
    }

    @Test("a group's password identity hands no key to the hosts beneath it either")
    func passwordGivesNoKeyThroughAGroup() {
        // The walk up the groups is a second copy of the rule and had the
        // same hole, and the group editor's own Key row a third.
        let switches = Identity(
            id: "i4", name: "switches", kind: .password, user: "root",
            keyPath: "~/.ssh/left-over")
        let production = Group(id: "g0", name: "Production", identityId: "i4")
        let edge = Group(id: "g1", name: "Edge", parentId: "g0")
        let host = Shellhand.Host(id: "h", name: "sw-1", addr: "10.0.9.2", groupId: "g1")
        let out = resolver(
            groups: [production, edge], hosts: [host], identities: [switches]
        ).resolve(host)
        // The premise: the walk really did reach the identity, since it
        // took the user off it.
        #expect(out.user == "root")
        #expect(out.userFrom == "the switches identity")
        #expect(out.keyPath == "")

        let above = FromAbove(of: edge, among: [production, edge], identities: [switches])
        #expect(above.user == "root")
        #expect(above.keyPath == "")
        // And the group editor's Key row itself, which read the path
        // straight off the identity and so promised its hosts a key they
        // never log in with. **Pinned to the value, not only to the
        // resolver**: `key.value == out.keyPath` holds the two to each
        // other, as `passedPassword` is meant to, and under the defect both
        // were wrong together and agreed.
        let key = GroupEditorSheet.passedKey(picked: switches, above: above)
        #expect(key.value == "")
        #expect(key.from == "")
        #expect(key.value == out.keyPath)
        #expect(key.from == out.keyPathFrom)
        // The control again: as a key identity the row says the path, so
        // the row is reading the identity and not simply saying nothing.
        var asAKey = switches
        asAKey.kind = .key
        let through = FromAbove(of: edge, among: [production, edge], identities: [asAKey])
        #expect(GroupEditorSheet.passedKey(picked: asAKey, above: through).value
            == "~/.ssh/left-over")
    }

    @Test("what an identity gives is its path for a key and nothing for a password")
    func keyGiven() {
        #expect(deploy.keyGiven == "~/.ssh/id_ed25519")
        #expect(Identity(name: "x", kind: .password, keyPath: "~/.ssh/k").keyGiven == "")
        // The field keeps what was typed, so switching the kind back
        // restores it: what changes is only what reaches a host.
        var back = Identity(name: "x", kind: .password, keyPath: "~/.ssh/k")
        #expect(back.keyPath == "~/.ssh/k")
        back.kind = .key
        #expect(back.keyGiven == "~/.ssh/k")
    }

    // MARK: the host editor's User row

    @Test("picking an identity that names a user clears a user typed beside it")
    func pickingClearsATypedUser() {
        let picked = UserField.picking(deploy, over: "root")
        #expect(picked.identityId == "i1")
        // Left typed, it would log in in the identity's place: the host's
        // own user comes before the identity it points at.
        #expect(picked.user == "")
    }

    @Test("picking one that names no user keeps the user typed, the only one there is")
    func pickingKeepsATypedUser() {
        let laptop = Identity(id: "i5", name: "laptop", keyPath: "~/.ssh/id_laptop")
        let picked = UserField.picking(laptop, over: "root")
        #expect(picked.identityId == "i5")
        #expect(picked.user == "root")
    }

    @Test("the User row says where its user is from only where the record says none itself")
    func userCaption() {
        let laptop = Identity(id: "i5", name: "laptop", keyPath: "~/.ssh/id_laptop")
        // Inherited, from a group or from a group's identity.
        #expect(UserField.caption(typed: "", picked: nil, from: "Production")
            == "Production")
        #expect(UserField.caption(typed: " ", picked: nil, from: "the deploy identity")
            == "the deploy identity")
        // Typed here, whatever is picked beside it.
        #expect(UserField.caption(typed: "root", picked: nil, from: "Production") == nil)
        #expect(UserField.caption(
            typed: "root", picked: deploy, from: "the deploy identity") == nil)
        // An identity that names a user: the Identity row above says whose.
        #expect(UserField.caption(
            typed: "", picked: deploy, from: "the deploy identity") == nil)
        // One that names none leaves the user to whatever is above, which says so.
        #expect(UserField.caption(typed: "", picked: laptop, from: "Production")
            == "Production")
        // Nothing anywhere: nothing to say.
        #expect(UserField.caption(typed: "", picked: nil, from: "") == nil)
    }

    // **`typingPrompt` went on 2026-12-07** with the token it was about: the
    // identity moved to a row of its own (`IdentityRow`) at the owner's
    // word, so there is no token for a grey user to stand after and no
    // chance of saying one word twice. The rule it held is in this file's
    // history if the choice is ever folded back into the field.

    @Test("a group's rows read the identity it picks before the groups above it")
    func groupPassesDownItsIdentity() {
        // What the identity fills in, credited to it, as the resolver gives
        // the hosts beneath.
        let key = GroupEditorSheet.passedDown(
            picked: deploy.keyPath, pickedFrom: deploy.source,
            above: "~/.ssh/id_rsa", aboveFrom: "Production")
        #expect(key.value == "~/.ssh/id_ed25519")
        #expect(key.from == "the deploy identity")
        // Where it fills nothing in, the groups above still do.
        let user = GroupEditorSheet.passedDown(
            picked: "  ", pickedFrom: "the laptop identity",
            above: "ops", aboveFrom: "Production")
        #expect(user.value == "ops")
        #expect(user.from == "Production")
        // And with nothing picked, only the groups above.
        let none = GroupEditorSheet.passedDown(
            picked: "", pickedFrom: "", above: "", aboveFrom: "")
        #expect(none.value == "" && none.from == "")
    }

    @Test("a group's rows agree with what the resolver gives a host beneath it")
    func groupRowsAgreeWithTheResolver() {
        // Production picks deploy; a host under it that sets nothing logs
        // in with what the group's editor says it passes down.
        let production = Group(id: "g1", name: "Production", identityId: "i1")
        let host = Shellhand.Host(id: "h", name: "db-01", addr: "10.0.0.1", groupId: "g1")
        let out = resolver(groups: [production], hosts: [host], identities: [deploy]).resolve(host)
        let above = FromAbove(of: production, among: [production], identities: [deploy])
        let key = GroupEditorSheet.passedDown(
            picked: deploy.keyPath, pickedFrom: deploy.source,
            above: above.keyPath, aboveFrom: above.keyPathFrom)
        #expect(key.value == out.keyPath)
        #expect(key.from == out.keyPathFrom)
        let user = GroupEditorSheet.passedDown(
            picked: deploy.user, pickedFrom: deploy.source,
            above: above.user, aboveFrom: above.userFrom)
        #expect(user.value == out.user)
        #expect(user.from == out.userFrom)
    }

    // MARK: the Identities sheet's own decisions

    @Test("deleting a row leaves the one under it selected, or the one above it where it was last")
    func nextAfterDeleting() {
        let rows = [deploy, operatorID, empty]
        // The one under it, so the detail pane goes on describing something
        // and the next delete needs no click first.
        #expect(IdentitiesModel.next(after: "i1", in: rows)?.id == "i2")
        #expect(IdentitiesModel.next(after: "i2", in: rows)?.id == "i3")
        // Last in the list: the one above it, there being nothing under.
        #expect(IdentitiesModel.next(after: "i3", in: rows)?.id == "i2")
        // The only one, and an id the list does not hold: nothing, which is
        // the one case that should leave the pane saying so.
        #expect(IdentitiesModel.next(after: "i1", in: [deploy]) == nil)
        #expect(IdentitiesModel.next(after: "i9", in: rows) == nil)
        #expect(IdentitiesModel.next(after: "i1", in: []) == nil)
    }

    @Test("a password typed into the form is filed under the row it was typed on")
    func whereATypedPasswordIsFiled() {
        // A saved password identity: its own id, which is what the keychain
        // files one under.
        let switches = Identity(id: "i4", name: "switches", kind: .password)
        #expect(IdentitiesModel.filedUnder(switches) == "i4")
        // A draft has no id yet — a record gets one when it is written — so
        // there is nowhere to file it and nothing is written. The form keeps
        // it in the field instead, where it used to empty itself the moment
        // the name first saved.
        #expect(IdentitiesModel.filedUnder(Identity(name: "switches", kind: .password)) == nil)
        // And a record that logs in with a key keeps no password, so one
        // typed before the kind was changed is not filed against it.
        #expect(IdentitiesModel.filedUnder(deploy) == nil)
        #expect(IdentitiesModel.filedUnder(nil) == nil)
    }

    // MARK: what the table's columns say

    /// The `−` button used to say which of two things it would do — Discard
    /// over a draft, Delete over a saved row — and three tests held that one
    /// verb fed both the button and the key hint. **There is no draft in the
    /// list any more**, so there is nothing to discard and the button has one
    /// meaning; the tests that pinned the pair went with the shape they were
    /// about.
    @Test("the third column says the key, or that it is a password")
    func logsInWithColumn() {
        #expect(IdentitiesView.logsInWith(deploy) == deploy.keyPath)
        #expect(IdentitiesView.logsInWith(
            Identity(id: "i4", name: "switches", kind: .password)) == "A password")
        // A key identity that has not named one yet says so rather than
        // leaving the column blank, which would read as a missing value.
        #expect(IdentitiesView.logsInWith(Identity(id: "i5", name: "new"))
            == "A key, not yet named")
    }

    @Test("the Used by column counts hosts, and says nothing with an em dash")
    func usedByColumn() {
        #expect(IdentitiesView.usedBy(0) == "—")
        #expect(IdentitiesView.usedBy(1) == "1 host")
        #expect(IdentitiesView.usedBy(7) == "7 hosts")
    }

    @Test("the footer names all three keys, delete with its modifier")
    func keyHintsNameAllThree() {
        // All three since 2026-12-09, ⌘N included. This test used to assert
        // the opposite — that ⌘N must not be named, because `File ▸ New
        // Host…` holds it and a disabled menu item still takes its key —
        // and what that missed is that the key is on this window's own `+`,
        // which sees it before the menus. That is the half no test here can
        // hold: `window-check.sh` presses ⌘N at the window and reads the
        // dialog back.
        #expect(IdentitiesModel.keyHints.contains("⌘N"))
        #expect(IdentitiesModel.keyHints.contains("⌘↩"))
        #expect(IdentitiesModel.keyHints.contains("⌘⌫"))
        // Delete is the modified key, not the bare one it was: plain ⌫ still
        // works on the table, and naming it would name the key that can be
        // pressed by accident with a row picked.
        #expect(!IdentitiesModel.keyHints.contains("Delete: ⌫"))
    }
}

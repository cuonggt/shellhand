import Testing
@testable import Shellhand

// No `import Foundation`: it makes `Host` ambiguous.

/// What a jump field holds, now that it is a pop-up.
///
/// **The third case is the point of the suite.** A pop-up of your hosts
/// alone would have quietly dropped the jump host that is not one of them —
/// and the resolver supports exactly that, handing a name it does not
/// recognise straight to ssh.
@Suite("A jump host picked or typed")
nonisolated struct JumpChoiceTests {
    private let names = ["bastion", "edge-1"]

    @Test("nothing typed is None")
    func nothingIsNone() {
        #expect(JumpChoice.of("", among: names) == .none)
        #expect(JumpChoice.of("   ", among: names) == .none)
        #expect(JumpChoice.none.title == "None")
    }

    @Test("one of your hosts is that host, matched as names are matched here")
    func oneOfYours() {
        #expect(JumpChoice.of("bastion", among: names) == .host("bastion"))
        // Without regard to case or stray spaces, and the pop-up shows the
        // name as the list spells it rather than as it was typed.
        #expect(JumpChoice.of("  BASTION ", among: names) == .host("bastion"))
        #expect(JumpChoice.of("bastion", among: names).title == "bastion")
    }

    @Test("a machine only ssh knows is Other, which is what keeps it reachable")
    func notOneOfYours() {
        // The case a pop-up of your hosts alone would have lost: the
        // resolver stops its walk at a name it does not recognise and leaves
        // it for ssh, so this is a working jump host.
        #expect(JumpChoice.of("user@bastion.example.com", among: names) == .other)
        #expect(JumpChoice.of("some-host-from-my-ssh-config", among: names) == .other)
        #expect(JumpChoice.other.title == "Other…")
    }

    @Test("the field is drawn for a machine that is not one of yours")
    func showsTheField() {
        #expect(JumpChoice.showsField("user@bastion.example.com", among: names, asked: false))
        // And not for the two the pop-up can say by itself.
        #expect(!JumpChoice.showsField("", among: names, asked: false))
        #expect(!JumpChoice.showsField("bastion", among: names, asked: false))
    }

    @Test("choosing Other draws the field before anything is typed")
    func showsTheFieldWhenAsked() {
        // Nothing typed yet, so there is nothing for `of` to read — which is
        // why choosing Other… is remembered rather than worked out.
        #expect(JumpChoice.of("", among: names) == .none)
        #expect(JumpChoice.showsField("", among: names, asked: true))
    }

    @Test("with no hosts of your own, anything typed is still Other")
    func noHostsOfYourOwn() {
        #expect(JumpChoice.of("bastion", among: []) == .other)
        #expect(JumpChoice.showsField("bastion", among: [], asked: false))
    }
}

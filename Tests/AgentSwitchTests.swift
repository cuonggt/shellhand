import Testing

@testable import Shellhand

/// Agent forwarding as a switch, which has two positions for three states.
///
/// The third state is **inherit**, and it is worth keeping: a host that says
/// nothing follows its group, so changing Production changes everything under
/// it. The menu that this replaced had a row for it. A switch has nowhere to
/// put one, so what stands in its place is a rule — moving the switch back to
/// what inheritance gives goes back to inheriting — and a rule is a thing to
/// test rather than a thing to remember.
@Suite("agent forwarding as a switch")
nonisolated struct AgentSwitchTests {
    @Test("the switch stands where the record's own choice puts it")
    func ownChoiceWins() {
        #expect(AgentForwarding.on(own: true, inherited: false))
        #expect(!AgentForwarding.on(own: false, inherited: true))
    }

    @Test("with nothing of its own it stands where the groups above put it")
    func inheritsThePosition() {
        #expect(AgentForwarding.on(own: nil, inherited: true))
        #expect(!AgentForwarding.on(own: nil, inherited: false))
        // Nothing anywhere says, which is off: ssh carries no agent unless
        // it is told to.
        #expect(!AgentForwarding.on(own: nil, inherited: nil))
    }

    /// **The whole reason this is a rule and not a line in a view.** A host
    /// under a group that carries the agent, flipped off and on again, has to
    /// be following the group again — not pinned to `true` by hand, which
    /// would quietly stop following a group somebody later turns off.
    @Test("moved back to what inheriting gives, it inherits again")
    func backToInheriting() {
        #expect(AgentForwarding.chosen(true, inherited: true) == nil)
        #expect(AgentForwarding.chosen(false, inherited: false) == nil)
        // Nothing above says, so off is what inheriting gives.
        #expect(AgentForwarding.chosen(false, inherited: nil) == nil)
    }

    @Test("moved away from it, the record says so itself")
    func movedAway() {
        #expect(AgentForwarding.chosen(false, inherited: true) == false)
        #expect(AgentForwarding.chosen(true, inherited: false) == true)
        #expect(AgentForwarding.chosen(true, inherited: nil) == true)
    }

    /// The words beside it, in the form every inherited value in this app
    /// uses: the source, never a second copy of the value, which the switch
    /// is already showing.
    @Test("where the position came from is said beside it, and only then")
    func whereItCameFrom() {
        #expect(AgentForwarding.source(own: nil, inherited: true, from: "Production")
            == "from Production")
        #expect(AgentForwarding.source(own: nil, inherited: false, from: "EU") == "from EU")
        // Nothing above says either way: ssh's own answer, and nobody's
        // choice to credit.
        #expect(AgentForwarding.source(own: nil, inherited: nil, from: "") == "by default")
        // A group said so but has no name to give, which no walk produces
        // and a caption must not claim.
        #expect(AgentForwarding.source(own: nil, inherited: true, from: "") == "by default")
        // Set here, so there is no source: the switch is its own.
        #expect(AgentForwarding.source(own: true, inherited: false, from: "Production").isEmpty)
        #expect(AgentForwarding.source(own: false, inherited: true, from: "Production").isEmpty)
    }
}

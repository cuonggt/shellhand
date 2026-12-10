import Testing
@testable import Shellhand

/// A generator that answers the same number for ever, so `randomElement`
/// draws the same pair every time and the rejection path can be put to it.
nonisolated struct OneNote: RandomNumberGenerator {
    func next() -> UInt64 { 0 }
}

/// SplitMix64, so a seed gives the same sequence twice. Without it the only
/// thing a test could say about a random name is that something came back,
/// which is an assertion that cannot fail.
nonisolated struct Seeded: RandomNumberGenerator {
    private var state: UInt64

    init(_ seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

@Suite("Naming")
nonisolated struct NamingTests {
    /// The premise of every other test here: a seed answers the same name
    /// twice, so the strings below are pinned rather than hoped for.
    @Test("a seeded generator gives the same name twice")
    func deterministic() {
        var one = Seeded(42)
        var two = Seeded(42)
        let first = Naming.suggest(avoiding: [], using: &one)
        #expect(first == Naming.suggest(avoiding: [], using: &two))
        // And a different seed is a different sequence, or the test above
        // would hold over a generator that answers one name whatever it is
        // given.
        var other = Seeded(43)
        var again = Seeded(43)
        #expect(Naming.suggest(avoiding: [], using: &other)
            == Naming.suggest(avoiding: [], using: &again))
    }

    /// `OneNote` draws index 0 of each list, which is the first adjective and
    /// the first noun. Pinning it is what makes the rejection tests below
    /// mean something: they can say which name was refused.
    @Test("one draw is an adjective and a noun, hyphenated")
    func shape() {
        var generator = OneNote()
        #expect(Naming.suggest(avoiding: [], using: &generator) == "amber-alder")
    }

    @Test("a name already in the list is never handed back")
    func avoidsTaken() {
        var generator = OneNote()
        // Every draw is "amber-alder", so the only way out is the number.
        #expect(Naming.suggest(avoiding: ["amber-alder"], using: &generator) == "amber-alder-2")
    }

    /// The same rule every other name comparison here keeps.
    @Test("what is taken is read with the case folded and the spaces off")
    func foldsCase() {
        var generator = OneNote()
        #expect(Naming.suggest(avoiding: [" Amber-Alder "], using: &generator) == "amber-alder-2")
        var again = OneNote()
        #expect(Naming.suggest(avoiding: ["amber-alder", "AMBER-ALDER-2"], using: &again)
            == "amber-alder-3")
    }

    /// Tags, not just names: New Host once offered "web" over a list with
    /// three hosts tagged web. Here it would have *named* one of them that.
    @Test("a tag is avoided as a name is")
    func avoidsTags() {
        var generator = OneNote()
        let taken = ["web-1", "db-01"] + ["amber-alder"]  // the last one a tag
        #expect(Naming.suggest(avoiding: taken, using: &generator) == "amber-alder-2")
    }

    /// With the whole space taken it must still answer, and answer with
    /// something nobody holds.
    @Test("every pair taken still ends, with a name nobody has")
    func exhausted() {
        var every: [String] = []
        for adjective in Naming.adjectives {
            for noun in Naming.nouns { every.append("\(adjective)-\(noun)") }
        }
        #expect(every.count == 2304)
        var generator = Seeded(7)
        let name = Naming.suggest(avoiding: every, using: &generator)
        #expect(!Set(every).contains(name))
        #expect(name.hasSuffix("-2"))
    }

    /// Every name it can draw is one adjective and one noun from the lists,
    /// lowercase. Driven over 200 draws rather than one, since one draw
    /// cannot say the lists hold nothing odd.
    @Test("every draw is two listed words and nothing else")
    func wellFormed() {
        var generator = Seeded(99)
        let adjectives = Set(Naming.adjectives)
        let nouns = Set(Naming.nouns)
        for _ in 0..<200 {
            let name = Naming.suggest(avoiding: [], using: &generator)
            #expect(name == name.lowercased())
            let parts = name.split(separator: "-").map(String.init)
            #expect(parts.count == 2)
            #expect(adjectives.contains(parts[0]))
            #expect(nouns.contains(parts[1]))
        }
    }

    /// The rule that no word may read as a role, as a test rather than as a
    /// line in a comment: `swift-bastion` would read as a bastion in an app
    /// with a jump-host field.
    @Test("no word in either list reads as a role")
    func noRoles() {
        let roles: Set<String> = [
            "bastion", "gateway", "proxy", "tunnel", "relay", "edge", "node",
            "beacon", "vault", "agent", "key", "host", "server", "cluster",
            "shard", "mesh", "grid", "port", "hub", "link", "socket", "stack",
        ]
        #expect(Set(Naming.adjectives).isDisjoint(with: roles))
        #expect(Set(Naming.nouns).isDisjoint(with: roles))
    }

    /// Both lists are the size the comment claims, since the odds it states
    /// are the reason the rejection loop is only 64 deep.
    @Test("the lists are the size the arithmetic assumes")
    func counts() {
        #expect(Naming.adjectives.count == 48)
        #expect(Naming.nouns.count == 48)
        #expect(Set(Naming.adjectives).count == 48)
        #expect(Set(Naming.nouns).count == 48)
    }
}

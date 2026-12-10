import Foundation

/// A name for a host nobody has named: an adjective and a noun, hyphenated.
///
/// At the owner's word (2026-12-10). The Name field's placeholder was an
/// **example** — the first unused of `web`, `mail`, `files`, `backup` — and
/// is now a **proposal**: what the host is called if you add it without
/// typing a name. That is the one field in either editor where the
/// placeholder is a value rather than an illustration, which is why the form
/// says so in a line rather than leaving it to be found out.
///
/// **Lowercase and hyphenated, never "Quiet Harbor".** A host's name is typed
/// into the jump-host field, drawn in the window's title and cut in the
/// middle in the tab strip. A space is ambiguous in the first and ugly in the
/// other two, and every name this app's own lists carry — `web-1`, `db-01`,
/// `staging-web` — is spelled this way.
///
/// **It avoids tags as well as names.** The old example did too, because New
/// Host once suggested `web` while three hosts carried it as a tag. Here it
/// stops being cosmetic: two hosts cannot share a name, and the jump field is
/// the one place a name is load-bearing, so the check is the feature rather
/// than the polish.
///
/// **No word in either list may read as a role.** `swift-bastion`,
/// `golden-gateway` and `rusty-relay` all read as a thing of that kind, in an
/// app with a jump-host field — so there is no `bastion`, `gateway`, `proxy`,
/// `tunnel`, `relay`, `edge`, `node`, `beacon`, `vault`, `agent` or `key`
/// here. Trees, weather, minerals and animals cannot be mistaken for
/// infrastructure.
///
/// **Minted once, never in a view's body.** The caller holds what this gives
/// back in state: the editor rebuilds its preview on every keystroke, so a
/// name drawn at draw time would change under the person reading it, and the
/// one they were shown would not be the one they got.
nonisolated enum Naming {
    /// 48 × 48 is 2,304 pairs. Enough that a word rarely repeats in a
    /// sitting; the rejection below is what makes a *duplicate* impossible.
    static let adjectives: [String] = [
        "amber", "brave", "brisk", "calm", "clever", "cobalt", "copper", "crisp",
        "dusty", "eager", "early", "fleet", "gentle", "golden", "hazel", "humble",
        "ivory", "jolly", "keen", "lively", "lucky", "mellow", "merry", "misty",
        "noble", "olive", "plain", "polite", "prime", "quiet", "rapid", "rested",
        "rusty", "sage", "scarlet", "silent", "slate", "snug", "solid", "steady",
        "stout", "sunny", "swift", "teal", "tidy", "trusty", "velvet", "wise",
    ]

    static let nouns: [String] = [
        "alder", "anchor", "aspen", "badger", "basin", "birch", "brook", "canyon",
        "cedar", "cobble", "comet", "cove", "crane", "dune", "elm", "falcon",
        "fern", "fjord", "glade", "harbor", "heron", "hollow", "isle", "lantern",
        "ledge", "maple", "marsh", "meadow", "moss", "otter", "pebble", "pine",
        "quarry", "raven", "reef", "ridge", "river", "shale", "sparrow", "spruce",
        "stone", "thicket", "tundra", "vale", "walnut", "willow", "wren", "yarrow",
    ]

    /// How many draws before giving up and numbering one. 64 is far past the
    /// point of being unlucky: it is reached only when the list really does
    /// hold most of the 2,304.
    static let tries = 64

    /// A name nothing in `taken` answers to. Compared with the whitespace off
    /// and the case folded, as every other name comparison here is.
    static func suggest(avoiding taken: [String]) -> String {
        var generator = SystemRandomNumberGenerator()
        return suggest(avoiding: taken, using: &generator)
    }

    /// The same, from a generator the caller owns — which is the whole of why
    /// this is testable: seeded, it answers the same name twice, so a test
    /// can pin the string rather than assert that something came back.
    static func suggest<G: RandomNumberGenerator>(
        avoiding taken: [String], using generator: inout G
    ) -> String {
        let used = Set(taken.map { settled($0) })
        var last = draw(using: &generator)
        for _ in 0..<tries {
            if !used.contains(last) { return last }
            last = draw(using: &generator)
        }
        // Everything drawn was taken, which needs a list of thousands.
        // Numbering is the same answer `Validation.copyName` gives, and it
        // cannot loop: there is always an n nobody holds.
        var n = 2
        while used.contains("\(last)-\(n)") { n += 1 }
        return "\(last)-\(n)"
    }

    /// One pair, with no regard for what is taken.
    private static func draw<G: RandomNumberGenerator>(using generator: inout G) -> String {
        let adjective = adjectives.randomElement(using: &generator) ?? "quiet"
        let noun = nouns.randomElement(using: &generator) ?? "harbor"
        return "\(adjective)-\(noun)"
    }

    /// How a name is compared: trimmed and folded, so " Quiet-Harbor " is the
    /// same name as "quiet-harbor" and is not offered again.
    static func settled(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespaces).lowercased()
    }
}

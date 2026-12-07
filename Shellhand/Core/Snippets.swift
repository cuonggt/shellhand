import Foundation

/// Scripts worth keeping, and the rules about using them.
///
/// A snippet reaches a shell two ways and they are not the same thing. Sent
/// to a session somebody is sitting in front of, it is typing: it goes down
/// the pty and the shell there runs it. Named as a host's startup snippet, a
/// tab types it itself once the connection is through. Both are typing, so
/// both come through here — what differs is only who presses return.
///
/// **Nothing here runs anything.** These are rules about text and about which
/// snippet a record points at, so each is a test with a couple of values
/// rather than a connection to a machine.
nonisolated enum Snippets {
    /// The snippets matching what somebody typed, in the order they were in.
    ///
    /// The script is searched as well as the name, because half the time what
    /// is remembered is `docker` rather than whatever the snippet was called.
    static func matching(_ snippets: [Snippet], _ search: String) -> [Snippet] {
        let needle = search.trimmingCharacters(in: .whitespaces).lowercased()
        guard !needle.isEmpty else { return snippets }
        return snippets.filter {
            $0.name.lowercased().contains(needle) || $0.script.lowercased().contains(needle)
        }
    }

    /// What actually goes down the pty.
    ///
    /// `run` decides whether the last line is ended. Without that newline the
    /// script sits on the prompt for somebody to look at and press return on
    /// — which is the point of pasting rather than running.
    ///
    /// A script stored with a trailing newline would otherwise run itself
    /// when it was only meant to be pasted, and the text editor it is typed
    /// into leaves one behind most of the time.
    static func forSending(_ script: String, run: Bool) -> String {
        var text = script
        // `isNewline` rather than comparing against "\n" and "\r": Swift reads
        // CRLF as ONE Character, so a script written on a machine that ends
        // lines that way matches neither of them and keeps its newline.
        while let last = text.last, last.isNewline { text.removeLast() }
        // **Nothing but whitespace is nothing**, as `Snippet.saysNothing`
        // already says of the same script: a guard on `isEmpty` alone let a
        // script of three spaces through, so a snippet the window called "No
        // script yet" had a tab type spaces and a return at the far end's
        // prompt. Only the test is trimmed, never the text: leading
        // whitespace is indentation, and a heredoc needs it kept.
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "" }
        return run ? text + "\n" : text
    }

    /// Whether sending this without running it would run most of it anyway.
    ///
    /// A shell runs a line when it sees the newline ending it, so pasting a
    /// script of several lines executes all but the last however it is sent.
    /// Worth saying out loud rather than surprising somebody with.
    static func pasteRunsSomeOfIt(_ script: String) -> Bool {
        forSending(script, run: false).contains("\n")
    }

    /// The first line, for a list that has one line to describe a script in.
    ///
    /// Pure and taking the script rather than the record, so what a row shows
    /// can be checked without building one. `Snippet.summary` calls it.
    static func summary(_ script: String) -> String {
        let lines = script.split(whereSeparator: \.isNewline)
        guard let first = lines.first else { return "" }
        return lines.count > 1 ? "\(first) … (\(lines.count) lines)" : String(first)
    }

    // MARK: which snippet a record points at

    /// What a host or a group says when it wants nothing run on connecting,
    /// under a group that runs something.
    ///
    /// Empty already means "ask the group above", so opting out needs a word
    /// of its own. It stands where an id stands, and no id can collide with
    /// it: the store writes sixteen hex characters.
    static let nothing = "-"

    /// The snippet a stored pointer reaches, or nil for one that reaches none.
    ///
    /// Nil for nothing set, for `nothing` — the opt-out, which reaches no
    /// snippet on purpose — and for an id nothing answers to. That last is
    /// not an error: the store clears every pointer when a snippet is
    /// deleted, so it only happens to a list edited from outside, and
    /// connecting as the host always did beats failing.
    static func pointed(at id: String, in snippets: [Snippet]) -> Snippet? {
        let wanted = id.trimmingCharacters(in: .whitespaces)
        guard !wanted.isEmpty, wanted != nothing else { return nil }
        return snippets.first { $0.id == wanted }
    }

    /// Whether a stored pointer is the opt-out rather than a snippet or
    /// nothing at all. Three states, which is why this is not a Bool
    /// anywhere: set, unset, and set to nothing.
    static func optsOut(_ id: String) -> Bool {
        id.trimmingCharacters(in: .whitespaces) == nothing
    }

    /// The snippet of that name, however it is cased — what a file's
    /// `startup:` names, since a file names things rather than carrying ids.
    static func named(_ name: String, in snippets: [Snippet]) -> Snippet? {
        let wanted = name.trimmingCharacters(in: .whitespaces)
        guard !wanted.isEmpty, wanted != nothing else { return nil }
        return snippets.first { $0.name.caseInsensitiveCompare(wanted) == .orderedSame }
    }

    /// Who runs this on connecting, in one line: the hosts it reaches and
    /// the groups that pass it down.
    ///
    /// The window shows this rather than listing every host the way the
    /// Identities window's "Used by" does, and the reason is a rule this app
    /// already wrote down: a dialog holding a long list **and** an editor
    /// gives each its own band, or the editor scrolls off the top behind two
    /// hundred rows. The script is the point of the record and it takes the
    /// slack; what runs it is a sentence.
    ///
    /// Out here rather than in the view because it is a statement about the
    /// data, and a sentence inside a view can only be checked by driving the
    /// view.
    static func runBy(hosts: Int, groups: [String]) -> String {
        var who: [String] = []
        if hosts > 0 { who.append(hosts == 1 ? "1 host" : "\(hosts) hosts") }
        switch groups.count {
        case 0: break
        case 1: who.append("the group \(groups[0])")
        case 2...3:
            who.append(
                "the groups \(groups.dropLast().joined(separator: ", ")) and \(groups.last!)")
        default: who.append("\(groups.count) groups")
        }
        guard !who.isEmpty else { return "Nothing runs it on connecting yet." }
        let whom = who.joined(separator: " and ")
        let one = hosts + groups.count == 1
        return whom.prefix(1).uppercased() + whom.dropFirst()
            + (one ? " runs" : " run") + " it on connecting."
    }

    /// What the inherit choice reads as in a Startup row: the value it gives
    /// and where from, in the words every inherited value in this app uses —
    /// "tmux from Production", as a palette reads "Gruvbox Dark from
    /// Production".
    ///
    /// Three answers, because what is above can say three things: a snippet,
    /// the opt-out, or nothing at all. The last two both mean nothing runs,
    /// and they are still worded apart — a group that **says** its hosts run
    /// nothing is a decision somebody made, and a row that read the same as
    /// an untouched list would hide it.
    static func inheritedTitle(_ name: String, from: String, optsOut: Bool) -> String {
        let from = from.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty, !from.isEmpty { return "\(name) from \(from)" }
        if !name.isEmpty { return name }
        if optsOut, !from.isEmpty { return "Nothing from \(from)" }
        return "Nothing"
    }

    /// What the nothing-at-all choice is called wherever it is offered.
    static let nothingTitle = "Nothing"

    /// Whether a record needs a word for running nothing at all.
    ///
    /// **Only where inheriting would otherwise run something.** The opt-out
    /// exists so a host under a group that attaches to tmux can say it runs
    /// nothing; where the groups above name no snippet, inheriting already
    /// runs nothing and the two choices do the same thing — so the menu drew
    /// **"Nothing" twice**, once as what inheriting gives and once as the
    /// opt-out, with no way to tell them apart. Seen in the group editor on
    /// 2026-12-07, where nothing above `capichi-dev` named a snippet.
    ///
    /// Hiding the opt-out there is not only tidier, it is the better of the
    /// two: picking it would **pin** the record to running nothing, so a
    /// group given a startup snippet later would not reach it, where
    /// inheriting follows. That is the rule agent forwarding already keeps —
    /// moving the switch back to what inheriting gives goes back to
    /// inheriting rather than writing the same answer by hand.
    ///
    /// A record **already** holding the opt-out here keeps it: nothing
    /// rewrites it, the row still reads Nothing, and picking the one
    /// Nothing on offer moves it to inheriting, which is where it wanted to
    /// be.
    static func offersTheOptOut(inherited: String) -> Bool {
        !inherited.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Which id an old `startup` name translates to, for the one-time
    /// migration off the cut implementation's column (the store's v4, a
    /// name, to v16's `startupId`, an id).
    ///
    /// Empty where there is nothing to carry across: nothing said, or a name
    /// no snippet in the store answers to — which leaves the record
    /// inheriting, as it would if nobody had ever set one. The opt-out
    /// carries as itself rather than being looked up, since no snippet may
    /// be called it.
    ///
    /// Out here so the decision is a test with a couple of values; the
    /// migration around it is a loop and an `UPDATE`.
    static func translate(startup said: String, among snippets: [Snippet]) -> String {
        if optsOut(said) { return nothing }
        return named(said, in: snippets)?.id ?? ""
    }

    // MARK: drafts

    /// What the New button calls a snippet before it is anything.
    static let untitledBase = "New snippet"

    /// A name nothing else has, for a new snippet.
    ///
    /// Names have to be unique — an export names a host's startup snippet by
    /// one — so "New snippet" twice cannot both be saved, and a second one
    /// that silently refused to save would be the worst of it.
    static func untitled(like wanted: String = untitledBase, among others: [Snippet]) -> String {
        let taken = Set(others.map { $0.name.lowercased() })
        guard taken.contains(wanted.lowercased()) else { return wanted }
        for number in 2...999 {
            let tried = "\(wanted) \(number)"
            if !taken.contains(tried.lowercased()) { return tried }
        }
        return "\(wanted) \(UUID().uuidString.prefix(4))"
    }

    /// Whether this is a name the New button would have given: the base on
    /// its own, or the base and a number.
    static func isUntitled(_ name: String) -> Bool {
        let text = name.trimmingCharacters(in: .whitespaces)
        guard text.count >= untitledBase.count,
              text.prefix(untitledBase.count).caseInsensitiveCompare(untitledBase)
                  == .orderedSame
        else { return false }
        let rest = text.dropFirst(untitledBase.count).trimmingCharacters(in: .whitespaces)
        return rest.isEmpty || Int(rest) != nil
    }

    /// Whether a snippet is still exactly what the New button made, and so
    /// was never really made at all.
    ///
    /// The button has to write a row for the editor to have something to edit,
    /// so walking away from one leaves it behind — which is how a list fills
    /// up with "New snippet".
    ///
    /// A name typed and nothing else is **kept**: that is somebody who
    /// started, and throwing away what they typed would be worse than a stray
    /// row. So is an existing snippet whose script has been cleared — its name
    /// is its own, and losing it to a moment's emptiness is not on.
    static func abandoned(_ snippet: Snippet) -> Bool {
        snippet.saysNothing && isUntitled(snippet.name)
    }
}

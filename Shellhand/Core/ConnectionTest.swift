import Foundation

/// What trying a host's settings came to, without opening a tab on it.
///
/// **An answer, not an action**, which is the whole point of it: the editor
/// asks whether what has been typed would work and says so, where connecting
/// would dismiss the form and leave you reading a terminal. Proxyman's "Test
/// your Rule" is the same shape.
///
/// **It reuses `SessionEnding` for what ssh said.** A terminal already turns
/// ssh's last words into plain ones, and a second interpreter of the same
/// sentences would be two places for "Permission denied" to be explained
/// differently. What this adds is the way **forward**, which differs: a tab
/// can answer a host-key question and this cannot.
nonisolated struct ConnectionTest: Sendable, Equatable {
    nonisolated enum Outcome: String, Sendable, Equatable {
        /// ssh logged in and the far side ran something.
        case reached
        /// ssh stopped at a question only somebody at a terminal can answer.
        case needsTerminal
        /// The machine answered and turned the login away.
        case refused
        /// Something else: no route, no name, nothing listening, no time.
        case failed
    }

    var outcome: Outcome
    /// ssh's own line, which is the useful one and is always shown.
    var said: String
    var seconds: Double

    /// What ssh's exit status and its words come to.
    ///
    /// **255 is ssh's own failure and anything else is the far side's.** So a
    /// status that is neither 0 nor 255 means the login worked and the
    /// command did not — a `ForceCommand`, or a shell that will not run one —
    /// and that is still a connection reached, which is what was being asked.
    static func of(code: Int32?, said: String, seconds: Double) -> ConnectionTest {
        let line = said.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = line.lowercased()
        let outcome: Outcome
        if code == 0 {
            outcome = .reached
        } else if text.contains("host key verification failed")
            || text.contains("remote host identification has changed")
        {
            outcome = .needsTerminal
        } else if text.contains("permission denied") {
            outcome = .refused
        } else if let code, code != 255 {
            outcome = .reached
        } else {
            outcome = .failed
        }
        return ConnectionTest(outcome: outcome, said: line, seconds: seconds)
    }

    /// The one line the editor shows in bold.
    func headline(host: String) -> String {
        let name = host.trimmingCharacters(in: .whitespaces)
        let called = name.isEmpty ? "the host" : name
        switch outcome {
        case .reached: return "Reached \(called) in \(Self.spell(seconds))."
        case .needsTerminal: return "\(called) needs you at a terminal."
        case .refused: return "\(called) turned the login away."
        case .failed: return "Couldn't reach \(called)."
        }
    }

    /// What it means and what to do, where there is anything to add.
    ///
    /// `SessionEnding.reason` says what went wrong — one interpreter for
    /// ssh's words, shared with the terminal's own ending card — and the way
    /// forward is added here, since this is the thing that cannot ask a
    /// question and a tab is.
    var detail: String? {
        switch outcome {
        case .reached:
            return nil
        case .needsTerminal:
            let why = SessionEnding.reason(said)
            let next = "A test has nowhere to show you a fingerprint, so open it in a tab "
                + "once and answer there."
            return why.map { "\($0) \(next)" } ?? next
        case .refused:
            return "Check the user and the key. A password typed here is not tried until it "
                + "is saved — the keychain files it under the id the host gets when it is."
        case .failed:
            return SessionEnding.reason(said)
        }
    }

    /// How long it took, in as many figures as are worth reading: under ten
    /// seconds to a tenth, past that whole seconds, since nobody reads
    /// "12.4 s" differently from "12 s".
    static func spell(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "no time" }
        // **Decided on what will be shown, not on the raw value.** 9.95 is
        // under ten and prints as "10.0 s" at a tenth, where 10.05 prints as
        // "10 s" a twentieth of a second later — a seam nobody could explain
        // and nobody would have looked for. Rounding first puts the branch
        // on the number somebody reads.
        let tenths = (seconds * 10).rounded() / 10
        if tenths < 10 { return String(format: "%.1f s", tenths) }
        return "\(Int(seconds.rounded())) s"
    }
}

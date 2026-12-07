import Foundation

/// When a tab may type its host's startup snippet.
///
/// **A script typed too early is a password given away**, and a timer cannot
/// rule that out. `.connected` here means
/// `SessionProgress.heardFromTheFarSide`, which is true of plenty that
/// happens *before* authentication finishes:
///
/// - A host-key question and its echoed answer are on the screen, and neither
///   is one of ssh's own warnings, so a session reads as through the moment
///   one is answered — on purpose, as `SessionProgress` records.
/// - A `Banner` is printed by the far side **before** authentication. It
///   really is the far side talking, so no rule about whose words they are
///   can discount it.
///
/// In both cases ssh's password prompt may still be seconds away, and
/// characters typed at a pty before a prompt appears are buffered and handed
/// to it when it comes — with echo off. The script's first line would be sent
/// to the far side as a password attempt, in plain text, and the only trace
/// would be a failure in the host's auth log.
///
/// So this waits for a **shell prompt**, which is a real signal rather than a
/// guess: nothing prints one before authentication is done. The cost is the
/// other kind of wrong — a prompt this does not recognise means the snippet
/// does not run — and that is the way round to be wrong. Nothing happens, and
/// nothing has been sent anywhere.
///
/// The cut implementation typed 400ms after `.connected` and sent. Nothing
/// noticed, because a tab typing a password came in on 2026-11-08, long
/// after it was written.
///
/// `nonisolated`, with `TerminalSession.State`, so a test outside the app
/// target can reach it.
nonisolated enum StartupSnippet {
    /// The characters a shell prompt ends on, after its trailing space.
    ///
    /// `$` for sh, bash and zsh as an ordinary user, `#` for root, `%` for
    /// csh and for macOS's own default zsh, `>` for a continuation and for
    /// Windows, and `❯` for the themes that have made it common.
    ///
    /// **Deliberately short.** Every character added is one more thing a
    /// banner could end a line with, and a false positive here is the
    /// failure this whole rule exists to prevent — where a false negative is
    /// only a snippet that did not run.
    static let promptEndings: Set<Character> = ["$", "#", "%", ">", "❯"]

    /// Whether the last thing on the screen looks like a shell waiting for a
    /// command.
    ///
    /// The **last** non-blank row, because that is where a prompt stands: a
    /// `$` anywhere further up is part of what has already been printed —
    /// output, or a banner — and a prompt further up has had something typed
    /// at it already.
    ///
    /// Trailing spaces are dropped first, since a prompt almost always ends
    /// with one; nothing else about the row is read, so `PS1` can hold
    /// whatever anybody likes in front of the sigil.
    static func looksLikeAPrompt(_ screen: String) -> Bool {
        let rows = screen.split(whereSeparator: \.isNewline)
        guard let last = rows.last(where: {
            !$0.allSatisfy { $0.isWhitespace || $0 == "\0" }
        }) else { return false }
        let tight = last.reversed().drop { $0.isWhitespace || $0 == "\0" }
        guard let end = tight.first else { return false }
        return promptEndings.contains(end)
    }

    /// Whether the script may go down the pty now.
    ///
    /// Four conditions, and each of them has to be asked:
    ///
    /// - **Through.** Only a connected session can have a shell at all.
    /// - **A prompt.** The one that says authentication is behind us, above.
    /// - **Nothing is being asked about a host key.** A jump chain asks one
    ///   per hop, and `(yes/no/[fingerprint])? ` does not end on a prompt
    ///   character — but a question is read for itself rather than trusted to
    ///   fail that test by luck.
    /// - **ssh is not asking for a password.** The same: `password: ` ends on
    ///   a colon, and this is the condition that costs a password if it is
    ///   left to chance.
    ///
    /// Asked every look rather than once, so a script held back by a prompt
    /// goes as soon as the shell is really there — which is why the caller
    /// must not mark it sent until it has really sent it. Past
    /// `SessionProgress.settling` the watchdog stops reading the screen and
    /// so stops asking: a connection that spent two minutes authenticating
    /// types nothing.
    static func readyToType(
        state: TerminalSession.State, screen: String, route: Route, typed: [String] = [],
        localUser: String = NSUserName()
    ) -> Bool {
        guard case .connected = state else { return false }
        guard !HostKey.isBeingAsked(screen) else { return false }
        guard PasswordPrompt.asked(in: screen, route: route, localUser: localUser) == nil
        else { return false }
        return looksLikeAPrompt(screen)
    }
}

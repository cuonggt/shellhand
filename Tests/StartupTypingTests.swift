import Testing
@testable import Shellhand

// No `import Foundation`: it makes `Host` ambiguous. Where one is needed,
// spell the type `Shellhand.Host`.

/// When a tab may type its host's startup snippet.
///
/// **This is the rule that decides whether a script can be sent to a far end
/// as a password.** Every test here that expects `false` is about that, so
/// each one pins the thing it is reading: the screen it refuses really does
/// take a session to `.connected`, which is what makes refusing it worth
/// anything.
@Suite("Typing a startup snippet")
nonisolated struct StartupTypingTests {
    private let route = Route(stops: [Route.Stop(
        name: "db-01", dest: "203.0.113.31", addr: "203.0.113.31", port: 22,
        user: "deploy", password: "host:h1")])

    private let prompt = "Last login: Mon Dec 7\r\ndeploy@db-01:~$ "
    private let banner = "\r\n*** Authorised use only. All activity is logged. ***\r\n"
    private let question = """
        The authenticity of host 'db-01 (203.0.113.31)' can't be established.
        ED25519 key fingerprint is SHA256:abcdefghijklmnopqrstuvwxyz0123456789ABCDEFG.
        Are you sure you want to continue connecting (yes/no/[fingerprint])?
        """

    // MARK: the prompt itself

    @Test("the last row ending on a shell's own character is a prompt")
    func promptEndings() {
        #expect(StartupSnippet.looksLikeAPrompt("deploy@db-01:~$ "))
        #expect(StartupSnippet.looksLikeAPrompt("root@db-01:/# "))
        #expect(StartupSnippet.looksLikeAPrompt("cuonggt@mac ~ % "))
        #expect(StartupSnippet.looksLikeAPrompt("~ ❯ "))
        // No trailing space is as common as one.
        #expect(StartupSnippet.looksLikeAPrompt("deploy@db-01:~$"))
    }

    @Test("output above a prompt is read as output, and the last row decides")
    func lastRowDecides() {
        // A `$` further up is part of what has already been printed.
        #expect(!StartupSnippet.looksLikeAPrompt("deploy@db-01:~$ uptime\r\nload average: 0.1"))
        // And the prompt coming back after it is the shell waiting again.
        #expect(StartupSnippet.looksLikeAPrompt(
            "deploy@db-01:~$ uptime\r\nload average: 0.1\r\ndeploy@db-01:~$ "))
    }

    @Test("nothing, blanks and ordinary output are not a prompt")
    func notAPrompt() {
        #expect(!StartupSnippet.looksLikeAPrompt(""))
        #expect(!StartupSnippet.looksLikeAPrompt("   \r\n  \r\n"))
        #expect(!StartupSnippet.looksLikeAPrompt("Linux db-01 6.1.0 x86_64"))
        // A terminal that has heard nothing hands back its own blank rows, so
        // this is the shape every session starts in.
        #expect(!StartupSnippet.looksLikeAPrompt(String(repeating: " \n", count: 40)))
    }

    // MARK: the four conditions

    @Test("a session still connecting types nothing, prompt or no prompt")
    func notWhileConnecting() {
        #expect(!StartupSnippet.readyToType(
            state: .connecting, screen: prompt, route: route))
    }

    @Test("a host-key question is not a prompt to type a script at")
    func notWhileAskingHostKey() {
        // Pinned: this screen really is a live question, which is what the
        // refusal below is worth something about.
        #expect(HostKey.isBeingAsked(question))
        #expect(!StartupSnippet.readyToType(
            state: .connected, screen: question, route: route))
        // And it really does read as through, which is why a timer could
        // have fired here: `.askingHostKey` moves on once one is answered.
        #expect(SessionProgress.heardFromTheFarSide(question))
    }

    @Test("a banner reads as through and is still not somewhere to type a script")
    func notAfterABannerAlone() {
        // **The case a timer cannot see.** A `Banner` is printed by the far
        // side *before* authentication, so it really is the far side talking
        // — pinned here — and ssh's password prompt may be seconds away.
        // Characters typed at a pty before a prompt arrives are handed to it
        // when it comes, with echo off, so the script's first line would go
        // to the far end as a password.
        #expect(SessionProgress.heardFromTheFarSide(banner))
        #expect(SessionProgress.next(from: .connecting, screen: banner) == .connected)
        #expect(!StartupSnippet.readyToType(
            state: .connected, screen: banner, route: route))
    }

    @Test("ssh asking for a password is never typed a script")
    func notAtAPasswordPrompt() {
        let asking = banner + "\r\ndeploy@203.0.113.31's password: "
        // Pinned: ssh really is asking, by the same reader the tab types a
        // saved password with.
        #expect(PasswordPrompt.asked(in: asking, route: route) != nil)
        #expect(!StartupSnippet.readyToType(
            state: .connected, screen: asking, route: route))
    }

    @Test("a shell prompt after all of it is where the script goes")
    func readyAtAPrompt() {
        let screen = question + "yes\r\n" + banner
            + "\r\ndeploy@203.0.113.31's password: \r\n" + prompt
        #expect(StartupSnippet.readyToType(
            state: .connected, screen: screen, route: route))
    }

    @Test("a prompt is enough on its own, with nothing before it")
    func readyWithNothingBefore() {
        #expect(StartupSnippet.readyToType(
            state: .connected, screen: prompt, route: route))
    }
}


/// The same, driven: the real watchdog over a terminal fed by hand, which is
/// the only way to show that the loop asks at all and that a script really
/// goes down the pty.
@MainActor
@Suite("A tab typing its startup snippet")
struct TabStartupTests {
    private let route = Route(stops: [Route.Stop(
        name: "db-01", dest: "203.0.113.31", addr: "203.0.113.31", port: 22,
        user: "deploy", password: "host:h1")])

    private func waitUntil(_ done: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < deadline {
            if done() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return done()
    }

    /// Five looks of the real watchdog, so "it did not happen" means the loop
    /// ran and declined rather than that nothing was watching.
    private func looksAgain(_ session: TerminalSession) async {
        let looked = session.ticks
        _ = await waitUntil { session.ticks >= looked + 5 }
    }

    @Test("a tab types its script once a shell prompt is there")
    func typesAtAPrompt() async {
        let session = TerminalSession(title: "db-01", host: nil, route: route)
        defer { session.close() }
        session.startup = "tmux attach -t main"
        session.view.feed(text: "Last login: Mon Dec 7\r\ndeploy@db-01:~$ ")
        session.watch()

        #expect(await waitUntil { session.startupSent })
        #expect(session.state == .connected)
    }

    @Test("it types nothing while ssh is still asking for a password")
    func notWhileAuthenticating() async {
        let session = TerminalSession(title: "db-01", host: nil, route: route)
        defer { session.close() }
        session.startup = "tmux attach -t main"
        // A banner, which takes the session through, and then ssh's prompt.
        session.view.feed(text: "\r\n*** Authorised use only ***\r\n")
        session.watch()
        #expect(await waitUntil { session.state == .connected })

        session.view.feed(text: "\r\ndeploy@203.0.113.31's password: ")
        await looksAgain(session)
        #expect(!session.startupSent, "typed a script at a password prompt")

        // And once the shell is really there, it goes — a script held back is
        // not a script abandoned.
        session.view.feed(text: "\r\nLast login: Mon Dec 7\r\ndeploy@db-01:~$ ")
        #expect(await waitUntil { session.startupSent })
    }

    @Test("a tab with no startup snippet types nothing and says so")
    func nothingToType() async {
        let session = TerminalSession(title: "db-01", host: nil, route: route)
        defer { session.close() }
        session.view.feed(text: "Last login: Mon Dec 7\r\ndeploy@db-01:~$ ")
        session.watch()
        #expect(await waitUntil { session.state == .connected })
        await looksAgain(session)
        #expect(!session.startupSent)
    }

    @Test("a script with nothing in it is marked done rather than asked about for ever")
    func blankScript() async {
        let session = TerminalSession(title: "db-01", host: nil, route: route)
        defer { session.close() }
        session.startup = "\n  \n"
        session.view.feed(text: "Last login: Mon Dec 7\r\ndeploy@db-01:~$ ")
        session.watch()
        // Nothing to send, so it is not asked five times a second for the
        // two minutes the watchdog goes on reading the screen.
        #expect(await waitUntil { session.startupSent })
    }
}

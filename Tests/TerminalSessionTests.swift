// `Foundation` is imported for the log-file write, which brings
// `Foundation.Host` with it -- hence `Shellhand.Host` spelled out below.
// `AppKit`, for the terminal's font, brings it too.
import AppKit
import Foundation
import SwiftTerm
import Testing
@testable import Shellhand

/// What a session does when the far end tells it something.
///
/// The pty itself is SwiftTerm's, and running one means spawning a real
/// process — but the delegate callbacks it drives are ordinary methods, so
/// what the session *makes of* an exit code or a title can be asked without
/// any of that. What is left needing a pty after this is the watchdog and the
/// reading of the screen.
@MainActor
@Suite("Terminal session", .timeLimit(.minutes(1)))
struct TerminalSessionTests {
    /// The scrollback is handed over rather than left to default, so that
    /// nothing here turns on what the user has chosen in Settings: the
    /// clearing test below feeds a hundred lines and asks what survived.
    private func session(host: Shellhand.Host? = nil) -> TerminalSession {
        TerminalSession(title: "web", host: host,
                        scrollback: TerminalSession.defaultScrollback)
    }

    /// The delegate hops to the main actor to do its work, so give the queued
    /// task a turn rather than sleeping on it.
    private func settle(until done: () -> Bool) async {
        for _ in 0..<200 where !done() { await Task.yield() }
    }

    // MARK: the title the shell sends

    @Test("a title from the far end becomes the session's")
    func takesTheTitle() async {
        let session = session()
        session.setTerminalTitle(source: session.view, title: "root@web:~/srv")
        await settle { session.title == "root@web:~/srv" }
        #expect(session.title == "root@web:~/srv")
    }

    /// A shell that clears its title would otherwise leave the tab blank, and
    /// a tab with no name is worse than a stale one.
    @Test("an empty title is ignored rather than adopted")
    func keepsTheOldTitle() async {
        let session = session()
        session.setTerminalTitle(source: session.view, title: "root@web:~/srv")
        await settle { session.title == "root@web:~/srv" }

        session.setTerminalTitle(source: session.view, title: "")
        await settle { false }
        #expect(session.title == "root@web:~/srv")
    }

    // MARK: how it ends

    @Test("the far end's exit status is kept, not swallowed")
    func keepsTheExitCode() async {
        let session = session()
        session.processTerminated(source: session.view, exitCode: 255)
        await settle {
            if case .ended = session.state { return true }
            return false
        }
        guard case let .ended(code, _) = session.state else {
            Issue.record("the session did not end")
            return
        }
        #expect(code == 255)
    }

    /// Killed rather than exited: there is no status, and saying so is not
    /// the same as saying zero.
    @Test("a session that ended without a status says so")
    func noExitCode() async {
        let session = session()
        session.processTerminated(source: session.view, exitCode: nil)
        await settle {
            if case .ended = session.state { return true }
            return false
        }
        guard case let .ended(code, _) = session.state else {
            Issue.record("the session did not end")
            return
        }
        #expect(code == nil)
    }

    @Test("a session starts out connecting, and nothing else")
    func startsConnecting() {
        #expect(session().state == .connecting)
    }

    /// A swatch of what inheriting gives is drawn through this, so it shows
    /// what a terminal would: inheriting from Settings drew SwiftTerm's own
    /// colours where the terminal used the palette Settings chose.
    @Test("a palette's name paints as a terminal would: Settings' for none, SwiftTerm's own for System")
    func paletteNamed() throws {
        #expect(TerminalSession.palette(named: "")?.name == TerminalSession.preferredTheme?.name)
        #expect(TerminalSession.palette(named: Themes.systemName) == nil)
        #expect(TerminalSession.palette(named: "a palette nobody has")?.name
            == TerminalSession.preferredTheme?.name)
        let one = try #require(Themes.names.first { $0 != Themes.systemName })
        #expect(TerminalSession.palette(named: one)?.name == one)
    }

    // MARK: stopping and reconnecting

    @Test("Stop Connecting ends a connection being made as stopped, not as a failure")
    func stopsConnecting() async {
        let session = session()
        session.stopConnecting()
        #expect(session.stopped)
        session.processTerminated(source: session.view, exitCode: 255)
        await settle { session.status == .stopped }
        #expect(session.status == .stopped)
    }

    @Test("Stop Connecting does nothing once a session is no longer connecting")
    func stopsOnlyConnecting() async {
        let session = session()
        session.processTerminated(source: session.view, exitCode: 0)
        await settle {
            if case .ended = session.state { return true }
            return false
        }
        session.stopConnecting()
        #expect(!session.stopped)
    }

    /// Reconnecting closed the tab and opened another at the end of the
    /// strip, so the tab you were on moved away from where you had put it.
    /// `-V` is all the ssh here is given: it prints its version and exits,
    /// reading no config and reaching nothing.
    @Test("a reconnected session takes the old one's place, and its selection")
    func reopensInPlace() {
        let sessions = Sessions()
        let host = Shellhand.Host(id: "h", name: "web", addr: "198.51.100.1")
        let first = sessions.open(host: host, argv: ["-V"])
        let middle = sessions.open(host: host, argv: ["-V"])
        let last = sessions.open(host: host, argv: ["-V"])
        #expect(middle.startedAt != nil)
        sessions.selected = middle.id
        let route = Route(stops: [Route.Stop(name: "web", dest: "198.51.100.1", addr: "198.51.100.1", port: 22)])
        let new = sessions.reopen(middle, host: host, connection: Connection(argv: ["-V"], route: route))
        #expect(sessions.all.map(\.id) == [first.id, new.id, last.id])
        #expect(sessions.selected == new.id)
        #expect(new.route == route)
        for session in sessions.all { sessions.close(session) }
    }

    // MARK: adopting a host that changed

    /// Repainting is the only thing adopting does. A session keeps the host
    /// it was opened with for its title and its argv, so the match on id is
    /// what stops one session being redrawn as another.
    @Test("a session takes up the same host, edited")
    func adoptsTheSameHost() {
        let before = Shellhand.Host(id: "h1", name: "web", addr: "198.51.100.1")
        let session = session(host: before)

        var after = before
        after.addr = "198.51.100.9"
        session.adopt(after)
        #expect(session.host?.addr == "198.51.100.9")
    }

    @Test("a session does not take up a different host")
    func ignoresAnotherHost() {
        let mine = Shellhand.Host(id: "h1", name: "web", addr: "198.51.100.1")
        let session = session(host: mine)

        session.adopt(Shellhand.Host(id: "h2", name: "api", addr: "198.51.100.2"))
        #expect(session.host?.id == "h1")
        #expect(session.host?.name == "web")
    }

    @Test("a local session has no host to take up")
    func localTakesNothing() {
        let session = session(host: nil)
        session.adopt(Shellhand.Host(id: "h1", name: "web", addr: "198.51.100.1"))
        #expect(session.host == nil)
    }

    // MARK: the Option key

    /// Both ways round, because SwiftTerm's own default is Meta: a session
    /// that never handed its setting to the terminal would pass the second
    /// and fail only the first — and that terminal is the bug, Option turning
    /// the `@` or `|` a keyboard puts on it into Esc and a letter.
    @Test("a session's terminal takes the Option setting it is given")
    func takesTheOptionSetting() {
        #expect(!TerminalSession(title: "web", host: nil, optionAsMeta: false).view.optionAsMetaKey)
        #expect(TerminalSession(title: "web", host: nil, optionAsMeta: true).view.optionAsMetaKey)
    }

    /// Started the other way round from what Settings holds, then told the
    /// defaults changed: it has to come round to what Settings says. The
    /// notification is posted rather than the key written, because the test
    /// host shares the app's bundle id and its defaults are the user's own —
    /// and posting it holds whichever way the user's switch happens to be.
    @Test("an open session follows the Option switch in Settings")
    func followsTheOptionSwitch() async {
        let stored = TerminalSession.prefersOptionAsMeta
        let session = TerminalSession(title: "web", host: nil, optionAsMeta: !stored)
        #expect(session.view.optionAsMetaKey == !stored)

        NotificationCenter.default.post(
            name: UserDefaults.didChangeNotification, object: UserDefaults.standard)
        await settle { session.view.optionAsMetaKey == stored }
        #expect(session.view.optionAsMetaKey == stored)
    }

    // MARK: the font

    @Test("a session's terminal is drawn in the font it is given")
    func takesTheFont() {
        #expect(TerminalSession(title: "web", host: nil, fontFamily: "Menlo").view.font.familyName
            == "Menlo")
        let system = NSFont.monospacedSystemFont(
            ofSize: TerminalSession.preferredFontSize, weight: .regular)
        #expect(TerminalSession(title: "web", host: nil, fontFamily: "").view.font.fontName
            == system.fontName)
    }

    /// Started in a family other than the one stored and made bigger, then
    /// told the defaults changed: it takes Settings' family and keeps its own
    /// size, which ⌘+ put somewhere other than Settings'. Posted rather than
    /// written, as the Option test is, so it holds whichever font the user
    /// has chosen.
    @Test("an open session follows the font chosen in Settings, keeping its size")
    func followsTheFont() async {
        let stored = TerminalFont.preferred
        let session = TerminalSession(
            title: "web", host: nil, fontFamily: stored == "Menlo" ? "" : "Menlo")
        session.changeFontSize(by: 3)
        let size = session.view.font.pointSize
        let wanted = TerminalFont.font(named: stored, size: size).fontName

        NotificationCenter.default.post(
            name: UserDefaults.didChangeNotification, object: UserDefaults.standard)
        await settle { session.view.font.fontName == wanted }
        #expect(session.view.font.fontName == wanted)
        #expect(session.view.font.pointSize == size)
    }

    // MARK: how many lines are kept

    /// The reader rather than a session: building one stands up a 900×560
    /// view and a notification observer, which is a lot of machinery to ask
    /// what a number falls back to.
    @Test("the scrollback falls back, and is held to the sizes offered")
    func scrollbackLines() {
        #expect(TerminalSession.scrollbackLines(nil) == TerminalSession.defaultScrollback)
        // The control. Without it every reading below would hold just as well
        // over a function that can only ever answer the default.
        #expect(TerminalSession.scrollbackLines(25_000) == 25_000)
        // Not a number at all — a key put into the defaults by hand — falls
        // back rather than reading as no lines at all.
        #expect(TerminalSession.scrollbackLines("lots") == TerminalSession.defaultScrollback)
        // The ends are the picker's own, read off it rather than written out
        // again: a size the picker offers that the reader would move is the
        // disagreement this catches.
        #expect(TerminalSession.scrollbackLines(0) == TerminalSession.scrollbackChoices.first)
        #expect(TerminalSession.scrollbackLines(1_000_000)
            == TerminalSession.scrollbackChoices.last)
        for lines in TerminalSession.scrollbackChoices {
            #expect(TerminalSession.scrollbackLines(lines) == lines)
        }
    }

    // MARK: clearing the scrollback

    /// Numbered so that no line's text is the start of another's.
    private static func lines(_ prefix: String, _ range: ClosedRange<Int>) -> String {
        range.map { "\(prefix) \(String(format: "%03d", $0))\r\n" }.joined()
    }

    /// A hundred lines into a screen a few dozen high leaves the first ones
    /// above it. Clearing drops those and keeps what is on the screen — and
    /// lines that arrive afterwards are kept again, which is the half that
    /// would fail if the history were left shrunk to nothing.
    @Test("clearing the scrollback drops what is above the screen, and only that")
    func clearsTheScrollback() {
        let session = session()
        session.view.feed(text: Self.lines("old", 1...100))
        #expect(session.screen.contains("old 001"), "the first line never reached the scrollback")

        session.clearScrollback()
        #expect(!session.screen.contains("old 001"))
        #expect(session.screen.contains("old 100"), "the screen itself went too")

        session.view.feed(text: Self.lines("new", 1...100))
        #expect(session.screen.contains("new 001"), "the scrollback no longer keeps anything")
    }

    /// Actual Size used to put back SF Mono outright, which was harmless
    /// while there was nothing else and would undo the choice now.
    @Test("Actual Size goes back to Settings' size in the session's own font")
    func actualSizeKeepsTheFont() {
        let session = TerminalSession(title: "web", host: nil, fontFamily: "Menlo")
        session.changeFontSize(by: 4)
        session.resetFontSize()
        #expect(session.view.font.familyName == "Menlo")
        #expect(session.view.font.pointSize == TerminalSession.preferredFontSize)
    }

    /// The watchdog sleeps 200ms between looks, so yielding is not enough
    /// here: this one waits on the clock, with a ceiling so a rule that never
    /// fires fails rather than hangs.
    private func waitUntil(_ done: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < deadline {
            if done() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return done()
    }

    /// What ssh writes, kept well short of the terminal's width on purpose:
    /// how a *wrapped* question reads is a separate question from whether an
    /// unwrapped one is seen at all.
    private static let prompt =
        "The authenticity of host 'web' can't be established.\r\n"
        + "ED25519 key fingerprint is SHA256:abcdefgh.\r\n"
        + "Are you sure you want to continue connecting (yes/no)?"

    /// The next hop of a jump chain asking: another host and another key, so
    /// it is a new question rather than `prompt` again.
    private static let nextHop =
        "\r\nThe authenticity of host 'db' can't be established.\r\n"
        + "ED25519 key fingerprint is SHA256:ijklmnop.\r\n"
        + "Are you sure you want to continue connecting (yes/no)?"

    // MARK: reading the screen

    /// **The buffer is not empty, and that was a bug.** A terminal that has
    /// heard nothing hands back its own blank rows, so the watchdog's old
    /// `!screen.isEmpty` test read them as output and took every session to
    /// `.connected` on its first look. Both halves are pinned here, because
    /// the rule in `SessionProgress` is only correct while this stays true.
    @Test("a session that has heard nothing has a blank screen, not an empty one")
    func freshScreenIsBlank() {
        let screen = session().screen
        #expect(!screen.isEmpty)
        #expect(screen.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    @Test("the screen is what the terminal was fed")
    func readsTheScreen() {
        let session = session()
        session.view.feed(text: "deploy@web:~$ ls\r\nDocuments  notes.txt\r\n")
        #expect(session.screen.contains("deploy@web:~$ ls"))
        #expect(session.screen.contains("Documents  notes.txt"))
    }

    // MARK: the watchdog, against a screen fed by hand

    @Test("the watchdog sees output and takes the session through")
    func watchdogConnects() async {
        let session = session()
        session.view.feed(text: "deploy@web:~$ \r\n")
        session.watch()

        #expect(await waitUntil { session.state == .connected })
        #expect(session.ticks > 0)
    }

    /// The watchdog ran and the state did not move, which is the pair of facts
    /// `ticks` exists to tell apart.
    @Test("the watchdog leaves a silent session connecting")
    func watchdogLeavesSilenceAlone() async {
        let session = session()
        session.watch()

        #expect(await waitUntil { session.ticks > 0 })
        #expect(session.state == .connecting)
    }

    /// ssh warning about a key file that is not there, as it does before its
    /// log takes over: five looks — a whole second — and still connecting,
    /// then through as soon as the far side says anything. The walk after
    /// 0.1.4 found this shown connected while ssh was still trying.
    @Test("the watchdog leaves a session connecting through ssh's own warning")
    func watchdogLeavesWarningsAlone() async {
        let session = session()
        session.view.feed(text: "Warning: Identity file /Users/someone/.ssh/id_ed25519 "
            + "not accessible: No such file or directory.\r\n")
        session.watch()
        _ = await waitUntil { session.ticks >= 5 }
        #expect(session.ticks >= 5, "the watchdog stopped looking")
        #expect(session.state == .connecting)
        session.view.feed(text: "deploy@web:~$ ")
        #expect(await waitUntil { session.state == .connected })
    }

    @Test("the watchdog raises a host key question off the real screen")
    func watchdogAsks() async {
        let session = session()
        session.view.feed(text: Self.prompt)
        session.watch()

        let asked = await waitUntil {
            if case .askingHostKey = session.state { return true }
            return false
        }
        #expect(asked)
        guard case let .askingHostKey(question) = session.state else { return }
        #expect(question.contains("SHA256:abcdefgh"))
    }

    /// The race held open. No process sits behind a fed view, so an answer is
    /// typed into nothing and nothing ever echoes it: every watchdog look after
    /// the answer is the look *before* the echo, which a real session passes
    /// through in a millisecond and this one never leaves. Five looks — a whole
    /// second — and the answered question must not have been asked again.
    @Test("an answered question is not asked again while its echo is on the way")
    func answeredStaysAnswered() async {
        let session = session()
        defer { session.close() }
        session.view.feed(text: Self.prompt)
        session.watch()
        let asked = await waitUntil {
            if case .askingHostKey = session.state { return true }
            return false
        }
        guard asked else {
            Issue.record("the question was never asked to begin with")
            return
        }

        session.answerHostKey(accept: true)
        let looked = session.ticks
        _ = await waitUntil { session.ticks >= looked + 5 }
        #expect(session.ticks >= looked + 5, "the watchdog stopped looking")
        #expect(session.state == .connecting, "the answered question came back: \(session.state)")
    }

    @Test("the watchdog picks up what ssh wrote to its own log")
    func watchdogReadsTheLog() async throws {
        let session = session()
        try "debug1: Connecting to web port 22\n".write(
            toFile: session.logPath, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(atPath: session.logPath) }
        session.watch()

        #expect(await waitUntil { session.diagnostics.contains("Connecting to web") })
    }

    /// The same question against a terminal narrow enough to wrap it, which
    /// is what a person gets from ⌘+ in a small window. The pure tests pin
    /// the rule; this pins that a real buffer really does split a line this
    /// way, because the rule is only worth anything if it does.
    @Test("a host key question wrapped by a narrow terminal is still seen")
    func watchdogAsksWhenWrapped() async {
        let session = session()
        session.view.resize(cols: 40, rows: 24)
        session.view.feed(
            text: "The authenticity of host 'web.example.com (198.51.100.11)'"
                + " can't be established.\r\n"
                + "ED25519 key fingerprint is"
                + " SHA256:uN8Fh2kLqW3xYvZ9pR5tS7mB1cD4eG6jH0iJ2kL3nOp.\r\n"
                + "Are you sure you want to continue connecting"
                + " (yes/no/[fingerprint])? ")
        session.watch()

        let asked = await waitUntil {
            if case .askingHostKey = session.state { return true }
            return false
        }
        #expect(asked, "screen was: \(session.screen.debugDescription)")
    }

    // MARK: the watchdog, once a session settles

    /// What a scrollback of any size rests on, and the reason 50,000 lines
    /// can be offered at all: the screen is the whole history, so once a
    /// session has settled the watchdog goes on ticking — ssh's log is still
    /// read — but stops reading it.
    @Test("a settled session's screen is not read")
    func settledIsNotRead() async {
        let session = session()
        defer { session.close() }
        session.view.feed(text: "deploy@web:~$ \r\n")
        session.watch()
        #expect(await waitUntil { session.state == .connected })
        #expect(session.looks > 0, "the watchdog never read the screen at all")

        session.connectedAt = Date(timeIntervalSinceNow: -SessionProgress.settling - 1)
        let looked = session.looks
        let ticked = session.ticks
        #expect(await waitUntil { session.ticks >= ticked + 3 }, "the watchdog stopped ticking")
        #expect(session.looks == looked,
                "the screen was read \(session.looks - looked) times after settling")
    }

    /// The control for the one above: a rule that never read a connected
    /// session's screen would pass that and lose a jump chain's next hop.
    @Test("a session just through is still read")
    func justThroughIsRead() async {
        let session = session()
        defer { session.close() }
        session.view.feed(text: "deploy@web:~$ \r\n")
        session.watch()
        #expect(await waitUntil { session.state == .connected })
        let looked = session.looks
        #expect(await waitUntil { session.looks >= looked + 3 },
                "a session just through stopped being read")
    }

    /// A jump chain asks once per hop, and the first answer on screen reads
    /// as being through — so the next hop asks after `.connected`. The echo
    /// is fed by hand: a fed view has no pty to echo the answer.
    @Test("a jump chain's next hop is still asked, after the first is answered")
    func nextHopIsAsked() async {
        let session = session()
        defer { session.close() }
        session.view.feed(text: Self.prompt)
        session.watch()
        let first = await waitUntil {
            if case .askingHostKey = session.state { return true }
            return false
        }
        guard first else {
            Issue.record("the first hop's question was never asked")
            return
        }
        session.answerHostKey(accept: true)
        session.view.feed(text: " yes\r\n")
        #expect(await waitUntil { session.state == .connected })

        session.view.feed(text: Self.nextHop)
        let next = await waitUntil {
            if case let .askingHostKey(question) = session.state {
                return question.contains("SHA256:ijklmnop")
            }
            return false
        }
        #expect(next, "the next hop was not asked: \(session.state)")
    }

    /// What the rule gives up, pinned so that it is a decision rather than an
    /// accident: a question turning up after the session settled is something
    /// run inside it asking — an `ssh` typed there — and the terminal is where
    /// it gets answered, as in any terminal.
    @Test("a question long after coming through is left to the terminal")
    func lateQuestionIsLeft() async {
        let session = session()
        defer { session.close() }
        session.view.feed(text: "deploy@web:~$ ssh db\r\n")
        session.watch()
        #expect(await waitUntil { session.state == .connected })
        session.connectedAt = Date(timeIntervalSinceNow: -SessionProgress.settling - 1)

        session.view.feed(text: Self.nextHop)
        let ticked = session.ticks
        #expect(await waitUntil { session.ticks >= ticked + 3 }, "the watchdog stopped ticking")
        #expect(session.state == .connected, "this app asked: \(session.state)")
    }

    // MARK: the history

    /// SwiftTerm's own default kept 500 lines, so a thousand in, the first
    /// was gone.
    @Test("a session keeps a long history")
    func keepsALongHistory() {
        let session = session()
        session.view.feed(text: Self.lines("line", 1...1000))
        #expect(session.screen.contains("line 001"), "the first of a thousand lines was not kept")
    }

    // MARK: a real shell on a real pty

    /// **The one test here that spawns a process**, and it is worth it: it
    /// asks the shell itself where it started, which is the only answer that
    /// cannot be wrong. A forked shell inherits the app's working directory
    /// and an app launched by LaunchServices has `/`, so a local shell used to
    /// open at the root of the disk.
    ///
    /// The oracle is the filesystem rather than the screen: reading the
    /// terminal back would depend on what SwiftTerm's own accessibility
    /// exposes and on the shell's prompt, neither of which is this test's
    /// business. A file either says `$HOME` or it does not.
    @Test("a local shell starts in the home directory, not at the root")
    func localShellStartsAtHome() async throws {
        let out = TestScratch.directory("shell") + "/pwd"
        let session = session()
        session.startLocalShell()
        defer { session.close() }

        // The shell has to be up before it can be typed at, and a login shell
        // reads the user's own rc files first, which is not instant.
        #expect(await waitUntil { session.state == .connected })
        session.send("pwd > \(out)\n")

        let landed = await waitUntil { FileManager.default.fileExists(atPath: out) }
        #expect(landed, "the shell never wrote to \(out)")
        guard landed else { return }

        let said = try String(contentsOfFile: out, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        #expect(said == home, "the shell started in \(said), not \(home)")
    }

    /// `Forking`'s lock is only worth anything if every terminal goes through
    /// it, and a start that skipped it would look exactly like one that did —
    /// the shell comes up either way. So these hold the lock from another
    /// thread and check the start **waited** for it. Both doors are tried,
    /// because they are two separate calls to `startProcess`.
    @Test("a local shell does not start while a pipe is being made")
    func localShellWaitsForTheLock() {
        let session = session()
        defer { session.close() }
        let timing = Self.timing(whileTheLockIsHeld: { session.startLocalShell() })
        #expect(timing.waited, "the shell started with the lock still held")
        #expect(timing.conclusive, "this thread woke after the lock was let go, so this shows nothing")
    }

    /// To `127.0.0.1` port 1, which refuses at once and reaches nothing.
    @Test("an ssh session does not start while a pipe is being made")
    func sshWaitsForTheLock() {
        let session = session()
        defer { session.close() }
        let timing = Self.timing(whileTheLockIsHeld: {
            session.start(argv: ["-o", "BatchMode=yes", "-p", "1", "127.0.0.1"])
        })
        #expect(timing.waited, "ssh started with the lock still held")
        #expect(timing.conclusive, "this thread woke after the lock was let go, so this shows nothing")
    }

    /// The measurement's own control. A start that never takes the lock comes
    /// back while it is held, and has to read as not having waited, or the two
    /// tests above would pass whatever `TerminalSession` did.
    @Test("a start that skips the lock reads as not having waited")
    func skippingTheLockIsCaught() {
        let timing = Self.timing(whileTheLockIsHeld: {})
        #expect(!timing.waited, "a start that took no lock read as having waited for it")
    }

    /// Holds the lock on another thread for 0.4s and calls `start` while it
    /// is certainly held. **Waiting for it means coming back after it was let
    /// go**, so that is what this checks — against the moment of release, not
    /// as a duration from when this thread woke. Timed from waking, a CI
    /// runner that woke this thread 0.13s after the lock was taken read a
    /// start that had waited as one that had not: 0.27s against the 0.3 asked
    /// for. Only a thread that wakes after the release can't tell, and says so.
    private static func timing(
        whileTheLockIsHeld start: () -> Void
    ) -> (waited: Bool, conclusive: Bool) {
        let held = DispatchSemaphore(value: 0)
        let letGo = Moment()
        Thread.detachNewThread {
            Forking.exclusively {
                held.signal()
                usleep(400_000)
                letGo.mark()
            }
        }
        held.wait()
        let began = Date()
        start()
        // Marked inside the lock, just before it is let go, so a start that
        // waited for the lock always finds it marked, and one that did not
        // came back while the other thread was still asleep holding it.
        guard let release = letGo.time else { return (false, true) }
        return (true, began < release)
    }
}

/// A time one thread marks and another reads. `nonisolated`, as every type a
/// test touches from another thread has to be: the target's default is the
/// main actor, and `mark()` called from the lock's thread trapped on the
/// runtime's isolation check.
private nonisolated final class Moment: @unchecked Sendable {
    private let lock = NSLock()
    private var at: Date?

    func mark() { lock.withLock { at = Date() } }
    var time: Date? { lock.withLock { at } }
}

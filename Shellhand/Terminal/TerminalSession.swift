import AppKit
import Foundation
import SwiftUI
import Observation
import SwiftTerm

/// One connection: /usr/bin/ssh on a pty the window owns, with the terminal
/// SwiftTerm draws.
///
/// Phase 0 settled two things this is built around. ssh's own output can be
/// kept out of the terminal with `-E`, which leaves the pty carrying only what
/// the remote wrote — so a refusal or an unknown host key becomes something
/// the app can show rather than text scrolling past. And a session riding a
/// shared master dies with it, so every tab makes its own connection.
@Observable
@MainActor
final class TerminalSession: Identifiable, LocalProcessTerminalViewDelegate {
    nonisolated enum State: Equatable {
        case connecting
        case connected
        /// ssh wants an answer about a host key. The text is what it asked.
        case askingHostKey(String)
        /// The connection ended. `code` is ssh's exit status, and `diagnostic`
        /// is whatever ssh wrote to its log rather than to the terminal.
        case ended(code: Int32?, diagnostic: String)
    }

    nonisolated let id = UUID()
    let view = FocusingTerminalView(frame: NSRect(x: 0, y: 0, width: 900, height: 560))

    /// What the terminal is drawn on, for the room around it.
    ///
    /// **The palette's own value, not the view's.** `nativeBackgroundColor`
    /// looks like the right source and is not: read back it answers white for
    /// a terminal that is plainly drawing black, which is how the first
    /// attempt at this put a white ring around a black terminal. The palette
    /// is what this app asked for, and is the only thing here that knows.
    ///
    /// Black for the **System** palette, which installs no colours of ours at
    /// all — taken off a screenshot of one rather than assumed, since there
    /// is nothing to ask.
    private(set) var background = SwiftUI.Color.black
    private(set) var state: State = .connecting
    private(set) var title: String
    /// What ssh said for itself, kept apart from what the remote wrote.
    private(set) var diagnostics = ""
    /// The scrollback search belongs to the session: the Find menu drives it,
    /// and switching tabs and back should not lose what was typed.
    var findOpen = false
    var findTerm = ""
    /// How many times the watchdog has looked, so a state that never moves can
    /// be told from a watchdog that never ran.
    private(set) var ticks = 0
    /// How many of those looks read the screen: all of them while there can
    /// be a question to ask, none once the session has settled — see
    /// `SessionProgress.watches`.
    private(set) var looks = 0
    /// When the watchdog last took the session through. Settable so that a
    /// test can settle a session without waiting two minutes for it.
    var connectedAt: Date?
    private(set) var host: Host?
    /// The machines this session goes through, for the connecting screen and
    /// for saying which of them a host-key question is about.
    let route: Route
    /// When ssh was started, for the connecting screen's count.
    private(set) var startedAt: Date?
    /// Whether Stop Connecting ended it, which is no failure to report.
    private(set) var stopped = false

    /// Whether the session ever came through — see `SessionStatus.of` for
    /// why that is not taken as having logged in.
    var gotThrough: Bool { connectedAt != nil }

    /// What the tab, the pane and the window's subtitle say it is doing.
    var status: SessionStatus {
        SessionStatus.of(state, stopped: stopped, gotThrough: gotThrough, turnedDown: turnedDown != nil)
    }

    /// The stop whose saved password this session typed last, by name, for
    /// the connecting card: "Typed db-01's password from the keychain".
    private(set) var typedFor: String?
    /// The stop whose saved password was turned down — ssh asked again
    /// after it was typed — by name. Nothing more is typed for it, and the
    /// tab says so until the session is through.
    private(set) var turnedDown: String?
    /// Each stop typed for, by its place in the route, and how many times
    /// its prompt stood on screen when it was: standing more times than that
    /// is ssh asking again (`PasswordPrompt.count`).
    private var typedAt: [Int: Int] = [:]
    /// The prompts typed into, as `PasswordPrompt` holds them, which the
    /// watchdog does not take for the far side.
    private var typedPrompts: [String] = []
    /// The script this session types once it is through — the host's startup
    /// snippet, already resolved. **The script, not its name**: a session has
    /// no store to look a name up in, and the group a host inherits it from
    /// is the resolver's business.
    var startup = ""
    /// Set only once the script has really gone down the pty, never when the
    /// decision to send it is taken: `StartupSnippet.readyToType` is asked
    /// every look so that a script held back by a password prompt goes when
    /// the prompt clears, and a flag set early would abandon it instead.
    private(set) var startupSent = false
    /// Where a stop's password is read from, by its keychain account: the
    /// keychain, unless a test hands the session one of its own.
    var passwordFor: (String) -> String? = { account in (try? Keychain.password(for: account)) ?? nil }

    /// Readable so that a test can put an ssh log where the watchdog looks.
    let logPath: String
    private var watchdog: Task<Void, Never>?
    private var themeObserver: (any NSObjectProtocol)?
    private var settingsObserver: (any NSObjectProtocol)?
    /// The Option setting as this session last took it from Settings, which
    /// is not always what its terminal is doing — see `watchSettings`.
    private var optionSetting: Bool
    /// The font family as this session last took it from Settings, empty for
    /// SF Mono — and what Actual Size goes back to, at Settings' size.
    private var fontSetting: String
    /// How many lines this session keeps, taken once when it was made.
    ///
    /// **Not read afresh, and not followed in `takeSettings`.** Clear
    /// Scrollback shrinks the history to nothing and puts it back, so reading
    /// Settings there would quietly resize a session somebody had changed the
    /// setting under; and following the setting at all would mean shrinking a
    /// live buffer, which is lines thrown away with nothing to say so. New
    /// sessions take the new number, and the pane says as much.
    let scrollback: Int

    /// `optionAsMeta`, `fontFamily` and `scrollback` are parameters so that a
    /// test can hand a session any of them without writing the user's own
    /// defaults to do it.
    init(title: String, host: Host?, route: Route = Route(),
         optionAsMeta: Bool = TerminalSession.prefersOptionAsMeta,
         fontFamily: String = TerminalFont.preferred,
         scrollback: Int = TerminalSession.preferredScrollback) {
        self.title = title
        self.host = host
        self.route = route
        self.optionSetting = optionAsMeta
        self.fontSetting = fontFamily
        self.scrollback = scrollback
        self.logPath = NSTemporaryDirectory() + "shellhand-ssh-\(UUID().uuidString).log"
        view.processDelegate = self
        view.font = TerminalFont.font(named: fontFamily, size: Self.preferredFontSize)
        view.optionAsMetaKey = optionAsMeta
        view.changeScrollback(scrollback)
        apply(theme: Self.theme(for: host))
        // Settings is a scene of its own and cannot reach the sessions a
        // window holds, so the change is announced and each one listens.
        watchTheme()
        watchSettings()
    }

    private func watchTheme() {
        themeObserver = NotificationCenter.default.addObserver(
            forName: .shellhandThemeChanged, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                // The host's own palette still wins: changing the Settings one
                // should not repaint a terminal whose colours were chosen for
                // it by its group.
                self.apply(theme: TerminalSession.theme(for: self.host))
            }
        }
    }

    /// Follows the Option switch and the font in Settings while the session
    /// is open.
    ///
    /// **Any change to the defaults, not a notice Settings has to remember
    /// to post.** A setting writing its key is then the whole of the wiring,
    /// with no second step to forget — which is how `confirmCloseLiveSession`
    /// switched nothing from the day it was added until it was wired up.
    /// The price is hearing every other write too, so only a change to a
    /// setting itself reaches the terminal: otherwise a window saving its
    /// frame would undo SwiftTerm's own ⌥⌘O, which flips the one terminal it
    /// is pressed in.
    private func watchSettings() {
        settingsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.takeSettings() }
        }
    }

    /// Takes whichever of Settings' choices changed since this session last
    /// took them. A new font keeps the size this session is at, since ⌘+ and
    /// ⌘- may have put it somewhere other than Settings' size.
    private func takeSettings() {
        let option = Self.prefersOptionAsMeta
        if option != optionSetting {
            optionSetting = option
            view.optionAsMetaKey = option
        }
        let family = TerminalFont.preferred
        if family != fontSetting {
            fontSetting = family
            view.font = TerminalFont.font(named: family, size: view.font.pointSize)
        }
    }

    isolated deinit {
        // A block observer is held by the centre until it is handed back —
        // `weak self` keeps the session from being pinned, but the block
        // itself would outlive every tab that was ever opened.
        if let themeObserver { NotificationCenter.default.removeObserver(themeObserver) }
        if let settingsObserver { NotificationCenter.default.removeObserver(settingsObserver) }
    }

    /// Starts ssh with the argv the core built, plus the one option the app
    /// adds for itself.
    func start(argv: [String]) {
        state = .connecting
        startedAt = Date()
        diagnostics = ""
        try? FileManager.default.removeItem(atPath: logPath)
        // nil rather than an empty array: SwiftTerm reads nil as "inherit",
        // and a session with no TERM or PATH is not a session.
        // Under `Forking`'s lock, so the fork cannot land while some pipe is
        // still unmarked and take it into this terminal for its whole life.
        Forking.exclusively {
            view.startProcess(executable: "/usr/bin/ssh", args: ["-E", logPath] + argv,
                              environment: nil)
        }
        watch()
    }

    /// A local shell, for a window that wants one.
    ///
    /// **It starts at home, and saying so is the whole point.** A forked shell
    /// inherits the app's working directory, and an app launched the ordinary
    /// way — by LaunchServices, from the Dock or Finder — has `/`. So a local
    /// shell opened at the root of the disk, which is nobody's idea of where a
    /// terminal begins; Terminal.app opens at home and so does this.
    func startLocalShell() {
        state = .connected
        // Through from the start, so that one killed by a signal reads as
        // ended rather than as a connection that never opened.
        connectedAt = Date()
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        Forking.exclusively {
            view.startProcess(
                executable: shell, execName: "-" + (shell as NSString).lastPathComponent,
                currentDirectory: FileManager.default.homeDirectoryForCurrentUser.path)
        }
    }

    func send(_ text: String) { view.send(txt: text) }

    @discardableResult
    func findNext() -> Bool {
        guard !findTerm.isEmpty else { return false }
        return view.findNext(findTerm)
    }

    @discardableResult
    func findPrevious() -> Bool {
        guard !findTerm.isEmpty else { return false }
        return view.findPrevious(findTerm)
    }

    /// "3 of 17", or nothing when nothing is being looked for.
    var findSummary: String {
        guard !findTerm.isEmpty else { return "" }
        let found = view.searchMatchSummary(findTerm)
        return found.total == 0 ? "none" : "\(found.index) of \(found.total)"
    }

    /// Bigger or smaller text, within what is readable.
    func changeFontSize(by delta: CGFloat) {
        let font = view.font
        let size = min(28, max(9, font.pointSize + delta))
        view.font = NSFont(descriptor: font.fontDescriptor, size: size) ?? font
    }

    /// How many lines a terminal keeps above its screen where Settings has
    /// not said otherwise, set here so this app knows the number — SwiftTerm
    /// will not say what it is, and Clear Scrollback has to put it back
    /// exactly.
    ///
    /// **10,000, where SwiftTerm's own default is 500**, and measured rather
    /// than picked: a line costs about 8 bytes a column, so 8–16MB a session
    /// at 80–200 columns; a search that finds nothing takes 0.1–0.2s and a
    /// resize that rewraps every line 10–14ms. 100,000 cost 70–140MB, 1–2s
    /// searches and 0.1–0.2s rewraps. Raising it waited on the watchdog,
    /// which read the whole history five times a second until
    /// `SessionProgress.watches` stopped it once a session settles — which
    /// is what left room to make it a choice at all, at the owner's word on
    /// 2026-12-09.
    nonisolated static let defaultScrollback = 10_000

    /// Where Settings keeps it, named once so the picker and the sessions
    /// cannot read two different keys.
    nonisolated static let scrollbackSetting = "scrollbackLines"

    /// What the picker offers, smallest first: round numbers rather than a
    /// field to type into, since 7,342 lines is nobody's intention.
    /// **100,000 is not among them**, though the numbers above were taken at
    /// it: a search that finds nothing takes 1–2 seconds there, and ⌘F over
    /// a session's history is something this app offers rather than an
    /// afterthought.
    nonisolated static let scrollbackChoices = [1_000, 5_000, 10_000, 25_000, 50_000]

    /// How many lines a **new** session keeps: what Settings says, the
    /// default where nothing is stored, and anything past either end brought
    /// back inside it. A number written into the defaults by hand is taken at
    /// its word between the ends — 30,000 is a reasonable thing to want —
    /// since those are the only sizes anybody has measured. A test pins the
    /// ends against `scrollbackChoices` rather than repeating them.
    nonisolated static func scrollbackLines(_ stored: Any?) -> Int {
        guard let asked = stored as? Int else { return defaultScrollback }
        return min(max(asked, 1_000), 50_000)
    }

    nonisolated static var preferredScrollback: Int {
        scrollbackLines(UserDefaults.standard.object(forKey: scrollbackSetting))
    }

    /// Clear Scrollback, ⌥⌘K: drops every line above the screen and keeps
    /// the screen itself — the shell's prompt, or the vim in front of it.
    ///
    /// **By shrinking the history to nothing and back.** `Terminal`'s own
    /// `clearScrollback` is out of reach, its view keeping the terminal
    /// internal. Feeding it the `ESC [3J` a shell's `clear` sends would work
    /// on the buffer in front only — nothing at all while vim has the
    /// alternate screen — and could land in the middle of an escape sequence
    /// the far end is half way through sending, and garble it. This acts on
    /// the normal buffer whatever is in front, and never goes near the
    /// parser.
    func clearScrollback() {
        view.changeScrollback(0)
        // This session's own size, never Settings' as it stands now: the two
        // differ the moment somebody changes the setting with a tab open.
        view.changeScrollback(scrollback)
    }

    /// Actual Size: Settings' size, in the font this session is drawn in —
    /// not SF Mono, which is what it went back to before there was a choice.
    func resetFontSize() {
        view.font = TerminalFont.font(named: fontSetting, size: Self.preferredFontSize)
    }

    /// Where Settings keeps the size. Named once for the reason the keys
    /// around it are: the literal was written out here and again in the pane,
    /// which is exactly the shape those names exist to prevent.
    nonisolated static let fontSizeSetting = "defaultFontSize"

    /// What Settings asks new sessions to start at.
    static var preferredFontSize: CGFloat {
        let stored = UserDefaults.standard.double(forKey: fontSizeSetting)
        return stored > 0 ? CGFloat(stored) : 12
    }

    /// Where Settings keeps whether Option is Meta, named once so the switch
    /// and the sessions cannot read two different keys.
    nonisolated static let optionAsMetaSetting = "optionAsMeta"

    /// Whether a new terminal treats Option as Meta: what Settings says, and
    /// **off** while nobody has touched the switch.
    ///
    /// Off, Option types what the keyboard puts on it. Meta turns that into
    /// Esc and the bare key instead, so on the many layouts that put `@`,
    /// `|`, `{}` or `[]` on Option those could not be typed into a session at
    /// all — and Meta is SwiftTerm's own default, which this app left alone
    /// for every release up to 0.0.11. Off is where Terminal.app, iTerm2 and
    /// Ghostty start too.
    nonisolated static var prefersOptionAsMeta: Bool {
        UserDefaults.standard.bool(forKey: optionAsMetaSetting)
    }

    /// The palette Settings has chosen, or nil for SwiftTerm's own.
    static var preferredTheme: Palette? {
        Themes.named(Themes.inSettings)
    }

    /// What this host's terminal is painted with: whatever the host, or the
    /// nearest group above it, asked for — and the one chosen in Settings when
    /// nothing in the chain did.
    ///
    /// A name nothing answers to falls through to Settings rather than
    /// blanking the terminal, which is what a theme renamed in the config file
    /// would otherwise do to every host that named it.
    static func theme(for host: Host?) -> Palette? {
        palette(named: host?.effective.theme ?? "")
    }

    /// The palette a theme name paints with — the rule above, for a name
    /// rather than a host, so a swatch of what inheriting gives shows what a
    /// terminal would. Empty is Settings' palette, where the swatches showed
    /// SwiftTerm's own.
    static func palette(named wanted: String) -> Palette? {
        guard !wanted.isEmpty else { return preferredTheme }
        // Asked for plainly: SwiftTerm's own colours, which is a different
        // answer from "whatever Settings says".
        guard wanted.caseInsensitiveCompare(Themes.systemName) != .orderedSame else { return nil }
        // A name nothing answers to — a palette renamed in the settings file
        // after a host was pointed at it — falls back rather than blanking
        // the terminal.
        return Themes.named(wanted) ?? preferredTheme
    }

    /// Paints the terminal. Nil leaves it as SwiftTerm made it, which is what
    /// the system palette means — there is no "undo" for installing colours,
    /// so choosing it back takes a new session.
    func apply(theme: Palette?) {
        guard let theme, theme.isComplete else { return }
        background = SwiftUI.Color(nsColor: NSColor(theme.background))
        view.installColors(theme.ansi.map {
            SwiftTerm.Color(red: UInt16($0.red) * 257, green: UInt16($0.green) * 257,
                            blue: UInt16($0.blue) * 257)
        })
        view.nativeBackgroundColor = NSColor(theme.background)
        view.nativeForegroundColor = NSColor(theme.foreground)
        view.caretColor = NSColor(theme.cursor)
        view.selectedTextBackgroundColor = NSColor(theme.selection)
    }

    /// Takes the host's settings again after the list has changed.
    ///
    /// A group's palette reaches every host under it, and the tabs already
    /// open are exactly the ones that should show that — the same reasoning
    /// that has the Settings picker repaint open terminals rather than
    /// waiting for the next connection. What is already on the screen is not
    /// touched; only the colours it is drawn in.
    func adopt(_ now: Host) {
        guard now.id == host?.id else { return }
        host = now
        apply(theme: Self.theme(for: now))
    }

    /// What is on screen, as a person would read it.
    var screen: String { String(decoding: view.getBufferAsData() as Data, as: UTF8.self) }

    /// The question most recently answered, kept until the session is
    /// through: an answer is typed before its echo arrives, so for an instant
    /// the screen still shows it being asked, and the watchdog is told not to
    /// ask it again.
    private var answered: String?

    func answerHostKey(accept: Bool) {
        if case .askingHostKey(let question) = state { answered = question }
        send(accept ? "yes\n" : "no\n")
        state = .connecting
    }

    func close() {
        watchdog?.cancel()
        view.terminate()
    }

    /// Stop Connecting, ⌘.: gives up on a connection still being made, and
    /// the session ends saying so rather than as a failure. Only while
    /// connecting — a session that is through is closed instead, which asks.
    func stopConnecting() {
        guard case .connecting = state else { return }
        stopped = true
        view.terminate()
    }

    /// Watches for the two things that need the app rather than the terminal:
    /// a host-key question, and ssh's own log filling up.
    ///
    /// What it *decides* is `SessionProgress`; this is only the looking. Not
    /// private, so that a test can run the loop against a view it has fed by
    /// hand rather than a real `ssh` on a real pty. The log is read on every
    /// look and the screen only while `SessionProgress.watches` says so,
    /// because the screen is the whole history.
    func watch() {
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                guard let self else { return }
                self.ticks += 1
                self.readDiagnostics()
                if case .ended = self.state { return }
                guard SessionProgress.watches(self.state, connectedAt: self.connectedAt) else {
                    continue
                }

                self.looks += 1
                // Read once a look: it is the whole history.
                let screen = self.screen
                self.typePassword(seeing: screen)
                if let next = SessionProgress.next(
                    from: self.state, screen: screen, answered: self.answered,
                    typed: self.typedPrompts)
                {
                    self.state = next
                    // Through, so any question after this is a new one, even
                    // one worded exactly like the last.
                    if next == .connected {
                        self.answered = nil
                        self.connectedAt = Date()
                        self.turnedDown = nil
                    }
                }
                // After the state has moved, so the look that brings a
                // session through has `connectedAt` set — and so that the
                // settle in `readyToType` is measured from it rather than
                // from whenever this happened to be asked.
                self.typeStartup(seeing: screen)
            }
        }
    }

    /// Types a stop's saved password at ssh's own prompt for it
    /// (`PasswordPrompt`), at the owner's word (2026-11-08): once, and only
    /// while the session is still connecting — never into anything asked once
    /// it is through, where `ssh` typed in the session could be asking.
    ///
    /// **Once.** That prompt standing again is ssh asking after turning the
    /// password down, and a second try of the same password is a second
    /// refusal at best and a locked account at worst: nothing more is typed
    /// for that stop, and the session says it was turned down, for the person
    /// to type there or change the one kept.
    ///
    /// A tab never forces `SSH_ASKPASS` for this, which would take the
    /// host-key question away from `HostKey.swift`: the password goes where a
    /// person would type it, onto ssh's own prompt on the pty.
    private func typePassword(seeing screen: String) {
        guard case .connecting = state,
              let asked = PasswordPrompt.asked(in: screen, route: route)
        else { return }
        let stop = route.stops[asked.stop]
        let times = PasswordPrompt.count(asked, in: screen)
        if let before = typedAt[asked.stop] {
            if times > before, turnedDown == nil { turnedDown = stop.name }
            return
        }
        guard !stop.password.isEmpty, let password = passwordFor(stop.password),
              !password.isEmpty
        else { return }
        typedAt[asked.stop] = times
        typedPrompts.append(asked.tight)
        typedFor = stop.name
        send(password + "\r")
    }

    /// Types the host's startup snippet, once, when it is safe to
    /// (`StartupSnippet.readyToType`).
    ///
    /// The run is a real return at the end, as a person pressing it would:
    /// `Snippets.forSending(run: true)` strips whatever trailing newlines the
    /// editor left and puts back exactly one.
    private func typeStartup(seeing screen: String) {
        guard !startupSent, !startup.isEmpty,
              StartupSnippet.readyToType(
                  state: state, screen: screen, route: route, typed: typedPrompts)
        else { return }
        let script = Snippets.forSending(startup, run: true)
        // A snippet whose script is blank is nothing to type. Marked sent
        // rather than asked again five times a second for two minutes.
        guard !script.isEmpty else {
            startupSent = true
            return
        }
        startupSent = true
        send(script)
    }

    private func readDiagnostics() {
        guard let text = try? String(contentsOfFile: logPath, encoding: .utf8) else { return }
        diagnostics = text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: LocalProcessTerminalViewDelegate

    nonisolated func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}

    nonisolated func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        guard !title.isEmpty else { return }
        Task { @MainActor [weak self] in self?.title = title }
    }

    nonisolated func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

    nonisolated func processTerminated(source: TerminalView, exitCode: Int32?) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.watchdog?.cancel()
            self.readDiagnostics()
            self.state = .ended(code: exitCode, diagnostic: self.diagnostics)
        }
    }

    nonisolated func processFailedToStart(source: TerminalView, error: LocalProcessError) {
        Task { @MainActor [weak self] in
            self?.state = .ended(code: nil, diagnostic: "ssh could not be started: \(error)")
        }
    }
}

extension Notification.Name {
    /// Settings changed the palette; every open terminal repaints.
    static let shellhandThemeChanged = Notification.Name("shellhand.themeChanged")
}

/// Turns a palette's colour into one AppKit can paint with.
extension NSColor {
    convenience init(_ rgb: RGB) {
        self.init(srgbRed: CGFloat(rgb.red) / 255, green: CGFloat(rgb.green) / 255,
                  blue: CGFloat(rgb.blue) / 255, alpha: 1)
    }
}

/// A terminal that takes the keyboard when it is put on screen.
///
/// Which is the whole of the question: a session is shown because it was just
/// opened or just switched to, and either way it is the thing about to be
/// typed in. Connecting and then having to click the terminal first is a step
/// nobody wants, and nothing else in the window is shown by being swapped in
/// like this, so there is nothing to steal focus from.
final class FocusingTerminalView: LocalProcessTerminalView {
    /// Cleared for the pane beside the one in front: splitting should not move
    /// you out of the terminal you were typing in.
    var takesKeyboardWhenShown = true

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard takesKeyboardWhenShown, let window else { return }
        // On the next turn of the run loop: during this one the responder
        // chain is still being rearranged by whatever added the view.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.window === window else { return }
            window.makeFirstResponder(self)
        }
    }
}

/// Every session the window holds.
///
/// The terminals. Which tab is in front is not kept here but in
/// `ContentView`'s `PaneTab`, so that the hosts or SFTP can be in front
/// instead and nothing has to encode "a session is selected but not shown".
@Observable
@MainActor
final class Sessions {
    private(set) var all: [TerminalSession] = []

    /// Every window's sessions, held weakly, for what quitting has to ask
    /// about: the app's delegate has no other way into a window's state.
    private static let everywhere = NSHashTable<Sessions>.weakObjects()

    /// Every session open in any window.
    static var inEveryWindow: [TerminalSession] { everywhere.allObjects.flatMap(\.all) }

    init() { Self.everywhere.add(self) }
    /// Which terminal is the current one. Not which tab is in front — that
    /// is `ContentView`'s `PaneTab`, because the hosts and an SFTP browser
    /// can be in front too, and neither is a session.
    var selected: UUID?

    // There is deliberately no `current` here. It read as "the session on
    // screen" and meant "the session whose id is selected", and once the
    // hosts could be in front those stopped being the same thing — which
    // put the wrong host in the inspector, the wrong name in the title bar
    // and the whole Terminal menu on a terminal nobody could see. What is
    // in front is `ContentView.pane`, and `frontSession` reads it.


    /// A session named short enough for a menu.
    ///
    /// The title is whatever the shell sends — `user@host:~/some/long/path` —
    /// which is too long for a menu and mostly the same across sessions on
    /// one machine. The machine and the tail of the path say which is which.
    static func shortTitle(of session: TerminalSession) -> String {
        shortTitle(host: session.host?.name, title: session.title)
    }

    /// Every session's short title in the order of `all`, a second of one
    /// name told apart by its number — "refuser", "refuser (2)" — so the
    /// Window menu, the strip and the inspector's Open now name them alike.
    /// The strip and Open now said "refuser" twice.
    var titles: [String] { Panes.menuTitles(all.map { Self.shortTitle(of: $0) }) }

    /// One session's name as the strip gives it, numbered where it shares
    /// one — for the title bar and the inspector's Open now, so that a tab,
    /// its menu item and the window over it say the same. The title bar
    /// showed the shell's own title, "cuonggt@Cuongs-MacBook-Pro:~" over a
    /// tab saying "Local — ~", and "refuser" over "refuser (2)".
    func title(of id: UUID) -> String? {
        guard let at = all.firstIndex(where: { $0.id == id }) else { return nil }
        return titles[at]
    }

    /// What a local shell is called — This Mac, as the inspector and SFTP
    /// call this machine, where its tab said Local.
    nonisolated static let localName = "This Mac"

    /// The rule itself, over the only two things it reads.
    ///
    /// Separate from the overload above so that checking it costs nothing: a
    /// `TerminalSession` builds a 900×560 terminal view and registers a
    /// notification observer, which is a lot of machinery to stand up in
    /// order to test where a string gets cut.
    nonisolated static func shortTitle(host: String?, title: String) -> String {
        let name = host ?? localName
        // A session starts out titled with its host's name, which is no
        // place: a machine typed into ⌘K is named `root@127.0.0.1:1`, and its
        // tab read "root@127.0.0.1:1 — 1" until the shell said otherwise.
        guard title != name, let colon = title.lastIndex(of: ":") else { return name }
        let place = title[title.index(after: colon)...]
        return place.isEmpty ? name : "\(name) — \(place)"
    }

    @discardableResult
    func open(
        host: Host, argv: [String], route: Route = Route(), startup: String = ""
    ) -> TerminalSession {
        let session = TerminalSession(title: host.name, host: host, route: route)
        session.startup = startup
        all.append(session)
        selected = session.id
        session.start(argv: argv)
        return session
    }

    @discardableResult
    func open(host: Host, connection: Connection) -> TerminalSession {
        open(
            host: host, argv: connection.argv, route: connection.route,
            startup: connection.startup)
    }

    /// Reconnecting: a new session in the old one's place, started.
    ///
    /// It runs the startup snippet again, as a connection made any other way
    /// does: reconnecting is connecting, and a snippet that puts you in the
    /// right directory is wanted most by somebody whose connection dropped.
    @discardableResult
    func reopen(_ old: TerminalSession, host: Host, connection: Connection) -> TerminalSession {
        let session = TerminalSession(title: host.name, host: host, route: connection.route)
        session.startup = connection.startup
        replace(old, with: session)
        session.start(argv: connection.argv)
        return session
    }

    /// Puts `new` where `old` is in the strip, and ends `old`. Reconnecting
    /// closed the tab and opened another at the end of the strip, so the tab
    /// you were on moved away from where you had put it.
    func replace(_ old: TerminalSession, with new: TerminalSession) {
        if let index = all.firstIndex(where: { $0.id == old.id }) {
            all[index] = new
        } else {
            all.append(new)
        }
        if selected == old.id { selected = new.id }
        old.close()
    }

    /// Hands every open session its host as the list now has it, so a palette
    /// chosen on a group shows up in the tabs that are already open.
    func repaint(from hosts: [Host]) {
        for session in all {
            guard let id = session.host?.id,
                  let now = hosts.first(where: { $0.id == id })
            else { continue }
            session.adopt(now)
        }
    }

    @discardableResult
    func openLocalShell() -> TerminalSession {
        let session = TerminalSession(title: Sessions.localName, host: nil)
        all.append(session)
        selected = session.id
        session.startLocalShell()
        return session
    }

    func close(_ session: TerminalSession) {
        session.close()
        all.removeAll { $0.id == session.id }
        if selected == session.id { selected = all.last?.id }
    }
}


extension TerminalSession.State {
    /// A word for the state, for reports and logs.
    var name: String {
        switch self {
        case .connecting: "connecting"
        case .connected: "connected"
        case .askingHostKey: "askingHostKey"
        case let .ended(code, _): "ended(\(code.map(String.init) ?? "signal"))"
        }
    }
}

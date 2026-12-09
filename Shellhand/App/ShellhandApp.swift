import SwiftUI

/// Shellhand's Mac app: the host list, in a window, with ssh on a pty for
/// every tab.
///
/// `--db <path>` points at a store other than the real one, and
/// `--config <path>` at ssh options somewhere other than their usual place.
@main
struct ShellhandApp: App {
    /// For ⌘Q and nothing else: whether to quit is the one question SwiftUI
    /// has no way to ask the app.
    @NSApplicationDelegateAdaptor(ShellhandAppDelegate.self) private var appDelegate
    private let options: LaunchOptions
    /// Where the ssh options came from, for Settings to show, and what was
    /// wrong with the file, for the window to say.
    private let config: LaunchConfig

    init() {
        // **Before everything**, including the settings file and Sparkle:
        // ssh runs this same binary as its askpass helper, handing it the
        // prompt as its only argument and naming the machines on the way in
        // the environment. It answers on standard output and exits; nothing
        // of the app proper should start, and no window should ever appear.
        if let stops = Askpass.stopsBeingAsked {
            Askpass.answer(
                stops: stops, prompt: CommandLine.arguments.dropFirst().first ?? "")
        }
        let options = LaunchOptions()
        self.options = options
        // Before any window, so nothing connects without the settings the
        // file names.
        self.config = LaunchConfig.read(options.configPath)
        // Sparkle wants its controller made before any window exists, which
        // is here; `start()` holds the first look until launching is done.
        // That hop was written when there was no app delegate to put it in;
        // there is one now, for ⌘Q, and the hop is left because it works.
        Updates.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            ContentView(dbPath: options.db, configPath: config.path, configProblem: config.problem)
        }
        // The window's narrowest with the inspector up, as `window-check.sh`
        // measures it, so the default is a width the window can be: asked
        // for 1100, AppKit opened it at 1106 anyway, and every check "at the
        // default size" had run at a width nothing named.
        .defaultSize(width: 1106, height: 720)
        .commands {
            ShellhandCommands(storePath: options.db, configPath: config.path)
        }
    }
}

/// What launching made of the settings file: where it is, and what was wrong
/// with it, if anything was.
///
/// **A settings file that could not be used was dropped without a word, in
/// every release up to 0.1.0.** The read was a `try?`, so a typo that broke
/// the YAML, a key that is not a setting and an option ssh would refuse all
/// left the app running without the file's ssh options and palettes, with
/// nothing anywhere to say so — undoing the very refusals `Config.parse`
/// exists to make. The window says it now.
nonisolated struct LaunchConfig: Equatable {
    /// The file read, the usual one when none was named, for Settings.
    var path: String
    /// What was wrong, ready to say, or nil when the file was used.
    var problem: String?

    /// Reads the file and applies it, keeping what went wrong rather than
    /// dropping it. A file with a problem applies nothing at all: `configure`
    /// throws before it sets anything.
    static func read(_ configPath: String) -> LaunchConfig {
        do {
            return LaunchConfig(path: try Core.configure(configPath: configPath).path)
        } catch {
            return LaunchConfig(
                path: Config.path(configPath),
                problem: "\(error.localizedDescription)\n\nNothing in it applies until it "
                    + "is fixed and Shellhand is opened again.")
        }
    }
}

/// Asks before quitting takes live sessions down with it.
///
/// Every window's sessions, not only the front one's, which is why `Sessions`
/// keeps a list of itself: quitting ends all of them, and this delegate has
/// no way into a window's state otherwise.
final class ShellhandAppDelegate: NSObject, NSApplicationDelegate {
    /// macOS's own window tabs, off before any window is made. Sessions are
    /// a strip inside the one window; left on, View offered Show Tab Bar and
    /// Show All Tabs, and Window offered Merge All Windows and a second Show
    /// Previous and Next Tab on ⇧⌘[ and ⇧⌘], the strip's own keys.
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let question = Self.question() else { return .terminateNow }
        return NSAlert(asking: question).runModal() == .alertFirstButtonReturn
            ? .terminateNow : .terminateCancel
    }

    /// What quitting would ask now, or nil to quit straight away.
    static func question(confirming: Bool = Closing.confirmsNow) -> Closing.Question? {
        Closing.question(
            .quitting, dropping: Sessions.inEveryWindow.map(Closing.Open.init),
            stopping: FilesWindowController.transfersStillToGo, confirming: confirming)
    }
}

/// What the run was asked for, read from the arguments LaunchServices passed.
struct LaunchOptions {
    var db: String
    /// The ssh options to read; empty means their usual place.
    var configPath = ""

    init(arguments: [String] = ProcessInfo.processInfo.arguments) {
        // The test bundle is hosted by this app, so running the suite launches
        // it — with no `--db`, that opened and migrated the real host list.
        // Nothing was lost, but a test run is not allowed anywhere near it.
        var db = LaunchOptions.underTest
            ? LaunchOptions.scratchStore : Store.defaultPath
        // The same for the config, and for a reason of the same size: its ssh
        // options become every connection's, so a run reading the real one
        // would take whatever the user wrote there — a `ProxyCommand` included
        // — into every connection the suite makes to its own `sshd`.
        var config = LaunchOptions.underTest ? LaunchOptions.scratchConfig : ""
        // Read through `LaunchFlags`, in `Core`, because `KnownHosts` reads
        // `--db` too — the host keys go beside the store — and `Core` cannot
        // reach up into here. Two readings of one command line would drift,
        // and the one that drifted would put the keys beside a store the
        // window never opened.
        if let given = LaunchFlags.value(of: "--db", in: arguments) { db = given }
        if let given = LaunchFlags.value(of: "--config", in: arguments) { config = given }
        self.db = db
        self.configPath = config
    }

    /// Whether the suite is running. The decision lives in `TestRun`, in
    /// `Core`, because `Core` redirects two files on the strength of it and
    /// cannot reach up into `App/` — and two copies of it would drift.
    static var underTest: Bool { TestRun.active }

    /// A store of this run's own, thrown away with the temporary directory.
    static var scratchStore: String { TestRun.store }

    /// A config of this run's own, beside the store. Nothing writes one, and
    /// a missing config reads as an empty one, so a run's ssh options are its
    /// own: none.
    static var scratchConfig: String { TestRun.config }
}

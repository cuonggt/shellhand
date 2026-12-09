import Foundation

/// Shellhand's own `known_hosts`, and the settings that point every `ssh` it
/// starts at it.
///
/// Left alone, ssh reads and writes `~/.ssh/known_hosts` — the same file your
/// own shell writes. So a machine trusted here was recorded in the file your
/// shell reads, and a machine reinstalled since was the same warning in two
/// places, each waiting for the other to be put right. This app keeps a file
/// of its own beside the store, and writes nowhere else.
///
/// **Seeded once from yours**, where ours is not there yet and yours is: the
/// machines your shell already trusts are not asked about again, and nothing
/// reads or writes yours after that one copy. Not under test, where yours is
/// the user's own and this suite's first rule is to stay out of `~/.ssh`.
///
/// **The path is quoted**, because ssh splits the value on whitespace and
/// this one holds `Application Support`. Unquoted it is two paths, the second
/// of them relative — and `ssh -G` prints the list space-separated, so it
/// reads back as exactly the one path it is not. Counted by overflowing ssh's
/// cap of 32 instead: seventeen quoted paths each holding a space are
/// seventeen entries, and the same seventeen unquoted are thirty-four, which
/// ssh refuses outright.
///
/// **`UpdateHostKeys` is asked for by name**, because naming the file turns
/// it off — *"enabled by default if the user has not overridden the default
/// UserKnownHostsFile setting"*. It is what learns a server's replacement
/// keys before the old ones go, so left off, a rotation every other client
/// took quietly would be this app's own alarm about a key that changed.
nonisolated enum KnownHosts {
    /// Where it lives when nothing says otherwise, beside the store.
    static var defaultPath: String {
        NSString(string: "~/Library/Application Support/Shellhand/known_hosts")
            .expandingTildeInPath
    }

    /// The file ssh would use left alone, and the one your own shell writes.
    static var yoursPath: String {
        NSString(string: "~/.ssh/known_hosts").expandingTildeInPath
    }

    /// The file for a launch given these arguments: **beside the store**
    /// `--db` names, where it names one, and otherwise where it lives when
    /// nothing says otherwise.
    ///
    /// **The keys follow the list**, at the owner's word (2026-12-09), after
    /// the walk after 0.8.0 found that they did not: a copy driven on a
    /// store of its own recorded host keys in the user's real file, and
    /// Settings ▸ General said so, naming the run's scratch paths for the
    /// host list and the settings file and the user's own for the host keys,
    /// three rows under one heading where one of them was theirs.
    ///
    /// **What it costs is less than it looked.** The worry was that anybody
    /// keeping a second list with `--db` would be asked about every machine
    /// again — but the file beside that store is seeded from
    /// `~/.ssh/known_hosts` exactly as a first run's is (`ready`), so a
    /// machine their shell already trusts is still not asked about. What is
    /// new is that a **drive** — `window-check.sh`, `readme-picture.sh`, a
    /// walk — now makes a `known_hosts` beside its scratch store and seeds
    /// it from the user's: a read of their file, never a write, and it goes
    /// with the scratch directory at the end of the run.
    ///
    /// A `--db` whose value is a bare filename names no folder, and that
    /// falls back rather than writing `known_hosts` into the process's
    /// working directory, which for a launched app is `/`.
    static func path(given arguments: [String]) -> String {
        guard let store = LaunchFlags.value(of: "--db", in: arguments) else { return defaultPath }
        let folder = NSString(string: store).deletingLastPathComponent
        guard !folder.isEmpty, folder != "/" else { return defaultPath }
        return NSString(string: folder).appendingPathComponent("known_hosts")
    }

    /// A run of the suite records keys somewhere else, as the store and both
    /// configs are sent elsewhere: the test bundle is hosted by the app, so
    /// a run that trusted a key would otherwise write the user's own file.
    /// Past that, the store a launch was told to open decides.
    static var pathInUse: String {
        TestRun.active ? TestRun.knownHosts : path(given: ProcessInfo.processInfo.arguments)
    }

    /// The `-o` settings: where the keys go, and that rotation still
    /// happens. They are the app's own default, so everything written
    /// against a machine comes first and ssh keeps that.
    static var options: [String] {
        _ = ready
        return ["-o", setting(path: pathInUse), "-o", "UpdateHostKeys=yes"]
    }

    /// What a path spells as a setting, so the quoting can be read back
    /// without anything being written.
    static func setting(path: String) -> String { "UserKnownHostsFile=\"" + path + "\"" }

    /// The folder made and the file seeded, once per process — a `static
    /// let` is computed once, and `options` is read for the command the
    /// editors draw as well, which would otherwise be a syscall a keystroke.
    ///
    /// ssh writes the file but not the folder it sits in, and a key it
    /// cannot write down is a machine asked about every single time.
    private static let ready: Bool = {
        let manager = FileManager.default
        let path = pathInUse
        try? manager.createDirectory(
            atPath: NSString(string: path).deletingLastPathComponent,
            withIntermediateDirectories: true)
        if seeds(ours: manager.fileExists(atPath: path),
                 yours: manager.fileExists(atPath: yoursPath), underTest: TestRun.active) {
            seed(from: yoursPath, to: path)
        }
        return true
    }()

    /// The copy itself, kept apart from where it reads and writes so that
    /// the suite can drive it with `~/.ssh` at neither end. A copy that
    /// fails leaves no file, which costs a question per machine and nothing
    /// else, so it is not worth saying anything about.
    @discardableResult
    static func seed(from yours: String, to ours: String) -> Bool {
        (try? FileManager.default.copyItem(atPath: yours, toPath: ours)) != nil
    }

    /// Whether ours is copied from yours: only where ours is not there yet
    /// and yours is — once, so the two go their own ways from then on — and
    /// **never under test**, where yours is the user's own file and this
    /// suite's first rule is to stay out of `~/.ssh`.
    static func seeds(ours: Bool, yours: Bool, underTest: Bool) -> Bool {
        !underTest && !ours && yours
    }
}

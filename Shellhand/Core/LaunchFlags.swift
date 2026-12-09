import Foundation

/// What a launch was told on its command line, read in `Core` as well as in
/// `App`.
///
/// `LaunchOptions` in `App/` is what the window reads, and it would be the
/// only reader but for one thing: the host keys go **beside the store**
/// (`KnownHosts.pathInUse`), and `Core` cannot reach up into `App/`. That is
/// the same reason `TestRun` lives down here rather than beside the launch
/// options — and the same reason this is one reading with two readers
/// instead of two readings that can drift.
nonisolated enum LaunchFlags {
    /// The value after `flag`; the **last**, where it is given more than
    /// once, which is what the launch options' own loop took by overwriting.
    /// Nil where the flag is absent, and nil where it ends the arguments
    /// with nothing after it — a `--db` with no path names no store.
    static func value(
        of flag: String, in arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> String? {
        var found: String?
        var i = 0
        while i < arguments.count {
            if arguments[i] == flag, i + 1 < arguments.count {
                found = arguments[i + 1]
                i += 1
            }
            i += 1
        }
        return found
    }
}

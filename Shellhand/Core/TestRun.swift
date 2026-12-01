import Foundation

/// Whether this process is a test run, and where its files go instead.
///
/// The test bundle is **hosted by the app**, so running the suite launches it
/// — and with nothing redirected that meant opening and migrating the real
/// host list. Four files and a folder now have to be sent somewhere else for
/// a run, each for a reason of its own size:
///
/// - the **store**, or a run edits the user's own list;
/// - this app's own **config**, whose ssh options become every connection's,
///   so a `ProxyCommand` written there would reach every connection the suite
///   makes to its own `sshd`;
/// - **ssh's config**, whose names now reach the resolver, so a `Host web`
///   somebody happens to have written would quietly change what a test about
///   a host called `web` sees;
/// - this app's own **known_hosts**, or a run that trusted a key would write
///   it into the user's own file — and the seed `KnownHosts` takes from
///   `~/.ssh/known_hosts` is left untaken, since that file is theirs;
/// - the SFTP window's **This Mac**, or a window a drive opens lists the real
///   home folder and puts up the privacy prompt.
///
/// It lives here rather than beside `LaunchOptions` because `Core` reads two
/// of these and cannot reach up into `App/` — and because one copy of the
/// decision is the point. `LaunchOptions` reads it from here.
///
/// Nothing writes the scratch config or the scratch ssh config, and both read
/// as empty when absent, so a run's ssh options and known names are its own:
/// none.
nonisolated enum TestRun {
    /// XCTest puts this in the environment of whatever hosts it, and an
    /// app-hosted bundle means that is this app.
    static var active: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || ProcessInfo.processInfo.environment["XCTestSessionIdentifier"] != nil
    }

    /// One directory per machine rather than per run, reused — which is why
    /// it is not litter when something goes looking for where the disk went.
    private static var directory: String {
        NSTemporaryDirectory() + "shellhand-under-test/"
    }

    static var store: String { directory + "shellhand.sqlite" }
    static var config: String { directory + "config.yaml" }
    static var sshConfig: String { directory + "ssh_config" }

    /// Where a run records host keys (`KnownHosts.pathInUse`).
    static var knownHosts: String { directory + "known_hosts" }

    /// What a run hands every `ssh` it starts, ahead of everything else: the
    /// config the resolver reads, or none where there is no such file, since
    /// ssh refuses a `-F` it cannot open. Left alone, ssh reads the user's
    /// own `~/.ssh/config` by itself, whatever the app reads — so a drive
    /// that connected from a scratch copy took their `Host *` along. ssh
    /// keeps the **last** `-F` it is given, so leading lets a caller's own,
    /// the suite's `-F /dev/null`, win. Nothing outside a test run.
    static var sshFixed: [String] {
        guard active else { return [] }
        return ["-F", FileManager.default.fileExists(atPath: sshConfig) ? sshConfig : "/dev/null"]
    }

    /// Where the SFTP window's This Mac opens: a folder of the run's own.
    /// The real home holds Desktop, Documents and Downloads, and listing it
    /// puts up macOS's privacy prompt whenever the build's signature is not
    /// the one macOS remembers — on the screen of whoever is at the Mac, for
    /// a window a drive opened.
    static var home: String {
        let path = directory + "home"
        // Made on first asking; a folder already there is no failure.
        try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        return path
    }
}

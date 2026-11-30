import Foundation
import Observation

/// The sync file, and the folder the user put it in.
///
/// Shellhand writes `shellhand-sync.yml` into a folder of the user's choosing
/// and folds it back in when it changes. **Which folder is their business**:
/// iCloud Drive, Dropbox, Syncthing, a git repository. There is no server
/// here, no account and nothing to configure beyond the path — the same
/// bargain the rest of the app makes with `ssh`.
///
/// What is in the file is `Portable` at version 6 and what to do about it is
/// `Syncing.fold`, both of which are checkable without a disk. This holds the
/// parts that need one: when to read, when to write, and how not to mistake
/// its own writing for somebody else's.
@Observable
@MainActor
final class SyncFolder {
    /// What the file is called inside whatever folder was chosen. Fixed, so
    /// two Macs pointed at one folder find each other without being told.
    static let filename = "shellhand-sync.yml"

    /// Where the folder is kept. Named like `libraryLayout`: renaming a
    /// stored key resets everybody's choice.
    private static let folderKey = "syncFolder"
    /// Whether this Mac has folded this folder in at least once, so the
    /// first fold — the only one that can merge two lists built apart — is
    /// the one that asks.
    private static let foldedKey = "syncFolded"

    /// One per store, because Settings and the host window are separate
    /// windows and both need the same one — Settings to choose the folder,
    /// the window to start it and to say the list changed.
    private static var instances: [String: SyncFolder] = [:]

    static func shared(for dbPath: String) -> SyncFolder {
        if let one = instances[dbPath] { return one }
        let one = SyncFolder(dbPath: dbPath)
        instances[dbPath] = one
        return one
    }

    let dbPath: String
    /// Where a host's, a group's or an identity's password is kept, so a
    /// test can file its own items somewhere unmistakable — as `HostStore`
    /// takes it, and for the same reason.
    var keychainService = Keychain.service
    /// Told to reread once a fold has written to the store. Set by whoever
    /// owns the list; nothing here reaches into a window.
    var reload: (@MainActor () async -> Void)?
    private let watcher = Watcher()
    private var pendingFold: Task<Void, Never>?
    private var pendingWrite: Task<Void, Never>?

    /// The file as this Mac last read or wrote it.
    ///
    /// **This is the loop guard.** Writing the file wakes our own watcher, and
    /// folding what we just wrote would write again. Comparing the text is
    /// exact where a timer is a guess: the store's own watcher closes that
    /// window with 400 milliseconds, which is a guess that happens to hold.
    private var lastSeen: String?

    private(set) var lastError: String?
    /// What the last fold came to, for the pane to show.
    private(set) var lastSummary: String?
    private(set) var lastSynced: Date?
    private(set) var working = false
    /// A fold waiting to be looked at: the first one on a Mac that already
    /// has a list of its own.
    private(set) var pending: SyncReport?
    /// The folder `pending` is about, which is not yet the chosen one.
    private(set) var proposed: String?

    private init(dbPath: String) {
        self.dbPath = dbPath
    }

    // MARK: where it is

    /// The chosen folder, or empty for off.
    ///
    /// Held here and written to the preferences **only outside a test run**.
    /// `UserDefaults` is keyed by the bundle id rather than by `--db`, so a
    /// run that persisted this would set the user's own choice — and one that
    /// read it would fold the user's own sync file into a scratch store. The
    /// store, both configs and This Mac are all sent elsewhere for a run for
    /// the same reason. Kept in memory rather than refused outright, so the
    /// suite can still drive a folder of its own.
    var folder: String {
        get { chosen ?? remembered(Self.folderKey) }
        set {
            chosen = newValue
            guard persists else { return }
            UserDefaults.standard.set(newValue, forKey: Self.folderKey)
        }
    }

    private var chosen: String?

    var on: Bool { !folder.isEmpty }

    var path: String {
        folder.isEmpty ? "" : (folder as NSString).appendingPathComponent(Self.filename)
    }

    /// Whether this Mac has folded before, kept the same way and for the
    /// same reason.
    private var folded: Bool?

    private var foldedOnce: Bool {
        get { folded ?? !remembered(Self.foldedKey).isEmpty }
        set {
            folded = newValue
            guard persists else { return }
            UserDefaults.standard.set(newValue ? "yes" : "", forKey: Self.foldedKey)
        }
    }

    /// What is stored for this key, or nothing where the preference is not
    /// this store's to read.
    ///
    /// **Only the real list syncs.** `UserDefaults` is keyed by the bundle id
    /// rather than by `--db`, so a copy opened on another store would read
    /// the folder chosen for the real one, fold the user's sync file into the
    /// scratch list, and then **write that list back out** — the seeded hosts
    /// of a drive, or whatever `--db` was pointed at, landing in the list
    /// their other Mac reads. `window-check.sh` launches a real app with
    /// `--db`, so this is not a hypothetical.
    ///
    /// A folder set in memory still counts, which is what lets the suite
    /// drive a folder of its own and what makes choosing one in Settings take
    /// effect at once.
    private func remembered(_ key: String) -> String {
        guard !TestRun.active, dbPath == Store.defaultPath else { return "" }
        return UserDefaults.standard.string(forKey: key) ?? ""
    }

    /// Whether what is chosen here is worth remembering past this launch.
    private var persists: Bool { !TestRun.active && dbPath == Store.defaultPath }

    // MARK: turning it on

    /// Offers a folder. Where this Mac has a list already and has never
    /// folded before, what the fold would do is handed back to be looked at
    /// rather than done: two lists built apart meet exactly once, and that is
    /// the moment a host can be lost.
    func propose(folder: String) async {
        proposed = folder
        pending = nil
        lastError = nil
        let file = (folder as NSString).appendingPathComponent(Self.filename)
        guard FileManager.default.fileExists(atPath: file) else {
            // Nothing there yet: this Mac is the first, so there is nothing
            // to look at and nothing it can lose.
            accept(folder)
            return
        }
        guard !foldedOnce else {
            accept(folder)
            return
        }
        guard let text = read(file) else { return }
        working = true
        defer { working = false }
        do {
            // Nothing here yet means nothing to lose, so there is nothing
            // worth stopping to look at.
            let here = try await Core.shared.snapshot(db: dbPath)
            guard !here.hosts.isEmpty || !here.groups.isEmpty || !here.identities.isEmpty else {
                accept(folder)
                return
            }
            pending = try await Core.shared.syncPlan(db: dbPath, text: text)
        } catch {
            lastError = error.localizedDescription
            proposed = nil
        }
    }

    /// Goes ahead with the folder last proposed. `accept` starts it, which
    /// folds, writes and watches — a fold of its own here would race that
    /// one, both reading the same text before either had recorded it.
    func confirm() {
        guard let folder = proposed else { return }
        accept(folder)
    }

    /// Leaves it off, and forgets what was proposed.
    func cancel() {
        proposed = nil
        pending = nil
    }

    private func accept(_ folder: String) {
        self.folder = folder
        pending = nil
        proposed = nil
        lastSeen = nil
        Task { @MainActor in await start() }
    }

    /// Stops syncing and forgets the folder. The file is left where it is:
    /// deleting somebody's list because they turned a switch off is not this
    /// app's call.
    func turnOff() {
        watcher.cancel()
        pendingFold?.cancel()
        pendingWrite?.cancel()
        folder = ""
        lastSeen = nil
        lastSummary = nil
        lastSynced = nil
        lastError = nil
    }

    // MARK: running

    /// Folds whatever is there, writes this Mac's own, and watches from then
    /// on. Called when the window comes up and whenever the folder changes.
    ///
    /// **Awaitable, and the watcher is up before it returns.** Left as a
    /// `Task` that returned at once there was a window between folding and
    /// watching in which a change to the file was simply missed — until
    /// whatever changed it next. The window's own `.task` is async anyway,
    /// so nothing was bought by not waiting.
    func start() async {
        guard on else { return }
        await fold()
        await write()
        watch()
    }

    /// Reads the file and folds it in.
    func fold() async {
        guard on, let text = read(path) else { return }
        guard text != lastSeen else { return }
        working = true
        defer { working = false }
        let db = dbPath
        do {
            // The dry run first, for the adoptions alone: a host both Macs
            // hold under ids of their own keeps its password under its id, so
            // the keychain item has to move before the row does. Keychain
            // first is the rule every write of a password here keeps, or the
            // list claims one the keychain cannot give.
            let looked = try await Core.shared.syncPlan(db: db, text: text)
            let failed = move(looked.adopted)
            let report = try await Core.shared.foldSyncFile(
                db: db, text: text, withoutPassword: failed)
            lastSeen = text
            lastSynced = Date()
            lastSummary = report.summary
            lastError = nil
            foldedOnce = true
            await reload?()
        } catch {
            // A file half written by whatever syncs the folder reads as
            // broken YAML. Said rather than dropped, and the next change
            // tries again.
            lastError = error.localizedDescription
        }
    }

    /// Writes this Mac's list out, where it differs from what is there.
    func write() async {
        guard on else { return }
        let db = dbPath
        do {
            let text = try await Core.shared.syncFile(db: db)
            guard text != lastSeen else { return }
            let folder = folder
            try FileManager.default.createDirectory(
                atPath: folder, withIntermediateDirectories: true)
            try text.write(toFile: path, atomically: true, encoding: .utf8)
            lastSeen = text
            lastSynced = Date()
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// The list changed here, so the file should say so — after a moment, in
    /// case more is coming.
    func listChanged() {
        guard on else { return }
        pendingWrite?.cancel()
        pendingWrite = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            await write()
        }
    }

    // MARK: watching

    /// Watches the **folder**, not the file.
    ///
    /// Whatever syncs the folder usually lands a new copy by renaming it into
    /// place, which a descriptor on the old file sees as a delete and then
    /// never hears from again. A descriptor on the folder outlives every one
    /// of those.
    private func watch() {
        guard on, watcher.source == nil else { return }
        // O_CLOEXEC, like the store's: this is held for the app's whole life,
        // and SwiftTerm forks without closing anything, so every terminal's
        // `ssh` would otherwise carry a descriptor on the sync folder.
        let descriptor = Darwin.open(folder, O_EVTONLY | O_CLOEXEC)
        guard descriptor >= 0 else {
            lastError = "Shellhand cannot watch \(folder)."
            return
        }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .rename, .delete], queue: .main)
        source.setEventHandler { [weak self] in
            Task { @MainActor in self?.foldSoon() }
        }
        source.setCancelHandler { Darwin.close(descriptor) }
        source.resume()
        watcher.source = source
    }

    /// Coalesces the flurry of events one write produces. A fold writes to
    /// the store, so this must not land while a list is drawing either: the
    /// sleep is what keeps it off the frame that asked for it.
    private func foldSoon() {
        pendingFold?.cancel()
        pendingFold = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            await fold()
            await write()
        }
    }

    deinit { watcher.cancel() }

    /// A cancellable the deinit, which is nonisolated, can reach.
    nonisolated private final class Watcher: @unchecked Sendable {
        var source: DispatchSourceFileSystemObject?
        func cancel() {
            source?.cancel()
            source = nil
        }
    }

    // MARK: the keychain

    /// Moves each adopted record's password to its new id, and says which
    /// could not be moved.
    ///
    /// A record with no password is nothing to do. One whose item will not
    /// copy is reported rather than guessed at, and its flag is then cleared
    /// with the fold — a list that claims a password the keychain cannot give
    /// sends a tab to type nothing and an sftp child to wait for it.
    private func move(_ adopted: [Syncing.Adoption]) -> Set<String> {
        var failed: Set<String> = []
        for move in adopted where move.hasPassword {
            let from = move.kind.account(move.from)
            let to = move.kind.account(move.to)
            do {
                guard let password = try Keychain.password(
                    for: from, service: keychainService)
                else {
                    failed.insert(move.to)
                    continue
                }
                try Keychain.save(password, for: to, service: keychainService)
                try? Keychain.remove(from, service: keychainService)
            } catch {
                failed.insert(move.to)
            }
        }
        return failed
    }

    // MARK: reading

    /// The file, or nothing where it is not there — which is not a failure:
    /// the other Mac may not have written yet.
    private func read(_ path: String) -> String? {
        guard !path.isEmpty, FileManager.default.fileExists(atPath: path) else { return nil }
        do {
            return try String(contentsOfFile: path, encoding: .utf8)
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }
}

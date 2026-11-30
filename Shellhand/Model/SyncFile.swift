import AppKit
import Foundation
import Observation

/// Where the sync file lives.
///
/// Two places, one at a time. A **folder** is carried by something else —
/// iCloud Drive, Dropbox, Syncthing, a repository — and is watched, so a
/// change arrives the moment it lands. A **host** is one of the user's own
/// machines, reached over the SFTP this app already speaks: no third party at
/// all, at the cost of having to be asked rather than watched.
nonisolated enum SyncPlace: Equatable, Sendable {
    case nowhere
    case folder(String)
    case host(id: String, path: String)

    var isOn: Bool { self != .nowhere }
}

/// The sync file, wherever it is kept.
///
/// What is **in** the file is `Portable` at version 6 and what to do about it
/// is `Syncing.fold`, both of which are checkable without a disk or a
/// connection. This holds the parts that need one: when to read, when to
/// write, and how not to mistake its own writing for somebody else's.
@Observable
@MainActor
final class SyncFile {
    /// What the file is called inside whatever folder was chosen, and the
    /// default name on a host. Fixed, so two Macs pointed at one place find
    /// each other without being told.
    /// `nonisolated`, because a test reaches it from outside the main actor
    /// — the rule every type the suite touches follows, and one nothing in
    /// the app notices until a test fails to compile.
    nonisolated static let filename = "shellhand-sync.yml"

    /// Where it goes on a host unless somebody says otherwise. A folder of
    /// this app's own rather than the home directory itself: a dotfile
    /// nobody put there is worse manners than a folder named after the app
    /// that made it.
    nonisolated static let defaultHostPath = ".shellhand/" + filename

    /// Named like `libraryLayout`: renaming a stored key resets everybody's
    /// choice.
    private static let folderKey = "syncFolder"
    private static let hostKey = "syncHost"
    private static let hostPathKey = "syncHostPath"
    private static let foldedKey = "syncFolded"

    /// How long after the last sync coming back to the app is worth another.
    ///
    /// A host is asked rather than watched, so coming back to this Mac is
    /// the moment to look — but switching apps happens all day, and a
    /// connection each time would be a connection all day. Five minutes is
    /// slow enough to be free and quick enough that a list edited on the
    /// other Mac over lunch is here when you sit down.
    private static let whenBack: TimeInterval = 300

    /// One per store, because Settings and the host window are separate
    /// windows and both need the same one.
    private static var instances: [String: SyncFile] = [:]

    static func shared(for dbPath: String) -> SyncFile {
        if let one = instances[dbPath] { return one }
        let one = SyncFile(dbPath: dbPath)
        instances[dbPath] = one
        return one
    }

    let dbPath: String
    /// Where a host's, a group's or an identity's password is kept, so a
    /// test can file its own items somewhere unmistakable.
    var keychainService = Keychain.service
    /// Told to reread once a fold has written to the store.
    var reload: (@MainActor () async -> Void)?
    /// Settings nothing may override, handed to every `ssh` this starts.
    /// The suite's seam, exactly as `Core.osOf` takes one.
    var fixed: [String] = []

    private let holder = Holder()
    private var pendingFold: Task<Void, Never>?

    /// The file as this Mac last read or wrote it.
    ///
    /// **This is the loop guard.** Writing wakes our own watcher, and folding
    /// what we just wrote would write again. Comparing the text is exact
    /// where a timer is a guess.
    private var lastSeen: String?

    private(set) var lastError: String?
    private(set) var lastSummary: String?
    private(set) var lastSynced: Date?
    private(set) var working = false
    /// A fold waiting to be looked at: the first one on a Mac that already
    /// has a list of its own.
    private(set) var pending: SyncReport?
    /// The place `pending` is about, which is not yet the chosen one.
    private(set) var proposed: SyncPlace?

    private init(dbPath: String) {
        self.dbPath = dbPath
    }

    // MARK: where it is

    /// Where the file is kept, or nowhere for off.
    ///
    /// Held here and written to the preferences **only for the real list**.
    /// `UserDefaults` is keyed by the bundle id and not by `--db`, so a copy
    /// opened on another store would otherwise read the place chosen for the
    /// real one, fold the user's file into the scratch list and write that
    /// list back out. A place set in memory still counts, which is what lets
    /// the suite drive one and what makes choosing one take effect at once.
    var place: SyncPlace {
        get {
            if let chosen { return chosen }
            let host = remembered(Self.hostKey)
            if !host.isEmpty {
                return .host(id: host, path: remembered(Self.hostPathKey))
            }
            let folder = remembered(Self.folderKey)
            return folder.isEmpty ? .nowhere : .folder(folder)
        }
        set {
            chosen = newValue
            guard persists else { return }
            let defaults = UserDefaults.standard
            switch newValue {
            case .nowhere:
                defaults.set("", forKey: Self.folderKey)
                defaults.set("", forKey: Self.hostKey)
            case .folder(let path):
                defaults.set(path, forKey: Self.folderKey)
                defaults.set("", forKey: Self.hostKey)
            case .host(let id, let path):
                defaults.set("", forKey: Self.folderKey)
                defaults.set(id, forKey: Self.hostKey)
                defaults.set(path, forKey: Self.hostPathKey)
            }
        }
    }

    private var chosen: SyncPlace?

    var on: Bool { place.isOn }

    /// The folder this is pointed at, or empty when it is not pointed at one.
    var folder: String {
        if case .folder(let path) = place { return path }
        return ""
    }

    /// The host this is pointed at and where on it, or nil for a folder.
    var host: (id: String, path: String)? {
        if case .host(let id, let path) = place { return (id, path) }
        return nil
    }

    /// Where the file is, said the way the pane shows it.
    var path: String {
        switch place {
        case .nowhere: ""
        case .folder(let folder): (folder as NSString).appendingPathComponent(Self.filename)
        case .host(_, let path): path.isEmpty ? Self.defaultHostPath : path
        }
    }

    private var folded: Bool?

    private var foldedOnce: Bool {
        get { folded ?? !remembered(Self.foldedKey).isEmpty }
        set {
            folded = newValue
            guard persists else { return }
            UserDefaults.standard.set(newValue ? "yes" : "", forKey: Self.foldedKey)
        }
    }

    private func remembered(_ key: String) -> String {
        guard !TestRun.active, dbPath == Store.defaultPath else { return "" }
        return UserDefaults.standard.string(forKey: key) ?? ""
    }

    private var persists: Bool { !TestRun.active && dbPath == Store.defaultPath }

    // MARK: turning it on

    /// Offers a place. Where this Mac has a list already and has never folded
    /// before, what the fold would do is handed back to be looked at rather
    /// than done: two lists built apart meet exactly once, and that is the
    /// moment a host can be lost.
    func propose(_ place: SyncPlace) async {
        proposed = place
        pending = nil
        lastError = nil
        working = true
        defer { working = false }
        guard let text = await read(from: place) else {
            // Nothing there yet: this Mac is the first, so there is nothing
            // to look at and nothing it can lose. A place that could not be
            // reached says so instead, and is not accepted.
            if lastError == nil { accept(place) } else { proposed = nil }
            return
        }
        guard !foldedOnce else {
            accept(place)
            return
        }
        do {
            // Nothing here yet means nothing to lose.
            let here = try await Core.shared.snapshot(db: dbPath)
            guard !here.hosts.isEmpty || !here.groups.isEmpty || !here.identities.isEmpty else {
                accept(place)
                return
            }
            pending = try await Core.shared.syncPlan(db: dbPath, text: text)
        } catch {
            lastError = error.localizedDescription
            proposed = nil
        }
    }

    /// Goes ahead with the place last proposed. `accept` starts it, which
    /// folds, writes and watches — a fold of its own here would race that
    /// one, both reading the same text before either had recorded it.
    func confirm() {
        guard let place = proposed else { return }
        accept(place)
    }

    /// Leaves it off, and forgets what was proposed.
    func cancel() {
        proposed = nil
        pending = nil
    }

    private func accept(_ place: SyncPlace) {
        self.place = place
        pending = nil
        proposed = nil
        lastSeen = nil
        Task { @MainActor in await start() }
    }

    /// Stops syncing and forgets where it was. The file is left where it is:
    /// deleting somebody's list because they turned a switch off is not this
    /// app's call.
    func turnOff() {
        holder.cancel()
        pendingFold?.cancel()
        place = .nowhere
        lastSeen = nil
        lastSummary = nil
        lastSynced = nil
        lastError = nil
    }

    // MARK: running

    /// Folds whatever is there, writes this Mac's own, and from then on
    /// watches — a folder through the file system, a host by being asked.
    ///
    /// **Awaitable, and watching before it returns.** Left as a `Task` that
    /// returned at once there was a window between folding and watching in
    /// which a change was simply missed.
    func start() async {
        guard on else { return }
        await fold()
        await write()
        watch()
    }

    /// Reads the file and folds it in.
    func fold() async {
        guard on, let text = await read(from: place) else { return }
        guard text != lastSeen else { return }
        working = true
        defer { working = false }
        let db = dbPath
        do {
            // The dry run first, for the adoptions alone: a host both Macs
            // hold under ids of their own keeps its password under its id, so
            // the keychain item has to move before the row does. Keychain
            // first is the rule every write of a password here keeps.
            let looked = try await Core.shared.syncPlan(db: db, text: text)
            let failed = move(looked.adopted)
            let report = try await Core.shared.foldSyncFile(
                db: db, text: text, withoutPassword: failed)
            // **The host this syncs through can itself be in the list being
            // synced** — it usually is, since it is one of your machines —
            // and the first fold may hand it the other Mac's id. Pointed at
            // the id it had, this would then be syncing through a record
            // that is gone, and every sync after it would fail with the
            // host no longer in the list. The adoption says where it went.
            if case .host(let id, let path) = place,
               let moved = looked.adopted.first(where: { $0.kind == .host && $0.from == id }) {
                place = .host(id: moved.to, path: path)
            }
            lastSeen = text
            lastSynced = Date()
            lastSummary = report.summary
            lastError = nil
            foldedOnce = true
            await reload?()
        } catch {
            // A file half written by whatever carries it reads as broken
            // YAML. Said rather than dropped, and the next change tries again.
            lastError = error.localizedDescription
        }
    }

    /// Writes this Mac's list out, where it differs from what is there.
    func write() async {
        guard on else { return }
        do {
            let text = try await Core.shared.syncFile(db: dbPath)
            guard text != lastSeen else { return }
            try await put(text, to: place)
            lastSeen = text
            lastSynced = Date()
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Reads and writes, now. What Sync Now presses, and what coming back to
    /// a Mac syncing through a host does.
    func syncNow() async {
        await fold()
        await write()
    }

    /// The list changed here, so the file should say so — after a moment, in
    /// case more is coming.
    ///
    /// It reads before it writes, even for a folder where the watcher would
    /// have said: a host is not watched at all, and reading first is what
    /// keeps this Mac from writing over a change the other one made while
    /// nobody was looking.
    func listChanged() {
        guard on else { return }
        soon()
    }

    // MARK: watching, or being asked

    /// A folder is watched. A host is **not**: there is nothing to watch
    /// short of a connection held open or a timer, and a list that changes a
    /// few times a day does not earn either. It is read when the app opens,
    /// when the list changes here, when somebody presses Sync Now, and when
    /// this Mac is come back to after `whenBack`.
    private func watch() {
        guard on else { return }
        if holder.active == nil { holder.active = activation() }
        guard case .folder(let folder) = place, holder.source == nil else { return }
        // O_CLOEXEC, like the store's: this is held for the app's whole life,
        // and SwiftTerm forks without closing anything, so every terminal's
        // `ssh` would otherwise carry a descriptor on the sync folder.
        //
        // The **folder**, not the file: whatever carries it lands a new copy
        // by renaming it into place, which a descriptor on the old file sees
        // as a delete and then never hears from again.
        let descriptor = Darwin.open(folder, O_EVTONLY | O_CLOEXEC)
        guard descriptor >= 0 else {
            lastError = "Shellhand cannot watch \(folder)."
            return
        }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .rename, .delete], queue: .main)
        source.setEventHandler { [weak self] in
            Task { @MainActor in self?.soon() }
        }
        source.setCancelHandler { Darwin.close(descriptor) }
        source.resume()
        holder.source = source
    }

    /// Coming back to this Mac is worth a look, where it has been a while.
    ///
    /// The token is kept and handed back in `deinit`: the centre holds the
    /// block until it is, and `weak self` only stops the object being pinned,
    /// not the block from piling up.
    private func activation() -> NSObjectProtocol {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.on else { return }
                if let last = self.lastSynced,
                   Date().timeIntervalSince(last) < Self.whenBack { return }
                await self.syncNow()
            }
        }
    }

    /// Coalesces the flurry of events one write produces.
    ///
    /// A fold writes to the store, and **writing to the store while a list is
    /// drawing crashes the table view reading it** — the sleep is what keeps
    /// it off the frame that asked for it.
    private func soon() {
        pendingFold?.cancel()
        pendingFold = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            await syncNow()
        }
    }

    deinit { holder.cancel() }

    /// The cancellables the deinit, which is nonisolated, can reach.
    nonisolated private final class Holder: @unchecked Sendable {
        var source: DispatchSourceFileSystemObject?
        var active: NSObjectProtocol?
        func cancel() {
            source?.cancel()
            source = nil
            if let active { NotificationCenter.default.removeObserver(active) }
            active = nil
        }
    }

    // MARK: the keychain

    /// Moves each adopted record's password to its new id, and says which
    /// could not be moved.
    ///
    /// One whose item will not copy is reported rather than guessed at, and
    /// its flag is then cleared with the fold — a list that claims a password
    /// the keychain cannot give sends a tab to type nothing and an sftp child
    /// to wait for it.
    private func move(_ adopted: [Syncing.Adoption]) -> Set<String> {
        var failed: Set<String> = []
        for move in adopted where move.hasPassword {
            let from = move.kind.account(move.from)
            let to = move.kind.account(move.to)
            do {
                guard let password = try Keychain.password(for: from, service: keychainService)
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

    // MARK: reading and writing, wherever it is

    /// The file, or nothing where it is not there — which is not a failure:
    /// the other Mac may not have written yet. A place that could not be
    /// reached at all is, and says so.
    private func read(from place: SyncPlace) async -> String? {
        switch place {
        case .nowhere:
            return nil
        case .folder(let folder):
            let at = (folder as NSString).appendingPathComponent(Self.filename)
            guard FileManager.default.fileExists(atPath: at) else { return nil }
            do {
                return try String(contentsOfFile: at, encoding: .utf8)
            } catch {
                lastError = error.localizedDescription
                return nil
            }
        case .host(let id, let path):
            do {
                return try await Core.shared.syncFileOn(
                    db: dbPath, hostID: id, path: path.isEmpty ? Self.defaultHostPath : path,
                    fixed: fixed)
            } catch {
                lastError = error.localizedDescription
                return nil
            }
        }
    }

    private func put(_ text: String, to place: SyncPlace) async throws {
        switch place {
        case .nowhere:
            return
        case .folder(let folder):
            try FileManager.default.createDirectory(
                atPath: folder, withIntermediateDirectories: true)
            try text.write(
                toFile: (folder as NSString).appendingPathComponent(Self.filename),
                atomically: true, encoding: .utf8)
        case .host(let id, let path):
            try await Core.shared.putSyncFileOn(
                db: dbPath, hostID: id, path: path.isEmpty ? Self.defaultHostPath : path,
                text: text, fixed: fixed)
        }
    }
}

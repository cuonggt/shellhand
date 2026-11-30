import Foundation

/// Folding one Mac's host list into another's through a file both can see.
///
/// The file is a `Portable.Document` at version 6 — the same thing an export
/// writes, plus an id and a stamp on every record and a list of what has been
/// deleted. The folder it sits in is the user's business: iCloud Drive,
/// Dropbox, Syncthing, a git repository. This app only reads it, writes it,
/// and works out what each change means.
///
/// **Matched by id, not by name.** That is the whole reason the sync file
/// carries ids where an export does not: by name a rename is a deletion and
/// an addition at once, so renaming a host on one Mac would leave two on the
/// other. The first fold between two Macs that each built a list of their own
/// has no ids in common, so a record whose id is unknown here falls back to
/// its name — and then **the file's id wins**, which is what makes the two
/// agree after one round rather than trading ids for ever.
///
/// Nothing here touches a disk or a store: it takes what both sides hold and
/// says what it would do. That is the shape `TransferQueue` and `Replacing`
/// have, for the same reason — a decision this consequential should be
/// checkable without a file, a connection or a window.
/// A record that says when somebody last changed it, so one rule can stamp
/// all three rather than three copies of it drifting apart.
nonisolated protocol Stamped {
    var revised: Int { get }
}

nonisolated extension Host: Stamped {}
nonisolated extension Group: Stamped {}
nonisolated extension Identity: Stamped {}

nonisolated enum Syncing {
    // MARK: what counts as an edit

    /// Whether these two differ in a way **somebody did**.
    ///
    /// `os`, `osSeen` and `osName` are the far end's answers rather than
    /// anything typed, and `revised` is the stamp itself. Counting them would
    /// make the once-a-day OS question an edit: every host would be re-stamped
    /// every day, win every fold, and rewrite the file each morning for
    /// nothing.
    ///
    /// **`hasPassword` is not counted either, and must not be.** It says that
    /// *this* Mac's keychain holds one, which is true here and false there:
    /// nothing about a password travels, not even that there is one, exactly
    /// as the export carries neither. A record arriving from the file keeps
    /// the flag this Mac already had (`Syncing.taking`), or the resolver
    /// would claim a password reaches a host whose keychain has nothing —
    /// and the rule that the list never claims one the keychain refused is
    /// the whole reason the flag is in the store at all. Typing a password
    /// in is therefore a purely local change: no stamp, and no file written.
    static func edited(_ a: Host, from b: Host) -> Bool {
        a.name != b.name || a.addr != b.addr || a.port != b.port || a.user != b.user
            || a.keyPath != b.keyPath || a.identityId != b.identityId
            || a.proxyJump != b.proxyJump
            || a.groupId != b.groupId || a.tags != b.tags || a.sshOptions != b.sshOptions
            || a.forwardAgent != b.forwardAgent || a.theme != b.theme
    }

    static func edited(_ a: Group, from b: Group) -> Bool {
        a.name != b.name || a.parentId != b.parentId || a.user != b.user
            || a.keyPath != b.keyPath || a.identityId != b.identityId
            || a.proxyJump != b.proxyJump
            || a.sshOptions != b.sshOptions || a.forwardAgent != b.forwardAgent
            || a.theme != b.theme
    }

    static func edited(_ a: Identity, from b: Identity) -> Bool {
        a.name != b.name || a.kind != b.kind || a.user != b.user || a.keyPath != b.keyPath
    }
}

// MARK: - the fold

/// A record a fold can match across Macs: it has an id, a name to fall back
/// on the first time, and a stamp. One rule then folds all three kinds rather
/// than three copies of it drifting apart.
nonisolated protocol Syncable: Stamped, Equatable, Sendable {
    var id: String { get set }
    var name: String { get }
    static var kind: Deletion.Kind { get }
    /// Whether this Mac's keychain holds a password filed under this
    /// record's id, so an adoption knows there is an item to move with the
    /// row. All three kinds can have one: a host's and a group's under
    /// `Keychain.account(host:)` and `(group:)`, an identity's under its
    /// bare id.
    var keepsPassword: Bool { get }
}

nonisolated extension Host: Syncable {
    static var kind: Deletion.Kind { .host }
    var keepsPassword: Bool { hasPassword }
}

nonisolated extension Group: Syncable {
    static var kind: Deletion.Kind { .group }
    var keepsPassword: Bool { hasPassword }
}

nonisolated extension Identity: Syncable {
    static var kind: Deletion.Kind { .identity }
    var keepsPassword: Bool { kind == .password }
}

nonisolated extension Syncing {
    /// A local record that turns out to be the file's, under another id.
    ///
    /// The first fold between two Macs that each built a list of their own
    /// has no ids in common, so a host both of them call `db-01` is two
    /// records with two ids. **The file's id wins**, and this is the rewrite
    /// that makes it so — once, after which the two agree. A rule that let
    /// each Mac keep its own would trade ids on every fold for ever.
    ///
    /// It carries a cost the rest of the fold does not: a host's or a group's
    /// password is in the keychain under its **id**
    /// (`Keychain.account(host:)`), so whatever applies this has to move the
    /// item as well as the row — keychain first, as everything that writes
    /// one does, or the list would claim a password the keychain cannot give.
    nonisolated struct Adoption: Sendable, Equatable {
        var kind: Deletion.Kind
        var from: String
        var to: String
        var name: String
        /// Whether this Mac holds a password for it, so the caller knows
        /// there is an item to move.
        var hasPassword = false
    }

    /// Everything a fold would do to this Mac.
    ///
    /// The records to write reuse `Portable.Plan`, so `Store.apply` is the
    /// one path that writes them — an import and a fold land through the same
    /// transaction rather than two that have to be kept in step.
    nonisolated struct Plan: Sendable {
        var write = Portable.Plan()
        /// Local ids to rewrite to the file's, before anything else.
        var adopt: [Adoption] = []
        /// What to delete here, because the file says it is gone.
        var remove: [Deletion] = []
        /// The file's tombstones this Mac has not got, so the next write
        /// carries them on to a third Mac that has yet to hear.
        var remember: [Deletion] = []
        /// Tombstones to drop: a record somebody edited after this Mac
        /// deleted it, so the deletion no longer stands.
        var forget: [String] = []
        var changes: [Change] = []

        var isEmpty: Bool {
            write.groups.isEmpty && write.hosts.isEmpty && write.identities.isEmpty
                && adopt.isEmpty && remove.isEmpty && remember.isEmpty && forget.isEmpty
        }

        /// What this fold comes to, in a line: what the pane says after it
        /// and what the first one asks about before it.
        ///
        /// Its own words rather than `MergeResult.plan`'s, which says "Would
        /// add" — an import is something somebody pressed, and a fold is
        /// something that happened.
        var summary: String {
            var doing: [String] = []
            let added = changes.count { $0.action == "add" }
            let updated = changes.count { $0.action == "update" }
            if added > 0 { doing.append("\(added) added") }
            if updated > 0 { doing.append("\(updated) changed") }
            if !remove.isEmpty { doing.append("\(remove.count) deleted") }
            return doing.isEmpty ? "Already up to date" : doing.joined(separator: ", ")
        }
    }

    /// What one fold of the file into this Mac's list comes to.
    ///
    /// Nothing is written here and nothing is read from a disk: hand it both
    /// sides and it says what it would do. Order matters only in that
    /// identities are folded before the groups that point at them and groups
    /// before the hosts they hold, so a pointer always has something to point
    /// at inside one plan.
    static func fold(
        _ file: Portable.Document, into snapshot: Snapshot, deleted: [Deletion],
        at now: Int = Store.now()
    ) throws -> Plan {
        guard file.version >= Portable.syncFrom else {
            throw PortableError(
                "this file says version \(file.version); a sync file is version "
                    + "\(Portable.syncFrom) or later. File ▸ Import… reads the older ones.")
        }
        try file.validate()
        let incoming = try incoming(file)
        var plan = Plan()

        let mine = Dictionary(deleted.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let theirs = Dictionary(file.deleted.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        let identities = fold(
            mine: snapshot.identities, theirs: incoming.identities,
            myTombstones: mine, theirTombstones: theirs,
            taking: { theirs, _ in theirs })
        let groups = fold(
            mine: snapshot.groups, theirs: incoming.groups,
            myTombstones: mine, theirTombstones: theirs,
            // **A password is this Mac's.** Nothing about one travels, so a
            // record arriving from the file says nothing about it and the
            // flag stays whatever is true here.
            taking: { theirs, mine in
                var out = theirs
                out.hasPassword = mine.hasPassword
                return out
            })
        let hosts = fold(
            mine: snapshot.hosts, theirs: incoming.hosts,
            myTombstones: mine, theirTombstones: theirs,
            // What the far end said it is, as well: `os`, `osSeen` and
            // `osName` are answers this Mac got from the machine itself, not
            // anything typed, so they are not the other Mac's to overwrite.
            taking: { theirs, mine in
                var out = theirs
                out.hasPassword = mine.hasPassword
                out.os = mine.os
                out.osSeen = mine.osSeen
                out.osName = mine.osName
                return out
            })

        plan.write.identities = identities.write
        plan.write.groups = groups.write
        plan.write.hosts = hosts.write
        plan.adopt = identities.adopt + groups.adopt + hosts.adopt
        plan.remove = identities.remove + groups.remove + hosts.remove
        plan.forget = identities.forget + groups.forget + hosts.forget
        plan.remember = file.deleted.filter { mine[$0.id] == nil && !plan.forget.contains($0.id) }

        // What the list will hold once this is applied, so nothing is left
        // pointing at a record that is gone. The same care `deleteGroup` and
        // `deleteIdentity` take in one transaction, for the same reason: a
        // host naming an identity nothing answers to resolves to nothing in
        // silence, which reads exactly like a host that inherits less.
        plan.changes = identities.changes + groups.changes + hosts.changes
        try settle(&plan, snapshot: snapshot)
        return plan
    }

    /// The document's records as this app's, with the names it uses resolved
    /// to the ids the file itself declares.
    ///
    /// A sync file names a group, a parent and an identity exactly as an
    /// export does — the two share one writer — and carries an id beside
    /// every record, so the names are resolved against the file's own tables
    /// rather than against this Mac's. A name nothing in the file answers to
    /// is a file that contradicts itself, and is refused whole.
    static func incoming(
        _ file: Portable.Document
    ) throws -> (identities: [Identity], groups: [Group], hosts: [Host]) {
        let identityID = Dictionary(
            file.identities.map { (Portable.key($0.name), $0.id) }, uniquingKeysWith: { a, _ in a })
        let groupID = Dictionary(
            file.groups.map { (Portable.key($0.name), $0.id) }, uniquingKeysWith: { a, _ in a })

        func pointed(at name: String, in table: [String: String], _ what: String) throws -> String {
            let name = name.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { return "" }
            guard let id = table[Portable.key(name)] else {
                throw PortableError("\(what) is not in this file")
            }
            return id
        }

        let identities = file.identities.map { input in
            var out = Identity()
            out.id = input.id
            out.revised = input.revised
            out.name = input.name
            out.kind = input.kind ?? .key
            out.user = input.user
            out.keyPath = input.keyPath
            return out
        }
        let groups = try file.groups.map { input in
            var out = Group()
            out.id = input.id
            out.revised = input.revised
            out.name = input.name
            out.parentId = try pointed(
                at: input.parent, in: groupID,
                "group \"\(input.name)\" names parent \"\(input.parent)\", which")
            out.user = input.user
            out.keyPath = input.keyPath
            out.identityId = try pointed(
                at: input.identity, in: identityID,
                "group \"\(input.name)\" names identity \"\(input.identity)\", which")
            out.proxyJump = input.jump
            out.sshOptions = input.options
            out.forwardAgent = input.forwardAgent
            out.theme = input.theme
            return out
        }
        let hosts = try file.hosts.map { input in
            var out = Host()
            out.id = input.id
            out.revised = input.revised
            out.name = input.name
            out.addr = input.addr
            out.port = input.port
            out.user = input.user
            out.keyPath = input.keyPath
            out.identityId = try pointed(
                at: input.identity, in: identityID,
                "host \"\(input.name)\" names identity \"\(input.identity)\", which")
            out.proxyJump = input.jump
            out.groupId = try pointed(
                at: input.group, in: groupID,
                "host \"\(input.name)\" names group \"\(input.group)\", which")
            out.tags = input.tags
            out.sshOptions = input.options
            out.forwardAgent = input.forwardAgent
            out.theme = input.theme
            return out
        }
        // Every record needs an id of its own: a version 6 file is written by
        // this app and always carries them, so one without is corrupt rather
        // than old, and two alike would make one record of two.
        let kinds: [(one: String, many: String, ids: [String])] = [
            ("an identity", "identities", identities.map { $0.id }),
            ("a group", "groups", groups.map { $0.id }),
            ("a host", "hosts", hosts.map { $0.id }),
        ]
        for kind in kinds {
            if kind.ids.contains(where: { $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                throw PortableError("\(kind.one) in this file has no id")
            }
            if Set(kind.ids).count != kind.ids.count {
                throw PortableError("two of this file's \(kind.many) share an id")
            }
        }
        return (identities, groups, hosts)
    }

    /// Leaves nothing pointing at a record that will not be there, and no
    /// group its own ancestor.
    ///
    /// A fold writes and deletes in one go, so a pointer can be left dangling
    /// by a deletion the other Mac made — a host filed in a group it removed,
    /// a group naming an identity it removed. `deleteGroup` and
    /// `deleteIdentity` take exactly this care inside their own transactions,
    /// and for the same reason: a host naming an identity nothing answers to
    /// resolves to nothing in silence, which reads like a host that simply
    /// inherits less, with nothing anywhere to notice.
    ///
    /// The loop guard is not optional. Every walk over the tree carries one
    /// because a group that became its own ancestor hangs the window, and a
    /// fold is the one place two Macs can build a loop neither of them has:
    /// move A under B here, B under A there.
    private static func settle(_ plan: inout Plan, snapshot: Snapshot) throws {
        let removed = Set(plan.remove.map(\.id))
        // **The whole list, pointers included.** Rewriting only each
        // record's own id left every pointer *at* an adopted record naming
        // an id nothing answered to, so this read them all as dangling and
        // cleared them — a host filed in Production came out filed nowhere,
        // over a row `Store.apply` had just put right.
        let mine = adopting(snapshot, plan.adopt)

        /// What the list holds once this plan is applied: what is here, then
        /// what the plan writes over it, then what it takes away.
        func settled<T: Syncable>(_ mine: [T], _ writing: [T]) -> [String: T] {
            var out: [String: T] = [:]
            for record in mine { out[record.id] = record }
            for record in writing { out[record.id] = record }
            for id in removed { out[id] = nil }
            return out
        }

        let identities = settled(mine.identities, plan.write.identities)
        var groups = settled(mine.groups, plan.write.groups)
        let hosts = settled(mine.hosts, plan.write.hosts)

        /// Adds a record to what the plan writes, or replaces what it already
        /// writes for it, so one record is never written twice.
        func writing<T: Syncable>(_ record: T, _ into: inout [T]) {
            if let at = into.firstIndex(where: { $0.id == record.id }) {
                into[at] = record
            } else {
                into.append(record)
            }
        }

        // A group whose parent is gone goes to the top, where `deleteGroup`
        // puts what it held.
        for (id, group) in groups where !group.parentId.isEmpty {
            guard groups[group.parentId] == nil else { continue }
            var out = group
            out.parentId = ""
            groups[id] = out
            writing(out, &plan.write.groups)
        }
        // Then the loop guard, over the tree as it will stand.
        for group in groups.values {
            var seen: Set<String> = [group.id]
            var parent = groups[group.id]?.parentId ?? ""
            while !parent.isEmpty {
                if seen.contains(parent) {
                    throw PortableError(
                        "this file would make group \"\(group.name)\" its own ancestor")
                }
                seen.insert(parent)
                parent = groups[parent]?.parentId ?? ""
            }
        }
        for group in groups.values where !group.identityId.isEmpty {
            guard identities[group.identityId] == nil else { continue }
            var out = group
            out.identityId = ""
            writing(out, &plan.write.groups)
        }
        for host in hosts.values {
            var out = host
            if !out.groupId.isEmpty, groups[out.groupId] == nil { out.groupId = "" }
            if !out.identityId.isEmpty, identities[out.identityId] == nil { out.identityId = "" }
            guard out != host else { continue }
            writing(out, &plan.write.hosts)
        }
    }

    /// This Mac's list as `Store.apply` will leave it once the adoptions are
    /// done: every adopted record under its new id, and everything that
    /// pointed at the old one pointing at the new.
    ///
    /// The same rewrites as the SQL in `Store.apply`, which is the point —
    /// what the rest of `settle` is measured against has to be the list that
    /// will really be there, not the one that is there now.
    static func adopting(_ snapshot: Snapshot, _ adopt: [Adoption]) -> Snapshot {
        guard !adopt.isEmpty else { return snapshot }
        func table(_ kind: Deletion.Kind) -> [String: String] {
            Dictionary(
                adopt.filter { $0.kind == kind }.map { ($0.from, $0.to) },
                uniquingKeysWith: { a, _ in a })
        }
        let hosts = table(.host)
        let groups = table(.group)
        let identities = table(.identity)

        var out = snapshot
        for at in out.identities.indices {
            if let now = identities[out.identities[at].id] { out.identities[at].id = now }
        }
        for at in out.groups.indices {
            if let now = groups[out.groups[at].id] { out.groups[at].id = now }
            if let now = groups[out.groups[at].parentId] { out.groups[at].parentId = now }
            if let now = identities[out.groups[at].identityId] {
                out.groups[at].identityId = now
            }
        }
        for at in out.hosts.indices {
            if let now = hosts[out.hosts[at].id] { out.hosts[at].id = now }
            if let now = groups[out.hosts[at].groupId] { out.hosts[at].groupId = now }
            if let now = identities[out.hosts[at].identityId] { out.hosts[at].identityId = now }
        }
        return out
    }

    /// One kind folded: what to write here, what to delete, what to adopt and
    /// which of this Mac's tombstones no longer stand.
    private static func fold<T: Syncable>(
        mine: [T], theirs: [T], myTombstones: [String: Deletion],
        theirTombstones: [String: Deletion], taking: (T, T) -> T
    ) -> Folded<T> {
        var out = Folded<T>()
        var byID = Dictionary(mine.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let inFile = Set(theirs.map(\.id))

        // **The first fold's one job.** A record whose id this Mac has never
        // seen may still be one it holds under an id of its own, from before
        // the two were ever folded together. Matched by name, and only where
        // exactly one record here carries that name and its own id is not in
        // the file as well — two hosts called `web` cannot say which is meant,
        // and a local id the file already lists is a different record.
        var names: [String: [T]] = [:]
        for record in mine where !inFile.contains(record.id) {
            names[Portable.key(record.name), default: []].append(record)
        }
        for their in theirs where byID[their.id] == nil && myTombstones[their.id] == nil {
            guard let candidates = names[Portable.key(their.name)], candidates.count == 1,
                  let ours = candidates.first
            else { continue }
            out.adopt.append(
                Adoption(
                    kind: T.kind, from: ours.id, to: their.id, name: ours.name,
                    hasPassword: ours.keepsPassword))
            var moved = ours
            moved.id = their.id
            byID[their.id] = moved
            byID[ours.id] = nil
            names[Portable.key(their.name)] = nil
        }

        for their in theirs {
            if let gone = myTombstones[their.id] {
                // Deleted here. It comes back only if somebody changed it
                // after that: a deletion must not beat a later edit, or the
                // last word would go to whoever deleted rather than whoever
                // acted last.
                if their.revised > gone.at {
                    out.write.append(their)
                    out.forget.append(their.id)
                    out.note(their.name, "added again elsewhere")
                }
                continue
            }
            guard let ours = byID[their.id] else {
                out.write.append(their)
                out.note(their.name, "add")
                continue
            }
            // Theirs on a tie as well as when it is newer. **Not "keep
            // mine"**: with seconds' resolution a tie happens, and two Macs
            // that each kept their own would never agree — the file would
            // flip between them for ever. Taking theirs settles it in one
            // round, and where the two are the same record it changes
            // nothing.
            guard their.revised >= ours.revised else { continue }
            let next = taking(their, ours)
            // **The stamp counts as a change**, which is why this is plain
            // inequality rather than `edited`: where the two records read
            // the same but theirs is stamped later, taking the content alone
            // would leave this Mac's stamp behind, and the next write would
            // hand the older one back. The file then flipped between the two
            // stamps on every fold, for ever, with nothing changing.
            guard next != ours else { continue }
            out.write.append(next)
            out.note(next.name, "update")
        }

        for ours in byID.values {
            guard !inFile.contains(ours.id) else { continue }
            guard let gone = theirTombstones[ours.id] else { continue }
            // Deleted on the other Mac. Kept here only if it was changed
            // after that, which then goes back out as an edit.
            if ours.revised > gone.at { continue }
            out.remove.append(
                Deletion(id: ours.id, kind: T.kind, name: ours.name, at: gone.at))
            out.note(ours.name, "delete")
        }
        return out
    }

    /// What one kind's fold came to, kept apart from the plan so the lines
    /// the pane shows can be written once at the end.
    private struct Folded<T: Syncable> {
        var write: [T] = []
        var remove: [Deletion] = []
        var adopt: [Adoption] = []
        var forget: [String] = []
        var changes: [Change] = []

        mutating func note(_ name: String, _ action: String) {
            changes.append(Change(kind: T.kind.rawValue, name: name, action: action))
        }
    }
}

/// What a fold came to, in the words the window needs and nothing more.
///
/// Apart from `Syncing.Plan`, which carries the records: this crosses from
/// the engine to the window, where only the lines and the adoptions matter —
/// the adoptions because a keychain item has to move with each of them, and
/// the keychain is the window's side of the house.
nonisolated struct SyncReport: Sendable {
    var summary = "Already up to date"
    var changes: [Change] = []
    var adopted: [Syncing.Adoption] = []
    var isEmpty = true
}

nonisolated extension Deletion.Kind {
    /// What a record of this kind files its password under in this Mac's
    /// keychain, so an adoption can move the item with the row.
    ///
    /// One place, because the three spellings differ: a host's and a group's
    /// say what they belong to and an identity's is its bare id, as it was
    /// before the other two existed.
    func account(_ id: String) -> String {
        switch self {
        case .host: Keychain.account(host: id)
        case .group: Keychain.account(group: id)
        case .identity: id
        }
    }
}

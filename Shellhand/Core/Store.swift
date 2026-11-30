import Foundation
import GRDB

/// Shellhand's own host list, in SQLite.
///
/// SQLite rather than a file this app encodes itself, because the list is
/// relational — hosts sit in groups, groups sit in groups — and because
/// deleting a group has to re-parent what was under it in the same breath
/// that removes it.
///
/// One connection is held open for the life of the process, which is what
/// makes a snapshot of a few hundred hosts a millisecond or two. Nothing
/// outside this app writes the file, so there is nobody to share it with.
nonisolated final class Store: Sendable {
    let path: String
    private let db: DatabaseQueue

    init(path: String) throws {
        self.path = path
        let folder = (path as NSString).deletingLastPathComponent
        if !folder.isEmpty {
            try FileManager.default.createDirectory(
                atPath: folder, withIntermediateDirectories: true)
        }
        var configuration = Configuration()
        configuration.foreignKeysEnabled = false
        db = try DatabaseQueue(path: path, configuration: configuration)
        try Store.migrator.migrate(db)
    }

    /// Where the list lives when nothing says otherwise.
    static var defaultPath: String {
        NSString(string: "~/Library/Application Support/Shellhand/shellhand.sqlite")
            .expandingTildeInPath
    }

    // MARK: the schema

    private static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        // `groups` is a keyword in SQLite's window-function grammar, so the
        // table is host_groups and the type is still Group.
        migrator.registerMigration("v1") { db in
            try db.create(table: "host_groups") { t in
                t.primaryKey("id", .text)
                t.column("name", .text).notNull().defaults(to: "")
                t.column("parentId", .text).notNull().defaults(to: "")
                t.column("user", .text).notNull().defaults(to: "")
                t.column("identity", .text).notNull().defaults(to: "")
                t.column("proxyJump", .text).notNull().defaults(to: "")
                t.column("credentialId", .text).notNull().defaults(to: "")
            }
            try db.create(table: "hosts") { t in
                t.primaryKey("id", .text)
                t.column("name", .text).notNull().defaults(to: "")
                t.column("addr", .text).notNull().defaults(to: "")
                t.column("port", .integer).notNull().defaults(to: 0)
                t.column("user", .text).notNull().defaults(to: "")
                t.column("identity", .text).notNull().defaults(to: "")
                t.column("proxyJump", .text).notNull().defaults(to: "")
                t.column("groupId", .text).notNull().defaults(to: "")
                t.column("credentialId", .text).notNull().defaults(to: "")
                // A JSON array. Tags are read with the host and never queried
                // on their own, so a table of their own would buy nothing.
                t.column("tags", .text).notNull().defaults(to: "[]")
            }
            try db.create(indexOn: "hosts", columns: ["groupId"])
            try db.create(table: "credentials") { t in
                t.primaryKey("id", .text)
                t.column("name", .text).notNull().defaults(to: "")
                t.column("kind", .text).notNull().defaults(to: "key")
                t.column("user", .text).notNull().defaults(to: "")
                t.column("identity", .text).notNull().defaults(to: "")
            }
            try db.create(table: "snippets") { t in
                t.primaryKey("id", .text)
                t.column("name", .text).notNull().defaults(to: "")
                t.column("script", .text).notNull().defaults(to: "")
            }
            try db.create(table: "forwards") { t in
                t.primaryKey("id", .text)
                t.column("hostId", .text).notNull().defaults(to: "")
                t.column("kind", .text).notNull().defaults(to: "local")
                t.column("listen", .text).notNull().defaults(to: "")
                t.column("listenPort", .integer).notNull().defaults(to: 0)
                t.column("dest", .text).notNull().defaults(to: "")
                t.column("destPort", .integer).notNull().defaults(to: 0)
            }
            try db.create(indexOn: "forwards", columns: ["hostId"])
        }
        // Settings a host or a group carries to ssh itself, rather than only
        // the ones the config gives every connection.
        migrator.registerMigration("v2") { db in
            for table in ["host_groups", "hosts"] {
                try db.alter(table: table) { t in
                    t.add(column: "sshOptions", .text).notNull().defaults(to: "[]")
                    // Null means "ask the group above".
                    t.add(column: "forwardAgent", .boolean)
                }
            }
        }
        // A palette, inherited like everything else a group hands down, so a
        // production machine can be told from a staging one before anything is
        // typed into it.
        migrator.registerMigration("v3") { db in
            for table in ["host_groups", "hosts"] {
                try db.alter(table: table) { t in
                    // Empty means "ask the group above"; a name nothing
                    // answers to falls back rather than blanking the terminal.
                    t.add(column: "theme", .text).notNull().defaults(to: "")
                }
            }
        }
        // A snippet, by name, run on connecting — inherited like the rest.
        migrator.registerMigration("v4") { db in
            for table in ["host_groups", "hosts"] {
                try db.alter(table: table) { t in
                    t.add(column: "startup", .text).notNull().defaults(to: "")
                }
            }
        }
        // The hosts a snippet is usually run on, so they do not have to be
        // picked out of the list every time.
        migrator.registerMigration("v5") { db in
            try db.alter(table: "snippets") { t in
                t.add(column: "targets", .text).notNull().defaults(to: "[]")
            }
        }
        // Port forwarding is gone. v1 is left as it was rather than edited:
        // migrations are append-only, and every store in existence has
        // already run it — rewriting history would leave those stores with a
        // table the migrator thinks it never made.
        migrator.registerMigration("v6") { db in
            try db.execute(sql: "DROP TABLE IF EXISTS forwards")
        }
        // Keys, credentials and snippets are gone, and the two tables and the
        // four columns go with them. Like v6 this is a migration of its own
        // rather than an edit to v1 and v4, which every store in existence
        // has already run. The columns are looked up before they are dropped:
        // an `ALTER TABLE … DROP COLUMN` for one that is not there throws, and
        // a store that cannot be opened is the whole host list lost.
        migrator.registerMigration("v7") { db in
            try db.execute(sql: "DROP TABLE IF EXISTS credentials")
            try db.execute(sql: "DROP TABLE IF EXISTS snippets")
            for table in ["host_groups", "hosts"] {
                let held = try String.fetchAll(
                    db, sql: "SELECT name FROM pragma_table_info(?)", arguments: [table])
                for column in ["credentialId", "startup"] where held.contains(column) {
                    try db.alter(table: table) { t in t.drop(column: column) }
                }
            }
        }
        // **Append-only, like every migration here.** Every store in
        // existence has already run v1, so adding this column there would
        // leave those stores holding one the migrator believes it made.
        migrator.registerMigration("v8") { db in
            let held = try String.fetchAll(
                db, sql: "SELECT name FROM pragma_table_info(?)", arguments: ["hosts"])
            if !held.contains("os") {
                try db.alter(table: "hosts") { t in
                    t.add(column: "os", .text).notNull().defaults(to: "")
                }
            }
        }
        // The third round of the same append-only rule. `osSeen` is when the
        // host was last asked what it is, which is what stops a host that
        // cannot answer being asked on every connect for ever.
        migrator.registerMigration("v9") { db in
            let held = try String.fetchAll(
                db, sql: "SELECT name FROM pragma_table_info(?)", arguments: ["hosts"])
            if !held.contains("osSeen") {
                try db.alter(table: "hosts") { t in
                    t.add(column: "osSeen", .double).notNull().defaults(to: 0)
                }
            }
        }
        // What the machine calls itself, beside the id that finds its mark.
        migrator.registerMigration("v10") { db in
            let held = try String.fetchAll(
                db, sql: "SELECT name FROM pragma_table_info(?)", arguments: ["hosts"])
            if !held.contains("osName") {
                try db.alter(table: "hosts") { t in
                    t.add(column: "osName", .text).notNull().defaults(to: "")
                }
            }
        }
        // A login written once and pointed at from many hosts and groups.
        // The pointer is a column on each, like every other inherited
        // setting; what it points at is a record of its own, since a login is
        // a thing and not a place.
        //
        // **The key path's column here is `keyPath`, where `hosts` and
        // `host_groups` call theirs `identity`.** Those two cannot be renamed
        // — every store in existence has them under that name — and a column
        // called `identity` on the `identities` table would mean the record's
        // own name. The hand-written row mappings at the foot of this file are
        // where the two spellings meet.
        //
        // Append-only, like every migration here: the columns are looked up
        // before they are added, since a store that cannot be opened is the
        // whole host list lost.
        migrator.registerMigration("v11") { db in
            try db.create(table: "identities") { t in
                t.primaryKey("id", .text)
                t.column("name", .text).notNull().defaults(to: "")
                t.column("user", .text).notNull().defaults(to: "")
                t.column("keyPath", .text).notNull().defaults(to: "")
            }
            for table in ["host_groups", "hosts"] {
                let held = try String.fetchAll(
                    db, sql: "SELECT name FROM pragma_table_info(?)", arguments: [table])
                if !held.contains("identityId") {
                    try db.alter(table: table) { t in
                        t.add(column: "identityId", .text).notNull().defaults(to: "")
                    }
                }
            }
            try db.create(indexOn: "hosts", columns: ["identityId"])
        }
        // How an identity proves who it is. A password is **not** here — it
        // goes to this Mac's keychain, filed under the identity's id — so
        // this column says only which kind it is, and an export carries the
        // kind and nothing else.
        migrator.registerMigration("v12") { db in
            let held = try String.fetchAll(
                db, sql: "SELECT name FROM pragma_table_info(?)", arguments: ["identities"])
            if !held.contains("kind") {
                try db.alter(table: "identities") { t in
                    t.add(column: "kind", .text).notNull().defaults(to: "key")
                }
            }
        }
        // Whether a host or a group keeps a password of its own, at the
        // owner's word (2026-11-08). The password is **not** here: it goes to
        // this Mac's keychain, under `Keychain.account(host:)` or
        // `(group:)`, and the export carries neither it nor this — a list
        // moved to another Mac arrives with no passwords in its keychain.
        migrator.registerMigration("v13") { db in
            for table in ["host_groups", "hosts"] {
                let held = try String.fetchAll(
                    db, sql: "SELECT name FROM pragma_table_info(?)", arguments: [table])
                if !held.contains("hasPassword") {
                    try db.alter(table: table) { t in
                        t.add(column: "hasPassword", .boolean).notNull().defaults(to: false)
                    }
                }
            }
        }
        // When each record was last changed **by somebody**, as whole seconds
        // since 1970, so two Macs folding one file into each other can say
        // which copy of a host is the newer one. Stamped by `save`, which is
        // every edit the window makes, and carried verbatim by `apply`,
        // which is how an import and a sync fold write — a record arriving
        // from the file keeps the stamp the other Mac gave it, or it would
        // look newer than its source and bounce straight back.
        //
        // Whole seconds, not a `Double` like `osSeen`: it goes into a YAML
        // file, where a float is a formatting question nobody needs, and two
        // edits inside one second on two Macs is not a case worth a decimal
        // point. `Syncing` breaks a tie by id so the outcome is still the
        // same on both.
        //
        // Zero for every record written before this, which reads as "older
        // than anything" — the first sync then takes the other Mac's copy of
        // a host both have. That is why the first fold shows its plan.
        migrator.registerMigration("v14") { db in
            for table in ["host_groups", "hosts", "identities"] {
                let held = try String.fetchAll(
                    db, sql: "SELECT name FROM pragma_table_info(?)", arguments: [table])
                if !held.contains("revised") {
                    try db.alter(table: table) { t in
                        t.add(column: "revised", .integer).notNull().defaults(to: 0)
                    }
                }
            }
        }
        // What this Mac has deleted, so a fold can tell a record somebody
        // removed from one a machine has not heard of yet. Without it the two
        // are the same thing — absent from the file — and a deletion could
        // never cross: the other Mac would read it as a host of its own and
        // hand it straight back.
        //
        // The name is kept for the report, not for matching: a tombstone
        // names an id, and ids are what a sync file carries.
        migrator.registerMigration("v15") { db in
            try db.create(table: "deletions", options: .ifNotExists) { t in
                t.primaryKey("id", .text)
                t.column("kind", .text).notNull().defaults(to: "host")
                t.column("name", .text).notNull().defaults(to: "")
                t.column("at", .integer).notNull().defaults(to: 0)
            }
        }
        return migrator
    }

    /// Now, as the stamp a record carries: whole seconds since 1970.
    static func now() -> Int { Int(Date().timeIntervalSince1970) }

    // MARK: reading

    /// The whole list in one go, which is how the window reads it: a few
    /// hundred hosts is nothing to SQLite, and a window that asked per row
    /// would ask a few hundred times.
    func snapshot() throws -> Snapshot {
        try db.read { db in
            Snapshot(
                groups: try Group.fetchAll(db),
                hosts: try Host.fetchAll(db),
                identities: try Identity.fetchAll(db))
        }
    }


    func host(_ id: String) throws -> Host? {
        try db.read { db in
            try Host.fetchOne(db, sql: "SELECT * FROM hosts WHERE id = ?", arguments: [id])
        }
    }

    /// What this Mac has deleted, newest first, for a sync file to carry.
    func deletions() throws -> [Deletion] {
        try db.read { db in
            try Deletion.fetchAll(db, sql: "SELECT * FROM deletions ORDER BY at DESC")
        }
    }

    // MARK: writing

    /// Saves a host, giving it an id if it arrived without one, and hands back
    /// what was written rather than what was asked for — the caller wants the
    /// id, and a trimmed name is the store's business.
    ///
    /// A rename takes the jump fields that named the host along
    /// (`Validation.renaming`), in the same transaction, so what follows is
    /// decided from the state it is written into.
    /// A host is stamped with `revised` only where somebody really changed
    /// it (`Syncing.edited`). The once-a-day OS question saves through here
    /// too, and a stamp on that would make every host look edited every day
    /// — winning every sync and rewriting the file each morning.
    @discardableResult
    func save(_ host: Host) throws -> Host {
        var out = host
        out.id = out.id.isEmpty ? Store.newID() : out.id
        out.name = out.name.trimmingCharacters(in: .whitespaces)
        try db.write { db in
            let was = try Host.fetchOne(
                db, sql: "SELECT * FROM hosts WHERE id = ?", arguments: [out.id])
            out.revised = Store.stamp(out, was, Syncing.edited)
            try out.upsert(db)
            guard let was, was.name != out.name else { return }
            // A rename follows into every jump field that named it, and each
            // record it moves is an edit of its own: another Mac has to hear
            // that its jump host is spelled differently now.
            let following = Validation.renaming(
                out, from: was.name, hosts: try Host.fetchAll(db), groups: try Group.fetchAll(db))
            let now = Store.now()
            for moved in following.hosts {
                var moved = moved
                moved.revised = now
                try moved.upsert(db)
            }
            for moved in following.groups {
                var moved = moved
                moved.revised = now
                try moved.upsert(db)
            }
        }
        return out
    }

    @discardableResult
    func save(_ group: Group) throws -> Group {
        var out = group
        out.id = out.id.isEmpty ? Store.newID() : out.id
        out.name = out.name.trimmingCharacters(in: .whitespaces)
        // A group that is its own parent would make the sidebar walk forever.
        if out.parentId == out.id { out.parentId = "" }
        try db.write { db in
            let was = try Group.fetchOne(
                db, sql: "SELECT * FROM host_groups WHERE id = ?", arguments: [out.id])
            out.revised = Store.stamp(out, was, Syncing.edited)
            try out.upsert(db)
        }
        return out
    }

    /// Saves an identity. Nothing follows a rename: hosts and groups point at
    /// one by id, so the name is free to change — which is the whole reason
    /// the pointer is an id and not a name.
    @discardableResult
    func save(_ identity: Identity) throws -> Identity {
        var out = identity
        out.id = out.id.isEmpty ? Store.newID() : out.id
        out.name = out.name.trimmingCharacters(in: .whitespaces)
        try db.write { db in
            let was = try Identity.fetchOne(
                db, sql: "SELECT * FROM identities WHERE id = ?", arguments: [out.id])
            out.revised = Store.stamp(out, was, Syncing.edited)
            try out.upsert(db)
        }
        return out
    }

    /// When a record being saved should say it changed: now where somebody
    /// changed it, and whatever it already carried where they did not.
    ///
    /// A record that is new is stamped, since arriving is a change. One whose
    /// stamp has never been set — every record written before v14 — is
    /// stamped on its first save, so the list fills in as it is used rather
    /// than all at once.
    private static func stamp<T: Stamped>(_ now: T, _ was: T?, _ edited: (T, T) -> Bool) -> Int {
        guard let was else { return Store.now() }
        if edited(now, was) { return Store.now() }
        return was.revised == 0 ? Store.now() : was.revised
    }

    func deleteHost(id: String) throws {
        try db.write { db in
            let name = try String.fetchOne(
                db, sql: "SELECT name FROM hosts WHERE id = ?", arguments: [id])
            guard let name else { return }
            try db.execute(sql: "DELETE FROM hosts WHERE id = ?", arguments: [id])
            try Deletion(id: id, kind: .host, name: name, at: Store.now()).upsert(db)
        }
    }

    /// Deleting an identity leaves nothing pointing at a record that is gone.
    ///
    /// One transaction, as `deleteGroup` is: a host left naming a deleted
    /// identity would resolve to nothing in silence, which looks exactly like
    /// a host that simply inherits less — the worst of the two outcomes,
    /// because there is nothing anywhere to notice.
    func deleteIdentity(id: String) throws {
        try db.write { db in
            let name = try String.fetchOne(
                db, sql: "SELECT name FROM identities WHERE id = ?", arguments: [id])
            guard let name else { return }
            // The cleared pointers are edits of their own, stamped so they
            // reach another Mac: a host left naming an identity that is gone
            // there would go on resolving to it.
            let now = Store.now()
            try db.execute(
                sql: "UPDATE hosts SET identityId = '', revised = ? WHERE identityId = ?",
                arguments: [now, id])
            try db.execute(
                sql: "UPDATE host_groups SET identityId = '', revised = ? WHERE identityId = ?",
                arguments: [now, id])
            try db.execute(sql: "DELETE FROM identities WHERE id = ?", arguments: [id])
            try Deletion(id: id, kind: .identity, name: name, at: now).upsert(db)
        }
    }

    /// Deleting a group hands what was under it to the group above, rather
    /// than deleting hosts somebody meant to keep or leaving them pointing at
    /// a group that is gone. One transaction, so what is re-parented is
    /// decided from the state it is written into.
    func deleteGroup(id: String) throws {
        try db.write { db in
            let was = try Group.fetchOne(
                db, sql: "SELECT * FROM host_groups WHERE id = ?", arguments: [id])
            guard let was else { return }
            let parent = was.parentId
            // Where what was beneath it lands is an edit of every record that
            // moves, stamped so the re-filing crosses with the deletion: a
            // Mac told only that the group is gone would leave its hosts
            // pointing at nothing.
            let now = Store.now()
            try db.execute(
                sql: "UPDATE host_groups SET parentId = ?, revised = ? WHERE parentId = ?",
                arguments: [parent, now, id])
            try db.execute(
                sql: "UPDATE hosts SET groupId = ?, revised = ? WHERE groupId = ?",
                arguments: [parent, now, id])
            try db.execute(sql: "DELETE FROM host_groups WHERE id = ?", arguments: [id])
            try Deletion(id: id, kind: .group, name: was.name, at: now).upsert(db)
        }
    }

    /// Writes everything an import planned, in one transaction: a document
    /// that fails half way through leaves the list as it was. The records
    /// arrive with their ids already decided, which is what lets the dry run
    /// be exactly this.
    func apply(_ plan: Portable.Plan) throws {
        try db.write { db in
            // Identities first: a host in the same plan may point at one, and
            // a pointer written before its record would be a dangling id for
            // as long as the transaction lasts.
            for identity in plan.identities { try identity.upsert(db) }
            for group in plan.groups { try group.upsert(db) }
            for host in plan.hosts { try host.upsert(db) }
        }
    }

    /// Writes a fold: ids adopted, records taken from the file, records the
    /// other Mac deleted, and the tombstone bookkeeping — one transaction, so
    /// a fold that fails half way leaves the list as it was.
    ///
    /// **Adoptions go first.** The records the plan writes already carry the
    /// file's ids, so the local rows have to be under those ids before
    /// anything is written over them, and everything pointing at the old id
    /// has to move with them.
    ///
    /// `withoutPassword` names records whose keychain item could not be moved
    /// to the new id. Their flag is cleared **last**, after the upserts that
    /// would otherwise set it back: a password that cannot be read is one the
    /// list must stop claiming, which is the rule every other write of it
    /// keeps.
    func apply(_ sync: Syncing.Plan, withoutPassword: Set<String> = []) throws {
        try db.write { db in
            for move in sync.adopt {
                switch move.kind {
                case .host:
                    try db.execute(
                        sql: "UPDATE hosts SET id = ? WHERE id = ?",
                        arguments: [move.to, move.from])
                case .group:
                    try db.execute(
                        sql: "UPDATE hosts SET groupId = ? WHERE groupId = ?",
                        arguments: [move.to, move.from])
                    try db.execute(
                        sql: "UPDATE host_groups SET parentId = ? WHERE parentId = ?",
                        arguments: [move.to, move.from])
                    try db.execute(
                        sql: "UPDATE host_groups SET id = ? WHERE id = ?",
                        arguments: [move.to, move.from])
                case .identity:
                    try db.execute(
                        sql: "UPDATE hosts SET identityId = ? WHERE identityId = ?",
                        arguments: [move.to, move.from])
                    try db.execute(
                        sql: "UPDATE host_groups SET identityId = ? WHERE identityId = ?",
                        arguments: [move.to, move.from])
                    try db.execute(
                        sql: "UPDATE identities SET id = ? WHERE id = ?",
                        arguments: [move.to, move.from])
                }
            }
            // Identities before the groups that point at them and groups
            // before the hosts they hold, as `apply(_ plan:)` writes them.
            for identity in sync.write.identities { try identity.upsert(db) }
            for group in sync.write.groups { try group.upsert(db) }
            for host in sync.write.hosts { try host.upsert(db) }
            for gone in sync.remove {
                switch gone.kind {
                case .host:
                    try db.execute(sql: "DELETE FROM hosts WHERE id = ?", arguments: [gone.id])
                case .group:
                    try db.execute(
                        sql: "DELETE FROM host_groups WHERE id = ?", arguments: [gone.id])
                case .identity:
                    try db.execute(
                        sql: "DELETE FROM identities WHERE id = ?", arguments: [gone.id])
                }
            }
            // Kept so the next write carries them to a third Mac.
            for gone in sync.remember { try gone.upsert(db) }
            // A record somebody changed after this Mac deleted it: the
            // deletion no longer stands, and a tombstone left behind would
            // delete it again on the next fold.
            for id in sync.forget {
                try db.execute(sql: "DELETE FROM deletions WHERE id = ?", arguments: [id])
            }
            for id in withoutPassword {
                try db.execute(
                    sql: "UPDATE hosts SET hasPassword = 0 WHERE id = ?", arguments: [id])
                try db.execute(
                    sql: "UPDATE host_groups SET hasPassword = 0 WHERE id = ?", arguments: [id])
            }
        }
    }

    /// Short and random. Ids never leave this app — an export names hosts by
    /// name — so they only have to be unique here.
    static func newID() -> String {
        UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(16).lowercased()
    }
}

// MARK: - the records
//
// Mapped by hand rather than by Codable: `Host.effective` is worked out by the
// resolver and belongs to no column, and `tags` is JSON in one. Each extension
// is `nonisolated` as a whole, not member by member: Swift 6.2 puts a
// conformance declared in an extension that is not on the main actor, and a
// database read, which runs off it, then cannot use the record at all.

nonisolated extension Group: FetchableRecord, PersistableRecord {
    static var databaseTableName: String { "host_groups" }

    init(row: Row) {
        self.init()
        id = row["id"]
        name = row["name"]
        parentId = row["parentId"]
        user = row["user"]
        keyPath = row["identity"]
        identityId = row["identityId"]
        hasPassword = row["hasPassword"]
        proxyJump = row["proxyJump"]
        sshOptions = Host.decodeTags(row["sshOptions"])
        forwardAgent = row["forwardAgent"]
        theme = row["theme"]
        revised = row["revised"]
    }

    func encode(to container: inout PersistenceContainer) {
        container["id"] = id
        container["name"] = name
        container["parentId"] = parentId
        container["user"] = user
        container["identity"] = keyPath
        container["identityId"] = identityId
        container["hasPassword"] = hasPassword
        container["proxyJump"] = proxyJump
        container["sshOptions"] = Host.encodeTags(sshOptions)
        container["forwardAgent"] = forwardAgent
        container["theme"] = theme
        container["revised"] = revised
    }
}

nonisolated extension Host: FetchableRecord, PersistableRecord {
    static var databaseTableName: String { "hosts" }

    init(row: Row) {
        self.init()
        id = row["id"]
        name = row["name"]
        addr = row["addr"]
        port = row["port"]
        user = row["user"]
        keyPath = row["identity"]
        identityId = row["identityId"]
        hasPassword = row["hasPassword"]
        proxyJump = row["proxyJump"]
        groupId = row["groupId"]
        tags = Host.decodeTags(row["tags"])
        sshOptions = Host.decodeTags(row["sshOptions"])
        forwardAgent = row["forwardAgent"]
        theme = row["theme"]
        os = row["os"]
        osSeen = row["osSeen"]
        osName = row["osName"]
        revised = row["revised"]
    }

    func encode(to container: inout PersistenceContainer) {
        container["id"] = id
        container["name"] = name
        container["addr"] = addr
        container["port"] = port
        container["user"] = user
        container["identity"] = keyPath
        container["identityId"] = identityId
        container["hasPassword"] = hasPassword
        container["proxyJump"] = proxyJump
        container["groupId"] = groupId
        container["tags"] = Host.encodeTags(tags)
        container["sshOptions"] = Host.encodeTags(sshOptions)
        container["forwardAgent"] = forwardAgent
        container["theme"] = theme
        // The third edit. Missing it is the recorded trap: the field reads and
        // writes as its default for ever, with no error anywhere.
        container["os"] = os
        container["osSeen"] = osSeen
        container["osName"] = osName
        container["revised"] = revised
    }

    /// A tag list that cannot be read is no tags, not a host that fails to
    /// load: the rest of the row is still worth having.
    static func decodeTags(_ raw: String?) -> [String] {
        guard let raw, let data = raw.data(using: .utf8),
              let tags = try? JSONDecoder().decode([String].self, from: data)
        else { return [] }
        return tags
    }

    static func encodeTags(_ tags: [String]) -> String {
        guard let data = try? JSONEncoder().encode(tags),
              let text = String(data: data, encoding: .utf8)
        else { return "[]" }
        return text
    }
}

// Its own table, so its key path keeps its own name. `hosts` and
// `host_groups` store theirs in a column called `identity`, which cannot be
// renamed; this one has no history to keep and says what it holds.
nonisolated extension Identity: FetchableRecord, PersistableRecord {
    static var databaseTableName: String { "identities" }

    init(row: Row) {
        self.init()
        id = row["id"]
        name = row["name"]
        // A kind nothing answers to reads as a key rather than failing the
        // row: a store written by something newer should cost at most the
        // wrong icon, never a list that will not load.
        kind = Identity.Kind(rawValue: row["kind"] ?? "") ?? .key
        user = row["user"]
        keyPath = row["keyPath"]
        revised = row["revised"]
    }

    func encode(to container: inout PersistenceContainer) {
        container["id"] = id
        container["name"] = name
        container["kind"] = kind.rawValue
        container["user"] = user
        container["keyPath"] = keyPath
        container["revised"] = revised
    }
}

// A tombstone. Mapped by hand like the rest, and for the same reason: the
// kind is an enum in one column.
nonisolated extension Deletion: FetchableRecord, PersistableRecord {
    static var databaseTableName: String { "deletions" }

    init(row: Row) {
        self.init()
        id = row["id"]
        kind = Deletion.Kind(rawValue: row["kind"] ?? "") ?? .host
        name = row["name"]
        at = row["at"]
    }

    func encode(to container: inout PersistenceContainer) {
        container["id"] = id
        container["kind"] = kind.rawValue
        container["name"] = name
        container["at"] = at
    }
}

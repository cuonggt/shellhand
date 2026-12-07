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
        // When each record was last changed by somebody, as whole seconds
        // since 1970. **It came in for syncing and nothing writes it now**:
        // two Macs folding one file needed to say which copy of a host was
        // the newer one, and that feature was taken out on 2026-12-06. The
        // column stays because migrations here are append-only — a store in
        // the wild has it, and dropping it would mean rewriting three tables
        // for a field nobody reads. Every row holds whatever it last held,
        // which is nought for anything written since.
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
        // What this Mac has deleted. **Empty, and written by nothing**, for
        // the reason above: a tombstone existed so a deletion could cross to
        // another Mac, since a record somebody removed and one a machine has
        // never heard of are both simply absent from a file. With syncing
        // gone there is nowhere for it to cross to, and the three deletes
        // stopped writing here on 2026-12-06. The table stays, unread.
        migrator.registerMigration("v15") { db in
            try db.create(table: "deletions", options: .ifNotExists) { t in
                t.primaryKey("id", .text)
                t.column("kind", .text).notNull().defaults(to: "host")
                t.column("name", .text).notNull().defaults(to: "")
                t.column("at", .integer).notNull().defaults(to: 0)
            }
        }
        // Snippets, and the one a host or a group runs on connecting, at the
        // owner's word (2026-12-07). The feature was built before the MVP cut
        // and taken out with keys and credentials; what comes back is the
        // list and the startup snippet, not the hosts a snippet remembered
        // running on.
        //
        // **The table is already there, and so are the rows.** v1 creates
        // `snippets` with these very three columns and v5 added `targets` to
        // it; migrations here are append-only, so the cut took the code and
        // left every row — which means anybody who wrote snippets before it
        // gets them back by this app simply reading its own store again.
        // `targets` stays, unread, as `revised` and `deletions` do.
        // `ifNotExists` is therefore belt and braces rather than the point.
        //
        // The pointer is `startupId` and holds an **id**, as `identityId`
        // does, so renaming a snippet takes nothing with it. `Snippets
        // .nothing` stands in it for a record that runs nothing under a group
        // that runs something — empty already means "ask above", so opting
        // out needed a word of its own, and no id can collide with it since
        // `newID` writes sixteen hex characters.
        //
        // **The old `startup` column holds a name**, which is how the cut
        // implementation pointed at one (v4), and it is translated here
        // rather than left behind: without this a store from 0.0.x would get
        // its snippets back with nothing attached to anything, which is worse
        // than either having them or not. In Swift rather than SQL so the
        // names are matched the way `Snippets.named` matches them — SQLite's
        // own `lower()` is ASCII-only. The column itself stays, unread, for
        // the reason every other dead column here does.
        migrator.registerMigration("v16") { db in
            try db.create(table: "snippets", options: .ifNotExists) { t in
                t.primaryKey("id", .text)
                t.column("name", .text).notNull().defaults(to: "")
                t.column("script", .text).notNull().defaults(to: "")
            }
            for table in ["host_groups", "hosts"] {
                let held = try String.fetchAll(
                    db, sql: "SELECT name FROM pragma_table_info(?)", arguments: [table])
                if !held.contains("startupId") {
                    try db.alter(table: table) { t in
                        t.add(column: "startupId", .text).notNull().defaults(to: "")
                    }
                }
            }
            try db.create(indexOn: "hosts", columns: ["startupId"])

            let snippets = try Snippet.fetchAll(db)
            for table in ["host_groups", "hosts"] {
                let held = try String.fetchAll(
                    db, sql: "SELECT name FROM pragma_table_info(?)", arguments: [table])
                guard held.contains("startup") else { continue }
                let rows = try Row.fetchAll(
                    db, sql: "SELECT id, startup FROM \(table) WHERE startup <> ''")
                for row in rows {
                    let id: String = row["id"]
                    let said: String = row["startup"]
                    let now = Snippets.translate(startup: said, among: snippets)
                    guard !now.isEmpty else { continue }
                    try db.execute(
                        sql: "UPDATE \(table) SET startupId = ? WHERE id = ?",
                        arguments: [now, id])
                }
            }
        }
        // How a host or a group proves who it is, at the owner's word
        // (2026-12-07): a key on disk or a password, never both. The same
        // column an identity has had since v12, in the same words and with
        // the same default — so every record written before this reads as
        // `key`, which is what nearly all of them meant.
        //
        // **The password column stays whatever this says.** `hasPassword`
        // records that the keychain holds one, not that it is in use, so
        // switching to a key and back finds it again — the rule
        // `Identity.keyGiven` already keeps for the key path.
        migrator.registerMigration("v17") { db in
            for table in ["host_groups", "hosts"] {
                let held = try String.fetchAll(
                    db, sql: "SELECT name FROM pragma_table_info(?)", arguments: [table])
                if !held.contains("logsInWith") {
                    try db.alter(table: table) { t in
                        t.add(column: "logsInWith", .text).notNull().defaults(to: "key")
                    }
                }
                // **Backfilled, or an upgrade stops using somebody's
                // password.** Before this column both a key and a password
                // reached a connection and ssh tried them in turn, so a
                // record whose only credential was a password worked — and
                // defaulting it to `key` would have made it hand on nothing
                // at all, which reads as "Permission denied" and nothing
                // anywhere would say why.
                //
                // A record with **both** keeps `key`: that is the one ssh
                // tried first, so it is the one that was working. A record
                // with only a password is the case this has to catch. The key
                // column is `identity`, as every store in existence spells
                // it.
                try db.execute(sql: """
                    UPDATE \(table) SET logsInWith = 'password'
                    WHERE hasPassword AND trim(identity) = ''
                    """)
            }
        }
        return migrator
    }


    // MARK: reading

    /// The whole list in one go, which is how the window reads it: a few
    /// hundred hosts is nothing to SQLite, and a window that asked per row
    /// would ask a few hundred times.
    func snapshot() throws -> Snapshot {
        try db.read { db in
            Snapshot(
                groups: try Group.fetchAll(db),
                hosts: try Host.fetchAll(db),
                identities: try Identity.fetchAll(db),
                snippets: try Snippet.fetchAll(db))
        }
    }


    func host(_ id: String) throws -> Host? {
        try db.read { db in
            try Host.fetchOne(db, sql: "SELECT * FROM hosts WHERE id = ?", arguments: [id])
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
    @discardableResult
    func save(_ host: Host) throws -> Host {
        var out = host
        out.id = out.id.isEmpty ? Store.newID() : out.id
        out.name = out.name.trimmingCharacters(in: .whitespaces)
        try db.write { db in
            let was = try Host.fetchOne(
                db, sql: "SELECT * FROM hosts WHERE id = ?", arguments: [out.id])
            try out.upsert(db)
            guard let was, was.name != out.name else { return }
            // A rename follows into every jump field that named it.
            let following = Validation.renaming(
                out, from: was.name, hosts: try Host.fetchAll(db), groups: try Group.fetchAll(db))
            for moved in following.hosts { try moved.upsert(db) }
            for moved in following.groups { try moved.upsert(db) }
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
        try db.write { db in try out.upsert(db) }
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
        try db.write { db in try out.upsert(db) }
        return out
    }

    /// Saves a snippet, giving it an id if it arrived without one, as the
    /// identity above it is saved and for the same reason: what points at it
    /// points by id, so the caller needs the one it was written under.
    @discardableResult
    func save(_ snippet: Snippet) throws -> Snippet {
        var out = snippet
        out.id = out.id.isEmpty ? Store.newID() : out.id
        out.name = out.name.trimmingCharacters(in: .whitespaces)
        try db.write { db in try out.upsert(db) }
        return out
    }

    func deleteHost(id: String) throws {
        try db.write { db in
            try db.execute(sql: "DELETE FROM hosts WHERE id = ?", arguments: [id])
        }
    }

    /// Deleting a snippet leaves nothing pointing at a record that is gone,
    /// in one transaction, exactly as `deleteIdentity` does.
    ///
    /// **The opt-out is left alone.** `Snippets.nothing` is not an id and
    /// names no snippet, so a host that says it runs nothing goes on saying
    /// it: matching on the id being deleted and not on "anything set" is what
    /// keeps the two apart.
    func deleteSnippet(id: String) throws {
        try db.write { db in
            try db.execute(
                sql: "UPDATE hosts SET startupId = '' WHERE startupId = ?", arguments: [id])
            try db.execute(
                sql: "UPDATE host_groups SET startupId = '' WHERE startupId = ?",
                arguments: [id])
            try db.execute(sql: "DELETE FROM snippets WHERE id = ?", arguments: [id])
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
            try db.execute(
                sql: "UPDATE hosts SET identityId = '' WHERE identityId = ?", arguments: [id])
            try db.execute(
                sql: "UPDATE host_groups SET identityId = '' WHERE identityId = ?",
                arguments: [id])
            try db.execute(sql: "DELETE FROM identities WHERE id = ?", arguments: [id])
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
            try db.execute(
                sql: "UPDATE host_groups SET parentId = ? WHERE parentId = ?",
                arguments: [parent, id])
            try db.execute(
                sql: "UPDATE hosts SET groupId = ? WHERE groupId = ?", arguments: [parent, id])
            try db.execute(sql: "DELETE FROM host_groups WHERE id = ?", arguments: [id])
        }
    }

    /// Writes everything an import planned, in one transaction: a document
    /// that fails half way through leaves the list as it was. The records
    /// arrive with their ids already decided, which is what lets the dry run
    /// be exactly this.
    func apply(_ plan: Portable.Plan) throws {
        try db.write { db in
            // Identities and snippets first: a host or a group in the same
            // plan may point at either, and a pointer written before its
            // record would be a dangling id for as long as the transaction
            // lasts.
            for identity in plan.identities { try identity.upsert(db) }
            for snippet in plan.snippets { try snippet.upsert(db) }
            for group in plan.groups { try group.upsert(db) }
            for host in plan.hosts { try host.upsert(db) }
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
        startupId = row["startupId"]
        // A kind nothing answers to reads as a key rather than failing the
        // row, as an identity's does: a store written by something newer
        // should cost at most the wrong field being shown.
        logsInWith = Identity.Kind(rawValue: row["logsInWith"] ?? "") ?? .key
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
        container["startupId"] = startupId
        container["logsInWith"] = logsInWith.rawValue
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
        startupId = row["startupId"]
        logsInWith = Identity.Kind(rawValue: row["logsInWith"] ?? "") ?? .key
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
        container["startupId"] = startupId
        container["logsInWith"] = logsInWith.rawValue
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

// A snippet. Mapped by hand like the rest, so that adding a field to it is
// the same three edits — the model, a migration, and here.
nonisolated extension Snippet: FetchableRecord, PersistableRecord {
    static var databaseTableName: String { "snippets" }

    init(row: Row) {
        self.init()
        id = row["id"]
        name = row["name"]
        script = row["script"]
    }

    func encode(to container: inout PersistenceContainer) {
        container["id"] = id
        container["name"] = name
        container["script"] = script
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

import Foundation
import Yams

/// The host list as a file: what an export writes and an import reads.
///
/// Records name each other by name here rather than by id, because this file
/// is meant for a dotfiles repository and an id means nothing outside the
/// store that minted it. Nothing in it is a secret.
nonisolated enum Portable {
    struct Document: Sendable, Equatable {
        var version = 1
        /// The logins the file declares, which its hosts and groups name.
        var identities: [Identity] = []
        /// The scripts the file declares, which its hosts and groups name as
        /// the one to run on connecting.
        var snippets: [Snippet] = []
        var groups: [Group] = []
        var hosts: [Host] = []
        /// What the Mac that wrote this file has deleted — only from version
        /// 6, the sync file. An export carries none: a file meant for a
        /// dotfiles repository says what the list **is**, and a tombstone is
        /// bookkeeping between two Macs.
        var deleted: [Shellhand.Deletion] = []
        /// What the file said that this app no longer keeps, in words an
        /// import can list — "credentials", "forwarding rules". Accepted and
        /// dropped rather than refused, for the reason the parser gives, and
        /// said rather than passed over in silence.
        var passedOver: [String] = []

        var isEmpty: Bool {
            groups.isEmpty && hosts.isEmpty && identities.isEmpty && snippets.isEmpty
        }
    }

    /// A login the file declares, named by the hosts and groups that use it.
    ///
    /// **Nothing secret.** A key is a path, as it is everywhere else here,
    /// and a password identity carries its *kind* and its user and no
    /// password at all — that lives in the keychain of the Mac that typed
    /// it, and a list meant for a dotfiles repository is the last place for
    /// one.
    struct Identity: Sendable, Equatable {
        /// The id the writing Mac holds it under — version 6 only. Empty in
        /// an export, which names records instead, and empty in every file
        /// written before sync existed.
        var id = ""
        /// When the writing Mac last had it changed, as whole seconds since
        /// 1970 — version 6 only, 0 otherwise.
        var revised = 0
        var name = ""
        /// Nil where the file says nothing, which keeps what the store
        /// already holds: an import fills in and corrects, and never blanks.
        var kind: Shellhand.Identity.Kind?
        var user = ""
        var keyPath = ""
    }

    /// A script the file declares, named by the hosts and groups that run it.
    ///
    /// No id and no stamp: the snippet section came in at version 3, long
    /// before the sync file added either, and an export names records.
    struct Snippet: Sendable, Equatable {
        var name = ""
        var script = ""
    }

    struct Group: Sendable, Equatable {
        /// See `Identity.id`.
        var id = ""
        /// See `Identity.revised`.
        var revised = 0
        var name = ""
        var parent = ""
        var user = ""
        var keyPath = ""
        /// The identity it points at, by name — `identity:` in a document at
        /// version 5 or later. Below that the word meant the key path, which
        /// is what `keyPath` above carries.
        var identity = ""
        var jump = ""
        var options: [String] = []
        var forwardAgent: Bool?
        var theme = ""
        /// The snippet its hosts run on connecting, by name, or
        /// `Snippets.nothing` for a group that says they run none.
        var startup = ""
        /// Nil where the file says nothing, which keeps what the store
        /// already holds: an import fills in and corrects, and never blanks.
        var logsInWith: Shellhand.Identity.Kind?
    }

    struct Host: Sendable, Equatable {
        /// See `Identity.id`.
        var id = ""
        /// See `Identity.revised`.
        var revised = 0
        var name = ""
        var addr = ""
        var port = 0
        var user = ""
        var keyPath = ""
        var identity = ""
        var jump = ""
        var group = ""
        var tags: [String] = []
        var options: [String] = []
        var forwardAgent: Bool?
        var theme = ""
        /// The snippet it runs on connecting, by name, or `Snippets.nothing`
        /// for a host that says it runs none.
        var startup = ""
        /// See `Group.logsInWith`.
        var logsInWith: Shellhand.Identity.Kind?
        /// Whether the file carried forwarding rules for this host. The rules
        /// themselves are not kept — this app no longer forwards ports — but
        /// the key is accepted rather than refused, and what was passed over
        /// is said. See the parser for why.
        var hadForwards = false
    }

    // MARK: reading

    /// Reads a document, refusing anything it cannot account for.
    ///
    /// A key that is not a field is an error rather than something to skip
    /// past: a file whose `hosts` were spelled `host` would import nothing and
    /// say nothing, which is the one outcome worth ruling out.
    static func parse(_ raw: String) throws -> Document {
        let documents: [Any]
        do {
            documents = try YAMLDocuments.read(raw)
        } catch {
            throw PortableError("this is not valid YAML — \(error)")
        }
        guard documents.count <= 1 else {
            throw PortableError(
                "this is more than one YAML document — everything after the --- would be skipped")
        }
        guard let first = documents.first else { return Document() }
        guard let top = first as? [String: Any] else {
            throw PortableError("the top of this file should be version, groups and hosts")
        }
        try reject(
            unknown: top,
            allowed: ["version", "credentials", "deleted", "groups", "hosts", "identities",
                      "snippets"],
            in: "this file")

        var out = Document()
        /// What records named that this app no longer keeps. A set, because
        /// forty hosts naming a credential is still one thing to say.
        var dropped: Set<String> = []
        if let version = top["version"] {
            guard let n = version as? Int else { throw PortableError("version should be a number") }
            out.version = n
        }
        // Keys and credentials are gone, but every export written before they
        // were cut carries the sections. A file is refused whole when it holds
        // something unknown, so refusing these would make those files
        // unimportable over features that no longer exist — the rule
        // `forwards` already set. They are accepted, dropped, and listed in
        // `passedOver`.
        //
        // Dropping a credential can leave a host with no user, since that is
        // one of the two things a credential filled in, which is exactly why
        // an import says so rather than quietly importing a host that cannot
        // log in.
        //
        // **Snippets are no longer among them.** They came back at the
        // owner's word on 2026-12-07, so a file that carries the section —
        // one written before the cut, or by this app since — has it read
        // rather than reported as passed over.
        if top["credentials"] != nil { out.passedOver.append("credentials") }

        // **What `identity` means depends on the version the file declares.**
        // From 5 it names one of the identities above and `key` carries the
        // key path; below 5 there were no identities, and `identity` *was*
        // the key path — which is what every file written before this means,
        // so that is what it goes on meaning. The version is read above, and
        // the fields a record may hold follow from it, so a file claiming 1
        // and carrying a `key` is refused with the usual list rather than
        // read two ways.
        let named = out.version >= identitiesFrom
        // **What a sync file adds.** An id and a stamp per record, and the
        // deletions section: bookkeeping between two Macs that an export has
        // no use for. Gated on the version like `key` above, so a file
        // claiming 5 and carrying an id is refused with the usual list
        // rather than half read.
        let stamped = out.version >= syncFrom
        // **Gated like `key` and the stamps**, since the parser refuses a
        // key it cannot account for: a file claiming 5 and carrying this
        // word is refused with the usual list rather than half read.
        let chooses = out.version >= logsInWithFrom
        if !stamped, top["deleted"] != nil {
            throw PortableError(
                "this file says version \(out.version) and has deletions, which came in at "
                    + "version \(syncFrom)")
        }
        out.deleted = try each(top["deleted"], "deleted") { fields in
            try reject(unknown: fields, allowed: ["id", "kind", "name", "at"], in: "a deletion")
            let said = try text(fields, "kind", required: true, in: "a deletion")
            guard let kind = Shellhand.Deletion.Kind(rawValue: said) else {
                throw PortableError(
                    "a deletion has kind \"\(said)\" — they are "
                        + Shellhand.Deletion.Kind.allCases.map(\.rawValue)
                            .sorted().joined(separator: ", "))
            }
            return Shellhand.Deletion(
                id: try text(fields, "id", required: true, in: "a deletion"),
                kind: kind,
                name: try text(fields, "name", in: "a deletion"),
                at: try number(fields, "at", in: "a deletion"))
        }

        out.identities = try each(top["identities"], "identities") { fields in
            try reject(
                unknown: fields,
                allowed: Set(["name", "kind", "user", "key"])
                    .union(stamped ? ["id", "revised"] : []),
                in: "an identity")
            let said = try text(fields, "kind", in: "an identity")
            var kind: Shellhand.Identity.Kind?
            if !said.isEmpty {
                guard let read = Shellhand.Identity.Kind(rawValue: said) else {
                    throw PortableError(
                        "an identity has kind \"\(said)\" — they are "
                            + Shellhand.Identity.Kind.allCases.map(\.rawValue)
                                .sorted().joined(separator: " and "))
                }
                kind = read
            }
            return Identity(
                id: try text(fields, "id", in: "an identity"),
                revised: try number(fields, "revised", in: "an identity"),
                name: try text(fields, "name", required: true, in: "an identity"),
                kind: kind,
                user: try text(fields, "user", in: "an identity"),
                keyPath: try text(fields, "key", in: "an identity"))
        }
        if !out.identities.isEmpty, !named {
            throw PortableError(
                "this file says version \(out.version) and has identities, which came in at "
                    + "version \(identitiesFrom)")
        }

        // **Not gated on the version.** The section came in at 3 and has
        // meant the same thing ever since — unlike `identity`, which gates
        // because the word changed meaning at 5. Every file that carries it
        // says 3 or more anyway, and a 1 that carries one is a file somebody
        // wrote by hand whose snippets are better read than refused.
        out.snippets = try each(top["snippets"], "snippets") { fields in
            try reject(unknown: fields, allowed: ["name", "script"], in: "a snippet")
            return Snippet(
                name: try text(fields, "name", required: true, in: "a snippet"),
                script: try text(fields, "script", in: "a snippet"))
        }

        out.groups = try each(top["groups"], "groups") { fields in
            try reject(unknown: fields,
                       allowed: Set(["name", "parent", "user", "identity", "jump", "credential",
                                 "options", "forward_agent", "theme", "startup"])
                           .union(named ? ["key"] : [])
                           .union(stamped ? ["id", "revised"] : [])
                           .union(chooses ? ["logs_in_with"] : []),
                       in: "a group")
            if fields["credential"] != nil { dropped.insert("credentials") }
            return Group(
                id: try text(fields, "id", in: "a group"),
                revised: try number(fields, "revised", in: "a group"),
                name: try text(fields, "name", required: true, in: "a group"),
                parent: try text(fields, "parent", in: "a group"),
                user: try text(fields, "user", in: "a group"),
                keyPath: try text(fields, named ? "key" : "identity", in: "a group"),
                identity: named ? try text(fields, "identity", in: "a group") : "",
                jump: try text(fields, "jump", in: "a group"),
                options: try strings(fields, "options", in: "a group"),
                forwardAgent: try flag(fields, "forward_agent", in: "a group"),
                theme: try text(fields, "theme", in: "a group"),
                startup: try text(fields, "startup", in: "a group"),
                logsInWith: try loginKind(fields, in: "a group"))
        }
        out.hosts = try each(top["hosts"], "hosts") { fields in
            try reject(unknown: fields,
                       allowed: Set(["name", "addr", "port", "user", "identity", "jump", "group",
                                 "credential", "tags", "options", "forward_agent", "theme",
                                 "startup", "forwards"])
                           .union(named ? ["key"] : [])
                           .union(stamped ? ["id", "revised"] : [])
                           .union(chooses ? ["logs_in_with"] : []),
                       in: "a host")
            if fields["credential"] != nil { dropped.insert("credentials") }
            var host = Host(
                id: try text(fields, "id", in: "a host"),
                revised: try number(fields, "revised", in: "a host"),
                name: try text(fields, "name", required: true, in: "a host"),
                addr: try text(fields, "addr", in: "a host"),
                port: try number(fields, "port", in: "a host"),
                user: try text(fields, "user", in: "a host"),
                keyPath: try text(fields, named ? "key" : "identity", in: "a host"),
                identity: named ? try text(fields, "identity", in: "a host") : "",
                jump: try text(fields, "jump", in: "a host"),
                group: try text(fields, "group", in: "a host"))
            if let tags = fields["tags"] {
                guard let list = tags as? [Any] else {
                    throw PortableError("the tags of host \"\(host.name)\" should be a list")
                }
                host.tags = try list.map {
                    guard let tag = $0 as? String else {
                        throw PortableError("every tag of host \"\(host.name)\" should be text")
                    }
                    return tag
                }
            }
            host.options = try strings(fields, "options", in: "a host")
            host.forwardAgent = try flag(fields, "forward_agent", in: "a host")
            host.theme = try text(fields, "theme", in: "a host")
            host.startup = try text(fields, "startup", in: "a host")
            host.logsInWith = try loginKind(fields, in: "a host")
            // Accepted, dropped and reported, for the reason above.
            host.hadForwards = fields["forwards"] != nil
            return host
        }
        // Whatever any record named, after the sections, each said once.
        for what in ["credentials"] where dropped.contains(what) {
            if !out.passedOver.contains(what) { out.passedOver.append(what) }
        }
        try out.validate()
        return out
    }

    // MARK: writing

    /// The store as a file, in the order the document declares things:
    /// identities, then groups, then hosts, so a name is declared above every
    /// record that uses it.
    ///
    /// **The key path is written as `key` only where the file says version 5
    /// or later**, since below that the word for it is `identity`. A list
    /// with no identities is still written as a 1 or a 4, so it imports into
    /// a copy of this app that has never heard of them.
    static func export(
        groups: [Shellhand.Group], hosts: [Shellhand.Host],
        identities: [Shellhand.Identity] = [], snippets: [Shellhand.Snippet] = []
    ) throws -> String {
        let groupByID = Dictionary(groups.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let identityByID = Dictionary(
            identities.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let snippetByID = Dictionary(
            snippets.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let sorted = { (a: String, b: String) in a.lowercased() < b.lowercased() }
        let groups = groups.sorted { sorted($0.name, $1.name) }
        let hosts = hosts.sorted { sorted($0.name, $1.name) }
        // Only the ones something points at, and only where there are any:
        // an identity nothing uses is still worth carrying, since it is a
        // record somebody made, so this is every one of them.
        let identities = identities.sorted { sorted($0.name, $1.name) }
        // Every one of them, as the identities are, and for the same reason:
        // a snippet nothing runs is still a record somebody made.
        let snippets = snippets.sorted { sorted($0.name, $1.name) }

        let number = version(
            settings: hosts.contains { !$0.sshOptions.isEmpty || $0.forwardAgent != nil }
                || groups.contains { !$0.sshOptions.isEmpty || $0.forwardAgent != nil },
            identities: !identities.isEmpty,
            snippets: !snippets.isEmpty,
            // Only where a record actually chooses the password: a list of
            // hosts that all log in with a key is the file it always was,
            // and goes on importing into a copy that has never heard of
            // this.
            logins: hosts.contains { $0.logsInWith != .key }
                || groups.contains { $0.logsInWith != .key })
        let named = number >= identitiesFrom
        /// What this file calls a key path.
        let keyField = named ? "key" : "identity"

        var top: [(String, Node)] = [("version", Node(String(number), Tag(.int)))]

        if !identities.isEmpty {
            top.append(("identities", sequence(identities.map { identity in
                var fields: [(String, Node)] = []
                fields.append(("name", Node(identity.name)))
                // Only when it is not the default, as every other optional
                // field here is written. **Never the password**: it is not in
                // the store to write, and this file is meant to be committed.
                if identity.kind != .key {
                    fields.append(("kind", Node(identity.kind.rawValue)))
                }
                if !identity.user.isEmpty { fields.append(("user", Node(identity.user))) }
                if !identity.keyPath.isEmpty { fields.append(("key", Node(identity.keyPath))) }
                return mapping(fields)
            })))
        }
        if !snippets.isEmpty {
            top.append(("snippets", sequence(snippets.map { snippet in
                var fields: [(String, Node)] = []
                fields.append(("name", Node(snippet.name)))
                // Written whatever it holds, where every other optional field
                // here is written only when it is set: a snippet with no
                // script is a record somebody started, and a `script:` key
                // that comes and goes would make the file's shape depend on
                // how far they got.
                fields.append(("script", Node(snippet.script)))
                return mapping(fields)
            })))
        }
        if !groups.isEmpty {
            top.append(("groups", sequence(groups.map { group in
                var fields: [(String, Node)] = []
                fields.append(("name", Node(group.name)))
                if let parent = groupByID[group.parentId] {
                    fields.append(("parent", Node(parent.name)))
                }
                if !group.user.isEmpty { fields.append(("user", Node(group.user))) }
                if named, let identity = identityByID[group.identityId] {
                    fields.append(("identity", Node(identity.name)))
                }
                if !group.keyPath.isEmpty { fields.append((keyField, Node(group.keyPath))) }
                if !group.proxyJump.isEmpty { fields.append(("jump", Node(group.proxyJump))) }
                fields += written(
                    group.sshOptions, group.forwardAgent, group.theme,
                    startup(group.startupId, in: snippetByID),
                    group.logsInWith)
                return mapping(fields)
            })))
        }
        if !hosts.isEmpty {
            top.append(("hosts", sequence(hosts.map { host in
                var fields: [(String, Node)] = []
                fields.append(("name", Node(host.name)))
                fields.append(("addr", Node(host.addr)))
                if host.port != 0 { fields.append(("port", Node(String(host.port), Tag(.int)))) }
                if !host.user.isEmpty { fields.append(("user", Node(host.user))) }
                if named, let identity = identityByID[host.identityId] {
                    fields.append(("identity", Node(identity.name)))
                }
                if !host.keyPath.isEmpty { fields.append((keyField, Node(host.keyPath))) }
                if !host.proxyJump.isEmpty { fields.append(("jump", Node(host.proxyJump))) }
                if let group = groupByID[host.groupId] {
                    fields.append(("group", Node(group.name)))
                }
                if !host.tags.isEmpty {
                    // Flow style: a list of short words reads better on one
                    // line than as five bullets.
                    fields.append(("tags", Node.sequence(
                        Node.Sequence(host.tags.map { Node($0) }, Tag(.seq), .flow))))
                }
                fields += written(
                    host.sshOptions, host.forwardAgent, host.theme,
                    startup(host.startupId, in: snippetByID),
                    host.logsInWith)
                return mapping(fields)
            })))
        }
        let header = """
            # Shellhand host list. Fold it into another machine with File ▸ Import.
            # Records match by name, so ids differing between machines does not matter.
            # No secrets here: a key is a path to one, never the key itself, and
            # no password travels — a host's, a group's or an identity's, each is
            # kept in its own Mac's keychain; type them in again on arrival.

            """
        return header + (try Yams.serialize(node: mapping(top)))
    }

    /// What a record's `startup:` says: the snippet's name, the opt-out as
    /// itself, or nothing.
    ///
    /// **The opt-out travels and a dangling pointer does not.** A host that
    /// says it runs nothing means it on the far machine too, so the word goes
    /// in the file; an id naming a snippet this list no longer has writes no
    /// key at all, since a name is all the file has to go on and there is
    /// none to write.
    private static func startup(
        _ id: String, in snippets: [String: Shellhand.Snippet]
    ) -> String {
        if Snippets.optsOut(id) { return Snippets.nothing }
        return snippets[id]?.name ?? ""
    }

    /// The `-o` settings, the agent flag, the palette and the startup
    /// snippet, where there are any to write.
    private static func written(
        _ options: [String], _ forwardAgent: Bool?, _ theme: String, _ startup: String = "",
        _ logsInWith: Shellhand.Identity.Kind = .key
    ) -> [(String, Node)] {
        var out: [(String, Node)] = []
        if !options.isEmpty {
            out.append(("options", sequence(options.map { Node($0) })))
        }
        if let forwardAgent {
            out.append(("forward_agent", Node(forwardAgent ? "true" : "false", Tag(.bool))))
        }
        if !theme.isEmpty { out.append(("theme", Node(theme))) }
        if !startup.isEmpty { out.append(("startup", Node(startup))) }
        // Only when it is not the default, as every other optional field
        // here is written — and as an identity's own `kind` is.
        if logsInWith != .key {
            out.append(("logs_in_with", Node(logsInWith.rawValue)))
        }
        return out
    }

    /// The version the identities section came in at, and with it the change
    /// of meaning: from here on `identity` on a host or a group names an
    /// identity and `key` carries the key path, where below it `identity`
    /// *was* the key path.
    ///
    /// This number is as permanent as the files written under it. Changing it
    /// would reinterpret every list anyone has exported.
    static let identitiesFrom = 5

    /// The version the sync file came in at: an id and a `revised` stamp on
    /// every record, and a `deleted` section.
    ///
    /// **Nothing writes one any more** — syncing between Macs was taken out
    /// on 2026-12-06 — but this still **reads** one, because anybody who
    /// synced with 0.3.0 or 0.4.0 has such a file sitting in a folder and the
    /// parser refuses a key it cannot account for: without this number, File
    /// ▸ Import… would turn their whole list away. The ids and stamps land
    /// in columns nothing reads and the tombstones are dropped.
    ///
    /// As permanent as the files written under it, like the number above.
    static let syncFrom = 6

    /// The version the snippet section came in at — and came back at, since
    /// the number was never reused while snippets were cut.
    ///
    /// 2 was the credential section, which this app still does not write. A
    /// file announcing either means those sections wherever it came from, so
    /// writing 3 for a list with snippets in it says exactly what it did
    /// before the cut, and the files written then import now.
    static let snippetsFrom = 3

    /// The version `logs_in_with` came in at: whether a host or a group
    /// proves who it is with its key or its password, where before this both
    /// reached a connection and ssh tried them in turn.
    ///
    /// It needs a number of its own, where snippets did not, because the
    /// parser **refuses a key it cannot account for** — so a file carrying
    /// this word would be turned away whole by any copy that has not heard
    /// of it, rather than read with one field ignored. As permanent as the
    /// files written under it.
    static let logsInWithFrom = 7

    /// What a reader has to understand to read this file: the highest version
    /// of any section or field this list actually uses.
    ///
    /// **The highest, not the newest thing thought of.** A list with no
    /// identities is still a 1 or a 4, so nothing that could read it before
    /// stops being able to — and a list with snippets and no identities is a
    /// 3, which is what it would have been in 0.0.x.
    static func version(
        settings: Bool = false, identities: Bool = false, snippets: Bool = false,
        logins: Bool = false
    ) -> Int {
        var out = 1
        if snippets { out = max(out, snippetsFrom) }
        if settings { out = max(out, 4) }
        if identities { out = max(out, identitiesFrom) }
        if logins { out = max(out, logsInWithFrom) }
        return out
    }

    /// How a record says it proves who it is, where it says.
    ///
    /// The same two words an identity's `kind` uses, read the same way: a
    /// word that is neither is refused rather than quietly read as a key,
    /// since the whole point of the field is which of the two reaches a
    /// connection.
    private static func loginKind(
        _ fields: [String: Any], in what: String
    ) throws -> Shellhand.Identity.Kind? {
        let said = try text(fields, "logs_in_with", in: what)
        guard !said.isEmpty else { return nil }
        guard let kind = Shellhand.Identity.Kind(rawValue: said) else {
            throw PortableError(
                "\(what) has logs_in_with \"\(said)\" — they are "
                    + Shellhand.Identity.Kind.allCases.map(\.rawValue)
                        .sorted().joined(separator: " and "))
        }
        return kind
    }

    // MARK: reading helpers

    private static func each<T>(
        _ value: Any?, _ what: String, _ build: ([String: Any]) throws -> T
    ) throws -> [T] {
        guard let value else { return [] }
        guard let list = value as? [Any] else {
            throw PortableError("\(what) should be a list")
        }
        return try list.map { item in
            guard let fields = item as? [String: Any] else {
                throw PortableError("every entry under \(what) should have named fields")
            }
            return try build(fields)
        }
    }

    private static func reject(
        unknown fields: [String: Any], allowed: Set<String>, in what: String
    ) throws {
        for key in fields.keys.sorted() where !allowed.contains(key) {
            throw PortableError(
                "\(what) has a \(key), which is not a field — they are "
                    + allowed.sorted().joined(separator: ", "))
        }
    }

    private static func text(
        _ fields: [String: Any], _ key: String, required: Bool = false, in what: String
    ) throws -> String {
        guard let value = fields[key] else {
            if required { throw PortableError("\(what) has no \(key)") }
            return ""
        }
        // A script written as a number or a date is still a script.
        if let string = value as? String { return string }
        if let number = value as? Int { return String(number) }
        throw PortableError("the \(key) of \(what) should be text")
    }

    private static func strings(
        _ fields: [String: Any], _ key: String, in what: String
    ) throws -> [String] {
        guard let value = fields[key] else { return [] }
        guard let list = value as? [Any] else {
            throw PortableError("the \(key) of \(what) should be a list")
        }
        return try list.map {
            guard let text = $0 as? String else {
                throw PortableError("every one of the \(key) of \(what) should be text")
            }
            return text
        }
    }

    private static func flag(
        _ fields: [String: Any], _ key: String, in what: String
    ) throws -> Bool? {
        guard let value = fields[key] else { return nil }
        guard let flag = value as? Bool else {
            throw PortableError("the \(key) of \(what) should be true or false")
        }
        return flag
    }

    private static func number(_ fields: [String: Any], _ key: String, in what: String) throws -> Int {
        guard let value = fields[key] else { return 0 }
        guard let number = value as? Int else {
            throw PortableError("the \(key) of \(what) should be a number")
        }
        return number
    }

    private static func sequence(_ nodes: [Node]) -> Node {
        Node.sequence(Node.Sequence(nodes, Tag(.seq), .block))
    }

    private static func mapping(_ pairs: [(String, Node)]) -> Node {
        Node.mapping(Node.Mapping(pairs.map { (Node($0.0), $0.1) }, Tag(.map), .block))
    }
}

extension Portable.Document {
    /// What has to hold before a document is worth merging: a name on every
    /// record, no two records of a kind sharing one, and an address on every
    /// host.
    nonisolated func validate() throws {
        guard (1...Portable.logsInWithFrom).contains(version) else {
            throw PortableError(
                "this file says version \(version); this reads up to version "
                    + "\(Portable.logsInWithFrom)")
        }
        try unique(groups.map(\.name), "group")
        try unique(hosts.map(\.name), "host")
        try unique(identities.map(\.name), "identity")
        try unique(snippets.map(\.name), "snippet")
        for host in hosts where host.addr.trimmingCharacters(in: .whitespaces).isEmpty {
            throw PortableError("host \"\(host.name)\" has no addr")
        }
    }

    nonisolated private func unique(_ names: [String], _ kind: String) throws {
        var seen: Set<String> = []
        for name in names {
            let trimmed = name.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { throw PortableError("a \(kind) has no name") }
            let key = trimmed.lowercased()
            if seen.contains(key) {
                throw PortableError("there are two \(kind)s called \"\(trimmed)\"")
            }
            seen.insert(key)
        }
    }
}

nonisolated struct PortableError: LocalizedError, Sendable, Equatable {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

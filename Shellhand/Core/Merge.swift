import Foundation

nonisolated extension Portable {
    /// Everything an import would do: the records to write, with ids already
    /// assigned, and a line for each.
    ///
    /// Worked out separately from applying it, which is what makes a dry run
    /// exactly the real thing rather than a second implementation that
    /// predicts it.
    nonisolated struct Plan: Sendable {
        var groups: [Shellhand.Group] = []
        var hosts: [Shellhand.Host] = []
        var identities: [Shellhand.Identity] = []
        var snippets: [Shellhand.Snippet] = []
        var changes: [Change] = []
        var unchanged = 0
        /// Sections and fields the file carried that this app no longer
        /// keeps, said once each.
        var passedOver: [String] = []

        var isEmpty: Bool { changes.isEmpty }

        var result: MergeResult {
            MergeResult(
                changes: changes,
                added: changes.count { $0.action == "add" },
                updated: changes.count { $0.action == "update" },
                unchanged: unchanged,
                passedOver: passedOver)
        }

        fileprivate mutating func note(_ kind: String, _ name: String, _ action: String) {
            changes.append(Change(kind: kind, name: name, action: action))
        }
    }

    /// Folds a document into what the store already holds.
    ///
    /// A record already present keeps its id, so importing does not orphan
    /// what hangs off it — the host you have connected to forty times is still
    /// that host afterwards.
    ///
    /// A field the document leaves empty keeps the value already in the store.
    /// Import fills in and corrects; it does not blank things. That is what
    /// lets an ssh config be imported twice without the second pass wiping a
    /// user or a tag added here in between, and the cost is that a field
    /// cannot be cleared by importing — which the editor does instead.
    ///
    /// `newHostsIn` is the group typed into the import sheet, for the hosts
    /// this import adds and the file leaves loose: thirty machines out of an
    /// ssh config land in one place rather than at the top of the list. A
    /// host **already in the list stays where it was filed**, and one the
    /// file files itself goes where the file says. The group was given to
    /// every loose host before the merge could tell new from old, so
    /// importing an ssh config again with a group typed moved hosts filed
    /// in Production into it, the sheet saying "Put new hosts in" all along.
    ///
    static func merge(
        _ document: Document, into snapshot: Snapshot, newHostsIn: String = ""
    ) throws -> Plan {
        try document.validate()
        var plan = Plan()

        // What the file carried that this app no longer keeps. Carried
        // through rather than noted as a change: nothing is written for it.
        plan.passedOver = document.passedOver

        // The identities first, since a group or a host may name one. Matched
        // by name against what is already here, so importing the same file
        // twice points at the same record rather than making a second.
        var identitiesByName: [String: Shellhand.Identity] = [:]
        for identity in snapshot.identities { identitiesByName[key(identity.name)] = identity }
        for input in document.identities {
            let k = key(input.name)
            let was = identitiesByName[k]
            var now = was ?? Shellhand.Identity()
            now.name = input.name
            // A file that says nothing about the kind keeps the one already
            // here, as an empty field keeps the value already here.
            now.kind = input.kind ?? was?.kind ?? .key
            now.user = pick(input.user, was?.user ?? "")
            now.keyPath = pick(input.keyPath, was?.keyPath ?? "")
            if was == nil {
                now.id = Store.newID()
                plan.identities.append(now)
                plan.note("identity", now.name, "add")
            } else if now != was! {
                plan.identities.append(now)
                plan.note("identity", now.name, "update")
            } else {
                plan.unchanged += 1
            }
            // A password never travels, so one arriving here has none on this
            // Mac. Said rather than left to be found by a host that will not
            // connect — the same reason a CSV reports a column it made
            // nothing of.
            if now.kind == .password, was?.kind != .password {
                plan.note("identity", now.name, "needs its password typing in")
            }
            identitiesByName[k] = now
        }

        // The snippets next, for the reason the identities came first: a
        // group or a host may name one. Matched by name against what is
        // already here, so importing the same file twice points at the same
        // record rather than making a second.
        var snippetsByName: [String: Shellhand.Snippet] = [:]
        for snippet in snapshot.snippets { snippetsByName[key(snippet.name)] = snippet }
        for input in document.snippets {
            let k = key(input.name)
            let was = snippetsByName[k]
            var now = was ?? Shellhand.Snippet()
            now.name = input.name
            // A file that says nothing keeps the script already here, as
            // every other field works: import fills in and corrects, and
            // never blanks.
            now.script = pick(input.script, was?.script ?? "")
            if was == nil {
                now.id = Store.newID()
                plan.snippets.append(now)
                plan.note("snippet", now.name, "add")
            } else if now != was! {
                plan.snippets.append(now)
                plan.note("snippet", now.name, "update")
            } else {
                plan.unchanged += 1
            }
            snippetsByName[k] = now
        }

        /// The id of the snippet a record runs on connecting, the opt-out as
        /// itself, or nothing where the file says nothing.
        ///
        /// A name nothing answers to is **refused**, as an unknown identity
        /// is and for the same reason: inventing an empty snippet would
        /// leave the host running nothing while the import reported success.
        func runs(_ name: String, by what: String) throws -> String {
            let name = name.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { return "" }
            // The opt-out is not a name and names no snippet: it travels as
            // itself, so a host that runs nothing on one Mac runs nothing on
            // the next.
            guard !Snippets.optsOut(name) else { return Snippets.nothing }
            guard let snippet = snippetsByName[key(name)] else {
                throw PortableError(
                    "\(what) runs snippet \"\(name)\" on connecting, which is neither in this "
                        + "document nor already here")
            }
            return snippet.id
        }

        /// The id of the identity a record names, or nothing where it names
        /// none.
        ///
        /// A name nothing answers to is **refused**, not turned into an empty
        /// identity: one that says nothing fills nothing in, so inventing it
        /// would quietly take the host's login away and leave the import
        /// reporting success. A group naming an unknown parent is refused for
        /// the same reason. An unknown *group*, by contrast, is created — a
        /// group is a place, and a place with nothing set is still a place.
        func pointed(at name: String, by what: String) throws -> String {
            let name = name.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { return "" }
            guard let identity = identitiesByName[key(name)] else {
                throw PortableError(
                    "\(what) names identity \"\(name)\", which is neither in this document "
                        + "nor already here")
            }
            return identity.id
        }

        // Every group the document names gets an id up front, so a parent
        // still resolves when the document lists the child first.
        var groupsByName: [String: Shellhand.Group] = [:]
        for group in snapshot.groups { groupsByName[key(group.name)] = group }
        var fresh: Set<String> = []
        func ensure(_ name: String) -> Shellhand.Group {
            let k = key(name)
            if let group = groupsByName[k] { return group }
            var group = Shellhand.Group()
            group.id = Store.newID()
            group.name = name
            groupsByName[k] = group
            fresh.insert(k)
            return group
        }
        // Which groups the report has already spoken for, so one declared once
        // and named by ten hosts is counted once.
        var accounted: Set<String> = []
        for group in document.groups {
            _ = ensure(group.name)
            accounted.insert(key(group.name))
        }
        for input in document.groups {
            let k = key(input.name)
            let was = groupsByName[k] ?? Shellhand.Group()
            var now = was
            now.user = pick(input.user, was.user)
            now.keyPath = pick(input.keyPath, was.keyPath)
            now.identityId = pick(
                try pointed(at: input.identity, by: "group \"\(input.name)\""), was.identityId)
            now.proxyJump = pick(input.jump, was.proxyJump)
            now.sshOptions = input.options.isEmpty ? was.sshOptions : input.options
            now.forwardAgent = input.forwardAgent ?? was.forwardAgent
            now.theme = pick(input.theme, was.theme)
            now.startupId = pick(
                try runs(input.startup, by: "group \"\(input.name)\""), was.startupId)
            // A file that says nothing keeps what is here, as every other
            // field does.
            now.logsInWith = input.logsInWith ?? was.logsInWith
            if !input.parent.isEmpty {
                guard let parent = groupsByName[key(input.parent)] else {
                    throw PortableError(
                        "group \"\(input.name)\" names parent \"\(input.parent)\", which is "
                            + "neither in this document nor already here")
                }
                now.parentId = parent.id
            }
            groupsByName[k] = now
            if fresh.contains(k) {
                plan.groups.append(now)
                plan.note("group", now.name, "add")
            } else if edited(now, from: was) {
                plan.groups.append(now)
                plan.note("group", now.name, "update")
            } else {
                plan.unchanged += 1
            }
        }

        var hostsByName: [String: Shellhand.Host] = [:]
        for host in snapshot.hosts { hostsByName[key(host.name)] = host }
        for input in document.hosts {
            let k = key(input.name)
            let was = hostsByName[k]
            var now = was ?? Shellhand.Host()
            now.name = input.name
            now.addr = pick(input.addr, was?.addr ?? "")
            now.port = input.port != 0 ? input.port : (was?.port ?? 0)
            now.user = pick(input.user, was?.user ?? "")
            now.keyPath = pick(input.keyPath, was?.keyPath ?? "")
            now.identityId = pick(
                try pointed(at: input.identity, by: "host \"\(input.name)\""),
                was?.identityId ?? "")
            now.proxyJump = pick(input.jump, was?.proxyJump ?? "")
            if !input.tags.isEmpty { now.tags = input.tags }
            if !input.options.isEmpty { now.sshOptions = input.options }
            now.forwardAgent = input.forwardAgent ?? was?.forwardAgent
            now.theme = pick(input.theme, was?.theme ?? "")
            now.startupId = pick(
                try runs(input.startup, by: "host \"\(input.name)\""), was?.startupId ?? "")
            now.logsInWith = input.logsInWith ?? was?.logsInWith ?? .key
            // Where the file files it, or — a new host it leaves loose — the
            // group the import was given. A host naming a group nothing has
            // heard of creates it, exactly as typing an unknown group into
            // the host form does.
            let filing = !input.group.isEmpty ? input.group
                : was == nil ? newHostsIn.trimmingCharacters(in: .whitespaces) : ""
            if !filing.isEmpty {
                let group = ensure(filing)
                now.groupId = group.id
                let gk = key(filing)
                if !accounted.contains(gk) {
                    accounted.insert(gk)
                    if fresh.contains(gk) {
                        plan.groups.append(group)
                        plan.note("group", group.name, "add")
                    } else {
                        plan.unchanged += 1
                    }
                }
            }
            if was == nil {
                now.id = Store.newID()
                plan.hosts.append(now)
                plan.note("host", now.name, "add")
            } else if edited(now, from: was!) {
                plan.hosts.append(now)
                plan.note("host", now.name, "update")
            } else {
                plan.unchanged += 1
            }
            // Said rather than dropped in silence, the way a CSV reports a
            // column it could make nothing of.
            if input.hadForwards {
                plan.note("host", now.name, "forwarding rules passed over")
            }
            hostsByName[k] = now
        }

        // The store checks for cycles against what it holds, which cannot see
        // groups this plan has not written yet, so the document's own tree is
        // checked here rather than failing halfway through applying it.
        try acyclic(groupsByName)
        return plan
    }

    static func key(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespaces).lowercased()
    }

    /// What the document says, or what the store already had.
    private static func pick(_ fromDocument: String, _ existing: String) -> String {
        fromDocument.isEmpty ? existing : fromDocument
    }

    private static func acyclic(_ byName: [String: Shellhand.Group]) throws {
        var byID: [String: Shellhand.Group] = [:]
        for group in byName.values { byID[group.id] = group }
        for group in byName.values {
            var seen: Set<String> = [group.id]
            var parent = group.parentId
            while !parent.isEmpty {
                if seen.contains(parent) {
                    throw PortableError("group \"\(group.name)\" is its own ancestor")
                }
                seen.insert(parent)
                parent = byID[parent]?.parentId ?? ""
            }
        }
    }
}

// MARK: - what counts as an edit

nonisolated extension Portable {
    /// Whether these two differ in a way **somebody did**.
    ///
    /// This is how the merge tells an "update" from a record the file repeats
    /// unchanged, which is what the dry run counts and reports. It came in
    /// with syncing, as `Syncing.edited`, and outlived it: the fold is gone
    /// but the import still has to say which of a hundred hosts in a file it
    /// would actually touch.
    ///
    /// `os`, `osSeen` and `osName` are the far end's answers rather than
    /// anything typed, and `revised` is a stamp the store carries rather
    /// than anything a person set. `hasPassword` is left out too: it says
    /// that *this* Mac's keychain holds one, which an imported record cannot
    /// know and the export never carries.
    static func edited(_ a: Shellhand.Host, from b: Shellhand.Host) -> Bool {
        a.name != b.name || a.addr != b.addr || a.port != b.port || a.user != b.user
            || a.keyPath != b.keyPath || a.identityId != b.identityId
            || a.proxyJump != b.proxyJump
            || a.groupId != b.groupId || a.tags != b.tags || a.sshOptions != b.sshOptions
            || a.forwardAgent != b.forwardAgent || a.theme != b.theme
            || a.startupId != b.startupId || a.logsInWith != b.logsInWith
    }

    static func edited(_ a: Shellhand.Group, from b: Shellhand.Group) -> Bool {
        a.name != b.name || a.parentId != b.parentId || a.user != b.user
            || a.keyPath != b.keyPath || a.identityId != b.identityId
            || a.proxyJump != b.proxyJump
            || a.sshOptions != b.sshOptions || a.forwardAgent != b.forwardAgent
            || a.theme != b.theme || a.startupId != b.startupId
            || a.logsInWith != b.logsInWith
    }

    static func edited(_ a: Shellhand.Identity, from b: Shellhand.Identity) -> Bool {
        a.name != b.name || a.kind != b.kind || a.user != b.user || a.keyPath != b.keyPath
    }
}

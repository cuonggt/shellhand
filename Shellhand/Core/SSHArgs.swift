import Foundation

/// One end of a connection, as the argv builder needs it: a host of yours, or
/// a hop standing in front of one.
nonisolated struct Endpoint: Sendable, Hashable {
    var addr = ""
    /// As stored. Nothing means ssh's own default, and `-p` is left off.
    var port = 0
    var user = ""
    var keyPath = ""
    /// The name ssh's own config knows this machine by, where it knows one.
    var alias = ""
    /// A jump host that is not one of yours, left for ssh to interpret.
    var proxyJumpText = ""
    /// This end's own `-o` settings, nearest first.
    var options: [String] = []
    var forwardAgent: Bool?
    /// Where this end's password is kept (`Keychain.account`), empty for
    /// none: what decides whether an unattended ssh reaching it may ask for
    /// one (`SSHArgs.unattended(at:)`).
    var password = ""

    /// user@addr, or the address alone.
    var target: String { user.isEmpty ? addr : user + "@" + addr }

    /// The address a hop in front of this one has to reach, written out rather
    /// than left to ssh's %h and %p.
    var forwardTarget: String { "[\(addr)]:\(Resolver.portOr22(port))" }
}

extension Resolved {
    /// This host and the chain in front of it, nearest hop first — what the
    /// argv builder walks.
    nonisolated var endpoints: [Endpoint] {
        var out = [Endpoint(
            addr: host.addr, port: host.port, user: user, keyPath: keyPath,
            alias: alias,
            // Where the chain resolved, the hops carry it; what is left here is
            // a destination ssh has to make sense of on its own.
            proxyJumpText: jumps.isEmpty ? proxyJump : "",
            options: sshOptions, forwardAgent: forwardAgent, password: passwordAccount)]
        out += jumps.map {
            Endpoint(
                addr: $0.addr, port: $0.port, user: $0.user, keyPath: $0.keyPath,
                alias: $0.alias,
                options: $0.options, forwardAgent: $0.forwardAgent, password: $0.passwordAccount)
        }
        return out
    }
}

/// The OpenSSH invocations Shellhand makes.
///
/// Every connection goes through here — the sessions, the tunnels, the script
/// runs and the file browser — so connection behaviour cannot drift between
/// them. `SSHArgsTests` pins the line it produces, so a change that alters
/// how a host is reached shows up as a failing test rather than a surprise.
nonisolated enum SSHArgs {
    // MARK: options that hold for every connection

    private static let lock = NSLock()
    nonisolated(unsafe) private static var options: [String] = []

    /// `-o` settings applied to every invocation, mirroring ssh's own flag.
    /// Set once at startup, before any connection is made.
    static func setGlobalOptions(_ list: [String]) {
        lock.lock()
        defer { lock.unlock() }
        options = list
    }

    static var globalOptions: [String] {
        lock.lock()
        defer { lock.unlock() }
        return options
    }

    /// What is wrong with an `-o` setting, or nil where ssh will take it.
    ///
    /// ssh reads one as it reads a line of a config file: a keyword, then
    /// whitespace or an `=`, then the argument. `BatchMode=yes`, `BatchMode
    /// yes` and `SetEnv FOO=bar` are all fine. What this refuses is a keyword
    /// with nothing after it — written into a config that was carried to every
    /// connection, and every one of them failed with ssh's words for a command
    /// line nobody had typed. The keyword itself is left to ssh, which knows
    /// them all and says which one it did not recognise.
    static func optionProblem(_ option: String) -> String? {
        let text = option.trimmingCharacters(in: .whitespaces)
        if text.isEmpty { return "is empty" }
        guard let i = text.firstIndex(where: { $0 == "=" || $0.isWhitespace }) else {
            return "has no value"
        }
        if i == text.startIndex { return "starts with its separator, so it names no setting" }
        let rest = text[i...].trimmingCharacters(in: .whitespaces)
        let value = rest.drop { $0 == "=" }.trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? "has no value" : nil
    }

    // MARK: the invocation

    /// The argv to reach a host, without the program name.
    ///
    /// `extra` is inserted before the target, which is where ssh wants flags
    /// like `-N` and `-W`. `fixed` are settings the caller cannot let anything
    /// override, so they lead — ssh keeps the first value it sees — and they
    /// are carried down every hop, because a hop stopping at a prompt inside a
    /// detached session is a tunnel that reports itself up while carrying
    /// nothing.
    ///
    /// `ownKnownHosts` is off for the **line the window shows and copies**,
    /// which is the one place it is left out: it is the same two settings for
    /// every host, says nothing about this one, and carries an absolute path
    /// off this Mac into every screenshot anybody shares — the README's own
    /// picture included, which is taken under test and would show a scratch
    /// path. A line pasted into a shell uses that shell's `known_hosts`, which
    /// is the right file for a line run there. It defaults **on**, so a new
    /// way of connecting cannot quietly go back to writing `~/.ssh`.
    static func build(
        _ resolved: Resolved, fixed: [String] = [], extra: [String] = [],
        ownKnownHosts: Bool = true
    ) -> [String] {
        build(resolved.endpoints, at: 0, fixed: fixed, extra: extra,
              ownKnownHosts: ownKnownHosts && !resolved.configNamesKnownHosts,
              keepAlive: !resolved.configKeepsAlive)
    }

    /// The argv for invoking a remote subsystem, such as `sftp`. ssh puts the
    /// subsystem name where a remote command would go.
    ///
    /// `opts` are preferences and go where `build` puts them, after the global
    /// options, so LogLevel can still be raised for a look at what ssh is
    /// doing.
    ///
    /// `each` adds what one end of the chain must not have overridden and the
    /// others must not be given — an unattended child's own BatchMode, or its
    /// own way of answering (`unattended(at:)`) — after `fixed`, at the head
    /// of that end's ssh alone.
    static func subsystem(
        _ resolved: Resolved, _ name: String, fixed: [String] = [], opts: [String] = [],
        each: (@Sendable (Endpoint) -> [String])? = nil, ownKnownHosts: Bool = true
    ) -> [String] {
        build(resolved.endpoints, at: 0, fixed: fixed, extra: ["-s"] + opts, each: each,
              ownKnownHosts: ownKnownHosts && !resolved.configNamesKnownHosts,
              keepAlive: !resolved.configKeepsAlive) + [name]
    }

    /// The argv for running one command on the host and coming straight
    /// back, which is what a connection test is: ssh puts a remote command
    /// where `subsystem` puts the subsystem's name, so this is that function
    /// with the `-s` taken off.
    ///
    /// `each` matters here for the reason it matters to an sftp child: what
    /// one end of the chain must not have overridden goes at the head of its
    /// own ssh alone. Without it a bastion that logs in with a key, in front
    /// of a host that takes a password, is told to try nothing but a
    /// password — which is how SFTP came to be turned away at the bastion of
    /// the commonest setup there is.
    static func running(
        _ resolved: Resolved, _ command: String, fixed: [String] = [], opts: [String] = [],
        each: (@Sendable (Endpoint) -> [String])? = nil, ownKnownHosts: Bool = true
    ) -> [String] {
        build(resolved.endpoints, at: 0, fixed: fixed, extra: opts, each: each,
              ownKnownHosts: ownKnownHosts && !resolved.configNamesKnownHosts,
              keepAlive: !resolved.configKeepsAlive) + [command]
    }

    /// What a test runs on the far side: a shell builtin that exists
    /// everywhere and says nothing. The point is reaching a shell at all —
    /// anything that printed would have to be read, and anything not a
    /// builtin is a `PATH` away from being somebody's false failure.
    static let testCommand = "true"

    /// How long a test waits for one hop, and how long the whole of it may
    /// take. Per hop because ssh counts it per connection; a chain of three
    /// may legitimately take three times as long as one.
    static let testConnectSeconds = 10

    /// The options a test adds to every hop: a bounded wait, and never a
    /// prompt — the window is a sheet, and there is nowhere in it to answer
    /// ssh.
    static func testing(at end: Endpoint) -> [String] {
        ["-o", "ConnectTimeout=\(testConnectSeconds)"] + unattended(at: end)
    }

    // MARK: keeping a connection alive

    /// How long a connection may go quiet before ssh asks the far end to
    /// answer: every connection is given it unless something nearer says
    /// otherwise. A router, a NAT or a firewall along the way forgets a
    /// connection that carries nothing for long enough, and ssh finds out
    /// only when it next writes — "client_loop: send disconnect: Broken
    /// pipe", from a tab left alone on a Mac that never slept. Thirty
    /// seconds is well inside the few minutes most of them allow, and
    /// ssh's own count of three unanswered ends a connection that is really
    /// gone in about a minute and a half, where it froze until a write gave
    /// up.
    static let keepAliveSeconds = 30

    /// What `keepAliveSeconds` puts on the command line: **last of the `-o`
    /// settings**, so the host's own, its groups' and the settings file's
    /// all come first and ssh keeps theirs — `ServerAliveInterval=0` in any
    /// of them turns it off — and **not where ssh's own config sets one**
    /// for the machine (`Resolved.configKeepsAlive`), since the command
    /// line comes before every config. Only the ssh that reaches the host
    /// is given it: its keepalives cross every hop on the way, so they keep
    /// the jump hosts' connections busy too.
    static var keepingAlive: [String] { ["-o", "ServerAliveInterval=\(keepAliveSeconds)"] }

    private static func build(
        _ chain: [Endpoint], at index: Int, fixed: [String], extra: [String],
        each: (@Sendable (Endpoint) -> [String])? = nil,
        ownKnownHosts: Bool = false, keepAlive: Bool = false
    ) -> [String] {
        guard index < chain.count else { return [] }
        let end = chain[index]
        var args = fixed + (each?(end) ?? [])

        // This host's own, and its groups', before the ones every connection
        // gets: a setting written against one machine should beat the default
        // written for all of them, and ssh keeps the first it is given.
        if let forwardAgent = end.forwardAgent {
            args += ["-o", "ForwardAgent=" + (forwardAgent ? "yes" : "no")]
        }
        for option in end.options { args += ["-o", option] }
        for option in globalOptions { args += ["-o", option] }
        // This app's own `known_hosts` rather than the one your shell writes,
        // and so after everything that could say otherwise — but **at every
        // hop**, since each `ssh` in a chain checks the key of the machine it
        // reaches and writes down what it learns. Given to the host's alone,
        // the hops went on recording keys in `~/.ssh/known_hosts`.
        if ownKnownHosts { args += KnownHosts.options }
        if keepAlive { args += keepingAlive }

        if end.port != 0 && end.port != 22 { args += ["-p", String(end.port)] }
        if !end.keyPath.isEmpty { args += ["-i", end.keyPath] }

        if index + 1 < chain.count {
            // ssh -J hands the hop only -l, -p and -v, so the hop's own key and
            // options would be dropped. Spelling the inner connection out is
            // what ssh does internally anyway, and it composes: a hop behind
            // another hop carries its own ProxyCommand.
            let inner = proxyCommand(
                chain, at: index + 1, reaching: end.forwardTarget, fixed: fixed, each: each,
                ownKnownHosts: ownKnownHosts)
            args += ["-o", "ProxyCommand=" + inner]
        } else if !end.proxyJumpText.isEmpty {
            // Not one of ours, so it is already an ssh destination.
            args += ["-J", end.proxyJumpText]
        }

        args += extra

        if end.alias.isEmpty || end.alias == end.addr {
            // Where the alias is the address itself, the address already names
            // the block and there is nothing to add.
            return args + [end.target]
        }
        // By the name ssh's own config gives this machine, so the block written
        // under it applies — ssh picks blocks by the name it is handed, and
        // handed the address it passed over all of them. HostName pins the
        // address, so the alias decides only which settings apply and never
        // which machine is reached.
        //
        // A % is doubled because ssh expands tokens in HostName and nowhere in
        // the destination: an address holding one, as an IPv6 address with its
        // zone does — fe80::1%en0 — would otherwise be refused outright.
        let dest = end.user.isEmpty ? end.alias : end.user + "@" + end.alias
        return args + ["-o", "HostName=" + end.addr.replacingOccurrences(of: "%", with: "%%"), dest]
    }

    /// The ssh invocation that opens a channel through a hop to an address, for
    /// use as another connection's ProxyCommand.
    ///
    /// `-W` makes the hop forward stdio to that address, which is what ssh's
    /// own implicit ProxyCommand does. The address is written out rather than
    /// left to ssh's %h and %p: those are expanded by the outermost ssh across
    /// the whole nested command, so in a chain every hop was handed the final
    /// destination — the first hop dialled it directly and the ones in between
    /// were never contacted at all.
    private static func proxyCommand(
        _ chain: [Endpoint], at index: Int, reaching dest: String, fixed: [String],
        each: (@Sendable (Endpoint) -> [String])? = nil, ownKnownHosts: Bool = false
    ) -> String {
        let inner = ["ssh"] + build(
            chain, at: index, fixed: fixed, extra: ["-W", dest], each: each,
            ownKnownHosts: ownKnownHosts)
        return inner.map(shellQuote).joined(separator: " ")
    }

    /// Makes one argument safe for the shell that runs a ProxyCommand.
    ///
    /// ssh runs it through the login shell, not /bin/sh, so glob characters
    /// matter: an unquoted `-W [%h]:%p` is a bracket expression, and zsh treats
    /// a pattern that matches nothing as a fatal error rather than passing it
    /// through. Key paths and addresses are yours to write, so they can hold
    /// spaces and anything else a shell would act on. %h and %p survive
    /// quoting: ssh substitutes them before the shell ever sees the string.
    static func shellQuote(_ s: String) -> String {
        if s.isEmpty { return "''" }
        let safe = s.allSatisfy { c in
            c.isASCII && (c.isLetter || c.isNumber || "@%_+=:,./-".contains(c))
        }
        if safe { return s }
        return "'" + s.replacingOccurrences(of: "'", with: "'\"'\"'") + "'"
    }

    // MARK: connections nobody is sitting in front of

    /// The options for a connection with nobody in front of it: a tunnel in a
    /// detached tmux session, or an sftp child whose stdin carries the protocol
    /// rather than a keyboard.
    ///
    /// BatchMode is how that is said: every prompt off, so a connection
    /// nobody is watching fails rather than waits. It also means a host that
    /// takes only a password cannot be reached this way at all — there is
    /// nothing left to answer with now that credentials are gone, and a
    /// transfer that hangs on an invisible prompt is the worse of the two.
    static let unattended = ["-o", "BatchMode=yes"]

    /// The options for a connection with nobody in front of it that **does**
    /// have an answer ready: a password in the keychain — the host's own, an
    /// identity's or a group's — handed to ssh by the askpass helper.
    ///
    /// BatchMode is absent on purpose — it turns every prompt off, the one
    /// the helper exists to answer included — and these two take its place:
    ///
    /// `PreferredAuthentications` because ssh would otherwise offer every key
    /// the agent holds before it ever reaches the password, and could get in
    /// as somebody else entirely; `NumberOfPasswordPrompts=1` because a
    /// password that has gone stale should fail once rather than three
    /// times, each one a keychain read answering the same wrong thing.
    ///
    /// **The key first where one is set**: a host with both is meant to log
    /// in with the key and fall back on the password, as a terminal tab's
    /// ssh does — so `publickey` leads, ahead of the two ways a password is
    /// asked for. Where none is set the password is all there is.
    ///
    /// They lead, with the rest of what nothing may override, so a config's
    /// own value cannot come first — ssh keeps the first it is given.
    static func answering(_ resolved: Resolved) -> [String] {
        answering(keyPath: resolved.keyPath)
    }

    static func answering(keyPath: String) -> [String] {
        let ways = keyPath.trimmingCharacters(in: .whitespaces).isEmpty
            ? "keyboard-interactive,password" : "publickey,keyboard-interactive,password"
        return ["-o", "PreferredAuthentications=\(ways)", "-o", "NumberOfPasswordPrompts=1"]
    }

    /// Which of the two the host itself gets: an answer ready, or every
    /// prompt off.
    static func unattended(_ resolved: Resolved) -> [String] {
        unattended(at: resolved.endpoints[0])
    }

    /// The same for one end of a chain — the host, or a jump host in front
    /// of it — **from its own key and password**, at the head of its own ssh
    /// alone. It was the host's, carried down every hop: a bastion that logs
    /// in with a key, in front of a host that takes a password, was told to
    /// try nothing but a password and turned SFTP away at the bastion.
    static func unattended(at end: Endpoint) -> [String] {
        end.password.isEmpty ? unattended : answering(keyPath: end.keyPath)
    }
}

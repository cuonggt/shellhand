import SwiftUI

// The three modifiers every pane here carries do one job each:
// `.formStyle(.grouped)` gives the inset rounded sections, `.scrollContent
// Background(.hidden)` lets the window's glass through instead of painting an
// opaque sheet over it, and the top margin keeps the first section off the
// toolbar.

/// How the app behaves, and where it keeps what it knows.
struct GeneralSettingsPane: View {
    /// True, which is also what `Closing.confirms` answers when nothing is
    /// stored. Nothing read this key from the day the switch was added until
    /// `Closing` did.
    @AppStorage(Closing.setting) private var confirmClose = true
    /// True, which is also what `Host.asks` answers when nothing is stored.
    @AppStorage(Host.askingSetting) private var asksHosts = true
    @State private var updates = Updates.shared
    let storePath: String
    let configPath: String
    /// Bumped once the settings file has been made, so the button below it
    /// is drawn again as Open.
    @State private var made = 0
    @State private var trouble: String?

    var body: some View {
        Form {
            // Here rather than in a pane of its own: a fourth pane holding
            // one switch would say updates are a subject, and they are one
            // line about how the app behaves. Check Now sits beside the
            // switch as well as in the app menu, because this is where you
            // come when you are wondering what version you are on — the
            // build number is in the corner of this very window.
            Section("Updates") {
                Toggle(isOn: Binding(
                    get: { updates.automatic },
                    set: { updates.automatic = $0 }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Check for updates automatically")
                        Text("Releases are published on GitHub; this looks "
                            + "there and offers what it finds.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)

                Button("Check Now\u{2026}") { updates.check() }
                    .disabled(!updates.canCheck)
            }

            Section("Closing") {
                Toggle(isOn: $confirmClose) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Ask before ending sessions and transfers")
                        Text("Closing a tab or a window, reconnecting, or quitting asks "
                            + "first while a session is still running or a file is still "
                            + "moving.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
            }

            Section("Hosts") {
                Toggle(isOn: $asksHosts) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Ask each host what system it runs")
                        // The path held whole, a word joiner after each slash and
                        // a hyphen that does not break: "/" ended one line and
                        // "etc/os-release" began the next.
                        Text("Once a day, when you connect, Shellhand logs in a second time, "
                            + "without a prompt, to read /\u{2060}etc/\u{2060}os\u{2011}release "
                            + "and draw the system's mark. Turn this off if a second login would "
                            + "set off an alert. Marks already learned stay.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
            }

            // One name for it — this row said "ssh options", the host
            // editor "Settings" and the palette's caption "your settings
            // file" — and a way to make it, which nothing gave.
            Section("Where things are") {
                PathRow(label: "Host list", path: storePath)
                PathRow(label: "Settings file", path: configPath)
                    .id(made)
                Button(settingsFileThere ? "Open Settings File" : "Create Settings File") {
                    openSettingsFile()
                }
                Text("The list is this app's own. The settings file is yours to edit: ssh "
                    + "options for every connection, and palettes of your own. It is read "
                    + "each time Shellhand opens.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let trouble {
                    Text(trouble)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .selectable(trouble)
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 8, for: .scrollContent)
    }

    /// Read on each drawing — after `made` moves, too — so the button says
    /// what it will do.
    private var settingsFileThere: Bool {
        _ = made
        return FileManager.default.fileExists(atPath: configPath)
    }

    /// Makes the file from `Config.template` if there is none — never over
    /// one — and opens it: in whatever opens YAML here, or TextEdit where
    /// nothing does.
    private func openSettingsFile() {
        do {
            try Config.create(at: configPath)
            made += 1
            trouble = nil
        } catch {
            trouble = "Couldn't make the settings file: \(error.localizedDescription)"
            return
        }
        let url = URL(fileURLWithPath: configPath)
        if NSWorkspace.shared.urlForApplication(toOpen: url) != nil {
            NSWorkspace.shared.open(url)
        } else {
            NSWorkspace.shared.open(
                [url], withApplicationAt: URL(fileURLWithPath: "/System/Applications/TextEdit.app"),
                configuration: NSWorkspace.OpenConfiguration())
        }
    }
}

/// What a new terminal comes up looking like.
struct TerminalSettingsPane: View {
    @AppStorage("defaultFontSize") private var fontSize = 12.0
    /// Empty for SF Mono, which is also what `TerminalFont.preferred` reads
    /// when nothing is stored. Writing it is all that reaches open sessions.
    @AppStorage(TerminalFont.setting) private var fontFamily = ""
    @AppStorage(Themes.settingKey) private var theme = Themes.systemName
    /// False, which is also what `TerminalSession.prefersOptionAsMeta` reads
    /// when nothing is stored — so the switch and the terminals agree on a
    /// fresh install. Writing it is all that reaches the open sessions.
    @AppStorage(TerminalSession.optionAsMetaSetting) private var optionAsMeta = false

    var body: some View {
        Form {
            // No header: the row is Colours, the setting's one name in the
            // editors and the inspectors too — "System from Settings" sent
            // you here to a row called Palette — and a header over it would
            // say the same word twice. And first, where a pane's first group
            // often goes headless: after Text, it read as Text's, 14pt under
            // it where headed groups stand 61.5pt apart.
            Section {
                // Chosen by looking at it, as everywhere a palette is; with
                // no row for inheriting, since this is what everything else
                // inherits.
                LabeledContent("Colours") {
                    PaletteChoice(
                        chosen: theme, inherited: nil, inheritedPalette: nil,
                        onChoose: { theme = $0 })
                }
                .onChange(of: theme) { _, _ in
                    NotificationCenter.default.post(name: .shellhandThemeChanged, object: nil)
                }
                // The same miniature the host picker shows, at a size you
                // can look at. It was a chart of all sixteen ANSI colours,
                // which answers "what is in this palette" — a fair question,
                // and not the one anybody is asking here. What you want to
                // know when choosing is what a terminal will look like.
                TerminalMiniature(palette: Themes.named(theme),
                                  size: CGSize(width: 160, height: 100))
                    .frame(maxWidth: .infinity, alignment: .leading)
                // Not "under themes", the settings file's key, read here as a
                // word nobody had been told.
                Text(Themes.named(theme) == nil
                    ? "The terminal's own colours. More palettes can be added in your settings file."
                    : "Open terminals repaint as soon as you choose. Going back to System takes a new one.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Text") {
                Picker("Font", selection: $fontFamily) {
                    Text(TerminalFont.systemName).tag("")
                    // Stored but not on this Mac — the setting came with a
                    // migration — so the picker says what is stored while the
                    // terminals fall back to SF Mono.
                    if !fontFamily.isEmpty && !TerminalFont.onThisMac.contains(fontFamily) {
                        Text("\(fontFamily) (not installed)").tag(fontFamily)
                    }
                    Divider()
                    ForEach(TerminalFont.onThisMac, id: \.self) { family in
                        Text(family).tag(family)
                    }
                }
                .pickerStyle(.menu)
                LabeledContent("Size") {
                    HStack(spacing: 12) {
                        Slider(value: $fontSize, in: 9...24, step: 1)
                            .frame(width: 180)
                        // Black, as a value set here is beside it: grey in
                        // this app says inherited.
                        Text(fontSize.formatted(.number.precision(.fractionLength(0))))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                            .frame(width: 24, alignment: .trailing)
                    }
                }
                // A font is chosen by looking at it, as a palette is: a line
                // a terminal might show, in the font and size chosen, with the
                // characters fonts most often confuse — whole at any size, on
                // two lines where one will not hold it. Held to one, it lost
                // "{} [] =>", what it is there to show, from about 19pt.
                ViewThatFits(in: .horizontal) {
                    Text("deploy@web:~$ ls -l  0O 1lI {} [] =>")
                        .lineLimit(1)
                    Text("deploy@web:~$ ls -l\n0O 1lI {} [] =>")
                }
                .font(Font(TerminalFont.font(named: fontFamily, size: fontSize) as CTFont))
                .textSelection(.enabled)
                // The keys last: mid-sentence, "⌘-" ended a line above
                // "change", and read as "⌘-change".
                Text("Sessions take the font as soon as you choose. New ones start at this size; "
                    + "resize the one in front with ⌘+ and ⌘-.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Keyboard") {
                Toggle(isOn: $optionAsMeta) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Use Option as Meta key")
                        Text("On for shell shortcuts like ⌥B and ⌥F. Off, Option types what "
                            + "your keyboard puts on it, like @ or | on many layouts outside the US.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 8, for: .scrollContent)
    }
}

/// Moving files about.
struct FilesSettingsPane: View {
    @AppStorage("transferWidth") private var transferWidth = TransferQueue.defaultWidth

    var body: some View {
        Form {
            Section("Transfers") {
                // The number beside its stepper, as Size's beside its slider:
                // drawn as the stepper's label, it sat with "At once" at the
                // left and the arrows 330pt away at the right.
                LabeledContent("At once") {
                    HStack(spacing: 12) {
                        // Black, as Size's number is.
                        Text("\(transferWidth)")
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                            .frame(width: 24, alignment: .trailing)
                        Stepper("At once", value: $transferWidth, in: TransferQueue.widths)
                            .labelsHidden()
                    }
                }
                .onChange(of: transferWidth) { _, now in
                    Task { await Core.shared.setTransferWidth(now) }
                }
                Text("The rest wait their turn. More at once share the same "
                    + "connection, so each one takes longer to arrive.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 8, for: .scrollContent)
    }
}

/// A path with a way to get to it, which on a Mac means Finder.
struct PathRow: View {
    let label: String
    let path: String

    /// The path under its name rather than beside it. Beside it, a
    /// `LabeledContent` wrapped the long one onto a second line and left the
    /// short one on the first, so two rows of the same kind did not match.
    var body: some View {
        let there = FileManager.default.fileExists(atPath: path)
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    // Said as an ssh config that is not there is said: a
                    // settings file nobody had made showed its path as one
                    // would be, beside a greyed Reveal in Finder that said
                    // nothing of why.
                    if !there {
                        Text("No file at")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize()
                    }
                    Text(shown)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        // From the front: the end is the file, which is the
                        // part that says which of the two this is.
                        .truncationMode(.head)
                        .lineLimit(1)
                        .textSelection(.enabled)
                        .help(path)
                }
            }
            Spacer(minLength: 4)
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
            } label: {
                Image(systemName: "arrow.up.forward.app").foregroundStyle(.controlIcon(there))
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Reveal \(label) in Finder")
            .help("Reveal in Finder")
            .disabled(!there)
        }
    }

    private var shown: String {
        let home = NSHomeDirectory()
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }
}

/// The folder the host list is kept in sync through.
///
/// One path and a switch, because that is the whole of it: there is no server
/// here and no account, so the only thing to decide is which folder both Macs
/// can see. What the file holds is `Portable` at version 6 and what a fold
/// does about it is `Syncing`.
struct SyncSettingsPane: View {
    let storePath: String
    @State private var choosing = false

    private var sync: SyncFolder { SyncFolder.shared(for: storePath) }

    var body: some View {
        Form {
            // Headless, and first, as the Terminal pane's Colours is: the
            // rows say Sync folder and the pane is called Sync, so a header
            // would say the word a third time.
            Section {
                if sync.on {
                    PathRow(label: "Sync file", path: sync.path)
                    HStack {
                        Button("Change Folder\u{2026}") { choosing = true }
                        Button("Turn Off") { sync.turnOff() }
                    }
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Button("Choose Folder\u{2026}") { choosing = true }
                    Text("Shellhand writes \(SyncFolder.filename) into a folder you choose "
                        + "and folds it back in when it changes. Put that folder anywhere "
                        + "both Macs can see it \u{2014} iCloud Drive, Dropbox, Syncthing, a "
                        + "repository you keep your dotfiles in. There is no server and no "
                        + "account: Shellhand only reads and writes the file.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let trouble = sync.lastError {
                    Text(trouble)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .selectable(trouble)
                }
            }

            // What is about to happen, where two lists built apart are
            // meeting for the first time. Only then: after that a fold is
            // quiet, as the store's own watcher is.
            if let pending = sync.pending {
                Section("Before Shellhand folds these together") {
                    Text(pending.summary)
                    if !losing(pending).isEmpty {
                        Text("This Mac would lose \(losing(pending).joined(separator: ", ")).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Button("Sync") { Task { await sync.confirm() } }
                            .buttonStyle(.borderedProminent)
                        Button("Cancel") { sync.cancel() }
                    }
                }
            }

            Section("What does not travel") {
                // The rule the export keeps, said where somebody is deciding
                // whether to put this file in a repository.
                Text("No password, and not even the fact that there is one: a host's, a "
                    + "group's and an identity's each stay in their own Mac's keychain, so "
                    + "type them in once on each. A key is a path to one, never the key "
                    + "itself. Everything else about the list crosses.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 8, for: .scrollContent)
        .fileImporter(
            isPresented: $choosing, allowedContentTypes: [.folder]
        ) { result in
            guard case let .success(url) = result else { return }
            Task { await sync.propose(folder: url.path) }
        }
        // Its own view's panel, so the folder it offers reaches no other:
        // the export's panel opened wherever a panel last chose.
        .fileDialogDefaultDirectory(YAMLDocument.exportFolder)
    }

    /// Where it stands, in one line: what the last fold came to and when.
    private var status: String {
        if sync.working { return "Syncing\u{2026}" }
        guard let when = sync.lastSynced else {
            return "Nothing folded yet. Shellhand looks when the file changes."
        }
        let said = sync.lastSummary ?? "Already up to date"
        return "\(said) \u{00b7} \(when.formatted(date: .omitted, time: .shortened))"
    }

    /// What a first fold would take off this Mac, named — the one thing in a
    /// fold worth stopping for. Six at most, since the point is to recognise
    /// the list rather than to read all of it.
    private func losing(_ report: SyncReport) -> [String] {
        let gone = report.changes.filter { $0.action == "delete" }.map(\.name)
        guard gone.count > 6 else { return gone }
        return gone.prefix(5) + ["and \(gone.count - 5) more"]
    }
}

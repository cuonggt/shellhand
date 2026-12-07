import SwiftUI

/// What the menu bar can ask the front window to do.
///
/// Menus live on the Scene and the state lives in the window, so the window
/// publishes its actions as a focused value and the commands read them. That
/// is also why the shortcuts are here rather than on buttons: a shortcut on a
/// toolbar button works, but it appears in no menu, so nobody discovers it —
/// and four of them were on invisible buttons stacked behind the terminal.
@MainActor
struct AppActions {
    var newTab: () -> Void = {}
    var newLocalShell: () -> Void = {}
    var newHost: () -> Void = {}
    /// A host filed under one group in particular, from that group's own menu.
    /// The group is handed over rather than read back out of the selection,
    /// so this does not depend on right-clicking a row having selected it,
    /// and so New Host… in the File menu goes on making a host with no group.
    var newHostIn: (Group) -> Void = { _ in }
    /// The row's own actions, each handed its subject rather than reading it
    /// back out of the selection — the same reason `newHostIn` takes its
    /// group, and **necessary** for a card in the grid: `contextMenu` on a
    /// card does not select it, so a menu that read the selection would edit
    /// or delete whatever happened to be picked before.
    var onHost = HostActions()
    /// The same for a group's own menu. Its Edit, Delete and New Group Inside
    /// read the selection until these existed, so on a card in the grid they
    /// acted on whichever group was picked before: "Delete Group…" opened on
    /// EU asked to delete Production.
    var onGroup = GroupActions()

    struct HostActions {
        var edit: (Host) -> Void = { _ in }
        var duplicate: (Host) -> Void = { _ in }
        var delete: (Host) -> Void = { _ in }
        var copyCommand: (Host) -> Void = { _ in }
    }

    struct GroupActions {
        var newGroupIn: (Group) -> Void = { _ in }
        var edit: (Group) -> Void = { _ in }
        var delete: (Group) -> Void = { _ in }
    }
    var editHost: () -> Void = {}
    /// Opens the editor on a copy of whatever host is the subject, which is
    /// nothing in the list until Add.
    var duplicateHost: () -> Void = {}
    /// Asks the window to open the file window. It cannot be done from here:
    /// `openWindow` is inert both in a `Commands` body and when captured into
    /// one of these closures — only a live view can call it — so this nudges
    /// the window, which does it where the environment is real.
    var openFiles: () -> Void = {}
    /// Selecting the hosts tab, which is not the same as bringing the window
    /// forward — the app menu's Hosts does both.
    var showHosts: () -> Void = {}
    /// Files on one host in particular, from that host's own menu.
    var openFilesOn: (Host) -> Void = { _ in }
    var newGroup: () -> Void = {}
    var editGroup: () -> Void = {}
    /// Asks; the window is where the question is put, because deleting is not
    /// something a menu should do on the way past.
    var deleteHost: () -> Void = {}
    var deleteGroup: () -> Void = {}
    var copyAsCommand: () -> Void = {}
    var connect: () -> Void = {}
    var reconnect: () -> Void = {}
    /// Gives up on the connection being made in the tab in front.
    var stopConnecting: () -> Void = {}
    var closeTab: () -> Void = {}
    var toggleSplit: () -> Void = {}
    var quickConnect: () -> Void = {}
    var openImport: () -> Void = {}
    /// The identities manager. In File because its items act on the list, as
    /// Import and Export do, and an identity is part of the list.
    var openIdentities: () -> Void = {}
    /// The snippets manager, beside it and in File for the same reason: a
    /// snippet is part of the list, and the export carries it.
    var openSnippets: () -> Void = {}
    /// The snippets, for the Terminal menu's two submenus. The records
    /// themselves rather than names, since sending one needs its script and
    /// a menu built from names would have to look each up again.
    var snippets: [Snippet] = []
    /// Sends a snippet to the session in front: `run` presses return at the
    /// end of it, where pasting leaves the last line on the prompt for
    /// somebody to look at first (`Snippets.forSending`).
    var sendSnippet: (Snippet, Bool) -> Void = { _, _ in }
    var find: () -> Void = {}
    var findNext: () -> Void = {}
    var findPrevious: () -> Void = {}
    var clearScrollback: () -> Void = {}
    var biggerText: () -> Void = {}
    var smallerText: () -> Void = {}
    var actualSize: () -> Void = {}
    var toggleInspector: () -> Void = {}
    var toggleSidebar: () -> Void = {}

    /// The sessions open, for the Window menu.
    ///
    /// The sidebar is where you switch between them, and the sidebar can be
    /// collapsed — by exactly the person running six of them, to widen the
    /// terminal. This is so collapsing it does not take the switcher away.
    var openSessions: [SessionItem] = []
    var showSession: (UUID) -> Void = { _ in }
    /// The next or previous tab of the strip, round from the last to the
    /// first — `Panes.stepping` says which.
    var nextTab: () -> Void = {}
    var previousTab: () -> Void = {}

    /// The group a new group would go inside, named, so the menu item can
    /// say so — empty when it would go to the top of the list. The sidebar's
    /// own version of that item can say "Inside" and leave the row to name
    /// the group; the menu bar has no row, so it names it itself.
    var groupInside = ""

    /// What is possible right now, so menu items grey out rather than lie.
    var hasHost = false
    var hasGroup = false
    var hasSession = false
    /// Whether the session in front is still connecting.
    var canStopConnecting = false
    /// Whether the session in front has a host to reconnect to, which a
    /// local shell has not: Reconnect was live there and did nothing.
    var canReconnect = false
    /// Whether there are two things that could go side by side — terminals
    /// and SFTP tabs alike — and the one in front is one of them.
    var canSplit = false
    /// Whether a tab is shown beside the one in front, which ⌘D would close.
    var besideOpen = false
    /// Whether the inspector is up, which ⌥⌘I would close.
    var inspectorShown = false
    /// Whether the sidebar is out, which ⌃⌘S would put away.
    var sidebarShown = false
    /// Whether the strip holds more than the hosts, so stepping goes anywhere.
    var canStepTabs = false
    /// File ▸ Export…: the list as YAML, the way the import sheet's Export…
    /// writes it. It lived only in that sheet, behind a button labelled
    /// Import.
    var exportList: () -> Void = {}
    /// Whether there is a list to export.
    var canExport = false
    /// Whether ⌘T has anything to open — another of the session in front,
    /// or with the hosts in front the host selected. `Panes.newTab` decides;
    /// it used to be `hasHost`, which greyed ⌘T out in a terminal whenever
    /// the list had a group picked.
    var canNewTab = false
}

/// One open session, named short enough for a menu.
nonisolated struct SessionItem: Identifiable, Hashable {
    let id: UUID
    let title: String
}

struct AppActionsKey: FocusedValueKey {
    typealias Value = AppActions
}

extension FocusedValues {
    var appActions: AppActions? {
        get { self[AppActionsKey.self] }
        set { self[AppActionsKey.self] = newValue }
    }
}

struct ShellhandCommands: Commands {
    @FocusedValue(\.appActions) private var actions

    /// Settings needs these to say where the host list and the ssh options
    /// are; they come down from the app rather than through `AppActions`,
    /// because they are the same whatever window is in front.
    let storePath: String
    let configPath: String

    /// One item that does two things, so it says which: a group selected in
    /// the sidebar means the new one goes inside it, and nothing selected
    /// means the top of the list. Without this the only way to find out was
    /// to open the editor and read its parent picker.
    /// The SFTP window's model while it is in front (`FilesInFront`).
    private var sftp: FilesModel? { FilesInFront.shared.model }

    private var newGroupTitle: String {
        let inside = actions?.groupInside ?? ""
        return inside.isEmpty ? "New Group…" : "New Group Inside \(inside)…"
    }

    /// What acts on the connection in the session in front.
    @ViewBuilder private var sessionItems: some View {
        Button("Reconnect") { actions?.reconnect() }
            // Not ⌘R while SFTP is in front, where the key is its Refresh
            // button's: the bar named it a greyed Reconnect there.
            .keyboardShortcut(sftp == nil ? KeyboardShortcut("r", modifiers: .command) : nil)
            .disabled(!(actions?.canReconnect ?? false))
        // ⌘., the Mac's key for giving up on something under way, and only
        // while a connection is. Disabled, it still takes the key — a menu
        // item does — which nothing else here wants.
        Button("Stop Connecting") { actions?.stopConnecting() }
            .keyboardShortcut(".", modifiers: .command)
            .disabled(!(actions?.canStopConnecting ?? false))
        Divider()
        Button(Panes.splitTitle(besideOpen: actions?.besideOpen ?? false)) { actions?.toggleSplit() }
            .keyboardShortcut("d", modifiers: .command)
            .disabled(!(actions?.canSplit ?? false))
        Divider()
        // ⌥⌘K, Terminal.app's own key for this. ⌘K, which clears in
        // Terminal.app, iTerm2 and Ghostty, stays Quick Connect's.
        Button("Clear Scrollback") { actions?.clearScrollback() }
            .keyboardShortcut("k", modifiers: [.command, .option])
            .disabled(!(actions?.hasSession ?? false))
    }

    /// The snippets, as two submenus rather than one with a modifier on it.
    ///
    /// **Two actions, said rather than hidden.** Running types the script and
    /// presses return; pasting leaves it on the prompt to be looked at and
    /// returned by hand, which is what somebody does with a script that
    /// deletes things. A held-down Option would make the second
    /// undiscoverable, and this app's rule about shortcuts is that a key
    /// nobody can see is a key nobody finds.
    ///
    /// Here rather than in Host, where the cut implementation had them: a
    /// menu is named for what its items act on, and these act on the session
    /// in front. That is also what gates them, and why both grey out with no
    /// terminal — and with no snippets, where an empty submenu is a dead end
    /// rather than an invitation.
    @ViewBuilder private var snippetItems: some View {
        Divider()
        Menu("Run Snippet") {
            ForEach(actions?.snippets ?? []) { snippet in
                Button(snippet.name) { actions?.sendSnippet(snippet, true) }
            }
        }
        .disabled(!(actions?.hasSession ?? false) || (actions?.snippets ?? []).isEmpty)
        Menu("Paste Snippet") {
            ForEach(actions?.snippets ?? []) { snippet in
                Button(snippet.name) { actions?.sendSnippet(snippet, false) }
            }
        }
        .disabled(!(actions?.hasSession ?? false) || (actions?.snippets ?? []).isEmpty)
    }

    /// Here rather than in View, where "Bigger Text" does not say bigger than
    /// what. These size the terminal and nothing else.
    @ViewBuilder private var textSizeItems: some View {
        Divider()
        Button("Bigger Text") { actions?.biggerText() }
            .keyboardShortcut("+", modifiers: .command)
            .disabled(!(actions?.hasSession ?? false))
        Button("Smaller Text") { actions?.smallerText() }
            .keyboardShortcut("-", modifiers: .command)
            .disabled(!(actions?.hasSession ?? false))
        Button("Actual Size") { actions?.actualSize() }
            .keyboardShortcut("0", modifiers: .command)
            .disabled(!(actions?.hasSession ?? false))
    }

    /// **A `Commands` body takes ten at most on CI's Xcode 26**, whose
    /// `CommandsBuilder` stops at ten where Xcode 27's back-deploys one
    /// taking any number — so a body of eleven, then twelve, built here and
    /// failed every run on the runner from c76121f on, "extra arguments at
    /// positions #11, #12 in call". Each menu made of more than one group
    /// gathers them in a property of its own, which leaves room.
    var body: some Commands {
        appMenu

        fileMenu

        // Three menus where there was one. "Host" had grown to nineteen items
        // covering connecting, editing, deleting, copying, four unrelated
        // dialogs and two snippet submenus — which is not a menu about hosts,
        // it is everything that did not fit in File. The line between them is
        // what each item acts on, which is also what gates it: a host, the
        // session in front, or nothing at all.
        CommandMenu("Host") {
            Button("Connect") { actions?.connect() }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!(actions?.hasHost ?? false))
            Button("Quick Connect…") { actions?.quickConnect() }
                .keyboardShortcut("k", modifiers: .command)
                .disabled(actions == nil)
            Divider()
            Button("Edit Host…") { actions?.editHost() }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(!(actions?.hasHost ?? false))
            // ⇧⌘D, not Proxyman's ⌘D: that is Show Beside here, and a
            // disabled menu item still takes its key, so a second item on
            // ⌘D would never fire whatever the menus did.
            Button("Duplicate Host…") { actions?.duplicateHost() }
                .keyboardShortcut("d", modifiers: [.command, .shift])
                .disabled(!(actions?.hasHost ?? false))
            Button("Edit Group…") { actions?.editGroup() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(!(actions?.hasGroup ?? false))
            Divider()
            Button("Copy as ssh Command") { actions?.copyAsCommand() }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(!(actions?.hasHost ?? false))
            Divider()
            Button("Delete Host…") { actions?.deleteHost() }
                .disabled(!(actions?.hasHost ?? false))
            // One `.disabled`, not two. This carried a second one on `hasHost`
            // as well, so deleting a group needed a host selected too — which
            // nothing about deleting a group requires.
            Button("Delete Group…") { actions?.deleteGroup() }
                .disabled(!(actions?.hasGroup ?? false))
        }

        // Everything that acts on the session in front, and nothing that does
        // not — so the whole menu greys out together when there is no
        // terminal, rather than items greying out one by one inside a menu
        // about something else.
        // **Gathered into three properties, not written out flat.** This
        // menu stood at exactly ten children, which is all CI's Xcode 26
        // gives a `ViewBuilder` as well as a `CommandsBuilder` — so the two
        // snippet submenus would have made twelve and failed every run on the
        // runner while building here, which is the trap c76121f recorded for
        // the body above.
        CommandMenu("Terminal") {
            sessionItems
            snippetItems
            textSizeItems
        }

        // The sessions, above the window list, with ⌘1 to ⌘9 for the first
        // nine. The sidebar is where you switch between them; this is what
        // still works when the sidebar has been collapsed to widen the
        // terminal, which is exactly what somebody with six of them does.
        //
        // Stepping comes first, on ⇧⌘[ and ⇧⌘] as in Terminal.app and
        // Safari. ⌃⇧⇥ and ⌃⇥ do the same, and are not here: an item holds one
        // key, so those are `StepsTabs`'s, behind the host list.
        CommandGroup(before: .windowList) {
            Button("Show Previous Tab") { actions?.previousTab() }
                .keyboardShortcut("[", modifiers: [.command, .shift])
                .disabled(!(actions?.canStepTabs ?? false))
            Button("Show Next Tab") { actions?.nextTab() }
                .keyboardShortcut("]", modifiers: [.command, .shift])
                .disabled(!(actions?.canStepTabs ?? false))
            Divider()
            let open = actions?.openSessions ?? []
            if !open.isEmpty {
                ForEach(Array(open.prefix(9).enumerated()), id: \.element.id) { index, item in
                    Button(item.title) { actions?.showSession(item.id) }
                        .keyboardShortcut(
                            KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                }
                ForEach(Array(open.dropFirst(9))) { item in
                    Button(item.title) { actions?.showSession(item.id) }
                }
                Divider()
            }
        }

        // Find belongs beside the system's own text commands.
        CommandGroup(after: .textEditing) {
            Divider()
            // A session's scrollback, or with the hosts in front the hosts.
            Button(actions?.hasSession == true ? "Find…" : "Find Hosts…") { actions?.find() }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(actions == nil)
            Button("Find Next") { actions?.findNext() }
                .keyboardShortcut("g", modifiers: .command)
                .disabled(!(actions?.hasSession ?? false))
            Button("Find Previous") { actions?.findPrevious() }
                .keyboardShortcut("g", modifiers: [.command, .shift])
                .disabled(!(actions?.hasSession ?? false))
        }

        viewMenu

        // Replacing the system's own "Shellhand Help", which only said help
        // was not available. Needs nothing selected, like the app menu's.
        CommandGroup(replacing: .help) {
            Button("Shellhand Help") { NSWorkspace.shared.open(Help.readme) }
            Button("Report a Problem…") { NSWorkspace.shared.open(Help.reportFromHere) }
        }
    }

    /// The app menu: looking for an update, then the two things this app
    /// shows, all above Settings.
    @CommandsBuilder private var appMenu: some Commands {
        // **Hosts does not go through `AppActions`.** That is a focused scene
        // value, so it is nil whenever the host window is not the front one —
        // which is exactly when "bring the host list forward" is wanted, and
        // the item would be greyed out at the only moment it has a job.
        // `HostsWindow.front()` asks AppKit directly instead.
        //
        // SFTP does go through it, because opening the window needs the
        // store the host window holds — so with Settings in front and no
        // browser open to bring forward, it greys out rather than doing
        // nothing. Bring the host list forward and it works.
        CommandGroup(after: .appInfo) {
            Divider()
            // Straight under About, where every Mac app keeps it. Like Hosts
            // and SFTP it needs nothing selected, so it is not gated on the
            // sidebar — only on whether Sparkle can look at all, which a
            // Debug build never can, so this greys out while developing
            // rather than looking live and doing nothing.
            Button("Check for Updates\u{2026}") { Updates.shared.check() }
                .disabled(!Updates.shared.canCheck)
            Divider()
            Button("Hosts") {
                HostsWindow.front()
                actions?.showHosts()
            }
            // Fronting a browser that already exists needs no store, so it
            // works from the SFTP window itself where `AppActions` is nil.
            // Only making a new one has to go through the host window.
            Button("SFTP") {
                if !FilesWindowController.front() { actions?.openFiles() }
            }
            .keyboardShortcut("b", modifiers: .command)
            .disabled(actions == nil && !FilesWindowController.isOpen)
        }

        // Settings is a window of this app's own making, not a `Settings`
        // scene — the scene cannot be given the style mask the glass chrome
        // needs. Replacing `.appSettings` keeps the item where every Mac app
        // has it, and carries ⌘, which the scene used to give for free.
        CommandGroup(replacing: .appSettings) {
            Button("Settings\u{2026}") {
                SettingsWindowController.show(
                    storePath: storePath, configPath: configPath)
            }
            .keyboardShortcut(",", modifiers: .command)
        }
    }

    /// File: what is made new, imported and exported, and what ⌘W closes.
    @CommandsBuilder private var fileMenu: some Commands {
        // Replacing .newItem puts these where New and Open live in every
        // other Mac app, rather than adding a menu nobody looks in. Each
        // needs the host window, so with SFTP or Settings in front they grey
        // out: they were live there and did nothing.
        CommandGroup(replacing: .newItem) {
            Button("New Tab") { actions?.newTab() }
                .keyboardShortcut("t", modifiers: .command)
                .disabled(!(actions?.canNewTab ?? false))
            Button("New Local Shell") { actions?.newLocalShell() }
                .keyboardShortcut("t", modifiers: [.command, .shift])
                .disabled(actions == nil)
            Divider()
            Button("New Host…") { actions?.newHost() }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(actions == nil)
            // With SFTP in front, ⇧⌘N is its New Folder, and this says so:
            // it was New Group…, greyed, on the very key. With the ellipsis
            // New Group… has, as it asks a name before anything is made.
            if let sftp {
                Button("New Folder…") { sftp.askNewFolder() }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                    .disabled(sftp.active.listing.path.isEmpty)
            } else {
                Button(newGroupTitle) { actions?.newGroup() }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                    .disabled(actions == nil)
            }
            Button("Import…") { actions?.openImport() }
                .keyboardShortcut("i", modifiers: [.command, .shift])
                .disabled(actions == nil)
            // No key: ⇧⌘E, the usual one, is Edit Group's here.
            Button("Export…") { actions?.exportList() }
                .disabled(!(actions?.canExport ?? false))
            Divider()
            // No key either: ⇧⌘I is Import's and ⌥⌘I is the inspector's.
            // Never greyed for an empty list — an empty list is exactly when
            // the first identity gets made.
            //
            // A window now, so it is brought forward the way SFTP is, and
            // stays live while it is the window in front: `AppActions` is nil
            // whenever the host window is not key, and that includes standing
            // in the identities window itself, which is the one window this
            // item is about. Opening needs the store the host window holds;
            // bringing an open one forward does not.
            Button("Snippets…") {
                if !SnippetsWindowController.front() { actions?.openSnippets() }
            }
            // Live while its own window is in front, as Identities is:
            // `AppActions` is nil whenever the host window is not, so without
            // this the item greyed out on the one window it is about.
            .disabled(actions == nil && !SnippetsWindowController.isOpen)
            Button("Identities…") {
                if !IdentitiesWindowController.front() { actions?.openIdentities() }
            }
            .disabled(actions == nil && !IdentitiesWindowController.isOpen)
        }

        // With the host window in front, ⌘W closes the tab in front and
        // nothing else. With another window in front — SFTP, Settings — it
        // closes that window, as everywhere on a Mac: before, this item took
        // ⌘W there while disabled, and no window of this app but the host
        // window could be closed from the keyboard.
        //
        // **It stands in place of the system's own Close and Close All**,
        // which sit on ⌘W too. With two items on one key, SwiftUI picks the
        // one that gets it, and it changed its mind: Close Tab held ⌘W until
        // its title began to change in 0.1.3, then the system's Close did,
        // and ⌘W closed the whole window. With nothing else on ⌘W, nothing
        // is left to pick between. `window-check.sh` checks who holds it.
        CommandGroup(replacing: .saveItem) {
            Button(actions == nil ? "Close Window" : "Close Tab") {
                if let actions { actions.closeTab() } else { NSApp.keyWindow?.performClose(nil) }
            }
            .keyboardShortcut("w", modifiers: .command)
            .disabled(!(actions?.hasSession ?? true))
        }
    }

    /// View: SFTP's Refresh while it is in front, and the inspector's and
    /// the sidebar's items.
    @CommandsBuilder private var viewMenu: some Commands {
        // With SFTP in front, its Refresh, as File's New Folder is. Its ⌘R
        // stays the side's own button's, and Reconnect gives the key up
        // meanwhile, where the bar named ⌘R a greyed Reconnect: no key is
        // drawn here, since SwiftUI draws none on an item that gains one
        // after the menu is made — measured, put in with ⌘R or here always
        // and handed ⌘R, this showed none — and here always with ⌘R, it
        // would take the key from Reconnect, greyed or not. Set apart at the
        // head of the menu, as it acts on what a side lists, not on the
        // window: it stood undivided between Show Inspector and Show Sidebar.
        CommandGroup(before: .toolbar) {
            if let sftp {
                Button("Refresh") { Task { await sftp.active.refresh() } }
                    .disabled(sftp.active.listing.path.isEmpty)
                Divider()
            }
        }

        // Named as ⌘D's item is, for what it would do, and greyed with no
        // host window in front, where it did nothing.
        CommandGroup(after: .toolbar) {
            Button(Panes.inspectorTitle(showing: actions?.inspectorShown ?? false)) {
                actions?.toggleInspector()
            }
            .keyboardShortcut("i", modifiers: [.command, .option])
            .disabled(actions == nil)
        }

        // In place of the system's own, `SidebarCommands`, whose item drew
        // Hide Sidebar with the sidebar out while accessibility read it as
        // Show Sidebar either way, menu open or shut. A title set here is
        // read as drawn, as the inspector's is. Greyed with no host window
        // in front: Settings holds its sidebar out.
        CommandGroup(replacing: .sidebar) {
            Button(Panes.sidebarTitle(shown: actions?.sidebarShown ?? false)) {
                actions?.toggleSidebar()
            }
            .keyboardShortcut("s", modifiers: [.command, .control])
            .disabled(actions == nil)
        }
    }
}

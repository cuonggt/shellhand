# How the app is put together

Shellhand is one window: the host list as a tree in the sidebar; beside it a
strip of tabs, the first holding the list again — as rows or as cards — and
one more for each session; and on the right an inspector describing the host
selected. SFTP and Settings are windows of their own. Everything below the
views goes through `Core`, an actor that holds the store connection and the
work — sessions, transfers — that outlives the call that started it.

## The layers

- `Shellhand/Core/` — the engine. The store, the inheritance resolver, the
  argv builder, the config, YAML and `ssh_config`, SFTP. Plain values and
  rules, no views, which is why it is the part that has tests.
- `Shellhand/Model/` — what the window reads. `HostStore` holds a snapshot and
  refreshes it when something changes, so nothing calls into `Core` per view,
  per row or per keystroke. `FilesModel` is the SFTP browser's two places and
  what is moving between them.
- `Shellhand/Terminal/` — a session: `ssh` on a pty through SwiftTerm.
- `Shellhand/Views/` — SwiftUI, plus the handful of AppKit pieces SwiftUI
  cannot do: the Settings and SFTP windows, the sidebar's click monitor, the
  key monitor that steps the tabs on ⌃⇥, and a guard standing in front of
  SwiftUI's own window delegate so that closing the window asks first.

The host list is SQLite through GRDB, at
`~/Library/Application Support/Shellhand/`. A snapshot of a couple of hundred
hosts is a millisecond or two, because the store is one connection held open
rather than a file opened per call.

Every host arrives with what is written on it **plus an `effective` block**:
what inheritance made of each value, and the name of whatever supplied it.
That is why the inspector can say not just `deploy` but where `deploy` came
from, and why the editor's empty fields can show what they would inherit.

## Connecting

Every tab is its own `ssh`. They are not multiplexed over one connection, and
that is deliberate: `ssh -O exit` takes down every session riding a master, so
a shared connection means one error closes every shell.

The app adds one option of its own, `-E`, which sends ssh's own output to a log
file instead of the terminal. With it the pty carries only what the remote
wrote, so refusals, warnings and host-key questions can be shown as the app's
own words; without it they arrive mixed into the shell's output, as they do in
any terminal.

So a session that ends shows what ssh said about it, with Reconnect beside it;
and a host key nobody has seen stops the session and asks, with the
fingerprint ssh printed. Answering writes `yes` or `no` back to the pty, which
is exactly what answering ssh would do, and the key lands in Shellhand's own
`known_hosts` the usual way. The question is only recognised at the end of the
buffer, because ssh writes it last and then waits — matching it anywhere left
a session stuck on a prompt that had already been answered. That rule is
`Terminal/HostKey.swift`, out on its own so it can be asked without a pty, an
unknown host or a window; the tests include the stuck case, and the boundary
of how far back it looks.

**The screen is watched only around connecting**: while connecting, while a
question is up, and for two minutes after the session comes through, which
covers every hop of a jump chain. Reading the screen means reading the whole
history — SwiftTerm gives the app no part of it — and five reads a second of
10,000 lines would cost every open session the main thread. A question asked
later, by something run inside the session, is answered in the terminal, as
anywhere else.

**A stored password is typed into the terminal, once.** A host, a group or
an identity can keep one in this Mac's keychain, inherited as the user is; the
store holds only that there is one. A tab types it at ssh's own prompt for it
— `user@host's password:` or `(user@host) Password:`, last on the screen,
naming a machine on the route and the user it logs in as — and only while
connecting, each jump host getting its own (`Terminal/PasswordPrompt.swift`).
Asked again, it types nothing more and says the password was turned down,
leaving the prompt to the person; anything else asked, a code or `sudo`, is
the person's too. A tab never forces `SSH_ASKPASS`: forced, ssh hands the
host-key question to the helper as well, and the pty never sees it.

**A connection nobody is in front of is answered by the app itself**, run as
ssh's own askpass helper (`Core/Askpass.swift`). The SFTP window's `sftp`
child has no pty, so it is started with `SSH_ASKPASS_REQUIRE=force` and the
machines on the way in its environment — never the password — and each ssh in
its chain is told its own way to log in (`SSHArgs.unattended(at:)`). The
helper answers each prompt with the password of the machine it names, and
answers no to a host-key question, which nobody could read in a window with no
terminal. Where no password is stored, the child keeps `BatchMode=yes`, and
fails rather than waits at a prompt nobody can see.

## The settings file

`config.yaml` names `ssh_options` that reach every connection the app makes,
and `themes:` for terminal palettes — eighteen colours is a thing to paste,
not a thing to fill in on a form. Options are ordered by how specific they
are, because ssh keeps the **first** value it is given: the host's own, then
each group going up, then the config's — and last the keepalive every
connection is given, `ServerAliveInterval=30`, left off where ssh's own
config sets one for the machine, since the command line would beat it.

It is read once, when the app opens. A file that cannot be used — not YAML, a
key that is not a setting, an option ssh would refuse — applies nothing, and
the window names what is wrong in an alert rather than running without it in
silence.

## What the window shows

- Hosts in their groups, folded on open under a "Hosts" heading, with the tags
  they carry along the bottom and a search that takes a name, an address, a
  user or a tag.
- The list again beside it, as rows or cards, the arrows walking it and
  Return or a double-click connecting; and the sessions as tabs after it,
  stepped through with ⇧⌘] and ⇧⌘[ or ⌃⇥, each with a menu of its own.
- ⌘K to connect to a host by part of its name, nearest match first, with the
  arrows moving the highlight — or to any `user@host:port` typed there, which
  connects without being saved.
- The inspector, for the host selected: where it goes, what it logs in as,
  the system it runs, the `ssh` line it will actually be given, the sessions
  already open on it, its palette, and beside each value the group it came
  from. A jump host or `ProxyCommand` your ssh config gives it is shown as
  such, and a config entry that takes this host's name somewhere else is
  called out, since the settings written there are not this host's.
- An editor whose empty fields say what they would inherit, so leaving one
  empty reads as a decision rather than an omission.
- Importing from `~/.ssh/config`, a CSV, or this app's own YAML, with a
  preview of exactly what the import will do.
- ⌘F searches the scrollback — 10,000 lines of it — ⌘G and ⇧⌘G walk the
  matches, ⌥⌘K clears it, and ⌘+, ⌘- and ⌘0 size the text, in any monospaced
  font installed. Links in the output are already clickable: SwiftTerm opens
  them itself.
- SFTP: a window of its own, one at a time, this Mac on the left and a host on
  the right, with transfers along the bottom. The session is kept open, so
  walking into a directory is not a connection each time, and progress counts
  the bytes. Carrying a file onto one already there asks before replacing it.
- Two sessions side by side, which shows a session that already exists rather
  than making a pane a thing of its own.
- Menus. Every shortcut is in one, because a shortcut that is only on a
  toolbar button is a shortcut nobody finds. **A menu is named for what its
  items act on**, and that is what gates it: **Host** needs one selected,
  **Terminal** needs a session in front, and the app menu's own two — Hosts
  and SFTP — need nothing. Help opens the README and this repository's
  problem form.

macOS restores the window; the app restores what was selected in it. Nothing
reconnects on its own — opening a window should not reach out to other
people's machines.

## SFTP

Version 3, written here, over the pipe `ssh -s sftp` opens. Driving `sftp -b`
instead would have been a tenth of the code and lost the byte-level progress
the transfer list shows. Reads are pipelined eight deep, and only whole chunks
are committed — a server may answer a read short, and code that assumed
otherwise would write a file with a hole in it.

Transfers queue rather than all starting at once: one file's turn ends with a
close and the next begins with an open and a stat, so a second transfer keeps
the link busy across that gap, while many at once are back to competing for
the one connection.

## Importing

Three shapes arrive — OpenSSH's own config, a CSV, and this app's YAML — and
all three become one `Portable.Document`, so the merge, the preview and the
apply are one path rather than three. The preview is the plan the import
applies, not a second implementation that predicts it.

The merge **fills in and corrects but never blanks**, which is what lets a
config be imported twice without the second pass wiping something added in
between. An unsupported `Match` block is skipped rather than refusing the
file: a `Match exec` cannot be answered from here, and importing the rest of a
config beats importing none of it. Keys the app no longer keeps are accepted,
dropped, and listed in the preview — refusing a whole file over a field that
is no longer read would be worse than saying what was passed over. A file
that is not YAML at all is refused with Yams's own line and column, where it
used to come in as an empty list.

## Syncing

Two Macs keep one list through **a file**, not a server:
`shellhand-sync.yml`, written whenever the list changes and folded back in
whenever it changes on the other side. It lives in one of two places, one at
a time. A **folder** the user picks, carried by something else — iCloud
Drive, Dropbox, Syncthing, a dotfiles repository — which is watched, so a
change arrives the moment it lands. Or a path on **one of their own hosts**,
over the SFTP this app already speaks, which involves nobody else at all but
has to be asked rather than watched: on opening, on a change here, on coming
back to this Mac, and on Sync Now. Settings ▸ Sync is the whole of the setup.

The file is a `Portable.Document` at **version 6**: everything an export
writes, plus an `id` and a `revised` stamp on every record and a `deleted`
section. That is the difference between the two files, and it matters.
An **export** names records rather than carrying ids, so it reads as a list
and every copy of Shellhand can import it; a **sync file** carries the
bookkeeping two Macs need to tell a rename from a deletion, which no copy
before sync can read. File ▸ Export… goes on writing version 5 or below.

Because by name a rename is a deletion and an addition at once, records are
matched **by id**. Two Macs that each built a list of their own share none, so
the first fold matches by name and **the file's id wins** — once, after which
they agree. Each record carries when somebody last changed it, and the later
copy wins, with a tie going to the file so that the two settle in one round
rather than trading copies for ever. A deletion travels as a tombstone,
because a record somebody removed and one the far Mac never heard of are
otherwise the same thing; a tombstone does not beat an edit made after it.

**Nothing about a password travels, not even that there is one.** The flag in
the store says that *this* Mac's keychain holds one, which the resolver reads
to answer whose password reaches a host — so a record arriving from the file
keeps the flag this Mac already had. Type each password in once per Mac.

`Core/Syncing.swift` decides all of it and touches no disk: hand it both
sides and it says what it would do, the shape `TransferQueue` and `Replacing`
have. `Model/SyncFile.swift` holds the parts that need one — when to read,
when to write, and how not to mistake its own writing for somebody else's.

## Building and checking it

```bash
xcodegen generate               # after adding or removing a file
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild build \
  -project Shellhand.xcodeproj -scheme Shellhand -configuration Debug \
  -destination "platform=macOS" -derivedDataPath build -skipPackagePluginValidation
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test \
  -project Shellhand.xcodeproj -scheme Shellhand -configuration Debug \
  -destination "platform=macOS" -derivedDataPath build -skipPackagePluginValidation
```

`Tests/` is the whole suite: inheritance, the argv, the merge, the delete
rules, SFTP's wire format and the conversation over it — including against
OpenSSH's own `sftp-server` — the `ssh` layer itself against macOS's own
`sshd`, and a terminal session over it, real host-key prompt included, the
transfer queue,
validation, themes, tags — and the rules lifted out of the layers above
`Core/`, which is most of what used to be out of reach. What is under what and
the fold the sidebar opens on; what a file pane calls itself and how it names a
child; which tab is in front, what is beside it, and what ⌘D and closing a tab
do; what ⌘K offers for what was typed; the sidebar flattened into one list and
what search narrows it to; whether ssh is waiting to be told about a host key,
and which part of the screen is the question; what a session's state becomes
given what is on its screen, and when the screen is read at all; whether
closing or quitting asks first. None of those needs a window, because none of
them keeps state — the views still own that and simply obey.

**What it still does not do is drive the views themselves.** One thing checks
the app end to end: `scripts/window-check.sh`, which seeds a store of its own,
launches a real window against it with `--db`, and walks the sidebar through
System Events the way somebody on the keyboard does — folded as it comes up,
then opened with the arrow keys, then a row picked and the **Host** menu read
back to prove the selection reached the app rather than only the outline. It
asks the app for nothing it does not already publish. Everything else above
`Core/` is judged by building it and using it, or by driving a scratch copy
through System Events — a store of its own, the preferences borrowed and
given back — which is why so much of `CLAUDE.md` and `docs/notes/` is about
what that costs and how to do it without being fooled.

A release is `scripts/release.sh`, which takes it from `xcodebuild` through
signing, notarization and a stapled DMG to a signed appcast and an updated
cask — and **publishes nothing**, printing the three commands that would, in
the one order that works.

## Traps worth knowing

**A binding that cannot say no.** Three of these turned up together. An error
alert bound to `.constant(store.lastError != nil)` could not be dismissed and
came straight back. A sheet driven by a flag rather than `.sheet(item:)` could
open with nothing to show. A host-key prompt on a constant binding left the
session hanging when dismissed — that question is a decision and ssh is
waiting on it, so dismissing it any other way now answers no.

**A terminal can only be in one place.** The pane showing a session sits at
the same spot in the view tree whichever tab is in front, so SwiftUI saw no
reason to rebuild it: the first session's terminal was handed over once and
every tab showed that one. A terminal is an `NSView` and a representable
cannot swap the view it already returned, so the identity has to change, which
`.id(session.id)` does. The same fact bites in a split: showing the session
already beside the front one would ask for one view in two places, so the two
panes trade places instead.

Focus belongs to the view for the same reason. Handing it the keyboard from
the representable does nothing, because at that moment the terminal is not in
a window yet; `viewDidMoveToWindow` is where it knows.

**A list cannot hold two shapes.** Searching used to swap the sidebar from a
tree of nested `DisclosureGroup`s to a flat section of matches. AppKit kept
rows of the shape it had just left and drew them over the new ones, and
because the leftovers were real rows they survived clearing the search and
piled up. The tree is flattened to rows now — one `ForEach` over one array —
so filtering is an ordinary row diff.

**A name that means two things.** `Sessions` had a `current` meaning "the
session whose id is selected", which was the same as "the session in front"
right up until the hosts tab could be in front too. It then became quietly
wrong in four places at once: the inspector, the window title, the subtitle
and the whole Terminal menu, where it left ⌘W closing a session off screen.
What is in front is `ContentView.pane`; `current` is gone so it cannot be
asked again.

**A descriptor borrowed by number.** A run of the suite once sat sixteen
minutes on one SFTP conversation, and for weeks the stall was bounded — a
request deadline named the request — rather than understood. It was the
suite's own scripted server: its reader thread held the pipe's descriptor by
number, the `FileHandle` owning it went away under heavy churn, and the number
was handed to the next pipe, so an orphaned thread read another
conversation's bytes and lost them in both directions at once. A `dup` of its
own, closed by the thread, ended it — none in 100,000 conversations, against
11 in 80,000 without. The engine was never at fault, and `SFTPChurnTests`
keeps it that way.

`CLAUDE.md` has the rest, and there are a lot of them — as rules, each linked
to its story in `docs/notes/`.

## Two names to know

`Group` and `Host` are this app's own types, and SwiftUI has a `Group` of its
own; `Color` belongs to both SwiftUI and SwiftTerm. Write `SwiftUI.Group` and
`SwiftUI.Color` in a file that hits them.

## Not here yet

**The SFTP window cannot answer a host key this Mac has never seen.** The
question comes before any password, and a window with no terminal has nowhere
to put a fingerprint in front of a person, so the askpass helper answers no
and the window offers Open in Terminal: a tab asks it once, and SFTP connects
from then on.

**A host-key question is found by putting rows back together, not by reading
logical lines.** It is found and shown whole down to about three columns, which
is narrower than anyone types in, but the right fix is still at the source —
have `screen` rejoin wrapped rows, so every reader sees logical lines — and it
is not available: SwiftTerm 1.99's view keeps its `Terminal` internal, so the
app can ask neither how wide the terminal is nor which rows continued — nor
read part of the buffer, which is why the screen is watched only around
connecting.

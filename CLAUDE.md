# CLAUDE.md

Shellhand is a native macOS SSH client: the host list, tabs on real `ssh`,
and files over SFTP, in a window. It is Swift all the way down, and it
keeps its own list.

`docs/architecture.md` has the shape of it and the traps worth knowing before
touching anything.

This repository is public, under GPL-3.0-or-later: `LICENSE` holds the licence
and `README.md` is what a visitor reads. `docs/name-and-pricing.md` has the
name, and the decision that it is free and open-source. A vulnerability goes to
a private report, never an issue: `.github/SECURITY.md` says so, and the
README, the issue form and the site point there. `.github/CONTRIBUTING.md` is
what a contributor reads: the ad-hoc build, a feature discussed before it is
written, and GPL with no CLA.

## How it fits together

`Shellhand/Core/` is the engine: the store, the inheritance resolver, the argv
builder, the config, YAML and `ssh_config`, and SFTP. Everything above it —
`Model/`, `Terminal/`, `Views/` — goes through `Core`, an actor holding the
store connection and the sessions, runs and transfers that outlive the call
that started them.

The list lives in SQLite at `~/Library/Application Support/Shellhand/`,
through GRDB. A YAML export is how a list moves between machines: plain text
meant for a dotfiles repository, naming things rather than carrying ids.

## Build & test

```bash
xcodegen generate               # after adding or removing a file, or editing project.yml
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild build \
  -project Shellhand.xcodeproj -scheme Shellhand -configuration Debug \
  -destination "platform=macOS" -derivedDataPath build -skipPackagePluginValidation
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test \
  -project Shellhand.xcodeproj -scheme Shellhand -configuration Debug \
  -destination "platform=macOS" -derivedDataPath build -skipPackagePluginValidation
```

`Tests/` is the whole suite. It covers `Core/`, and the rules lifted out of
the layers above it: `Model/Tree.swift` (what is under what, what is above it,
and the fold the sidebar opens on), `Model/Places.swift` (what a file pane
calls itself, what it shows, how it names a child and what it says about a
host it cannot reach),
`Views/Panes.swift` (which tab is in front,
what is beside it, what ⌘D and closing a tab do), `Views/QuickConnect.swift`
(what ⌘K offers for what was typed, and where an arrow moves the highlight),
`Views/SidebarRows.swift` (the sidebar flattened into one list, and what the
search field narrows it to),
`Sessions.shortTitle`, `Terminal/HostKey.swift` (whether ssh is waiting to be
told about a host key, which part of the screen is the question, and what it
is about), `Terminal/SessionStatus.swift` (what a session says it is doing,
and what ssh's last words mean),
`Terminal/SessionProgress.swift` (what a session's state becomes given what is
on its screen) — driven both as a rule and against a terminal fed by hand, with
the real watchdog running over it — `Model/Files.swift`'s own orchestration
(the guard that keeps a pane from re-opening, and the replace question with a
copy genuinely parked on its continuation), the SFTP
conversation — against a server written in Swift in this process, **and against
OpenSSH's own `sftp-server`**, which ships with macOS — the `ssh` layer itself
against macOS's own `sshd`, kept off your own `~/.ssh`,
**where host keys are recorded** — that a quoted path holding a space is the
one file a real `ssh` writes a key into, and that your own
`~/.ssh/known_hosts` is byte for byte as it was, in
`Tests/KnownHostsTests.swift` —
**identities** — where one sits in the resolver's chain, what `FromAbove`
gives a row, what deleting one says, and the file's two readings of
`identity:`, in `Tests/IdentityTests.swift` and
`Tests/IdentityFileTests.swift` —
**passwords** — where a host's or a group's sits in the walk, the prompt a
tab types one at and how often, against a terminal fed by hand, and the
store's keychain writes under a service of the test's own, in
`Tests/PasswordTests.swift` — **snippets** — what goes down the pty and what
a row shows of a script, where a startup snippet sits in the walk and what
the opt-out does to it, the file's version-3 section both ways and the
store's pointers surviving a delete, in `Tests/SnippetsTests.swift` and
`Tests/SnippetsFileTests.swift`; and **when a tab may type one**, in
`Tests/StartupTypingTests.swift`, as a rule and against a terminal fed by
hand with the real watchdog over it — where every expectation of `false`
pins the screen it refuses as one that really does take a session through,
since refusing a screen that was never connected is worth nothing —
**agent forwarding as a switch** — two positions for three states, in
`Tests/AgentSwitchTests.swift`: where the switch stands, and that moving it
back to what inheriting gives goes back to inheriting rather than pinning
the same answer by hand — **a row's mark on a selected row**, in
`Tests/RowMarkTests.swift`, rendered under both backgrounds because a glyph
held to the accent draws perfectly well on nothing and vanishes on the
accent — and
`HostStore` itself — its writes, moves, tag
rewrites and imports, driven against a scratch database through the same code
path the app runs.

**One thing checks the app end to end: `scripts/window-check.sh`.** It seeds a
store of its own, launches a real window against it with `--db`, and drives the
sidebar through System Events the way somebody on the keyboard does — the tree
folded as it comes up, then opened with the arrow keys, then a row picked and
the **Host** menu read back to prove the selection reached the app rather than
only the outline. It also holds what no unit test can: that the app's own store
gains the **identities** table, that the inspector names the identity and
credits **it** — not the group holding the pointer — for the user and key it
fills in, that File ▸ Identities… is there and live **and opens a window** —
two windows with a sheet on neither, which is the "window, not a sheet" rule
with each count the other's premise, the footer's `+` and `−` both 40×24, the
item still live with that window in front (`isOpen`), asking again giving one
window and not two, and closing it leaving the host window alone and the app
alive; **driven both ways on 2026-12-07**, since with the glyphs' 16pt box
taken off and the app rebuilt the same run reads `plus=37x20 minus=37x11` and
fails on the difference. **The sizes are not pinned to a literal**, since
`ControlGroup` is entitled to pad them differently — the grouped pair reads
24×24 where the old bordered one read 40×24 — so what is pinned is that the
two **match** and that neither shrinks under a target you can hit, which is
the eleven-point `−` this was held to one box to end; and **the host window
is found by elimination, never by title**, which this asked for first and
failed against a correct build — with a host picked that window is
`Hosts – web-1 · Production`, not the bare "Hosts" the Window menu lists.
**All of it was driven on 2026-12-08**, where this had said none of it
had been: the screen was locked when that was written, and nothing is
concluded from behind a lock, so every arm stood on a crafted reading —
eleven of them, plus three databases — until a run put each to the app and
every one came back green.

**The table and its dialog are driven since 2026-12-09**, in place of the
inline draft's arms: `+` putting **one** sheet up headed **New identity** and
Cancel taking it away, with `select count(*) from identities` answering 1
afterwards so that a cancelled dialog is read as having written nothing; then
a name typed into that dialog with real key events, Add clicked, the sheet
gone, and `select count(*) from identities where name = 'typedIn'` answering
1 — the only thing here saying the dialog writes at all. **Neither button can
be found by its label**: System Events reads no name on either, a probe
answering `{n=missing value d=button t=missing value}` twice over, so they
are told apart **by behaviour** — the greyed one is Add, an identity with no
name being one `Validation.problem` refuses, and the live one beside it is
Cancel — and the Add helper notes that index **before** typing, since with a
name in the field neither is greyed and the two are indistinguishable again.
**Its two keys are pressed here too, since 2026-12-09**, and ⌘N is the one
worth the press: `File ▸ New Host…` holds that key and is greyed with this
window in front, so either the window's own `+` sees it first or the greyed
item swallows it — a dialog against no dialog, which is a reading rather
than an argument. The host window's sheet count is read either side of it,
since the other way to be wrong is File's item firing after all and opening
a host editor over there (`elsewhere=0->0`). Then ⌘⌫ with a row picked, which
must put the deletion question up naming the identity — the row's selection
read off the **table** as the premise, after two attempts at reading it off a
button failed for one cause: **a SwiftUI button in these windows has no
readable `name` at all.** Dumped, every one reads `name=missing value`, with
whatever `.accessibilityLabel` set in `description` and whatever `.help` set
in `AXHelp` — so the hunts that have always worked here match **`AXHelp`**,
and four I wrote on 2026-12-09 matched `name`, found nothing, and said so in
silence behind a `try`. The first of them read `no-minus` and the cause
written down at the time — that a sheet having been up and dismissed hides
the footer from a by-name hunt — was wrong, and is corrected here; the
others took the Snippets footer arm down with `NO-FOOTER plus=[] minus=[]`
against a window whose footer was perfectly there. `.help()` is still not an
accessibility *name*; what is new is that it is the only thing these buttons
publish that a hunt can match.

**What went with the inline draft went from here with it**: the `−`'s two
titles, the flush on close measured against its own debounce, and the count
of 1 for a draft nobody typed into. Those were the last arms of either
manager window to stay by hand, driven on 2026-12-08 and gone the next day —
a dialog has two answers and no middle, so there is no draft for them to be
about.

**The same window is held for snippets**, driven for the first time on
2026-12-07: File ▸ Snippets… there and live with an **empty** list, which is
exactly when the first one gets made; the window titled Snippets beside the
host window with a sheet on neither; its footer's `+` and `−` the same size
as each other and neither under a usable target; asking again giving one
window; and closing it leaving the host window in front and the app alive.
**Its arms became the Identities block's on 2026-12-09**, when the window
became a table whose `+` opens a dialog: `+` putting one sheet up headed
**New snippet** and Cancel taking it away, with the footer's own key line
read off the window in the same breath; `select count(*) from snippets`
answering 0 after it, so a cancelled dialog is read as having written
nothing; then a name typed into that dialog with real key events, Add
clicked, the sheet gone and the row in the store — the only thing here saying
the dialog writes at all. The two buttons are told apart **by behaviour**, as
that window's are, the greyed one being Add. Then the count must answer
**1** after the window closes, which is what is left of the arm it replaced:
a close that wrote a second row, or wrote over that one, fails there, and a
store without the table answers with an error rather than a number, so that
one read is also the only thing saying the **v16 migration ran**.

**Its footer arm had to become recursive with the footer.** It walked
`UI elements of UI element 1` one level deep and matched each button on its
`AXHelp`, which worked while `+` and `−` were two bordered buttons in an
`HStack`; the pair went into a `ControlGroup` inside a `VStack` with the key
hints above it, and a flat search then finds no button at all and reads as a
window with no footer. It borrows the Identities block's `hunt` now — on
`AXHelp`, for the reason above.

**Three things about driving this window were learned the hard way on
2026-12-09, and each read as a defect in the app first.** A **scroller's
parts are buttons**: the dialog's script box brings four, increment and
decrement, arrow and page, so the count of buttons in that sheet is 6 and
the "exactly Cancel and Add" reading fails — they are told apart by
**subrole**, which those four carry and the dialog's own two do not. (The
identities' dialog never had to answer this: no text view in it.) **The
footer's key line is drawn in the window, not in the sheet**, so reading it
off `sheet 1` reported a footer drawing no keys over one drawing all three;
it is read off the window before the dialog goes up. And **the window exists
before its footer does**: the poll that waits for a window with that title
returns a moment before SwiftUI has built what is in it, so the arm waits
for the `+` rather than for the window. **What went with the draft went from here too**: the `−`'s two
titles read off a row the run's own `+` made, the ⌫ hint agreeing with the
verb taken off the button, and the count of 0 for a draft nobody typed into.
Every assertion in it was put to a crafted failing reading before it was
driven at all, the historical `plus=37x20 minus=37x11` among them, since a
check nobody has watched fail is a check nobody has watched.

It also holds that **neither tab of
either editor scrolls**, read off each form's own scroll area — the host
editor in **its own window since 2026-12-10**, told from the host window by
holding no outline of its own, and the group editor as a sheet over a window
made tall enough not to cap it, with each form's area found at whatever depth
it sits rather than among a sheet's grandchildren — **both tabs, measured for
the first time on 2026-12-04**, which settles the walk after 0.3.0's question:
the Advanced segment had never been clicked in any run, because System Events
gives a segmented picker's segments **no name at all** and puts their words in
`description`, so a match on the name could not fire and the `try` round it
swallowed the miss, leaving General measured twice under the word "Advanced".
It matches on `description` now and reads the segment's `value` back to say
the click landed, and it raises its copy before **every** menu read rather
than once at the top, after a run read File ▸ Identities… as greyed — which is
the host window not being in front — where the run before it passed that very
line on the same build. **Two reads still did not, found 2026-12-07** by
auditing every `osascript` in the script for a `raise` since the last one:
the arrow walk to a group before the group editor, and the one at the
narrowest window. Both read the Host menu after every key press, and behind
another app both halves fail together — `AppActions` is nil with no key
window, so every `Edit Group…` reads as disabled, while the keys go to
whatever *is* in front and the selection never moves — so the first answers
"no group", word for word what a sidebar with no groups would answer. It
did, against a build whose sidebar had drawn Production and EU twenty lines
above. **A third did not, found 2026-12-08** by the same audit, which the
2026-12-07 sweep had missed: the Settings read, whose nearest `raise` was
110 lines back, before the group editor. Behind another app ⌘, is worse
than a stale read — the keystroke goes to whatever *is* in front, and in
Chrome it opens Chrome's own settings — and the check could not say so,
because the host window has an outline of its own: `findList` found the
sidebar, `NO-SETTINGS-SIDEBAR` never fired, and the walk arrowed the host
sidebar and reported "never reached the last pane" over All Hosts,
Production and Production's inspector grid. It asks what the front window
is before arrowing it, and answers `NO-SETTINGS-WINDOW` or
`SETTINGS-NOT-IN-FRONT` apart from the pane walk's own failure, with the
window counts in the answer either way so a passing run can be audited.
**Three more did not, found 2026-12-09 by auditing the other half**: the
first three audits swept the **menu reads**, and these three only press
keys — the arrow walk that opens the tree, the one that arrows the pane's
own list, and the inspector arm. `keystroke` and `key code` go to whatever
is in front whatever process the `tell` names, so arrows sent from behind
another app scroll that app's list and leave this sidebar folded, which
reads word for word as a tree the keyboard cannot reach. **Audit key
presses as well as menu reads**, and note that the pane arm is the reason
the four inspector readings above it hold over its arrows never landing:
its `focused of pane` is an AX write and lands either way, so those arms
read the host the **sidebar** had selected.
**And one `raise` covers only a block's first press.** The inspector arm
presses, waits, walks a whole tree, presses again: twice that day it read
as the **app** being broken — the first ⌥⌘I closed the inspector, whatever
activated next took the second, and the control failed as "⌥⌘I did not
bring the inspector back" against a build that toggles it **ten times out
of ten** when measured on an idle Mac, by a probe of the arm's own
sequence. Both failures had Slack in front. So the front is read beside
each of the three readings and said in the answer (`FRONT YYY`), and a
copy that lost it fails as that rather than as the app — the shape
`SETTINGS-NOT-IN-FRONT` already has, moved inside a block that spans
seconds.
**Each tab's form is told from the command's box by
height**, measured 2026-12-06 at two window heights: the host editor's sheet
has two scroll areas as direct children, the form 560×553 and the box
528×59 under it, where the group editor, drawing no command, has the form
alone at 560×372 — so the taller is the form, a box never passing
`commandRoom`'s 116 and a form never under 360. **370 was the written bound
until 2026-12-07**, when the group editor's form came back 368 with the
Startup snippet row in it: two points, and the ranking was never near
wrong — the forms measured 526 and 368 against a box of 82 and none at
all — but the bound is the stated premise of that ranking, so the bound
moves rather than the measurement being rounded to suit it. It matters because **the box
scrolls on purpose**, cutting the command partway down a line past its cap,
so a jump chain's seventh line would have failed a correct build; the check
counted the word "fits" twice without saying which reading was which, and
the seeded host's three-line command in a box holding six is the only reason
it never fired. Each tab's box is named too, since a form that lost it would
fit more easily rather than less. The same run settled that **the SCROLLS
branch fires at all**, which nothing had shown: capped to a 632pt sheet,
General's form read its bar as 19×481 and the check failed as it should, so
`size of b` does resolve three levels down and that line was not passing for
free. The heights the editors were tuned to by eye hold:
765pt and 517 — that Settings opens at 932pt and its sidebar arrows to the
last pane, which is **SFTP** since sync was taken out (it was the Sync pane,
and deleting the check with the pane would have taken every bit of Settings
coverage with it). Not that the pane fits: a Settings pane's height cannot be
read this way, and why is below. And **that the inspector stays shut when a
host is picked**, three readings with the third as the control — shut, a
host picked, opened again — since two negatives over a window that answered
nothing would pass on silence. It asks the app for nothing it does not
already publish: `--db` is the whole of it.

Two things about the suite hold whatever is added to it. The removed shell
harnesses stay removed: they cost a Go toolchain and test-only flags inside
the shipping binary, and driving the app from outside costs it nothing. And
**every connection the suite makes is kept off its user's own `~/.ssh`**:
`ssh` is tested against macOS's own `sshd`, a server of the test's own on
`127.0.0.1`, through `LocalSSHD.isolation` — `-F /dev/null`, known hosts in
scratch, no agent, no control sockets — with `ProxyCommand=none` and
`ClearAllForwardings` left out on purpose, since they would break jumps.
→ [the suite's harnesses](docs/notes/testing.md#the-suites-harnesses)

**CI is `.github/workflows/tests.yml`**: the whole suite on GitHub's
`macos-26` runner, for every push and pull request that touches more than
docs, the site or Markdown. It signs ad hoc —
`CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= ENABLE_HARDENED_RUNTIME=NO`, the
README's line for anyone without the Developer ID — and fails a run in which
the result bundle counts nothing passed. The runner's Xcode is older than the
one releases are built with, so read a red run as possibly the toolchain's.
**A result builder there can take fewer children than here**: Xcode 27's
SDK back-deploys a `CommandsBuilder.buildBlock` taking any number, where the
runner's Xcode 26 stops at ten, so the menus' `body` grew to eleven groups,
then twelve, built here, and failed every run on CI for a day — 27 pushes
from c76121f, "extra arguments at positions #11, #12 in call". Each menu
made of more than one group gathers them in a `@CommandsBuilder` property
of its own, which leaves the body room.
**Don't run that ad-hoc build on this Mac under the app's own bundle id**:
macOS re-records the Desktop, Documents and Downloads grants against the
ad-hoc signature, and the signed app — the installed one too — is asked again.
→ [CI](docs/notes/testing.md#ci)

The app icon has tooling of its own, because an Icon Composer bundle cannot be
judged by reading its SVG — the squircle, the gradient, the shadow and the
specular are added by macOS when it is composited:

```bash
python3 tools/icon.py Shellhand/Resources/Shellhand.icon   # rewrite the bundle
./tools/icon-preview.sh /tmp/shellhand-icon                # render it small
```

`docs/app-icon.md` says why the format and the mark are what they are.

A release is `scripts/release.sh`, which builds, signs, notarizes, packages and
rewrites the appcast and the cask — and **publishes nothing**, printing the two
commands that would. `--skip-notarize` runs everything that needs no
credentials, which is most of it.

## Layout

- `Shellhand/` — the app. `App/` (entry, menus, settings), `Core/` (the
  engine), `Model/` (the cached store, the file browser), `Terminal/` (a
  session: `ssh` on a pty through SwiftTerm), `Views/`.
- `Tests/` — the suite. Hosted by the app target, so
  `@testable import Shellhand` reaches the engine.
- `tools/` — `osmarks.swift`, which writes the distribution marks, and
  `osmarks-preview.swift`, which sheets them at the sizes that decide them;
  `icon.py`, which writes the icon bundle, and `icon-preview.sh`
  with `RenderIcon.swift`, which render it at the sizes that decide it. Not
  checks: `icon.py` is where the mark's geometry lives, so it is the only way
  to change the icon at all.
- `scripts/release.sh` — the whole of a release, from `xcodebuild` to the cask.
- `scripts/readme-picture.sh` — the README's picture, seeded, driven and taken.
- `scripts/askpass-probe.sh` — where ssh puts each prompt when `SSH_ASKPASS`
  is forced, against a server of its own on loopback. Not a check: it answers
  a question the suite cannot, and it needs no password and nothing of the
  user's.
- `scripts/askpass-helper-check.sh` — that the app, run as ssh's askpass
  helper, answers on stdout and exits without a window. The suite holds which
  prompt is a question and what a connection carries; being the helper is the
  part only this can prove. **It exits non-zero on a failed check, and until
  2026-12-06 it did not**: every assertion printed a tick or a cross and the
  run went on, so its status came from a trailing `pgrep ... || echo` and a
  cross on the stored-password answer read as a pass. Eight checks now, each
  stream kept apart — stdout is what ssh takes a password from, so a
  complaint on it would be handed over as one — and
  `SHELLHAND_HELPER_CHECK_MUST_FAIL` is the arm that proves the script can
  report a failure at all. Its last check matches on the binary this run
  drove, since `SHELLHAND_APP` overrides the path and a pattern with `Debug`
  in it looked for a process never started.
- `Casks/shellhand.rb` — the Homebrew cask, copied into the tap on release.
- `appcast.xml` — the update feed, served from `main`. Generated, never
  hand-edited.
- `site/` — shellhand.com: one static page with no build step, published to
  GitHub Pages by `.github/workflows/site.yml` whenever it changes on `main`.
  `tools/site-images.swift` makes its images from `docs/screenshot.png` and
  the rendered icon. Like the README it names no version: its download
  buttons ask GitHub for the latest release.
- `docs/` — the architecture, the Phase 0 measurements, the engine comparison,
  the app icon, and the name.
- `docs/notes/` — the stories behind the rules below, one file per subject,
  moved there word for word: how each was found, what was measured, and what
  went wrong first. A rule here links to its story; read it before changing
  what the rule is about.

## Conventions

- The sources are in `Shellhand/`, not `shellhand/`: the disk is
  case-insensitive.
- `-skipPackagePluginValidation` is needed because SwiftTerm 1.99 carries a
  build plugin Xcode otherwise asks a human to trust.
- **Port forwarding is gone, and tmux with it**: in weeks of real use the list
  held no rules. Its table is dropped by migration v6, since migrations are
  append-only. **Don't bring it back without a reason from someone other than
  us.**
  → [port forwarding](docs/notes/cuts-and-sweeps.md#port-forwarding)
- **No Docker and no external hosts.** This held when there were harnesses —
  anything needing a server ran `gliderlabs/ssh` in-process on loopback — and
  it still binds anything added later. A check that reaches someone else's
  machine is not a check.
- **Keys, credentials and snippets are gone**, and the askpass helper went
  with them for a while: the MVP cut left this app answering no password
  prompt, and the SFTP window unable to reach a host that takes only a
  password. `identity` stayed, a plain `-i`. **Don't bring any of it back
  without a reason from someone other than us** — the exceptions being the
  owner's own word: **identities**, and with them the keychain and the
  askpass helper for **unattended connections**, so the SFTP window logs in
  with a stored password; then **a host's or a group's own password**
  (2026-11-08), which **a terminal tab types** at ssh's own prompt for it;
  and then **snippets, with a startup snippet per host** (2026-12-07).
  Key generation, `ssh-copy-id` and the Keys manager stayed cut, and so did
  the hosts a snippet remembered running on.
  → [the MVP cut](docs/notes/cuts-and-sweeps.md#the-mvp-cut),
  [snippets](docs/notes/snippets.md)

- **A snippet is a script kept by name**, at the owner's word (2026-12-07),
  after being cut with keys and credentials: a name and a script
  (`Snippet`, the store's v16) and nothing else — no folders and no
  variables, neither of which Termius has either. It reaches a shell two
  ways and they are not the same thing: **Terminal ▸ Run Snippet** types it
  into the session in front and presses return, **Paste Snippet** leaves
  the last line on the prompt to be read and returned by hand, and a
  **host's startup snippet** is typed by the tab itself (below). Both
  submenus are in Terminal because that is what they act on, which is also
  what gates them — the cut implementation had them in Host, which is the
  menu that had grown to nineteen items. What goes down the pty is
  `Snippets.forSending(run:)`: trailing newlines stripped and exactly one
  put back when running, none when pasting, and **nothing but whitespace is
  nothing**, which `Snippet.saysNothing` already said of the same script
  while this sent three spaces and a return. Pasting several lines runs all
  but the last however it is sent, because a shell runs a line when it sees
  the newline ending it, and the window says so rather than surprising
  somebody. It is **File ▸ Snippets…**, a window as Identities is
  (`SnippetsWindowController`, one at a time, opening **820×520** — the
  Identities window's own size — and remembering its frame as
  `SnippetsWindow`), with what it is in the middle of in `SnippetsModel`
  rather than the view, since a window closes through its controller.
  **It is a table whose `+` opens a dialog, since 2026-12-09**, at the
  owner's word: the shape Identities took earlier the same day, asked for
  here in the same words — the list only, with add, remove and edit. Three
  columns, Name, Script and Used by, the script taking the slack as the
  identities' third column does, since the first line of a script is what
  tells one snippet from another where the name does not. The window was
  600 tall because the editor was a pane beside the list and 520 left it
  about eight lines; the script is in the dialog now, so those 80 points
  were holding nothing open. **The dialog is `DialogSize.medium`**, a
  record's width, with the script box taking its whole middle band and what
  runs it as a sentence along the foot (`Snippets.runBy`) — a sentence
  rather than the named list the identities' dialog draws, because this
  record's own band is the script and listing every host would push the box
  somebody came here to type in off the top.

  **Everything that hung off the draft went with it.** The debounce and its
  500ms write, the flush on close that `windowWillClose` called, `choose`
  and its guard against re-picking the row already selected, and a `−` that
  meant Discard here and Delete there — one verb now, so `lessVerb` is gone
  too. **Four rules left `Core/Snippets.swift`**: `untitledBase` and
  `untitled`, which named a row "New snippet" because `+` had to write one
  for the editor pane to have something to edit; `isUntitled`, which only
  `abandoned` asked; and `abandoned`, which decided a row nobody had typed
  into was never really made. Their three tests went with them. A dialog
  writes on Add and nothing else, so a snippet nobody finished never
  exists — and the dialog starts **nameless**, as a new identity does, with
  "A snippet needs a name." under it rather than a name chosen on somebody's
  behalf. The story is kept in `docs/notes/snippets.md`.

  **Its footer is the Identities footer, action for action**: `+` and `−` as
  one `ControlGroup` — 24×24, where the two bordered buttons it replaced drew
  40×24, so the check pins that they **match** and that neither is too small
  to hit rather than a literal — **Edit…** beside them, a More menu at the
  far end, and the keys named on a line above the row
  (`SnippetsModel.keyHints`, which a test holds equal to
  `IdentitiesModel.keyHints`, so one cannot drift from the other). **Three
  keys where there were two**: ⌘N on the `+`, ⌘↩ on Edit… and ⌘⌫ on the `−`.
  Edit… is what the shape change bought — with the editor in a dialog there
  is something for a button and for ⌘↩ to open, where before the editor was
  the pane beside the list and a button would have opened what was already
  open. **Plain ⌫ does nothing here any more**, at the owner's word:
  `onDeleteCommand` came off the table the same day, since the footer names
  ⌘⌫ and an unmodified key was both a second way nothing said and the one
  that could be pressed by accident with a row picked. And the question a
  window-wide ⌘⌫ raised while the editor was a pane — whether it shadows an
  `NSTextView`'s own `deleteToBeginningOfLine:` — **no longer arises**: the
  script box is in a sheet, which is its own window, so the footer's key
  cannot reach it. That question was never answered, and it is written down
  in case a script box ever comes back into this window: the drive that
  would have settled it was stopped by another copy of the app being open,
  after a run that looked like an answer and had pressed `character id 127`,
  forward delete, where `ASCII character 8` is the key.  **The script takes the slack and what runs it is a sentence**
  (`Snippets.runBy`): a dialog holding a long list and an editor gives each
  its own band, so listing every host the way Identities lists what points
  at an identity would push the editor off the top.
  → [snippets](docs/notes/snippets.md#what-came-back-and-what-did-not)

- **A literal in `Text("…")` is parsed as Markdown, so an example that looks
  like an email becomes a link** (2026-12-10). `Text(_ key: LocalizedStringKey)`
  is what a string *literal* selects, and SwiftUI runs it through inline
  Markdown, which autolinks a bare address — so the jump host dialog's
  placeholder, `user@bastion.example.com`, was drawn as a live `mailto:` in
  the accent colour where every other placeholder in the app is grey. It had
  been there since the row was a field and nothing caught it: the suite cannot
  see a colour, and it is only obvious beside another placeholder. **Found by
  photographing the dialog**, then put to the parser rather than guessed —
  `AttributedString(markdown:)` with `.inlineOnlyPreservingWhitespace` hands
  the string back carrying `mailto:user@bastion.example.com`. The cure is
  `Text(verbatim:)`. **A variable is safe**: `Text(someString)` selects the
  non-localized overload, so only literals are at risk — which is why
  `UserField`, `KeyPicker` and `JumpHostField`, whose prompts are parameters,
  never showed it. The same parser was asked about the others and said no:
  Settings' font sample, `deploy@web:~$ ls -l 0O 1lI {} [] =>`, comes back
  unchanged and unlinked — `web` has no dot, and a bare `[]` is not a link —
  so it keeps its literal rather than being changed on a hunch.
  → [macOS was rewriting the script](docs/notes/snippets.md#macos-was-rewriting-the-script)

- **Forcing one app into dark mode no longer works, so a dark drive moves
  the Mac** (2026-12-11). `-AppleInterfaceStyle Dark` in the argument domain
  still reaches the process — a probe reads `AppleInterfaceStyle=Dark` out of
  `UserDefaults.standard` — but `NSApp.effectiveAppearance` stays
  `NSAppearanceNameAqua`, so AppKit does not derive the appearance from that
  default any more; writing it into the app's own domain fails for the same
  reason, and both were driven before this was written down. **Read a light
  screenshot as that, not as the flag not arriving**: the value is there and
  the appearance is not. What is left is the system's own setting, through
  System Events' `appearance preferences`, which means a dark photograph
  flips the whole Mac for a minute — so set it from a trap that restores on
  **any** exit, and record `AppleInterfaceStyleSwitchesAutomatically` too,
  or a Mac on Auto comes back pinned. **Verify the theme from the picture**,
  by sampling a ground rather than trusting the toggle: the two runs this
  rule came from both reported success and both photographed a light window.

- **`defaults import` merges, it does not replace**, so a drive that borrows
  the preference domain gives back every key the user had and **leaves behind
  any key it added that they did not** (2026-12-10). Measured: a scratch run
  wrote `AppleInterfaceStyle` into the domain, the trap imported the saved
  plist, and the key was still there afterwards — while `libraryLayout`, which
  the user did have, came back as theirs. `scripts/readme-picture.sh` and
  `scripts/window-check.sh` both restore this way and both write keys
  (`libraryLayout`, `hostInspector`, `askHostsWhatTheyRun`, and the rest), so
  each leaks whichever of those the user had never set. It matters most for
  `askHostsWhatTheyRun`, which is **on unless stored** (`Host.asks`): a
  leftover `false` quietly stops the app learning what a machine runs. The fix
  is to `defaults delete` the keys the run added before importing, not to
  trust the import.

- **A script box is `ScriptEditor`, never a `TextEditor`**: an
  `NSTextView` has the system's "Smart quotes and dashes" on by default, so
  a box whose whole purpose is shell script turned `"` into `"` and `--`
  into an en dash as it was typed — and the script then fails on the far
  side with a message about an unexpected token, several hops from the
  window that wrote it. SwiftUI has no modifier for it here:
  `textInputAutocapitalization` is iOS-only and `autocorrectionDisabled`
  reaches spelling rather than substitution, so the view is made by hand
  and six switches are thrown. Its own trap is `updateNSView`, where
  assigning `string` unguarded rewrites the document as somebody types in
  it and sends the insertion point to the end.
  → [macOS was rewriting the script](docs/notes/snippets.md#macos-was-rewriting-the-script)

- **A host or a group names a startup snippet by id, and `-` means it runs
  nothing** (`Host.startupId`, `Group.startupId`, `Snippets.nothing`). By
  id as an identity is, so renaming a snippet takes nothing with it and
  there is no rename to follow; the export carries the **name**, as it does
  an identity's. **It is inherited as everything else is** — the host's
  own, then each group above (`Resolver.inherit`, `FromAbove`), credited to
  whatever supplied it — and the walk has a third state, because one of the
  answers is "nothing": empty already means "ask above", so a host under a
  group that attaches to tmux needs a word of its own to opt out.
  **It is offered only where inheriting would otherwise run something**
  (`Snippets.offersTheOptOut`): where no group above names a snippet, what
  inheriting gives reads "Nothing" and so does the opt-out, and the group
  editor drew both one above the other with nothing to tell them apart —
  found by using it, 2026-12-07. Hiding it there is also the better of the
  two, by the rule agent forwarding already keeps: picking the opt-out would
  **pin** the record to running nothing, so a group given a startup snippet
  later would not reach it, where inheriting follows. A record already
  holding the opt-out keeps it, and picking the one Nothing on offer moves it
  to inheriting. That word
  stops the walk, travels in the file, and **survives the snippet being
  deleted**, since it is not an id and names none — `deleteSnippet` matches
  on the id going rather than on anything set. No id can collide with it:
  `Store.newID` writes sixteen hex characters, which a test pins rather
  than assumes. Three places read the raw pointer rather than the resolved
  name, so the editors can tell "nothing said" from "a group said nothing
  runs" and word the two apart; `Resolved.startup` is empty for both,
  because running nothing is running nothing. A pointer nothing answers to
  falls through rather than resolving to nothing, as an unknown identity
  does. Deleting a snippet clears every pointer in the same transaction and
  says what stops running it (`Validation.deletionWarning`).
  **In the group editor it is a dialog since 2026-12-11**
  (`StartupSnippetSheet`), at the owner's word — the jump host dialog's
  shape, for its reason: a menu names a snippet and nothing else, where a row
  can say what the script **starts with**, and the first line of a script is
  what tells one snippet from another when the name does not.
  `StartupList.opening(of:)` skips blank lines and comments for that, since a
  script opening with a shebang and a comment block would otherwise read as
  four identical snippets. **No search**, where the jump host's dialog has
  one: a snippet list is a handful by nature, having neither folders nor
  variables. The row is the Colours row's button, so three rows in that form
  now open a dialog and all three look alike — and `StartupList.shown` is the
  one spelling of the row's words, shared with the menu below so the two
  cannot drift. **The host editor keeps the menu**, as it keeps the jump
  pop-up, and for the same reason: the ask was for the group editor.

  **Its row is a `Menu` in the host editor, not a `Picker`, and that is
  load-bearing** (`StartupField`). Photographed on 2026-12-11 it reads as the odd control in
  the form — every other pop-up there draws the double chevron a `Picker`
  gives and this one draws a `Menu`'s single one — and the answer is **not**
  to convert it. The opt-out is offered only where inheriting would otherwise
  run something (`Snippets.offersTheOptOut`), while a record already holding
  it keeps it, so there is a real state in which `choice` is
  `Snippets.nothing` and no item carries that tag: a `Picker` there draws
  **blank**, where a `Menu` draws its own label whatever the value is. The
  chevron is the price of a row with more states than its menu has items.
  **`FromAbove`'s `snippets:` defaults to empty, and every view had left it
  out** — found 2026-12-11 by photographing the group editor. Without it
  `Snippets.pointed(at:in:)` searches an empty list, so `startup` comes back
  `""` while `startupId` is set, and `Snippets.inheritedTitle` draws that as
  **Nothing**. A group or host inheriting a startup snippet therefore said it
  runs nothing — in the group editor, the host editor **and** the group
  inspector, all three, since the day snippets landed. The store was right
  throughout: a scratch store seeded by hand read `startupId=[s1]` back while
  the screen said Nothing, which is what told the seeding from the app. All
  three now pass `store.snapshot.snippets`.
  **The parameter is still defaulted**, because making it required costs 31
  call sites in the suite, so the guard is a sweep rather than the compiler:
  `FromAbove\((?:[^()]|\([^()]*\))*\)` with `of:` and without `snippets:`
  finds a call site that has forgotten it, and it comes back empty today.
  A unit test cannot catch this — it is a view omitting an argument — which
  is why it survived a suite of 1139 and fell to one photograph.
  → [by id, and the word for nothing](docs/notes/snippets.md#by-id-and-the-word-for-nothing)

- **A startup snippet is typed at a shell prompt, never on a timer**
  (`StartupSnippet.readyToType`, `looksLikeAPrompt`). **The cut
  implementation sent it 400ms after `.connected` and that is a password
  given away**: `.connected` is `heardFromTheFarSide`, which is true of an
  answered host-key question's own text and of a `Banner` the far side
  prints **before** authentication — and characters typed at a pty before a
  prompt arrives are buffered and handed to it when it comes, with echo
  off, so the script's first line goes to the far end as a password
  attempt in plain text, the only trace being a failure in that host's auth
  log. Nothing noticed then because a tab typing a password came in on
  2026-11-08, after that code was written. **No delay fixes it** — nothing
  distinguishes "banner, then shell" from "banner, then password prompt" by
  timing — and subtracting the host-key exchange from "the far side spoke"
  closes only half of it, since a banner really is the far side. So the
  signal is a **shell prompt**, which nothing prints before authentication
  is done: the last non-blank row, trailing whitespace dropped, ending on
  one of `$ # % > ❯`. The set is deliberately short, because every
  character added is one more thing a banner could end a line with, and the
  two kinds of wrong are not equal — a false positive is the failure this
  exists to prevent, a false negative is a snippet that does not run, so an
  exotic `PS1` costs the snippet and that is the way round to be wrong.
  Beside it, no host-key question and no password prompt may be up: both
  end on characters the prompt test would reject anyway, and are read for
  themselves rather than trusted to fail it by luck. Asked **every look**,
  with `startupSent` set only once the script has really gone, so one held
  back by a prompt goes when the shell is there rather than being
  abandoned; past `SessionProgress.settling` the watchdog stops reading the
  screen and so stops asking. **ssh's own log with `-v` was the more honest
  answer and was turned down on cost**: `diagnostics` is that log and
  `SessionEnding` reads its last words, so filling it with `debug1:` lines
  means filtering it, and the failure cards are too walked to risk for
  this.
  → [a prompt, not a timer](docs/notes/snippets.md#a-prompt-not-a-timer)
- **A host or a group keeps a password of its own** beside its key, at the
  owner's word: the password in this Mac's keychain under
  `Keychain.account(host:)` or `(group:)` — an identity's under its bare id,
  as before — and in the store only `hasPassword` (v13), so the resolver says
  whose reaches a host without a keychain read per row. **It is inherited as
  the user is**: your own, then the identity you point at where that is a
  password one, then the same again for each group above
  (`Resolver.inherit`, `FromAbove`), credited to whatever supplied it —
  "from Production", "from the switches identity". Both editors' Password row
  (`PasswordField`) never reads one back to show it: the field over one says
  it is kept, what is typed replaces it, and its bin forgets it, all on the
  record's own Add or Save (`HostStore.save(_:password:)`, the keychain
  first, then the flag, so the list never claims one the keychain refused).
  Deleting a host or a group takes its password away, and deleting a group
  says so. **The export carries neither the password nor that this Mac keeps
  one**: `hasPassword` is written nowhere, and a list moved to another Mac
  arrives with nothing in its keychain. **It does carry `logs_in_with`**
  since 2026-12-07 — how a record proves who it is — which is the same thing
  an identity's `kind` has carried since there were identities: without it a
  list would arrive saying every host logs in with a key, and a password
  host would fail on the far Mac with nothing to say why. Under test the
  store keeps passwords under a service of the test's own
  (`HostStore.keychainService`), or it would write the user's.
  **The empty field says "Optional" and carries an eye** (2026-12-11, at the
  owner's word). The prompt was empty on the reasoning that an example of a
  password is no use to anyone — still true, and "Optional" is not an
  example: it says the row may be left alone, which is what somebody meeting
  an empty field wants to know. **The eye is offered only over something
  typed**, since a password kept is never read back and an eye over an empty
  field would promise to reveal what this app does not hold — so it shares
  the bin's slot rather than taking one of its own, the two being exactly
  mutually exclusive (the bin shows only while nothing is typed), and the row
  still ends where every other row in the form ends. Two views rather than
  one with a flag, `SecureField` and `TextField` being different types over
  one binding, so what was typed survives the switch.
- **A tab types a stored password at ssh's own prompt, once**
  (`PasswordPrompt`, `TerminalSession.typePassword`): only `user@host's
  password:` or `(user@host) Password:`, starting a row, last on the screen,
  naming a stop on the route by its name or address **and logging in as
  that stop's user** — this Mac's login name where it names none — and only
  while the session is still connecting. A code from an authenticator, a
  server's prompt worded otherwise and `sudo` inside a session are left to
  the person: a password typed into the wrong question is a password given
  away. **Each hop's own**: a jump host's prompt gets the jump host's
  password, from the resolver's chain (`Route.Stop.password`). A prompt
  typed into, and ssh's "Permission denied, please try again." after it, are
  ssh's own words, not the far side (`SessionProgress.heardFromTheFarSide`
  `typed:`), so the tab stays connecting and its card says "Typed db-01's
  password from the keychain"; a prompt left alone is read as through, as it
  always was. **Asked again, nothing more is typed** — twice is a refusal
  earned twice and, on some machines, a locked account — and the tab needs
  you (`SessionStatus.needsPassword`): "db-01 turned down its saved
  password", with Edit Host… and Close Tab, while the person types it in the
  terminal. A tab never forces `SSH_ASKPASS` for this, which would take the
  host-key question away from `HostKey.swift`: the password goes where a
  person would type it, onto the pty.
- **A password is answered by the app run as ssh's own askpass helper**
  (`Core/Askpass.swift`) where there is nobody in front of the connection —
  the SFTP window's child; a tab types its own (above). What travels is
  **the machines on the way** — each one's user, name, address and the
  keychain account its password is kept under, an identity's id or a host's
  or a group's (`Keychain.account`), in `SHELLHAND_ASKPASS_STOPS` — and the
  path to this bundle — never the password, since an argument list is
  readable by every process on the machine and an environment variable by
  every child of one;
  the password goes keychain to the helper's stdout and nowhere else.
  **`SSH_ASKPASS_REQUIRE=force` is required here, and leaving it out is a
  recorded mistake**: ssh uses a helper only with no tty **and** `DISPLAY`
  set, a GUI app has no `DISPLAY`, and without it the helper never ran — the
  connection died at `preauth` with "Permission denied", which reads exactly
  like a wrong password. Safe for an unattended child, which has no pty, and
  **not for a session**, where forcing it takes the host-key question away
  from `HostKey.swift`. The helper tells that question
  from a password prompt (`Askpass.isQuestion`) and answers **no** — nobody
  can read a fingerprint in a window with no terminal — which is the trap the
  cut-era code recorded: answered with the password, ssh asked again several
  hundred times a second, each one a keychain read, and the connection never
  ended. `ShellhandApp.init()` intercepts **before everything**, so no window
  ever appears; `scripts/askpass-helper-check.sh` proves it does, which the
  suite cannot — and it is a check that can fail since 2026-12-06, where
  this line claimed proof from a script that exited 0 whatever it saw.
- **An sftp child drops `BatchMode=yes` exactly when it has an answer ready**
  (`SSHArgs.unattended(_:)`): BatchMode turns off the very prompt the helper
  exists to answer, and `SSHArgs.answering(_:)` stands in its place —
  `PreferredAuthentications=keyboard-interactive,password` so ssh does not
  get in as somebody else on an agent key first, **with `publickey` leading
  where the host has a key**, since a host with both logs in with the key
  and falls back on the password, as a tab's ssh does; and
  `NumberOfPasswordPrompts=1` so a stale password fails once rather than
  three times. Both lead, with what nothing may override, since ssh keeps
  the first value it is given. **Each ssh in the chain gets its own**
  (`SSHArgs.unattended(at:)`, through `subsystem`'s `each`), from its own key
  and password: the host's, carried down every hop, told a bastion that logs
  in with a key to try nothing but a password, and SFTP was turned away at
  the bastion of the commonest setup there is. And the helper answers each
  prompt for the machine it names, by user and machine in either of ssh's
  shapes whatever words follow (`Askpass.account(for:among:)`,
  `PasswordPrompt.stop(namedIn:)`): a jump host is never handed the host's
  password, and a prompt naming no machine on the way is answered only where
  the host is all there is.
- **Syncing between Macs was built and taken out** (2026-12-06, at the
  owner's word). A list was carried by a file — `shellhand-sync.yml`, in a
  folder something else syncs or on one of your own hosts over SFTP — with
  `Core/Syncing.swift` folding the two sides, `Model/SyncFile.swift` watching
  and writing, and a Sync pane in Settings. All of it is gone, with its four
  test files and `SFTPClient.put`, which existed to write that one small file.
  **What is left behind on purpose is schema**: the `revised` column on all
  three tables (v14) and the `deletions` table (v15), both now written by
  nothing. Migrations here are append-only and a store in the wild has them,
  so dropping them would mean rewriting three tables for fields nobody reads.
  The story of how it worked, and what it cost to get right, is kept whole in
  `docs/notes/syncing.md` — read it before building this again, because
  every trap in it is still a trap.
  → [syncing, and its removal](docs/notes/syncing.md)
- **A version 6 file is still read, and nothing writes one.** That is the
  sync file's own version, carrying an `id` and a `revised` stamp per record
  and a `deleted` section, and `Portable.parse` refuses a key it cannot
  account for — so dropping version 6 from the reader would turn away the
  whole list of anybody who synced with 0.3.0 or 0.4.0. The ids and stamps
  land in columns nothing reads and the tombstones are dropped.
  `Portable.export` writes 5 or below, names and no ids, as it always did for
  a dotfiles repository.
- **Snippets went back to version 3, which was never reused.** 2 and 3 were
  the credential and snippet sections, and `Portable` had already written
  down that the numbers are not reused and the sections are still read — so
  bringing snippets back needed no new version, nothing added to the
  reader's range, and every export written before the cut now imports with
  its snippets, where until 2026-12-07 both `snippets:` and `startup:` were
  accepted, dropped and reported in `passedOver`. `Portable.version` is now
  the **highest** version of anything a list uses rather than a cascade,
  since one list can hold snippets (3), settings (4) and identities (5); a
  list with no snippets is still a 1 or a 4. The section is **not** gated on
  the version, where identities are: that gate exists because `identity`
  changed meaning at 5, and `snippets:` has meant one thing wherever it
  appears.
  → [version 3](docs/notes/snippets.md#version-3-which-was-never-reused)
- **The additive merge deletes nothing and blanks nothing, on purpose.**
  `Portable.merge` is what lets an ssh config be imported twice without the
  second pass wiping a tag added here in between. The fold was a second mode
  beside it rather than a change to it, and with the fold gone this is the
  only mode; keep it additive. **`Portable.edited` is the fold's one
  survivor**: the rule for whether two records differ in a way somebody did,
  which the merge reads to tell an "update" from a record the file repeats
  unchanged — what the dry run counts and reports. It was `Syncing.edited`
  and now lives in `Core/Merge.swift` beside its only caller, with its test
  moved into `Tests/PortableTests.swift`.
- **An identity is a group that is not a place**: a named user and key
  (`Identity`, the store's v11) that a host or a group points at **by id**, so
  renaming one takes nothing with it and there is no rename to follow — don't
  add one. It sits in the resolver's existing walk between a record's own
  fields and its parent's — **your own first, then whatever you point at,
  then the same again for each group above you** (`Resolver.take`,
  `FromAbove`) — so it is one more step in a walk that already guards against
  a looping tree, not a second precedence to get wrong. A value an identity
  supplies is credited to the **identity**, never to the group that pointed at
  it (`Identity.source`, "from the deploy identity"): the group holds the
  pointer and the identity holds the value, and a caption naming the group
  sends somebody to the wrong editor. An identity that says nothing blocks
  nothing, and an id nothing answers to falls through rather than resolving to
  nothing. Deleting one clears every pointer in the same transaction and says
  what loses what (`Validation.deletionWarning`); an editor's inherit row
  reads `FromAbove`, never the preview, which has the record's own choice in
  it. **A password identity hands no key down** (`Identity.keyGiven`): the
  field keeps whatever was typed in it, so switching the kind back restores
  it, but nothing reaches a host — the resolver, the walk up the groups and
  the group editor's Key row all read `keyGiven`, where they read `keyPath`
  and so handed on a path the sheet hides, `saysNothing` ignores, `summary`
  leaves out and `Validation.deletionWarning` says such a host does not
  lose. **The one test that would have caught it held over nothing**: it
  asserted `out.keyPath == ""` of a password identity carrying no path at
  all, while its name claimed the kind was what kept the key out. Proved by
  pinning the path and watching it fail before anything was changed, and
  each of the three now has a key identity beside it as the control.
  → [no key from a password identity](docs/notes/identities.md#a-password-identity-hands-no-key-down)
  **A password typed into the form belongs to the sheet**
  (`IdentitiesModel.password`, `flushPassword`, `filedUnder`), not to the
  form: held in the form's own state it was wiped by
  `.task(id: identity.id)` on the `"" → id` change a draft makes when its
  name first saves, so picking "A password", typing one and then typing the
  name lost it in silence — and `.onDisappear`'s guard against exactly that
  never fired, the view not having disappeared. It is written under the row
  it was typed on, before the record's own guard can return early, and
  dropped rather than written where that row was deleted or the draft
  discarded; the `"" → id` change writes nothing and leaves it in the field
  with Set live. The wiring is not driven, only the decision.
  → [the pending password](docs/notes/identities.md#the-pending-passwords-owner)
  **The Password row is in the section with Credential and Key since
  2026-12-11**, at the owner's word, where it was a `Section("The
  password")` of its own below that one: the credential chosen, then the one
  row that credential needs, which is the shape both record editors already
  have. A section apart put two answers to one question in two places and
  left the first section ending on Key for one kind and on Credential for
  the other. **It is drawn by `PasswordField`**, the editors' own, so the
  bin that forgets one and the eye over one typed are where they are
  everywhere else — which is also what decided the two things that lived in
  the old section: the **Forget it** button became that bin, and the
  keychain sentence became the field's tooltip, as it is in the editors.
  **That fixed a defect rather than only moving a row.** The dialog defers
  the password *write* to Add or Save, but `forget()` called
  `Keychain.remove` **on the press** — so Forget it followed by **Cancel**
  still lost the password, in the one window whose whole premise is that it
  has two answers and no middle. `forgetting` lives in `IdentitiesModel`
  beside `password` now, for the reason that one does, is applied in
  `commit()` through `PasswordField.change(typed:forgetting:)` and is
  cleared by `cancel()`. `trouble` went with `forget()`, being the only
  thing that ever set it. **The decision is tested and the wiring is not**,
  as above: `PasswordField.change` is held to its four answers in
  `Tests/PasswordTests.swift`, while nothing drives the switch in `commit()`
  reaching the keychain — the drive opens this dialog but never presses the
  bin. **The "fills nothing in yet" row is absent for a password identity**,
  photographed the same day and *not* caused by this change:
  `Identity.saysNothing` is gated on `kind == .key`, so it has never been
  drawn for the other kind, which is why that dialog stands 288 points tall
  against the key kind's 342.
  **Most of what follows about this window's shape was superseded on
  2026-12-09**, at the owner's word, after Proxyman's Scripting window: the
  list beside a detail pane became a **table** of four columns — Name, User,
  Logs in with, Used by — and `+` now opens a **dialog** rather than putting
  a half-typed row into the list. The pane went because the table says what
  it had to be opened to read, and with the inline draft went the debounce,
  the flush on close, the `−` that meant Discard here and Delete there, and
  a password belonging to a row with no id yet: a dialog has two answers and
  no middle, so none of those states exist to get wrong. `filedUnder` stayed
  and is now asked of the record **as written**, which carries the id the
  store has just minted — the whole of what used to go wrong. The footer is
  `+` and `−` as one `ControlGroup` with **Edit…** beside it, since a key and
  a double-click are both invisible and one of the three ways has to be a
  button you can see — and, since 2026-12-09 at the owner's word, a **More
  menu** at the far end carrying the same three actions, and the keys named
  on a line **above** the row rather than at its trailing end. The menu is
  not the thing this once argued against: a menu of two being a click to
  open before a click to choose is why Edit… is a button rather than
  *becoming* a menu, and is a weaker argument against one standing beside
  the buttons and taking nothing away. **Its wording and its key column are
  Proxyman's**, at the owner's word (2026-12-09) from the SSL Proxying List's
  own: a button saying **More** rather than an ellipsis glyph, "Add
  Identity…" where the `+` would be, a bare "Edit…", a bare "Delete" — which
  drops the ellipsis `File ▸ Delete Host…` keeps though both ask — and a
  divider between the three. **The items carry the keys as well as the
  buttons**, which this had refused: two controls in one window holding one
  key is the hazard Connect's ⌘↩ is kept in a single place to avoid, and it
  is not that hazard here, since both holders call the same method and
  whichever `performKeyEquivalent` reaches first does the same thing.
  Without them the menu is the one place in either window that teaches a key
  by showing it.
  **All three keys are named, ⌘N included** — `New: ⌘N`, `Edit: ⌘↩`,
  `Delete: ⌘⌫`. This had said ⌘N could never fire, since `File ▸ New Host…`
  holds it and a disabled menu item still takes its key; what that missed is
  that the key here is on **this window's own `+`**, and a window's own
  controls see a key before the menus — the rule the SFTP window's ⌘R and
  ⇧⌘N already rest on. It is driven rather than argued (below). Delete is
  **⌘⌫, and bare ⌫ does nothing here any more**: `onDeleteCommand` came
  off this table on 2026-12-09, at the owner's word, as it came off the
  Snippets one the same day — the footer names ⌘⌫, so an unmodified key was
  both a second way nothing said and the one that could be pressed by
  accident with a row picked. **This claimed the opposite until it was
  corrected**: that plain ⌫ still did it, as in any Mac list, and that the
  key worth *naming* was the safer of two that both worked. That was true of
  the build which first named three keys, and it was left standing when the
  key came off the table later the same day. **`window-check.sh` drives the new shape on every run**: `+`
  putting one sheet up headed New identity, Cancel leaving the store at one
  record, then a name typed with real key events and Add leaving a row of
  that name — with the two buttons told apart **by behaviour**, the greyed
  one being Add, since System Events reads no label on either. Read the rest
  of this paragraph as the history of a shape that is gone, except where it
  is about the glyph box, the segmented control, or what deleting one
  costs — those are unchanged.
  It is **File ▸ Identities…**, and since 2026-12-06 a **window**, at the
  owner's word (`IdentitiesWindowController`, one at a time, opening 820×520
  and remembering its frame as `IdentitiesWindow`): a sheet pinned the host
  window, and an identity is a thing to look at beside the hosts its own
  Used by names. So `front()` needs no store and the menu item stays live
  while this is the window in front, and **what it is in the middle of lives
  in `IdentitiesModel`**, not in the view — a window closes through its
  controller, which cannot reach a view's state, so `windowWillClose` calls
  `close()` where `.onDisappear` used to flush. Done went with the sheet,
  and `onExitCommand` with it: a window closes with its own button or ⌘W.
  It is written on a debounce and flushed on the way out, since a save
  resolves every host and crashes the table view drawing the list.
  **"Logs in with" is a segmented control**, where it was a pop-up menu of
  two for a setting with two named answers — the shape agent forwarding was
  given up for — and the one control in the form that did not start where
  the fields start: 118pt at the right-hand end of a 241.5pt column. The
  two labels measure 209 segmented, so neither had to be shortened — and
  it takes `alignment: .leading`, since **a segmented control will not
  stretch** and `maxWidth: .infinity` alone centres it, which the window
  drew at x=1019 against the fields' 1002.5, lined up with nothing.
  **Driven 2026-12-06** on a scratch store, preferences borrowed and given
  back: both footer buttons 40×24 as predicted, the host window reporting
  0 sheets beside it, asking twice giving one window, `−` discarding a
  draft and writing nothing — and **closing writing a half-typed name**,
  typed with real key events and closed from the same process inside the
  debounce, which is the path only a drive can reach. **All of that but the
  last two runs on every `window-check.sh` since 2026-12-07**: the `−`'s
  two titles need a draft made and the flush needs real keys inside the
  debounce, so those stayed the drive by hand **here** — the snippets block
  makes its draft by clicking `+`, so the first of the two was drivable all
  along. **It was borrowed on 2026-12-08** and the two titles are in the
  script; the flush went in beside it the same day and **both are driven**,
  where this had said the borrow was written and not yet driven. The flush
  arm types with real key events, reads the field back to say they landed,
  closes by the window's own button and **measures the gap from the last
  character** — about 95ms against the debounce's 500 — because past that
  the pending task could have written the record itself and the arm would
  prove nothing, so it fails rather than passing for the wrong reason. It
  is also **the premise for the arm above it**: a count of 1 for a draft
  nobody typed into is satisfied by a `+` that made no draft at all, and by
  a flush that never runs, where this shows the same `+` and the same close
  writing once something is typed.
  → [a window, not a sheet](docs/notes/identities.md#a-window-not-a-sheet)
  **Its footer is one row of controls**: `+` and `−` were a pair in name
  only, since `minus` is a bar 4pt tall where `plus` is 13 and a bordered
  button is as tall as its label — read off the window, 37.5×20.5 against
  37.5×11.5, the `−` floating in the middle of the `+`'s height beside a
  Done of 24, so three heights and an 11.5pt target on the button that
  deletes things — and each glyph is held to a 16pt box, which makes both
  40×24, Done's own. **`−` discards a draft**, where it was greyed for one
  and a draft could only be shed by picking another row, of which a list
  somebody meets for the first time has none; it says which of the two it
  would do (`lessTitle`), since "Delete this identity" over a row never
  saved claims more than happens, and a saved identity still asks. Deleting
  leaves the row under it selected (`next(after:in:)`, read before the
  delete lands), where the pane said "Nothing selected" after every one.
  **Escape leaves**, through `onExitCommand` as the palette picker's does —
  this was the one dialog here with no keyboard way out, every other sheet
  binding Cancel to `.cancelAction` — and ⌫ on the list did what `−` does
  until 2026-12-09, when it came off both tables at the owner's word: the
  footers name ⌘⌫, so the unmodified key was a second way nothing said.
  **Its footer names the ⌫ key** (`lessKey`, 2026-12-07), at the right-hand
  end where Proxyman prints its own list's keys — and only that one, because
  it is the only key in either manager window no menu carries: ⌘W and Escape
  are macOS's own, `+` has no key at all, and everything else there is a
  button you can see. **The verb is shared with the button** (`lessVerb`),
  so the hint cannot come to say Delete over a `−` that would discard.
  **The host pane gets none of this**, which is the other half of the
  decision: ⌘E, ⇧⌘E, ⌘T, ⌘B, ⌘K and ⌘↩ are all on menu items already, which
  is this app's recorded way of making a key findable and macOS's too, so a
  strip under the list would say twice what the menu bar says — and the pane
  has no footer, so one would cost the list vertical room and move a layout
  measured to the point. **Nor does a default button get its key drawn on
  it**: Proxyman labels Save & Activate ⌘S because ⌘S there is not obvious,
  where ⏎ on a prominent Add and Escape on Cancel are what macOS means by
  prominent and cancel, and labelling them would be the one thing in the
  editors that did not look like a Mac.
  → [the footer's buttons](docs/notes/identities.md#the-footers-buttons)
  **Its Key row is a pop-up of the keys on this Mac** (`SSHKeys`,
  `KeyPicker`, 2026-12-09), at the owner's word after Proxyman's SSL
  Proxying List, whose add sheet lists what it discovered and keeps a
  custom path beside it. It was a field whose placeholder came from
  `keyExample` — `~/.ssh/id_ed25519` and two more by name, a **guess** at
  what somebody might have, where nothing in this app had ever looked at
  what they do have. **A key is a file with a `.pub` of the same name
  beside it**, which separates keys from `config`, `known_hosts` and
  `authorized_keys` without opening any of them; one kept without its
  public half is not listed, and Other… is there for those, since guessing
  at them would mean reading them. This is the third thing here that
  touches `~/.ssh` and the shallowest — the importer reads `config`,
  `KnownHosts` copies the file once, and this reads a list of names — and
  `found(in:)` takes the folder so the suite hands it one of its own.
  **The pop-up starts where the fields start**, which copying
  `JumpHostPicker` did not give it: that one hangs at the trailing edge
  because the host editor's fields end on a common right edge, and this
  form's "Logs in with" had already been told `alignment: .leading` for the
  same reason. Photographed at the far right against fields starting at the
  left, then read back with every control at **x=1002** — the number the
  row above it records. **It is read at the call site, not held in
  `@State`**: in state, filled by the detail's `.task` beside the keychain
  read, it drew an empty pop-up, and a counter put into the help string
  read `n=0 direct=5` — the state empty while the same call at draw time
  found five keys. One `readdir` of eighteen entries times at **79
  microseconds**, where the keychain read beside it can block on a prompt;
  the two are not the same cost, and the comment there said they were until
  it was measured. **Both record editors' Key rows followed on 2026-12-09**,
  at the owner's word, so all three places that take a key path offer the
  same pop-up — the group editor's with it, since a group handing one key to
  everything beneath it is the common case and that is the argument the jump
  host's own pop-up already won here. **The edge is the caller's and has no
  default** (`KeyPicker.aligned`): leading in the Identities dialog, whose
  controls start where its fields start, and trailing in the editors, whose
  fields end on a common right edge — which is the mistake this row made
  once already, in the other direction, and a default would have carried it
  back. Measured in the real window: the host editor's Key pop-up ends at
  **942** showing a listed key, exactly where the Name and User fields end,
  and its Other… field spans 608–942 as they do; the pop-up reads 941 over a
  942 field whenever Other… is up, which is **the shape's own**, not this
  row's — the jump picker beside it measures 850–941 over 608–942 in the
  same state, a rounded field's border being drawn a point outside its
  frame. **What this costs is height**, and the worst case was measured both
  ways on one binary: with a jump host only ssh knows, the host editor's
  General was **already 23pt short** before this change and is **52** after
  it, since the Key row can now be two controls tall as that row could
  already be. The 23 is from the jump pop-up of 2026-12-07 and nothing had
  measured it, because `window-check.sh` seeds no host with a jump host.
  → [the editors' heights](docs/notes/window.md#the-editors-heights-and-the-command-that-used-to-ration-them)
  **In both editors an identity is picked in the User row**
  (`UserField`), at the owner's word (2026-11-08) and where Termius puts
  it: the user has a line of its own above the key, typed or an identity
  picked from the menu at its end, which then stands in the field as a
  token. It was a named row, `IdentityChoice` (gone since), because a
  glyph on the user field had nowhere to put "from Production" — and the
  row's caption column
  is that somewhere: an inherited user says "from Production", or "from the
  deploy identity" where a group's identity supplies it, as the key beside
  it does, and the inspector's Identity row still names the group that
  points. **The field is the resolver's order made visible**: beside a token
  it still takes a user, typed to log in in the identity's place while the
  identity goes on giving the key, and left empty it shows in grey what it
  would log in as. Picking an identity that names a user clears a typed one,
  since picking it is asking for its login; one that names none leaves it.
  **The token's box is drawn over an unseen rounded field** (`tokenBox`),
  which gives it a field's frame and baseline, and the typing field after
  the token stands on that baseline: as the tag field's flowing box, whose
  baseline is its first token's words, the row stood 4pt taller with an
  identity picked than without, and the grey user after the token 3pt
  above the label's line. The Tags row still stands about 3.5pt lower in
  its row than a field does, the same way, as it has since it was drawn.
  **A group's rows read the identity it picks first**
  (`GroupEditorSheet.passedDown`): its User and Key rows show in grey what
  that identity fills in for the hosts beneath, credited to it, and only
  then what the groups above give — the resolver's order, and what the
  host editor's preview already showed. Read off the groups above alone, a
  group picking the deploy identity showed "ubuntu" and "~/.ssh/id_rsa",
  examples, where its hosts log in as deploy with `~/.ssh/id_ed25519`.
  **So does the group inspector's grid**, its Password row included,
  through the same two rules (`passedDown`, `passedPassword` — the
  editor's caption reads the second too): read off the groups above
  alone, Edge, picking deploy, said "—" for its user and key beside an
  editor saying deploy's, and a group picking a password identity showed
  no password, or credited the group above for one its hosts never take.
- **ssh puts every prompt through `SSH_ASKPASS`, the host-key question
  included** — measured, under a pty, against macOS's own `sshd`. Forcing it
  (`SSH_ASKPASS_REQUIRE=force`) takes that question away from
  `Terminal/HostKey.swift`, which owns it on the pty, and a yes from a helper
  writes `known_hosts` with nobody having seen the fingerprint; a helper that
  exits non-zero on it ends the connection rather than handing it back; and
  **unforced, with a pty, the helper is never called at all**. An unattended
  child has no tty, so `SSH_ASKPASS` alone is enough there and nothing needs
  forcing. **Don't force askpass on a session until the question has
  somewhere a person can see it.**
  → [a forced askpass](docs/notes/terminal.md#where-a-forced-askpass-puts-the-host-key-question)
- **`identity` in the model is a key path, and is spelled `keyPath`**; the
  record called an identity is the thing above. The store's columns on `hosts`
  and `host_groups` are still `identity` — every store in existence has them —
  while the `identities` table's is `keyPath`, and the two spellings meet in
  the hand-written row mappings at the foot of `Core/Store.swift`. In the
  file, **`identity:` means a key path in a document at version 4 or below and
  an identity's name at 5 or above**, with `key:` carrying the path from 5 on
  (`Portable.identitiesFrom`); a list with no identities is still written as a
  1 or a 4, so an older copy goes on reading it, and a file below 5 may carry
  neither `key` nor `identities`. **That rule is as permanent as the files
  written under it.** A host naming an identity no document and no store has
  is refused, as a group naming an unknown parent is — an unknown *group* is
  created instead, because a place with nothing set is still a place.
- **The cut's leftover engines are gone**: `Core/Command.swift` and
  `Model/Shell.swift` ran programs for features since removed, and are in this
  repository's root commit. Three things in `Command` outlast it, for whenever
  something runs a program again: read output as it arrives, lock what a
  `readabilityHandler` appends to, and record a cancel apart from a failure.
  → [the cut's leftovers](docs/notes/cuts-and-sweeps.md#the-cuts-leftovers)
- **A negative assertion needs its premise pinned, or it holds over
  nothing.** `#expect(!records.contains { … "password" })` is satisfied by
  an export that wrote no records at all — which is how the test for
  "nothing about a password travels" came to pass over an empty file — so a
  test whose claim is an absence says first that the thing it is reading was
  produced. Four were like that, found 2026-12-06 sweeping all 992 for
  checks that cannot fail, and the sweep's good news is the baseline: none
  of the 992 lacks a failure mechanism, none hides every assertion behind an
  `if`, and the loop-only ones either iterate a literal or have their
  collection pinned by a sibling. **`?.` beside `== nil` is the grep**, not
  `?.` alone: `foo?.bar == nil` passes when `foo` is nil, while
  `foo?.bar == ""` fails there, since nil is not the empty string — a
  distinction this was written down the wrong way round until the control
  said so. Break what the test reads and watch it fail; three of the four
  were driven that way, with the old assertions left in place beside the new
  so one run showed both arms.
  → [a test that cannot fail](docs/notes/testing.md#a-test-that-cannot-fail)
- **Sweep for dead declarations both ways**: every method declared under
  `Shellhand/` against every mention anywhere — checking the **conformance**,
  not the name, so a framework's callbacks are not taken for dead — and the
  narrow sweep, declared under `Shellhand/` and mentioned only in `Tests/`,
  which finds what only the suite calls. Sweep preference keys and `try?`s
  too. → [sweeps](docs/notes/cuts-and-sweeps.md#sweeps)
- ssh options are ordered by how specific they are, because ssh keeps the
  **first** value it is given for a setting: what a caller must not have
  overridden leads, then the host's own, then each
  group going up, then the config's, which apply to everything. A setting
  written against one machine beats the default written for all of them.
  Within one call, options passed as `extra` still come after the config's.
- **Every connection keeps itself alive** (`SSHArgs.keepingAlive`,
  `ServerAliveInterval=30`), at the owner's word (2026-11-10): a tab left
  alone was dropped by something on the way — ssh's last words "client_loop:
  send disconnect: Broken pipe", on a Mac that had not slept — since nothing
  crossed the connection while nobody typed, and nothing here set a
  keepalive. It is **the last `-o`**, after the settings file's, so a
  host's own, its groups' and the file's come first and ssh keeps theirs —
  `ServerAliveInterval=0` in any of them turns it off — and it is **left off
  where ssh's own config sets one** for the machine
  (`SSHConfigFile.Route.keepsAlive`, `Resolved.configKeepsAlive`, asked
  whatever the route): the command line comes before every config, so the
  app's value would beat the one written for that very machine. Only the
  ssh that reaches the host carries it, since its keepalives cross every
  hop and keep the jump hosts' connections busy too. `ssh -G` reads the
  outcome back in `SSHConfigReachTests`, a config's 60, the app's 30 and a
  host's own 0. It does nothing while the Mac sleeps — whether a
  connection outlives that is the far end's and the network's to say — and
  a connection that is really gone ends after ssh's three unanswered, about
  a minute and a half, where it froze until a write gave up.
- **Host keys are recorded in a file of this app's own**
  (`Core/KnownHosts.swift`), beside the store — **beside whatever store
  `--db` names, since 2026-12-09 and at the owner's word**
  (`KnownHosts.path(given:)`, reading the command line through
  `Core/LaunchFlags.swift`, which exists because `Core` cannot reach up into
  `App/` where `LaunchOptions` lives, and two readings of one command line
  would drift). Before that the path was fixed wherever the store was, so a
  copy driven on a store of its own recorded keys in **yours** — found by
  the walk after 0.8.0, which read Settings ▸ General naming two scratch
  paths and one of the user's under one heading. **The seeding follows the
  file**, so a second list kept with `--db` is not re-asked about machines
  your shell already trusts; what that costs is that a drive now copies
  your `known_hosts` into its scratch folder — measured at 53,747 bytes,
  byte for byte yours, gone with the scratch directory, and a read of your
  file rather than a write. A `--db` naming no folder falls back rather
  than writing `known_hosts` into a launched app's working directory,
  which is `/`. It is **seeded once** from
  `~/.ssh/known_hosts` where ours is not there yet — so a machine your shell
  already trusts is not asked about again, the two go their own ways from then
  on, and nothing reads or writes yours after that one copy. It was ssh's
  default, so trusting a machine here wrote the file your own shell reads, and
  one rebuilt since was the same warning in two places, each waiting for the
  other to be put right. **The path is quoted**: ssh splits the value on
  whitespace and this one holds `Application Support`, so unquoted it is two
  paths, the second of them relative — counted by overflowing ssh's cap of 32,
  since `ssh -G` prints the list space-separated and so reads back as exactly
  the one path it is not. **`UpdateHostKeys=yes` is asked for by name**,
  because naming the file turns ssh's own off, and that is what takes a
  server's key rotation quietly. **Every hop gets it**, beside the global
  options rather than beside the keepalive, since each ssh in a chain records
  the key of the machine it reaches. It is the app's own default, so a host's
  own `-o`, its groups' and the settings file's all come first — and so does
  the suite's `LocalSSHD.isolation`, which leads as `fixed` — and it is **left
  off where ssh's own config names one** for the machine
  (`SSHConfigFile.Route.namesKnownHosts`, `Resolved.configNamesKnownHosts`),
  its `UpdateHostKeys` with it, since ssh turns that off by itself for anyone
  writing that line. **The line the window shows and copies leaves it out**,
  at the owner's word (2026-12-01), as it leaves out a run's `-F` and for a
  related reason: it is the same two settings for every host, says nothing
  about this one, and carries an absolute path off this Mac into every
  screenshot anybody shares — the README's own picture included, taken under
  test, where it would be a scratch path. A line pasted into a shell uses
  that shell's `known_hosts`, which is the right file for a line run there;
  `SSHArgs.build`'s `ownKnownHosts` defaults **on**, so a new way of
  connecting cannot quietly go back to writing `~/.ssh`. The question's own
  card says a yes writes this app's file and leaves yours alone. A run of
  the suite records keys in scratch (`TestRun.knownHosts`) and seeds
  nothing, `~/.ssh` not being the suite's to read. **Layering yours behind
  ours was the first design and is wrong**: ssh reads every file in a list
  and adds a key to the first, which would have cost no re-asking, but a
  named list turns rotation off and asking for it back puts ssh's own
  rewriting of known_hosts files in play over a list holding yours.
  → [its own known_hosts](docs/notes/engine.md#its-own-known_hosts)
- **ssh's own config reaches the resolver**, from one walk of its blocks
  (`SSHConfigFile.route`): a host whose name is an entry for the same machine
  is reached by that name, one whose name is an entry for another machine is
  flagged, and a jump host or `ProxyCommand` the config adds is shown. `glob`
  is a linear scan and every `Include`d file is read once — the naive versions
  cost 5 seconds a snapshot and 48 seconds a parse. A run under test reads an
  empty ssh config; the real branch is out of the suite's reach, so prove a
  change to it by hand.
  → [ssh's own config](docs/notes/ssh-config.md#sshs-own-config)
- Swift 6 language mode, the app target MainActor by default. The engine is
  `nonisolated` throughout — mark extensions of its types `nonisolated` too, or
  their members pick the default back up. **Mark the extension, not each
  member**: Swift 6.2 (Xcode 26, which CI builds with) puts a conformance in an
  extension that is not on the main actor however its members are marked, and
  Xcode 27 lets it through. → [CI](docs/notes/testing.md#ci)
- **An `async` wrapper over a `nonisolated` engine function does not move
  the work anywhere**: it runs on the caller's actor, and the `await` only
  looks like yielding. Read the compiler's *"no 'async' operations occur
  within 'await' expression"* rather than silencing it — but check which
  closure you are in, since one inside a `@Sendable` closure is real.
  → [async that does not move](docs/notes/engine.md#async-that-does-not-move)
- `deinit` is **nonisolated**, so a MainActor class cannot touch its own
  stored properties there — write `isolated deinit` rather than reaching for
  `nonisolated(unsafe)`. A block-based notification observer needs one: the
  centre holds the block until the token is handed back, and `weak self` only
  stops the object being pinned, not the block from piling up per tab.
- The test bundle is signed with the project's own Developer ID. A plug-in
  loaded into a hardened-runtime app must share its team, and an ad-hoc signed
  one is refused at `dlopen`.
- Rules about the data — what stops a record being saved, what deleting takes
  with it, which groups could hold another — live in `Core/Validation.swift`,
  not in the sheet that shows them. A rule in a view can only be tested by
  driving the view, and this app's dialogs do not answer to `click at`.
- **Decisions lifted out of the views live beside them**: `Views/Panes.swift`,
  `Views/QuickConnect.swift` and `Views/Browsing.swift` keep no state, so each
  behaviour is a test with a couple of values — and testing ⌘K by driving it
  once connected a live machine.
  → [rules upward](docs/notes/window.md#rules-upward)
- **The host pane shows the list, always, and the inspector says what a
  host is.** Where the pane is *looking*, `Browsing`, is kept apart from what
  is *selected* — a group is a place, a host a thing — so **don't collapse
  `browsing` back into `Selection`**. A group picked in the sidebar is gone
  to; one picked in the pane is only selected, and two clicks or ⏎ open it
  (`Browsing.scope`'s `pickedInPane`) — it opened on any pick, so the list
  was replaced under the highlight and ↓ could not get past Production. The
  grid's arrow keys follow
  `Views/GridMove.swift`, which takes the sections; a row's menu is
  `Views/RowMenu.swift`, handed its subject rather than reading the
  selection. **Picking a host does not open the inspector**, at the owner's
  word (2026-12-06): it opened one a turn of the loop after every host
  selected, so somebody who shut it got it back on the next click and could
  not walk the list with it closed. It is View ▸ Show Inspector, ⌥⌘I and
  the toolbar button, and `hostInspector` remembers it between launches as
  it always did. `window-check.sh` holds it: shut, a host picked, opened
  again, the third reading being the control that says the reader works.
  → [the host pane](docs/notes/window.md#the-host-pane),
  [the inspector stays shut](docs/notes/window.md#picking-a-host-does-not-open-the-inspector)
- **The pane tells the truth about the list.** A group counts everything
  beneath it (`Browsing.summary`): "Production · 1 host" held seven. The
  whole list counts every group as it counts every host — "12 hosts, 2
  groups" was said of four. **Every way into the list says what it holds, in
  one column down the sidebar**: All Hosts the whole list, a group
  everything beneath it as the pane counts it (`SidebarRows`'s `group`,
  `GroupRow`), and Ungrouped the hosts filed nowhere (`ungrouped`,
  `UngroupedRow`) — each flush with the row's trailing edge, none of the
  three padded there, read off the render in `SidebarCountsTests` with a
  control, since a number out of its column is invisible without driving the
  sidebar. It counted on All Hosts alone, so Production stood bare beside a
  pane saying "3 hosts" of it one click away; then Ungrouped stood bare
  beside both, for being built as a `header` — the case "Hosts" and
  "Matching" use, a label over a run of rows with nothing to count.
  **Ungrouped is not one of those: it is a place**, since a host dropped on
  it is taken out of its group, so it has a case of its own and the view no
  longer matches on its row id to know it takes a drop. Its count is the
  loose hosts' own number, **never the tree's at `""`**, which is the parent
  id of every top-level group as well and so answers with the whole list.
  **The sidebar heads its tree Hosts, All Hosts is
  the row under it, and everything the list holds is inside All Hosts** —
  the groups and Ungrouped one level in from it, as a group's own hosts are
  one level in from the group — at the owner's word (2026-12-04): it headed
  those rows Groups, because Hosts as a peer of
  Ungrouped read as the name of Production and Staging, and All Hosts
  standing over them is what answers that — the heading heads the ways
  into the list rather than the groups alone, which is why All Hosts is a
  row (`SidebarRows`'s `allHosts`, `AllHostsRow`) where it was a button
  above the list, and why the groups are not its peers: All Hosts is where
  the tree starts, not the first of its branches. **A header row is
  indented by its depth** like any other, or Ungrouped sits out to the
  groups' left and reads as heading the lot of them again. The pane goes on
  heading its own section Groups, since
  there it heads groups and nothing else. All Hosts
  and the pane's breadcrumb (`Tree.lineage`) lead
  back to the whole list, which nothing did once a group was open; All Hosts
  says you are there by its weight, not a band, which was the grey of a
  selection without the keyboard, so a host picked made two rows read as
  chosen. **It is selected like a group or a host** (`Selection.allHosts`),
  at the owner's word (2026-12-04), where it was a button from 0.1.2 so that
  the selection could only ever be a host or a group — a place you can go to
  is a place the list can highlight. That third case is answered everywhere
  the enum is switched on, and each answer is a decision: the pane goes to
  the whole list (`Browsing.scope`), the inspector describes it
  (`Panes.inspected`'s `selectedAll`, `AllHostsInspector` — "Nothing
  selected" beside a row drawn as selected is the lie that rule exists to
  end), its row menu offers New Host… and New Group… alone, since the root
  holds everything and there is nothing there to edit or delete, two clicks
  do nothing, and the pane tags no row with it. **A click on the row already
  selected still asks for the list** (`clicked(row:)`), as a group's does,
  since writing an unchanged value through a `List` binding fires nothing.
  **The breadcrumb's All Hosts does not select it**: `browse(to: "")` clears
  a group selection and leaves a host selected, so going back to the whole
  list keeps the host being inspected — which is what the README's picture
  is. So the band says what is picked and the weight says where the pane is
  looking, and the two are not the same thing. It keeps the
  groups' chevron slot empty beside its mark, so it stands a level out from
  the folders beneath it rather than in their column. The search
  text and the chosen tags belong to the window, and the pane narrows to the
  sidebar's own matches (`SidebarRows.matches`) and says so: they narrowed
  the sidebar alone, beside a pane still listing everything.
- **A host or a group logs in with a key or a password, never both**
  (`logsInWith`, `keyGiven`, `passwordGiven`, the store's v17), at the
  owner's word (2026-12-07), as an identity has since v12 and in the same
  words. Before it both reached a connection and ssh tried them in turn —
  which `SSHArgs.answering` still builds the argv for, since a key from one
  place in the walk and a password from another still meet there. **The
  hidden row keeps what was typed in it**, so switching back restores it;
  what changes is only what reaches a connection, which is
  `Identity.keyGiven`'s rule and exists for the same reason — a path left in
  a hidden field went on being inherited with nothing on screen showing it.
  **The migration backfills**, and leaving that out would have been the
  worst bug in this app's history: a record whose only credential was a
  password would have defaulted to `key` and handed on nothing, which reads
  as "Permission denied" and says nothing anywhere. So a record with a
  password and no key becomes `password`; one with both keeps `key`, since
  that is the one ssh tried first. `hasPassword` still records that the
  keychain holds one, not that it is in use, so `passwordGiven` is the thing
  to read — `Validation.deletionWarning` and the group inspector both said
  "the password" of a group that gives none until they were changed.
- **Identity is a row of its own again** (`IdentityRow`, 2026-12-07), at the
  owner's word, reversing the 2026-11-08 decision that folded it into the
  User field as a token: what that bought was Termius's shape, and what it
  cost was that the thing filling in the user, the key and the password was
  a glyph at the end of one of them. A pop-up at the trailing edge, with
  Group's and Colours'. `UserField` is a plain field again, and
  `tokenBox` and `typingPrompt` went with the token — both are in the file's
  history, and `tokenBox`'s trick of drawing over an unseen rounded field is
  the part that took measuring.
- **The jump host is a pop-up with Other… under it** (`JumpChoice`,
  `JumpHostPicker`, 2026-12-07) — the shape the Group row already uses for
  New group…, where a name typed sits under its menu rather than taking a
  row of its own. **Other… is not decoration**: the resolver stops its walk
  at a name it does not recognise and leaves it for ssh, so
  `user@bastion.example.com`, or a name out of your own ssh config, is a
  working jump host this app has never heard of — a pop-up of your hosts
  alone would have taken it away in silence.
  **In the group editor it is a dialog since 2026-12-10** (`JumpHostSheet`),
  at the owner's word: a button saying what the group goes through, opening
  a list of your hosts where each row can say **where the machine is** as
  well as what it is called, which is what tells two hosts of similar names
  apart. **The button is the Colours row's**, at the owner's word the same
  day — the words with `MenuArrows` beside them in a round bezel on a plain
  button, the view `PaletteChoice` draws, reused rather than copied so the
  bezel keeps the 3.5 points it holds in from the row's end. Both are a
  value you choose in a dialog rather than from a menu, which is what makes
  them one shape. Other… is the last section there, a field of its own, for the
  reason above — and typing in it picks it, or the dialog would take a
  machine and throw it away. It writes on Choose alone, so Escape leaves the
  row as it was. **The host editor followed on 2026-12-11**, at the owner's
  word, so both editors open the same dialog and the question of whether one
  over a *window* differs from one over a sheet is answered: it does not.
  With it went `JumpHostPicker` and `JumpHostField`, and `StartupField` with
  the startup row — **`JumpChoice` is kept whole** even so, since `of` is how
  the dialog reads a stored value, while `title` and `showsField` are now
  named only by `JumpChoiceTests`, which is the narrow sweep's "declared
  here, mentioned only in Tests/" and is left for a sweep of its own.
  **It takes height off rather than adding it**: a row whose pop-up had
  Other… under it was two controls tall and a button is one, so the worst
  case both editors were measured against shrinks. **Driven 2026-12-11**:
  both editors still fit on both panes, the host editor at 741×650 and the
  group editor at 560×629, and the host editor's General was photographed
  with its Jump host on one line where it had been two.
  **By how much they could shrink is still unknown, and this arm cannot
  say** — it reports a shortfall from the scroll bar's thumb when a form
  **scrolls**, and nothing at all when one fits, so a form with 60 points of
  slack and one with 6 read alike. Answering that wants a different
  measurement: shrink the window until the bar appears. So 770, 650 and 629
  are now known to be **enough** and not known to be right.

  **The dialog's first row says what empty means in the record, and until
  2026-12-10 it lied about it** (`JumpHostList.firstRow`, `rowValue`). Empty
  means "ask above", so the editor's own row drew the inherited host in grey
  — "bastion" — while the dialog it opened highlighted a row reading
  **None**, which claims the group connects to nothing. One value, two
  sentences, and the dialog's was the false one. The row reads
  `Inherit — bastion` / `from Production` now, and `None` / `Connect to each
  host directly` only where nothing is inherited. **Both sentences are lifted
  out of the views and tested together**, since the fault was that they
  disagreed and nothing could have noticed: `rowValue` is what the editor's
  row shows and `firstRow` what the dialog's shows, and
  `Tests/JumpHostListTests.swift` holds them to agreeing — with the
  nothing-inherited case as the control, where **None is the right answer in
  both** and a test that only forbade the word would pass over nothing. It
  went unseen because a top-level group has nothing above it, so the two
  agree exactly where most of them are. **There is still no way to say
  "nothing, whatever the group above says"** — empty is the one spelling of
  inherit, which is the third state agent forwarding keeps two positions for
  and the startup snippet spells `Snippets.nothing`. Nobody has asked for it
  here; this change only stops the dialog claiming the opposite.

  **Four things came off the Proxyman reference the same day**, at the owner's
  word, and each was already a rule this app keeps elsewhere: a **title** —
  it opened as a bare list — and one line of what picking does; a **search**,
  through `SidebarRows.matches`, where it listed every host you own
  unfiltered; a **count** on the section header, as All Hosts, every group
  and Ungrouped already count in the sidebar; and the **OS mark** on each
  row, as every other host row draws it. The row's second line is
  `Host.line(filedIn:)` — where the machine is, then where it is filed —
  **shared with the sidebar rather than copied**, the sidebar's `HostRow`
  having held its own private copy: a second spelling of one thing is how
  `destinationLine` came to be written five ways. A host filed nowhere says
  its destination alone, in both. **What was deliberately not taken is the
  footer**: the reference puts Cancel at the far left and splits two custom
  actions into the middle, where macOS puts the default button bottom-
  trailing and both manager dialogs here already do.

  **Other… is a band above the footer, not a row in the list.** As a
  `TextField` inside a selectable `List` it scrolled away behind a long host
  list and shared the arrow keys with the selection it sat in. Out of the
  list it also takes this dialog's height out of play — the list is the only
  part that scrolls now, so a height measured short shortens the list rather
  than hiding the one way to reach a machine that is not yours, which is the
  failure `DialogSize` records twice. **The keyboard opens in the list**, not
  the search field, as the host window and the SFTP window each open in
  theirs and for the same reason; a double-click chooses, through
  `contextMenu(forSelectionType:)`'s `primaryAction` rather than a
  `TapGesture(count: 2)`.

  **It is driven since 2026-12-11**, and the arm is in `window-check.sh`.
  The suite holds the rules — 12 tests, the two about the defect watched
  failing first — but what no test reaches is the **wiring**: whether the
  group editor hands the dialog what the record actually inherits. Proved
  rather than argued, by crafting exactly the bug that shipped
  (`inheriting: ""` in `GroupEditorSheet`): the whole suite passes at **1130**
  on that build and the arm fails on it, reading back `None | Connect to each
  host directly` for a group that inherits. **Two groups, because the claim
  is a difference**: EU, which names no jump host and so inherits
  Production's, and Production, which has one of its own and nothing above —
  so "None" is right there and "Inherit" must not appear. The control was
  driven too, with a fixed string in place of the reading: EU passes that
  build and Production fails it, which is the half a single-group arm would
  have missed. The arm also reads the count, that every seeded host is
  offered, that a row says where its host is filed, that Escape takes the
  dialog away and leaves the editor, and — as numbers — that the Other… field
  sits **below** the list rather than inside it. **What it does not cover is
  Choose writing the value**: "Cancel wrote nothing" cannot be asserted on
  its own, being satisfied by a dialog that never writes at all, so neither
  half is there and `picked` is the suite's. The opening height, **520**, is
  still arithmetic rather than a measurement — the list takes the slack, so
  it shortens the list rather than hiding anything.

  **Its seeding changed with it**: `g-eu` no longer names a jump host of its
  own, since a group that inherits one is the only way to seed the state the
  dialog was wrong about, and nothing else in the script asserted that value.
  No row is added, so every count arm is untouched; EU keeps its key off
  `~/.ssh`, which is where the group editor's worst case now comes from, that
  form's jump row having stopped being a pop-up with Other… under it on
  2026-12-10. Both fit arms still read `fits` on both tabs.
- **Both editors' labels take one measured column** (`EditorLabel.column`,
  `EditorRowStyle`, 2026-12-07): a grouped `Form` splits a `LabeledContent`
  about half and half, and nothing in these editors asked for a width, so
  against a 560pt form the labels — none of them long — were given 450 and
  every field started past the middle of the sheet. The column is the widest
  label either editor draws, in the font it is drawn in, as
  `ValueRow.labelColumn` is for the inspector, so a label added later that
  is wider moves it by itself. It also puts every control on one left edge,
  which the Advanced tab did not have.
- **A flowing box says its own baseline** (`TagField.borderedBaseline`,
  2026-12-07): a row aligns on the first text baseline, and the tag box's
  came from `FlowLayout.explicitAlignment`, which hands back its first
  subview's — a token's words, inset by the capsule's own padding, where
  there is a token, and the typing field's where there is not. So it stood
  about 3.5pt lower than a field in its row and moved as the first tag came
  and went. It is the fault `UserField.tokenBox` fixed by drawing over an
  unseen rounded field; a flowing box wraps and so cannot borrow a field's
  frame, only its baseline — and the probe for that is **bezeled**, where
  `fieldBaseline` beside it is borderless for the typing field inside.
- **A host's row says whether you are on it** (`Panes.liveMarks`,
  `Panes.Live`, 2026-12-07): the sidebar, the pane's list and its cards each
  draw the mark the strip draws (`StatusMark`), so six tabs open are visible
  in the list rather than only in the strip and the inspector's Open now —
  which both need you to be looking at the thing already. **It answers
  "where am I", not "what happened"**: a tab that ended, was stopped, was
  lost or never connected leaves no mark, since the strip already shows it
  and a red dot down the host list for a failure somebody has seen makes the
  list alarming about the past instead of useful about the present. **The
  exception is a tab that wants somebody** — a host-key question, a password
  turned down — which is precisely what happens in a tab nobody is looking
  at and what the far end gives up on, so it outranks connecting, which
  outranks connected. **At the trailing edge**, because the leading slot is
  the operating system's mark, measured to the point and belonging to host
  rows alone, and the trailing column is where a group's count already sits
  while a host row has nothing there — which also puts it outside
  `Browsing.rowShape`'s order of giving way, so the one thing saying you are
  on this machine never drops. On a card it stands beside the OS mark rather
  than under it, since a line of its own would make every card taller for
  the few with a session open. `StatusMark` hides itself from accessibility
  — in the strip a tab's own name says it — so each of the three says it
  itself.
- **A narrow pane drops before it squeezes.** A host's row shows what fits:
  its tags go first, then its group, then the name column narrows; and a grid
  with room for one column lets it fill the pane. In a pane about 450pt wide
  — a wide sidebar does it — the tags wrapped a letter to a line, group names
  hyphenated and destinations read "d…2", and one column of cards left a
  third of the pane empty. **Every row of a list drops the same**
  (`Browsing.rowShape`, from every row's text measured in the row's own
  fonts, with `ViewThatFits` below it for a row measured a point wrong):
  each row chose for itself, and at the window's default size one host kept
  its tag beside the next, with the same tag, losing it. **The name column
  is as wide as the list's widest name**, 120 to 240 (`Browsing.nameColumn`):
  held at 240, it stood mostly empty at the default size, "staging-web"
  about 76pt of it, while every row lost its tags. **A card is 210pt
  at its narrowest** (`Browsing.cardColumns`), so the grid holds two at the
  window's default size: at 230 two needed 470pt of the pane's 453, and the
  grid there was one column of wide cards, their words in the left quarter.
  A host card keeps its line of group and tags whether or not anything is
  on it, so a row's cards stand one height: one with neither stood 13pt
  shorter than a tagged one beside it, under a minimum that held only the
  short ones. The line is laid over a blank one as wide as the card, which
  hands it the card's width: in a ZStack beside the blank — any second
  child, before it or after — the tags were handed next to none, and every
  card read "US … …" for a walk, since the drive that proved the heights
  looked at nothing else. **Look at what a fix draws, not only the number
  it was for.** A group card's folder stands in a host card's mark's slot,
  22pt, and the card is as tall as what it holds: at its own 16.5pt the
  folder stood 2pt right of the marks, and held to 96 the card stood 13.5pt
  over its folder and 30 under its count.
  Its sections are named as the list's are, small, grey and semibold, where
  they were bold headlines over the list's grey ones. The title, the list
  and the grid share one left edge, the inset list's own 16pt
  (`HostsPane.inset`): at 24 the list stood 8pt left of All Hosts, and
  padding the list in to meet it took the rule under its first heading 8pt
  in from the pane's edges with it — `contentMargins` does not reach a
  list's rows here. The list/grid switch stands at its own width on the
  edge they end on, where in a frame of 84 it stood 16pt short of them.
  The grid starts where the inset list puts its first heading
  (`HostsPane.listTop`), so it stays put as the layout changes, where it
  rose 6.5pt into the grid. A group's row draws its folder in a host's
  mark's slot, so the names start together: at its own 17.5pt, a group's
  name stood 1.5pt right of the hosts' under it.
- **The sidebar's width is capped** (`Panes.sidebarLeast`, `sidebarIdeal`,
  `sidebarMost` — 220, 280, 480 — beside `paneMinimum`, where the window's
  column arithmetic already is). It had a min and an ideal and **no
  maximum**, and the middle column's own `minWidth` does not bound it:
  driven with a real mouse drag at the window's default size, a 600pt pull
  took the sidebar from the 391 it opens at to **990.5**, leaving the pane
  and the inspector about 115pt between them. Capped, the same drag stops
  at 480. **The cap is above the width the column opens at on purpose**, so
  capping moves nobody's divider — one under 391 would snap every existing
  sidebar narrower on the next launch, the README's picture included — and
  the room above it is for a deeper tree, a level of nesting costing the
  rows 14pt. By 391 there is nothing more to show: the widest realistic row
  is a search result's `deploy@203.0.113.22:22 · Production / EU`, 207pt in
  its own caption and about 250 with the mark, the gaps and the list's
  insets, and a 27-character name at depth 3, where the indent is already
  58, comes to about 280. **391 is a measurement and `ideal: 280` is not
  what the column opens at** — AppKit picks it, whatever the window's width
  and whatever is in the list — so the test carries 391 as a literal and a
  macOS that moves it wants the literal re-measured, not trusted.
  **The autosaved divider is no way to drive this**: a 900pt sidebar
  written into `NSSplitView Subview Frames …SidebarNavigationSplitView` is
  ignored with `-ApplePersistenceIgnoreState YES` and without it alike, so
  both arms of that experiment read 391 and neither says whether a cap
  binds. Only a drag moves it, which is why this is proved by hand and not
  in `window-check.sh`, where it would have to take the screen.
  → [the sidebar's width](docs/notes/window.md#the-sidebars-width-is-capped)
- **The inspector describes whatever the tab in front is about**
  (`Panes.inspected`): a listed host; the whole list, where the sidebar's
  root row is picked, with what it holds counted as the pane counts it
  (`Browsing.whole`, said once for both) and the two offers that make
  something in it; a group, with what it passes down
  (its own, the identity it picks, then `FromAbove`) — its ssh options too, and every group's above with whose
  they are, since they add up (`FromAbove.sshOptions`), where they showed
  nowhere but the editor — and what is inside, in one grid with it, where
  two put its values 41.5pt left of the rest; a local shell, with Open now
  listing the shells on this Mac, where it said neither which was in front
  nor offered the other; or a machine typed into
  ⌘K, with Save as Host…, its address written as a listed host's
  (`UnsavedHostInspector.addressLine`), port and all — it gave the port a row
  of its own — and What will run and Open now as a listed host's has them
  (`WhatWillRun`, `OpenNow`), its tabs those on the machine typed the same
  way (`UnsavedHostInspector.sameMachine`), never matched by the empty id
  every typed machine shares: with two tabs open on one, it said neither,
  and its command was nowhere but Save as Host…'s sheet. It said "Nothing
  selected" for the last three, so a ⌘K machine could not be saved from
  anywhere. `Views/Inspectors.swift` draws them. **A host's Open now marks
  each of its tabs as the strip does** (`StatusMark`): every row wore one
  terminal icon, so a tab that never connected was listed as open as a live
  one. The tab in front says In
  front, where its Show did nothing, and the heading counts nothing:
  "Open now (2)" sat over a tab named "refuser (2)". **Its values start in
  one place whatever is in front**: every label stands at least as wide as
  the longest any inspector draws, "Agent forwarding"
  (`ValueRow.labelColumn`), where each grid at its own longest put a local
  shell's values 50.5pt left of a host's.
- **A destination has one spelling, `Host.destinationLine`**, which is
  `QuickConnect.Destination.spelled`: the sidebar, the pane, the inspector,
  ⌘K and the window's subtitle wrote it five ways. **`Host.line(filedIn:)`
  is its sibling** (2026-12-10) — the destination, then where the host is
  filed — shared by the sidebar's rows and the jump host dialog's, which is
  where the second copy of it had started. An inherited value says
  "from Production", in the inspector as in the editors, and the command is
  read one argument a line (`HostPreview.lines`, drawn by `CommandLines`),
  a long value wrapping under itself rather than under its option — in the
  inspector's What will run and along the host editor's foot alike — while
  Copy gives the quoted line: wrapped to the margin, a jump host read as a
  second destination, and the editor's quoted line, cut to two, hid a jump
  chain's middle in `'"'"'`. The editor draws it in a pane beside the form,
  headed What will run as the inspector's section is, scrolling when it
  overflows.
- **A host is drawn with its operating system's mark**, learned by reading
  `/etc/os-release` over a connection of its own (`Core.osOf`), once a day per
  host — `Host.shouldAskOS`, on `osSeen`, which records the asking and not the
  answering — and never while the switch in Settings ▸ General is off. A mark
  is a file found by name, `os-<ID>.svg` with `ID_LIKE` behind it, made by
  `tools/osmarks.swift` from CC0 logos; they identify machines, so they belong
  on host rows and nowhere else. The folder's own `README.md` is the guard
  that it is bundled: don't exclude it. Where there is no mark, the plain
  server is fitted into a mark's slot: drawn at the slot's size in points,
  it inked 18.5pt across a row's 16 and 25.5 across a card's 22, past a
  mark's edges on both sides. Settings' sentence about the asking holds
  /etc/os-release whole, a word joiner after each slash and a hyphen that
  does not break: "/" ended one line and "etc/os-release" began the next.
  → [the OS marks](docs/notes/os-marks.md#the-os-marks)
- **The SFTP conversation is checked against `ScriptedSFTP`**, a server
  written in Swift in this process and reached through
  `SFTPClient.speaking(to:from:)`, for the misbehaviour no real server can be
  asked for. Do **not** `close()` a client made that way: its `Process` never
  ran, and terminating one that never ran raises.
  → [the scripted server](docs/notes/sftp.md#the-scripted-server)
- **Every suite that reaches an SFTP server carries
  `.timeLimit(.minutes(1))`**, which really does interrupt a continuation
  nothing will resume — checked, not assumed. **Conclude nothing about an
  episodic failure from a clean batch, however long.** Parse logs with
  something that fails loudly, and name `/usr/bin/sed` and `/usr/bin/paste` by
  path: the profile aliases `sed` to GNU's and `paste` to `pbpaste`, and BSD
  `sed` ignores `\|` without a word.
  → [the hang that roamed](docs/notes/sftp.md#the-hang-that-roamed)
- **Every SFTP request has a deadline** — `SFTPClient.Deadline`, 30
  seconds, and 120 for the handshake, which waits on ssh's own patience — and
  the failure names the request. Only that request fails, and `ended` stays
  unset so `close()` still ends the `ssh` child. `lateReplies` tells an answer
  that was slow from one that never came.
  → [the request deadline](docs/notes/sftp.md#the-request-deadline)
- **The SFTP stall was the suite's own server, never the engine.** A reader
  thread holds a `dup` of its own descriptor, made with `F_DUPFD_CLOEXEC` and
  closed by the thread — never a number borrowed from a `FileHandle` that can
  go away and see the number handed to the next pipe.
  `Tests/SFTPChurnTests.swift` guards it, 20,000 conversations in about two
  seconds. **When something is episodic, build a reproducer and measure both
  arms in one sitting before holding a theory.**
  → [the stall](docs/notes/sftp.md#the-stall-a-reproducer)
- **The SFTP conversation is held against OpenSSH's own `sftp-server`
  too**, in `Tests/SFTPRealServerTests.swift`, because the scripted server
  shares this project's misunderstandings — and was itself wrong for weeks.
  `-d` is where the server starts, not a jail: it runs as you, so every path is
  absolute and under `TestScratch`, and a test that only reads passes `-R`.
  OpenSSH sends at most 100 names per `readdir`.
  → [the real server](docs/notes/sftp.md#the-real-server)
- **A palette is chosen by looking at it**, everywhere one is chosen — the
  inspectors, both editors and Settings — through `PaletteChoice`, a swatch
  that opens `PalettePicker`; three of them were a menu of names, and the
  group inspector's row the palette's name, beside a host's swatch, though
  a group's palette is what tells production from staging. Its
  name is black when set there and grey when inherited, since a grouped
  form greys whatever it is handed: a group's own Gruvbox Dark read as
  grey as one from Production. Its arrows sit in a round bezel, as a menu's
  do beside it, where bare and grey they read as another kind of control —
  drawn as the menu's is, measured off it: its fill `secondarySystemFill`,
  its arrows black, 12.5pt after the words and 3.5pt in from the row's end,
  where `.quaternary`, arrows a grouped form greyed and an 8pt gap made a
  near copy whose circle stood 3.5pt right of the menu's under it;
  and its words drop under the swatch and its arrows where they would not
  keep their lines beside them: the bezel took 12pt from the inspector's
  column, and "Gruvbox Dark from Production" went down a word to a line.
  Its words' baseline is said, a line centred on the swatch having it
  `centreToBaseline` below the centre, so a form sets the row's label on
  it: "Colours" stood 1.5pt above "System". The inspectors set theirs on it
  too, the words under the swatch or beside it, where lined up by top
  "Colours" rode 3pt high against the swatch.
  `PalettePicker` draws each as a `TerminalMiniature` in its own colours,
  applies a choice at once and stays open, so two can be compared on the
  terminal behind. It is as tall as its rows need, where the window it
  opens over has room, and otherwise as the room allows
  (`PalettePicker.height`), Done's bar counted as macOS 26 draws it, 52pt
  — counted as 48, the list stood 3pt short of its rows, 10pt under the
  last palette against 11.5 over the first: Settings is shorter than the
  460 it was, and its Done hung below the window's edge; and held to 460
  with room to spare, the inherit row pushed the last palette out of
  sight. What inheriting gives is read with the host's own palette
  left out (`HostDetailView.inheriting`) and drawn through
  `TerminalSession.palette(named:)`, or a host's inherit row was named after
  its own palette. Test what a view draws by rendering it with
  `ImageRenderer` against colours rendered the same way; a `List` or a
  `ScrollView` will not render at all, **and anything AppKit backs comes out
  a yellow placeholder** — a `TextField`, a `SecureField`, a segmented
  `Picker` — where a pop-up `Picker`, which SwiftUI draws itself, renders
  fine. So `ImageRenderer` reaches what SwiftUI draws and nothing else: a
  form full of fields is checked by driving the window.
  → [the palette picker](docs/notes/terminal.md#the-palette-picker)
- **A mark drawn in the accent gives it up on a selected row** (`RowMark`,
  `.rowMark()`): macOS fills that row with the accent itself, so a glyph
  held to `.tint` is accent on accent and simply not there. All Hosts' mark
  vanished on the one row somebody picks most, and the pane's folders and
  the plain server behind a host that has never said what it runs went the
  same way — three sites, one defect, reported once. **It is not `OnFill`'s
  rule**: that one is about a ground this app fills itself, where nothing
  covers the words and they have to be picked from the fill's own luminance.
  Here macOS fills the ground and already draws everything on it in a colour
  that reads, so the fix is to stop overriding it rather than to compute
  anything. A card's folder in the pane keeps its `.tint`, since a card's
  selection is an 18% wash this app draws and an accent glyph is plain on
  it. Rendered under both backgrounds in `Tests/RowMarkTests.swift`, and
  photographed in the real window — a render of the row alone cannot show
  this, because the bug is the ground.
  → [a row's mark](docs/notes/window.md#a-rows-mark-on-a-selected-row)
- **Words on a ground this app fills itself are picked from that ground**
  (`OnFill`), never always white. macOS draws white on the accent whatever
  the accent is — `alternateSelectedControlTextColor` resolves to `#FFFFFF`
  under all eight, measured — so ⌘K's highlighted row and any list selection
  are right to follow it; a capsule this app fills has no such cover. The
  tag bar's chosen chip was `.white` on `.tint` at `.caption`, which
  measured **2.08:1** against the yellow accent, 3.29 green and 3.47 orange,
  where words that size want 4.5. Picking them from the ground's own
  luminance clears it on every accent, yellow by 10.2:1, and the threshold
  is derived rather than chosen: black overtakes white at √0.0525 − 0.05.
  **The accents are why this is invisible here**: blue is the one accent
  white was never wrong on, so nothing photographed on this Mac shows it —
  the measurement is a throwaway process under `-AppleAccentColor`, which
  overrides the accent for one process and leaves the Mac's own setting
  alone, and `Tests/OnFillTests.swift` holds the twelve grounds it read
  back.
- **A copy running from the build products has also been seen not to stop a
  run**, 539 passing beside one, so that rule is narrower than it reads. What
  holds is that `window-check.sh` cannot run beside another copy; address a
  copy by its `unix id`, never its name — and **put the pid into the script
  as a literal**. A process held in a variable instead (`repeat with q in
  application processes … contents of q`) sees the window and **not its
  sheet**, and reports the whole screen where the window's rect belongs,
  in silence: every sheet reads as "no sheet", which looks exactly like a
  dialog that failed to open.
  → [a copy beside the run](docs/notes/testing.md#a-copy-beside-the-run),
  [by unix id](docs/notes/driving.md#addressing-a-copy-by-its-unix-id)
- **One walk per release, and the walk's list is the release record.** A walk
  is drives over the whole window on a scratch copy, photographed, with every
  menu and static text dumped beside them and each finding checked against its
  evidence before it counts: the one after 0.1.4 found ⌘W closing the window,
  the one after 0.1.7 found the app aborting at its narrowest. **Fix what
  changes what the app says or lets you do, and what is visible without
  measuring; name the rest in the release record and leave it.** 0.2.0 carried
  156 commits because every finding became one, down to a folder 2pt right of a
  mark and a greyed placeholder reading 128 against 192 — two days of commits
  for one crash, and the next walk would find as many again. **A walk opens
  after a release and closes with the next one**; it is not a loop to run until
  it finds nothing.
  → [the walks](docs/notes/releases.md#the-walks)
- **The terminal's text is inset 8pt and its background still runs edge to
  edge**: `padding`, a `frame` filling the pane at `.topLeading`, and a
  `background` in `TerminalSession.background`, taken from the palette —
  never `nativeBackgroundColor`, which reads back white. A container `NSView`
  was tried first, and painted over the tab strip.
  → [the inset](docs/notes/terminal.md#the-inset)
- **Option types characters unless Settings says Meta.** SwiftTerm's
  `optionAsMetaKey` defaults to true, which left `@`, `|`, `{}` and `[]`
  untypeable on many layouts up to 0.0.11. An open session follows the switch
  through `UserDefaults.didChangeNotification`, acting only when the setting
  differs from the one it last took.
  → [Option](docs/notes/terminal.md#option)
- **The terminal's font is a choice in Settings ▸ Terminal**, SF Mono by
  default. `TerminalFont` decides what is offered, and falls back to SF Mono
  for a family not installed or not monospaced. Open sessions follow through
  the same defaults observer and keep their size; Actual Size keeps the
  family. Its sample line is shown whole at any size, on two lines where one
  will not hold it: held to one, it lost "{} [] =>", the characters it is
  there to show, from about 19pt. Its caption ends on the keys, "with ⌘+ and
  ⌘-", where "⌘-" ended a line above "change" and read as "⌘-change"; and
  Colours' says palettes are added in the settings file, not "under themes",
  its key. The pane starts with Colours, headless — its row is Colours, and
  a header would say it twice — where after Text it read as Text's, 14pt
  under it where headed groups stand 61.5pt apart.
  → [the font](docs/notes/terminal.md#the-font)
- **Clear Scrollback is ⌥⌘K**, and ⌘K stays Quick Connect's. It shrinks
  the history to nothing and back through `changeScrollback` — never by
  feeding `ESC [3J`, which acts on the buffer in front only and could land
  inside an escape sequence — and `TerminalSession.scrollback` names the size
  so it can be put back.
  → [Clear Scrollback](docs/notes/terminal.md#clear-scrollback)
- **Closing asks before it drops a live session**, by one rule,
  `Views/Closing.swift`: live is `.connected`, and nothing stored means ask.
  ⌘W, ⌘R and a tab's × ask through `ContentView.end`; the window through
  `ClosingGuard`, which stands **in front of** SwiftUI's own window delegate
  and is held by the window; ⌘Q through `ShellhandAppDelegate`, over every
  window's `Sessions`. ⌘W never reaches the window, so with the Hosts tab in
  front it does nothing — **because nothing else holds it**: Close Tab stands
  in place of the system's Close and Close All (`CommandGroup(replacing:
  .saveItem)`). Beside them SwiftUI gave ⌘W to its own Close in 0.1.3 and
  0.1.4, and ⌘W closed the whole window, asking only when a session was
  live. `window-check.sh` checks who holds it. The SFTP window asks the same way before it stops
  transfers still to go, and ⌘Q counts those too. Sweep preference keys as
  well as functions: this switch did nothing for eleven releases.
  → [closing](docs/notes/window.md#closing)
- **SwiftTerm leaks every descriptor not marked close-on-exec into every
  terminal's child**: its `fork(andExec:)` goes straight to `execve`, so a
  shell forked anywhere in the process holds whatever pipes are open, and a
  reader waiting for their end waits for ever. The app had the same leak. A
  teardown is bounded regardless: `RealSFTPServer.stop` ends its server after
  five seconds.
  → [what SwiftTerm leaks](docs/notes/engine.md#what-swiftterm-leaks)
- **Every descriptor this project opens is close-on-exec**: a pipe from
  `Pipe.marked()`, `open` with `O_CLOEXEC`, a `dup` with
  `fcntl(_, F_DUPFD_CLOEXEC, 0)`; `FileHandle`'s readers and writers already
  are. **`Forking`'s lock**, in `Core/Descriptors.swift`, holds both of
  `TerminalSession`'s starts and every pipe's making-and-marking, which closes
  the race macOS's missing `pipe2` leaves, and tests check each start waits on
  it. Upstream declined the fix in the child (SwiftTerm #716).
  → [close-on-exec](docs/notes/engine.md#close-on-exec)
- **Close an ssh child before reading its stderr to the end**: that read ends
  only when ssh does, so reading first hangs on a far end that keeps ssh alive.
  `close()` returns early once `ended` is set, which keeps a dead child's own
  sentence for the report.
  → [stderr](docs/notes/engine.md#stderr)
- **Write through a descriptor, never `FileHandle.write(contentsOf:)`**,
  which raises an ObjC exception no Swift `catch` can catch — it killed whole
  runs. `SFTPClient.writeAll(_:to:failing:)` is the one loop; a descriptor
  written to gets `F_SETNOSIGPIPE`, or a dead reader ends the process without
  a word; and a handle's `fileDescriptor` is taken while it is certainly open.
  → [writing to a descriptor](docs/notes/engine.md#writing-to-a-descriptor)
- **A size the far end gave must match exactly, zero included, and a size
  it did not give is not zero** — flattening the two left an empty file
  uncarryable up to 0.0.3. Uploads have no closing check, on purpose.
  → [empty files](docs/notes/sftp.md#empty-files)
- **A folder is carried whole, empty folders included**: `walk` records
  folders as well as files, and the destination and every folder are made
  before any file lands. An upload's `makeFolder` tolerates only a folder
  already there, found by asking the far end, since SFTP 3 answers a name
  already taken and a read-only disk with the same `SSH_FX_FAILURE`.
  → [empty folders](docs/notes/sftp.md#empty-folders)
- **A symlink is carried as a symlink, both ways** — its target copied
  verbatim, nothing followed. Ask what a path is with `attributesOfItem`
  (`lstat`), never `fileExists(atPath:isDirectory:)`, which follows the link.
  OpenSSH reads `SSH_FXP_SYMLINK`'s two paths target first, the reverse of
  draft 02. → [symlinks](docs/notes/sftp.md#symlinks)
- **A type a test will touch starts `nonisolated`**, the enum it works on
  included: the app target defaults to MainActor, `Tests/` is compiled into it,
  and nothing in the app notices until a test from outside fails to compile.
  → [nonisolated](docs/notes/engine.md#nonisolated)
- **A local shell starts at home**: `startProcess` is given
  `currentDirectory:`, since an app launched by LaunchServices has `/`. Its
  test asks the shell itself, through a file it writes, rather than reading
  the screen. → [the local shell](docs/notes/terminal.md#the-local-shell)
- **`Sessions.shortTitle` has a pure overload** taking the host's name and the
  title, with the `TerminalSession` one calling it. A session builds a 900×560
  terminal view and registers a notification observer, which is a lot of
  machinery to stand up in order to check where a string gets cut.
- **`HostStore` is tested against a scratch database**, since every call
  carries its own `db:` and it needs no fake. Check the real store's
  modification time after touching any of it — the suite once opened and
  migrated the real list.
  → [HostStore](docs/notes/testing.md#hoststore)
- **A file pane's derived values live in `Model/Places.swift`**, testable
  without a session. `isLocal` decides whether names clash case-insensitively,
  and a pane pointed nowhere is not local: three states are pinned, not two.
  → [a pane's places](docs/notes/sftp.md#a-panes-places)
- **`Model/Files.swift`'s orchestration is tested with local panes**,
  which need no session: the open guard, and the replace question with a copy
  really parked on its continuation. Do not walk `parent()` up out of a
  temporary directory; make a parent of your own.
  → [testing the file panes](docs/notes/sftp.md#testing-the-file-panes)
- **`FilePlace.opens` exists so that one open can be told from two**,
  because the guard on `opening` leaves no other trace. Test that race by
  making both tasks before either runs, never by polling — and a retry after
  a failure must stay allowed.
  → [one open or two](docs/notes/sftp.md#one-open-or-two)
- **Every scratch path in the suite goes through `Tests/TestScratch.swift`**:
  one root per run, removed at exit. Sweeping the temporary directory by hand,
  go by `-type d`, since `shellhand-ssh-` also names the log a live session is
  writing, and leave `shellhand-under-test` alone: it is the store a test run
  opens. → [scratch paths](docs/notes/testing.md#scratch-paths)
- **A file pane under test opens on a scratch `home:`**, never the real home
  directory: listing that reads Desktop, Documents and Downloads, and macOS
  holds the read on a privacy prompt whenever the test host's signature is not
  the one it remembers. Every test that did so timed out, on a question that
  came up on the screen of whoever was at the Mac.
  → [the privacy prompt](docs/notes/testing.md#the-privacy-prompt)
- **Every walk over the group tree lives in `Model/Tree.swift`**, built
  once per snapshot, because each walk carries a guard against a group that
  became its own ancestor, and the suite turns a loop through all of them — a
  rotted guard hangs the app. A host needs its own group open and everything
  above it; a group needs only its parents.
  → [the tree](docs/notes/engine.md#the-tree)
- Menus live in `Shellhand/App/Commands.swift` and reach the front window
  through `AppActions`, a focused scene value. Keyboard shortcuts belong there
  rather than on a button.
- **A disabled menu item still takes its key**: NSMenu stops at the first
  item whose key matches, enabled or not, so a second item on the same key in
  a later menu never fires — measured, two menus and ⌘R. A window's own
  controls see a key before the menus, so the SFTP window's ⌘R and ⇧⌘N are
  its active pane's buttons (`FilesModel.active`), and ⌘W with no host window
  in front is Close Window, where it did nothing. **The Identities window's
  ⌘N is the second instance** (2026-12-09): `File ▸ New Host…` holds ⌘N and
  is greyed with that window in front, and the footer's `+` gets the key
  anyway because it is the window's own control. That is the half worth
  keeping apart from the first sentence — a key a menu holds is still
  available to a window, and only to a window. With SFTP in front the bar
  names them, by `FilesInFront`, its model while its window is key: File's
  ⇧⌘N item is New Folder…, asking the side in front
  (`FilesModel.askNewFolder`), View has Refresh — at its head, a divider
  under it, as it acts on what a side lists, where it stood undivided
  between Show Inspector and Show Sidebar — and Reconnect gives ⌘R up —
  they were New Group… and Reconnect, greyed, on the very keys. New Folder…
  has New Group…'s ellipsis, as it too asks a name before anything is made,
  where it had none. Refresh draws
  no key: **SwiftUI draws none on an item that gains one after the menu is
  made** — measured, put in with ⌘R, or there always and handed ⌘R — while
  New Folder keeps ⇧⌘N by taking New Group's place, whose key never changes.
- **A menu item that would do nothing is greyed out**: File's New items,
  Import… and Quick Connect… need the host window, Shellhand ▸ SFTP a host
  window or a browser to bring forward, and Reconnect a host — a local
  shell has none. With SFTP or Settings in front they were live and did
  nothing. In the SFTP window Edit ▸ Delete needs a file selected:
  `onDeleteCommand` is handed nil without one.
- **A menu is named for what its items act on, and that gates it**:
  **Host** needs a listed host — the session in front's, or else the one
  selected (`Panes.subject`, ⌘T's rule) — **Terminal** a session in front,
  and the app menu's Hosts and SFTP nothing. With a session in front, ⌘B
  once opened SFTP on the sidebar's host rather than the one on screen. There is no Library menu and nothing is
  called Library, except `@AppStorage("libraryLayout")`, which keeps its name
  because renaming a stored key resets everybody's choice.
  → [menus](docs/notes/window.md#menus)
- Text size sits in **Terminal**, not View: "Bigger Text" in a View menu does
  not say bigger than what, and these size the terminal and nothing else.
- **View names the inspector and the sidebar, and says what each would
  do**: Show or Hide Inspector on ⌥⌘I (`Panes.inspectorTitle`, the toolbar
  button's tooltip too), and Show or Hide Sidebar on ⌃⌘S
  (`Panes.sidebarTitle`), both greyed with no host window in front. It said
  Toggle Host Details — a host over a group as well, Toggle beside ⌘D's Show
  Beside — and had nothing for the sidebar. **The sidebar's item is the
  app's own, not `SidebarCommands`**: the system's drew Hide Sidebar with
  the sidebar out, while accessibility read it as Show Sidebar however it
  stood, menu open or shut. A title the app sets is read as drawn.
- **The toolbar is placed by what each item acts on**, like the menus:
  Quick Connect, New Host and SFTP over the sidebar, and the inspector toggle
  alone at the trailing edge. Keep `paneToolbar` even with one item, since
  each column needs its own `.toolbar`. Quick Connect wears a bolt, not the
  magnifying glass the search field under it already wears.
  → [the toolbar](docs/notes/window.md#the-toolbar)
- **⌘F finds hosts with the hosts in front** — it puts the keyboard in the
  sidebar's search field, bringing a hidden sidebar back — and a session's
  scrollback with one in front. With the hosts in front it did nothing.
- **The window opens with the keyboard in the sidebar's host list**
  (`SidebarFocus`), so the arrows and Return work before anything is
  clicked. Left alone, macOS hands a window's keyboard to its first text
  field — the search — where ↓ and Return reached nothing, in every release
  up to 0.1.3. `window-check.sh` checks it as the window comes up.
  **It has been seen to fail once in six runs**, on 2026-12-08: the check
  polls for three seconds and then reported `AXOutline 316`, which is the
  pane's own list and not the sidebar's, against a build whose five other
  runs that sitting all passed it. 316 is also the width this Mac's
  autosaved divider gives the sidebar, which the run borrows with the
  preferences domain — so the offset names the pane's list rather than
  explaining why the keyboard was in it. **It did not reproduce**: 20
  launches the same day against one seeded store, under this check's own
  conditions — the same flag, the same activate, the same one-second
  settle and the same twelve-quarter-second poll — came back `AXOutline 0`
  twenty times out of twenty, with no other reading at all. A clean batch
  concludes nothing about an episodic failure, so this does not say the
  race is absent; what it says is that the keyboard is where it should be
  on an idle Mac, and that the one failure came in a sitting of
  back-to-back runs, which leaves load as the arm still unmeasured. Read
  a failure here as possibly that, not certainly a regression. The probe
  is a launch loop round the seeding and the poll this script already
  holds, so it is a few lines to write again and is kept nowhere.
- **It is called SFTP, everywhere**, at the user's word — **don't re-argue
  it**. Anything still called Files is a spot the rename missed, except
  `setFrameAutosaveName("FilesWindow")`, which must not change or every saved
  frame is lost.
  → [the name SFTP](docs/notes/window.md#the-name-sftp)
- **Connect is not in the toolbar**: it is in the inspector, on ⌘↩ in the
  Host menu — **and only there**, since a second ⌘↩ on the inspector's button
  could pick another host — and on ⏎ in the list. A double-click connects through
  `contextMenu(forSelectionType:)`'s `primaryAction` on rows and
  `NSApp.currentEvent?.clickCount` on cards — **never a `TapGesture(count: 2)`,
  which made every single click wait**. Look for the native hook before
  reaching for a gesture.
  → [connecting from the list](docs/notes/window.md#connecting-from-the-list)
- **Each column carries its own `.toolbar`**: hung on the split view, the
  detail's items land against the divider whatever the placement; with a
  toolbar of its own and `.primaryAction`, they sit at the trailing edge.
  → [a toolbar per column](docs/notes/window.md#a-toolbar-per-column)
- **A Settings pane cannot be read for fit the way an editor can.** Walked
  to depth 14 there is no `AXScrollArea` anywhere in the Settings window,
  where an editor's form — in a sheet — is found two levels down; so the rule
  that a form fits when its own scroll area has no bar has no counterpart
  here. Geometry is no way round it: **`position` and `size` do not resolve
  through a recursive walk**, a reference gathered across levels of `repeat
  with child in UI elements of el` becoming a specifier whose `size` is
  itself a list ("Can't make item 1 of size of item 1 of every UI element
  of … into type specifier"), or, inside a `try`, answering nothing at all —
  which read as a pane ending 872pt above the foot of a 757pt window, a
  check passing for the wrong reason. **Depth was only half of it: `size`
  must evaluate before it is indexed** — `size of b as text` answers two
  levels down where `item 1 of (size of b)` beside it dies, `item 1 of …`
  making the whole thing one specifier to resolve rather than a list to
  index, so `set {bw, bh} to size of b` is the shape that works at any depth,
  as the editors' own `set {sw, sh} to size of sheetEl` already did. **And a
  handler is the other half**: passed into one of its own, under a `tell
  application` of its own, `size of el` errors for *every* element including
  the window, while `role`, `description` and `AXHelp` all answer — so a
  tree-printer written that way reports `size=ERR` down the whole walk, which
  reads as this rule when it is only the handler.
  **A Settings pane's height is read by photographing it**, `screencapture -l` on a real window number; the Sync
  pane was before it was taken out, and ended about 300pt above the foot,
  which is what every pane but the tallest has.
  → [does it fit](docs/notes/driving.md#does-it-fit)
- **`LocalSSHD` is read-only unless a suite asks otherwise**
  (`writable:`): the session starts in the real home directory with no jail
  round it, so a stray path in a test should fail rather than write. The one
  suite that turns it on owes every path being absolute and under
  `TestScratch` — the rule `SFTPRealServerTests` already keeps, met from the
  writing side.
- **`words` is a kept word as well, found 2026-12-09**: a handler called
  `on words(…)` dies at compile with "Expected function name… but found
  plural class name", since `words of` is AppleScript's own. `wordsIn` beside
  it in the same script compiles, so it is the bare plural that is taken —
  and `osacompile` caught this before the drive, which is what that rule is
  for. **`after`, `before` and `back` are kept words**, found one at a time on
  2026-12-09 writing three arms. The first two die at compile; `set back
  to …` **compiles and then dies at run time**, with "Can't set last
  insertion point of process … to …" — a message naming neither the
  variable nor what the line was for.
  **`kind` is one as well, found 2026-12-11**: `set kind to "sheet"` dies at
  run time with "Can't set kind of process … to \"sheet\"", `kind` being a
  property of a System Events process — and `osacompile` passes it, so it
  joins the ones compiling does not catch. The message names the process
  rather than the script, which reads as the app refusing something.
  **`plain` is one too, found 2026-12-11**: `set plain to …` dies at run
  time with "Can't set plain to … Access not allowed", `plain text` being
  AppleScript's own — and `osacompile` passes it, so this is one of the ones
  compiling does not catch.
  **`up` is one as well, found 2026-12-11**: `set up to (count of sheets of
  …)` dies at compile with "Can't set up to count of every «class sheE» …
  Access not allowed", naming neither the variable nor what the line was for
  — and `osacompile` caught it before the drive, which is what that rule is
  for.
  **`titled`, `bottom`, `beside` and `named` are kept words too**, beside
  `middle`, `items`, `times`, `buttons`, `row`, `th` and `my`: `set titled
  to …` is read as setting a property of the process and `set bottom to …`
  as assigning a constant, and **`osacompile` passes both** — the first dies
  only at run time, the second at compile. `beside` is a parameter name
  ("Expected expression but found parameter name") and `named` a property or
  key form, both at compile; this project's own words are full of the two
  (`shownBeside`, Show Beside, named by), so they are easy to reach for.
  Compiling is necessary and not sufficient.
- **An assertion that passes on the empty string is passing on silence**,
  and silence is what every way of failing to read hands back: the process
  not found, the menu bar not built, the copy behind another app,
  `osascript` erroring with its stderr sent to `/dev/null`. So a helper
  returns a word of its own choosing — `OFF View=12 Window=9`, `true`,
  `"missing"` — and the shell asks for **that word**, never for nothing;
  and `2>&1` keeps an error in the variable, where a case statement says it
  instead of reading it as agreement. The window-tabs check asked for four
  menu item names and objected to finding any, so it passed with no app
  running at all, while `IDENTITIES_ITEM` beside it survived the same
  substitution for asking "true". Proven 2026-12-06 by pointing each helper
  at a process that does not exist. It is the shape the Advanced segment and
  the editors' scroll areas each had: **ask what would have to be true for
  this to fail, and then make that happen.**
  The same sweep found a second, by reading the script's order instead:
  **the narrowest-window check asked only that the window's title mention
  Production**, where the step before it arrows until Edit Group… is
  enabled and so leaves a group selected — the title said it before the
  first key was pressed, and arrows that did nothing would have passed.
  It counts the presses where Edit Group… is live and the presses where it
  is not, and needs both: `971 offGroup=12 onGroup=4` driven, where
  pressing nothing gives `offGroup=0 onGroup=16`. **An assertion whose
  evidence is printed only when it fails cannot be audited from a passing
  run**, so the counts are printed either way.
  → [passing on silence](docs/notes/driving.md#passing-on-silence)
- **Measure the toolbar, do not trust the placement names.** Its buttons
  publish `AXHelp`, so walking the window's `AXToolbar` and printing each
  button's x against the window's width says where they really are — and it
  needs no clicking, so unlike most of this app's UI it is checkable from a
  script.
- **Shellhand ▸ SFTP opens the window**, and carries ⌘B.
- **Shellhand ▸ Hosts goes around `AppActions`**, which is nil exactly when
  the host window is not in front: `HostsWindow.front()` finds the window by
  its identifier instead. SFTP fronts a browser already open the same way,
  with `FilesWindowController.front()`, before asking `AppActions` to open one.
  With the Hosts tab in front that window is titled Hosts, as the item and
  the strip's tab call it, what is picked said under it ("db-01 ·
  Production / US"), so the Window menu lists it so: it said Shellhand, and
  then the host picked — "waiter" beneath the session on waiter, named the
  same.
  → [Hosts and SFTP](docs/notes/window.md#hosts-and-sftp)
- Two `.disabled` on one menu item **compose**, so both have to be true for it
  to be usable. "Delete Group…" carried one on `hasGroup` and a second on
  `hasHost`, which meant deleting a group needed a host selected as well.
- **New Group… lives in File and says where it will land** — "New Group Inside
  Production…" — because it reads the selection; an item that quietly does two
  things has earned a longer label. It names the group by its path, "Inside
  Production / EU…", as the host editor's item does: by its name it said
  "Inside EU" where the editor said "inside Production / EU". **Inside is
  where a group sits**, there, in a row's menu and in the group editor's
  row; what a group holds is its
  Contents in the inspector and its Groups in the pane, where both said
  Inside, beside the editor's row meaning the opposite. **The host editor's
  New group… lands where the host was filed** and its item says so — "New
  group inside Production / US…", as File's does, and it stays the menu's
  value once chosen — so the host keeps what that group passes down; its
  preview and inherit rows read the host filed there. It went to the top of
  the list unsaid, taking the host's inherited user, key and jump host with
  it; a caption under the name said where, and cost the form a line it did
  not have at the window's default size. Its missing name is said quietly,
  as New Group says it, where on a host being edited it was a warning.
  → [New Group](docs/notes/window.md#new-group)
- **A menu on a row acts on that row**, handed it rather than reading the
  selection: a group's New Host… is `newHostIn` that group, while ⌘N in File
  still makes an unfiled host. `RowMenu.lines` carries each item's subject and
  `RowMenuTests` holds it: a group's Edit and Delete read the selection until
  0.1.1, so on a grid card they acted on some other group.
  → [a row's menu](docs/notes/window.md#a-rows-menu)
- **Duplicate Host… opens the editor on a copy rather than writing one**
  (`Validation.copy`, `copyName`, 2026-12-07), which is what its ellipsis
  says: adding the fifth near-identical host is the common case, and a
  duplicate somebody changed their mind about should leave nothing in the
  list. **It is ⇧⌘D, not Proxyman's ⌘D**, which is Show Beside here — and a
  disabled menu item still takes its key, so a second item on ⌘D would never
  fire whatever the menus did. A copy **drops four things**, each for its own
  reason: the id, so the store mints one; `hasPassword`, because the keychain
  files a password under the id a record is written with, so the copy's would
  be filed under an id nothing has yet and claiming one it cannot reach is
  worse than claiming none — the editor's empty Password row is where
  somebody finds out, rather than a failed login; what the machine said it
  was (`os`, `osSeen`, `osName`), learned about one machine where a copy is
  nearly always pointed at another; and `revised`, which nothing writes. It
  is **renamed**, because two hosts cannot share a name and the jump field
  names hosts by name, so a copy keeping it would be ambiguous in the one
  place a name is load-bearing — "web-1 copy", then "web-1 copy 2", counted
  from the **original** so three copies are not a copy of a copy of a copy.
  **A group gets none**, and that is a decision rather than an omission:
  duplicating one either copies the hosts inside it or does not, nobody has
  asked for either, and inventing the answer is how a feature arrives wrong.
- **A file session is opened once per pane**, behind a flag set before the
  first await; two opens together once sent a download to the wrong folder
  while the job reported success. **Once per place**: the flag names the
  host being opened (`FilePlace.opening`), so a side re-pointed while it
  connects opens where it points now, at once, and what the first open
  brings back is closed on arrival (`departures`) — the flag turned the
  second call away as a second open of the first, and the side named the
  host it was pointed at over nothing, neither a listing nor a refusal.
  Closing the window lets go the same way (`FilePlace.letGo`): a session
  arriving after it had closed was kept, its `ssh` child alive until quit.
  → [opened once](docs/notes/sftp.md#opened-once)
- **Sessions are a strip of tabs across the terminal**, at the user's word, and
  the sidebar is the host list alone. A tab shows its name from
  `Sessions.titles` — `Sessions.shortTitle`, a second of one name numbered
  as the Window menu, the inspector's Open now and **the title bar**
  (`Sessions.title(of:)`) number it, and a local shell named This Mac, as
  the inspector and SFTP call it; the title bar showed the shell's own title,
  "cuonggt@Cuongs-MacBook-Pro:~" over a tab saying "Local — ~", and
  "refuser" over "refuser (2)" — capped at
  180pt and cut in the middle, the name only: a number stays whole after
  it (`Panes.tabTitleParts`), where cut as one at a tab's least, 60pt,
  "root@127.0.0.1:2 (2)" read "root…(2)"; the name is drawn in the first
  of its spellings that fits (`Panes.tabTitleCuts`) — a machine typed into
  ⌘K without its user, then an address or a host's name without whole
  parts from between its dots, and never cut beside one: cut in the middle
  anywhere, "root@127.0.0.1:2" read "root@….0.1:2", and without its user
  "127….1:2", four dots in a row; and a name cut short starts from its mark,
  where centred in what it was given the gap after the mark ran 7.5, 10.5
  or 11.5pt; as the strip fills the tabs share its room
  by what each name needs, short names giving their spare to long ones,
  down to 60 (`Panes.tabTitleWidths`) before it scrolls — shared evenly,
  "This Mac — ~" was cut to "This…c — ~" with 65pt of the strip empty —
  and a name cut short takes only what its spelling draws, the rest of its
  share going to whichever tab it lets draw more (`Panes.tabTitleSteps`):
  given its share whole, "127.0.0.1:2" stood 19.5pt short of its ×, and
  "db-01…" 14; and what a tab takes besides its name is counted from the
  parts it is drawn with (`Panes.tabChrome`, its × at a width of its own),
  a Needs you badge included: a round 50 was 3pt short a tab, and four
  tabs scrolled at 1220pt with every name above 60, the first under its
  fade; and a tab's tooltip is its name whole (`Panes.tabHelp`), where it
  was the shell's own title alone; and the Hosts tab
  stays outside the scrolling, where a full strip pushed it half off its
  edge. An edge with tabs past it fades (`Panes.hiddenEdges`): at the
  window's default size four tabs fill the strip, and the first was shown
  sheared, square against Hosts, with nothing to say the strip scrolled. The
  tab shown beside is outlined. **Don't move sessions back to the sidebar**.
  → [the strip](docs/notes/window.md#the-strip)
- The strip is **not there at all when nothing is open**, list or no list
  (`Panes.showsTabs`): with nothing open it held one tab, the one you were
  on.
- **`Sessions` does not say what is on screen, and must not be asked**: what is
  in front is `ContentView.pane`, read through `frontSession`. `current` was
  removed after it went wrong in four places at once.
  → [what is on screen](docs/notes/window.md#what-is-on-screen)
- **The strip's selection is what the pane shows**: a `PaneTab`, held as `pane`
  in front and `beside` for the split. Picking the tab shown beside trades the
  two places, since a terminal is one view and can be in one place. **The
  split is `SideBySide`, not an `HSplitView`**: an `NSSplitView` sized its
  sides from the terminal views' own frames, 900pt from when they are made,
  and Show Beside widened the window past the screen. The sides are laid out
  in the room the window has, by `Panes.frontWidth`, with a line to drag.
  ⌘D's item reads Hide Beside while a tab is beside (`Panes.splitTitle`),
  since that is when it closes the split. **The hosts are never a side**:
  with them in front the split waits unshown (`Panes.shownBeside`), its tab
  not outlined and ⌘D not reading Hide Beside, and comes back with the next
  session picked, while the tab that was beside comes in front alone. It was
  outlined over the host list alone, and picking it put the list beside the
  terminal.
  → [the strip's selection](docs/notes/window.md#the-strips-selection)
- **The middle column has one minimum, whatever it shows**
  (`Panes.paneMinimum`, a frame on `DetailView`). Left to its content it
  moved — picking a group raised it 34pt — and a window already at its
  narrowest then had to widen inside a layout pass, which AppKit ends by
  throwing: 0.1.7 crashed on the first group picked there, every time.
  `window-check.sh` arrows through the sidebar at the narrowest. The column
  keeps about 300pt of its own beside that minimum while the inspector is
  up, so 500 made the narrowest window 1532 — **measure the narrowest window
  after touching either**, and keep the window's `defaultSize` at it: it
  asked for 1100 beside a narrowest of 1106, so every check at "the default
  1100×720" ran at 1106.
  **The arrow walk to a group in `window-check.sh` was flaky until
  2026-12-08, and the cause recorded here was wrong twice over.** It
  answered "no group" twice on 2026-12-07 and then passed with nothing
  functional changed, then three runs in a row the next sitting. Not a
  sheet left open — `SHEET-IN-THE-WAY` and `SHEET-LEFT-OPEN` were added for
  that and stayed quiet in every run — and **not the app being out of
  front**, which is what this said next: `Edit Host…` read live at the very
  moment `Edit Group…` read greyed, so there was a key window and
  `AppActions` was not nil, and `raise` asserts frontmost-ness itself and
  would have failed in its own words. **The Host menu's enablement lags the
  sidebar's selection by nought to two presses**, measured off a title trail
  with both items read at each stop: standing on the group EU it answered as
  the host below it, and standing on that host it answered as EU. The walk
  stands on a group at four of its twenty stops, so a run stale at all four
  says "no group" about a sidebar drawing two. **The cure is the shape
  `NARROWEST` always had** — read either side of the press, the title read
  between them as the settle, and a yes confirmed by a second look, since a
  stale yes stops the walk on a host and the group editor then does not open
  at all. **"No group" is gone as an answer**: `the selection never moved`
  is the keys not reaching SwiftUI, `the selection moved and the menu never
  named a group` is this app's own gating, and only the second is a bug in
  the app. The passing line names the row it stopped on.
  **Run the previous commit's copy of the script before suspecting your
  own**: this surfaced in the sitting that added 310 lines to it, and the
  pre-change copy against the same build answered "no group" word for word,
  which cleared them in one run.
  → [the menu lags the selection](docs/notes/driving.md#the-menu-lags-the-selection)
  **The number `window-check.sh` prints is not
  stable, so don't read a change in it as a regression**: on one build, one
  sitting, it came back 971 and then 838, and the 838 was reproduced against
  the previous build after stashing a day's changes to find out. It asks for
  a 600pt window and reads back what AppKit holds it at a second later, which
  is a race with the inspector column settling. What the check asserts is
  that the window survives a group picked there, and that part is sound.
  → [the narrowest window](docs/notes/window.md#the-narrowest-window)
- **Never change the inspector in the same update that swaps the pane**:
  it crashes, intermittently, as a reentrant table-view operation. Defer it a
  turn of the loop with `DispatchQueue.main.async`, and prove a change here
  with a dozen round trips, the previous build as the control. **Nothing
  does this now** — the one caller was the inspector opening itself on a
  host being picked, gone since 2026-12-06 — so the rule is here for the
  next thing that wants to, not for code to go and read.
  → [the inspector crash](docs/notes/window.md#the-inspector-crash)
- **An `onChange` sees a value, never the act**: before driving state off one,
  ask what happens when the value is set to what it already holds. A `Bool`
  mode set that way silently broke the strip, and the sidebar with it.
  → [onChange](docs/notes/window.md#onchange)
- The strip **comes with the first session**, so the hosts tab is there to
  come back to whenever there is somewhere else to be. It used to be drawn
  whenever there was a list, and a strip of the hosts tab alone was the
  clutter this line said to revisit; the UI/UX review settled it. A fresh
  install meets the **welcome** in place of the list.
- **The welcome stands in for the hosts tab, not the window** —
  `Panes.welcoming` and `Panes.showsTabs` — or a local shell opened on a fresh
  install runs hidden behind it. Only the welcome says there are no hosts:
  the sidebar says where they will go and the inspector what it will
  describe, where the sidebar said "No hosts yet" too and the inspector
  asked for a host to be picked from an empty list. The sidebar's has a
  line under it as the inspector's has, so the two stand level, where a
  title alone sat 30pt below the inspector's.
  → [the welcome](docs/notes/window.md#the-welcome)
- The **Window menu lists the sessions too**, with ⌘1 to ⌘9 for the first
  nine. That came in with the column and stays without it: a keyboard way to
  the fourth session is worth having whatever the switcher looks like, and
  one menu is cheaper than a second switcher. Sessions of one name are told
  apart there — "refuser", "refuser (2)", `Panes.menuTitles` — because
  SwiftUI matches menu items by title: two of one name came out as one item
  twice, both on ⌘2 and nothing on ⌘4.
- **⇧⌘] and ⇧⌘[, and ⌃⇥ and ⌃⇧⇥, step through the strip** by
  `Panes.stepping`, the Hosts tab included, going round. The first pair are
  Window menu items; ⌃⇥ is `StepsTabs`, a local key monitor that sees the key
  before the terminal can, acts only on keys meant for the host window, and
  lets it through when there is nowhere to go.
  → [the tab keys](docs/notes/window.md#the-tab-keys)
- **⌘T opens another of the session in front**, by `Panes.newTab`; only with
  the hosts in front does it open the host selected. A session on a host since
  deleted opens nothing rather than some other machine.
  → [⌘T](docs/notes/window.md#new-tab)
- **A tab has a menu of its own** — Reconnect, Duplicate, SFTP, Close Tab
  and Close Other Tabs — and each item is handed its session through
  `TabActions`, since right-clicking a tab does not bring it in front.
  → [the tab menu](docs/notes/window.md#the-tab-menu)
- **Reconnecting keeps the tab where it was** — `Sessions.replace` puts the
  new session in the old one's place in the strip, and `Panes.replacing` in
  front or beside — where it closed the tab and opened another at the end.
  The tab in front scrolls into view, which a new one past a full strip did
  not — **and again once the tabs' widths settle**: a tab opened with the
  strip nearly full shares the room out anew, and the scroll measured against
  the widths before stopped short, the new tab's × out of sight. At the
  default size with a fourth tab, four trials in four, before and after the
  strip's fade alike; with the second scroll, none in four. **And whenever
  the strip's own width changes**: a window narrowed with every title at
  its least changes no tab's width, and the tab in front, the fifth at
  1106pt, stood wholly past the strip's edge.
- **File ▸ Export…** writes the list the way the import sheet's Export… does,
  where it used to live alone — behind a sheet called Import. No key: ⇧⌘E,
  the usual one, is Edit Group's. `YAMLDocument.defaultFilename` names the
  file once for both, and **both greys with nothing to export and say a save
  the disk refuses** (`HostStore.canExport`, `YAMLDocument.failure`) — the
  menu's through the window's alert (`HostStore.report`), the sheet's along
  its foot; Cancel is not a failure. The sheet's wrote a file holding nothing
  from the welcome, and dropped every refusal without a word. Both offer
  the Documents folder (`YAMLDocument.exportFolder`, a run's own folder
  under test), each from a view of its own so the folder reaches no other
  panel: the save panel opened wherever a panel last chose — ~/.ssh, after
  the ssh config's Choose….
- **Help ▸ Report a Problem… opens `.github/ISSUE_TEMPLATE/problem.yml`**
  with its `version` and `macos` fields filled from the link, and carries
  nothing else: no host name goes into a URL. **Those ids are as permanent as
  `SUFeedURL`**, and `HelpTests` reads the form to hold the link to it;
  `config.yml` keeps blank issues allowed for the link 0.1.0 shipped. Quote a
  placeholder that looks like a number. → [Help](docs/notes/window.md#help)
- **Each session as its own `NSWindow`, drawn as a real macOS tab bar, was
  built and thrown away. Don't offer it again.** macOS's own window tabs are
  switched off at launch (`NSWindow.allowsAutomaticWindowTabbing`), or View
  and Window offer them anyway, beside a second pair of items on the
  strip's ⇧⌘[ and ⇧⌘]; `window-check.sh` checks they are gone.
  → [windows as tabs](docs/notes/window.md#windows-as-tabs)
- **The SFTP window opens with the keyboard in the active side's list**, This
  Mac's, as the host window opens in its host list: left alone, AppKit gave
  it to the first path field, where ↓, Space and ⌫ edited the path.
- **Quick Look's panel is the SFTP window's while that window is key**: its
  controller accepts the panel up the responder chain and is handed it, and
  only then is the data source set (`QuickLook.take`). It was set from
  outside, which the panel's header says never to do while not in control.
- **This Mac is always the left side** of the browser; the right is the host
  it was opened on. Opened from no host in particular — ⌘B, the toolbar
  button with nothing selected — the right side **asks which host** rather
  than showing this Mac a second time, which told you nothing and made you
  choose anyway. Either side can be re-pointed from its own menu, so
  host-to-host copying is intact; it is just not what opening SFTP means.
- **A side's Name column takes the table's spare room**: Size and Modified
  are held to what they hold, 100 and 150 at most, where with no most they
  shared it — Size 154pt for "6 bytes" beside a Name of 172.
- **SFTP is a window, and one at a time**: asking again brings it forward and
  re-points it through `FilesModel.show(host)`. It has flipped between tab and
  window four times — **don't flip it a fifth on reasoning alone**.
  → [a window, one at a time](docs/notes/sftp.md#a-window-one-at-a-time)
- **Closing the SFTP window ends both panes' sessions**, through
  `FilesModel.close()`, answering a replace question still up first — for
  weeks it left an `ssh` child per pane running until quit, while a comment
  beside it said the opposite.
  → [closing the window](docs/notes/sftp.md#closing-the-window)
- **A side showing no listing counts nothing** and draws no Copy of its own,
  which kept its place greyed with nothing to choose; the other side's Copy is
  plain Copy while this one is pointed nowhere (`Places.copyTitle`): "0
  items" read as an empty folder, and the button said "Copy to Choose a
  host". A file double-clicked or Returned on across from it beeps, as a key
  with nothing to do does, where it did nothing and said nothing. Its ↑
  greys where there is no folder above (`Places.goesUp`) — at "/" it stood
  live and did nothing. Its path field greys with the buttons beside it,
  where Return in
  it went nowhere and said nothing — and looks it, at half: greyed, a field
  draws as a live one, its border 235 and its placeholder the 128 of any
  empty field, where at half the placeholder is 191 beside their 192 — and
  so does its "…" menu, whose Show Hidden Files had nothing to act on. The header's icons are drawn in
  AppKit's control colours, black as the menu is while they can act and
  its grey while they cannot (`.controlIcon`: `controlTextColor`,
  `disabledControlTextColor`), as Settings' Reveal in Finder is, which was
  124 beside its black switches: borderless they came out mid-grey, nearer
  greyed than live, and a hierarchical style changed nothing — `.primary`
  in a borderless button is the button's own grey, and `.tertiary` drew
  the greyed ones fainter than the greyed menu. That fix was called done
  from a crop: **measure a colour, never judge it by eye** — the icons were
  128 before it and after, beside the menu's 37. **It draws no table**:
  the question or the refusal stands alone on the table's ground, where it
  was laid over an empty table whose stripes ran through it under a
  sortable header. A
  side's selection is cleared on the side, since the table is not there to
  see the listing it comes back with.
- A `FilePlace` that has not been pointed anywhere is **not this Mac** — it is
  a question (`chosen` is false) and says "Choose a host", its header and
  its empty side alike (the side said "Pick a host"), and under it "Choose
  one from the menu above, and its files show here" — after "Use the menu
  above", "its" read as the menu's; and the window says
  folder, never directory. Without that state
  an unpointed pane reads as "This Mac" with an empty listing, which looks
  like an empty home directory. `chosen` is set **before** the connecting
  starts, so a host that refuses leaves the pane showing what went wrong
  rather than falling back to the question.
- **A pane pointed at a host acts through its session or not at all**
  (`Places.session`), and drops its listing the moment it is re-pointed.
  An empty session is this Mac to `Core`, so a Delete made while a pane was
  connecting, or after its host refused, removed the same path here while the
  dialog named the host. A refused host stays named, rather than the pane
  calling itself This Mac over nothing.
- **A host SFTP cannot open says what it means and what to do**
  (`Places.trouble`): one never connected to, or one taking a password it has
  none stored for, offers Open in Terminal — a tab can answer what a
  connection with nobody in front of it cannot. **What a refusal means turns
  on whether a password was offered** (`answering:`): with one, it was tried
  and turned down, and "SFTP has no way to type one" would be plainly false,
  so the card says where to change it; without one, the way forward is to
  give the host an identity, which it did not used to be. Every failure
  offers Edit Host…, as a terminal tab that could
  not connect does, and Try Again, which reads the host from the list afresh
  (`FilePlace.tryAgain(with:)`, handed it by the window): it went again with
  the copy the side was pointed with, so a host renamed in Edit Host… kept
  its old name there. A host deleted since offers Try Again alone, which
  says so; its Edit Host… opened nothing.
  Only Try Again was there, under advice to check the host's user and key.
  Both reach the host window as a `HostRequest`, which one window takes. **It
  is drawn as the terminal's card for the same refusal**: the headline red
  with its mark, ssh's line boxed and first, the way on leading and
  prominent, its buttons small as the terminal's are. It was plain, the line
  unboxed after the advice and the retry last, so one failure looked like
  two things in two windows; then its buttons were the regular size. This
  Mac's own failure, with nothing listed, says "Couldn't open this folder",
  as a host's says "Couldn't connect to web", where it kept the "Cannot show
  this" the card replaced.
- **A transfer says which way it goes and where it lands**
  (`TransferQueue.route`): labels the engine's reports do not carry, which
  `Transfer.labelled` keeps across them. A failed one is retried in its own
  row while the sessions it went through are still the panes' own
  (`FilesModel.canRetry`), a relay between hosts as a whole.
- **Deleting on this Mac goes to the Trash**, and nothing in the suite calls
  it: a test would leave files in the user's Trash, which an app without Full
  Disk Access cannot take back out. A failure with a listing up is a banner
  (`Places.notice`); before that it was drawn nowhere.
- **New Folder's Create and Rename's button grey for a name they would
  refuse** (`Places.usableName`, which `FilePlace`'s own guards use): empty,
  a path, `.` or `..`, or the name already held. They took one, closed the
  question and did nothing. **New Folder says where the folder goes**
  (`Places.newFolderPlace`, `FilePlace.folder`) — "It goes in ~/Projects on
  This Mac", as Delete names its host: ⇧⌘N acts on whichever side last had
  the keyboard, and the question said only "New Folder". The home folder is
  named, "your home folder", where a bare "~" read as a stray mark.
- **There are no secondary `Window` scenes.** If one comes back: `openWindow`
  works only when a live view asks, and the first scene in `body` opens at
  launch, so another needs `.defaultLaunchBehavior(.suppressed)`.
  → [scenes](docs/notes/window.md#scenes)
- **The sidebar's `List` holds one `ForEach` over one flat array of rows**,
  tree and search alike, built and tested in `Views/SidebarRows.swift`; two
  shapes in one list drew stale rows over new ones. A group's row sets its
  user on its name's baseline, where centred the smaller words stood 1pt
  above it.
  → [the sidebar's rows](docs/notes/window.md#the-sidebars-rows)
- Anything automated waits for **its own copy** of the app. `pgrep
  Shellhand` matches every copy, including one the user has open. **And says
  which copy, with its version**, because every assertion is about whatever
  answered: a run reported Settings with no Sync pane and no Sync row to
  arrow to, which read as the pane having gone — it was a **0.2.0** bundle
  answering, sync having landed after it, against a working tree at 0.3.0.
  (Sync has since been taken out, so that reading would be right today and
  was wrong then, which is exactly the point.)
  **A stale bundle reads as current both ways round, found 2026-12-08**: a
  run came back PASSED with its banner saying **0.5.0 (24)** against a tree
  at 0.6.0 (25). `project.yml` had been bumped and `xcodegen` had been run
  — the `.xcodeproj` carried 0.6.0 — and only the Debug products were never
  rebuilt, which is why the two cheap freshness checks both say current:
  grepping `project.yml` reads the new version, and no Swift file is newer
  than the binary, since a version bump touches none. The code really was
  identical that time, no Swift having changed between the tag and HEAD, so
  every finding held — but that is a chain of reasoning, and the banner
  exists so that nobody has to follow it. Rebuild, and read the banner
  again.
  `SHELLHAND_APP` overrides the path, so the path is not a safe assumption;
  the version it prints is the bundle's own `Info.plist`, which is what the
  Settings footer reads.
- **Every scratch copy launches with `-ApplePersistenceIgnoreState YES`**,
  `window-check.sh`'s as well as the drives': a copy killed at the end of a
  run comes back at its next launch as it was left, and one launched with the
  flag still leaves its window behind. Without it window-check, run straight
  after itself, came up in the last run's window with the tree open and
  failed its first look, whichever build — the failure noted as unexplained.
  → [the window left behind](docs/notes/window.md#the-window-left-behind)
- **A SwiftUI form is driven with key events, never by setting `AXValue`**:
  setting it writes the `NSTextField`'s string and does **not** fire the
  binding, so the model keeps the old value — a check that read the typed
  name back out of the window and called the flush broken was reading the
  field it had just written. Type with `CGEvent`s
  (`keyboardSetUnicodeString`, the field focused through `AXFocused` first)
  and pin the premise on **the element drawn from the model**, which here
  is the list row, never "somewhere in the window". **`entire contents`
  does not resolve `role of`** — `every text field of entire contents` is
  not a specifier at all, and walking it inside a `try` finds nothing in
  silence, as `size` does — so walk `UI elements` a level at a time or use
  the Accessibility API by pid. And **`open` is shadowed in this shell**: a
  bare `open -n` exits 127 printing nothing, which reads like a launch that
  failed, so name `/usr/bin/open` by path as `sed` and `paste` are. Focus,
  type and close from **one process** where the point is what a close
  writes, or the 500ms debounce beats you to it.
  → [driving a SwiftUI form](docs/notes/driving.md#driving-a-swiftui-form)
- **Driving Quick Connect against a real host list connects to a real
  machine**: synthetic keys get dropped and arrive late. Drive a scratch store
  with a host at `127.0.0.1:1`, which fails at once and reaches nothing.
  → [Quick Connect](docs/notes/driving.md#quick-connect)
- `Group`, `Host` and `Color` are ambiguous: SwiftUI has a `Group` and a
  `Color`, SwiftTerm has a `Color`. Write `SwiftUI.Group` and `SwiftUI.Color`
  in files that hit them.
- **The sidebar is one list.** A second tab and a sidebar of three lists were
  both built and cut; if a second tab is ever wanted, make it one switch over a
  menu.
  → [one list](docs/notes/window.md#one-list)
- **Never write to the store while a list is drawing**: a save resolves every
  host and crashes the table view reading them. Anything that saves as it is
  typed must debounce, and flush on disappear.
  → [writes while drawing](docs/notes/window.md#writes-while-drawing)
- **`.searchable` goes where it likes, not where you put it.** Inside a plain
  sheet it detaches, drawing a second search box floating at the top right
  while the list draws its own; and with `placement: .sidebar` it is hoisted
  to the very **top of the column**, outside the list it belongs to. A plain
  `TextField` is what works in both places; the host sidebar draws its own in
  a `safeAreaInset(edge: .top)` on the list, which also avoids re-indenting
  the whole modifier chain.
- **In a list beside its detail, give the detail `maxWidth: .infinity`**: a
  `maxWidth` on the list caps the list, not its pane, and the slack shows on
  deselecting.
  → [a list beside its detail](docs/notes/window.md#a-list-beside-its-detail)
- An `HSplitView` in a sheet **sizes itself to its content** unless told to
  fill: without `.frame(maxWidth: .infinity, maxHeight: .infinity)` it sits in
  a band across the middle with empty space above and below it.
- A `TextField` in a `.formStyle(.grouped)` row draws **right-aligned against
  its label**, which this app read as "a value already decided rather than
  something to type in" and fought with `.roundedBorder` and
  `.multilineTextAlignment(.leading)`. **Reversed in both editors on
  2026-12-10, at the owner's word** (`View.editorField()`): borderless, with
  the words at the trailing edge, which is what macOS draws in its own
  settings now. The rule was this project's reading of the platform rather
  than anybody's finding, and the platform has gone the other way. What a
  border was doing that the alignment is not is giving the field a hit area,
  and `EditorRowStyle` already hands the content the whole value column, so a
  click right of the label still lands in it. **The Identities and Snippets
  dialogs followed on 2026-12-11**, at the owner's word, taking
  `EditorRowStyle` and `editorField()` both: they were already grouped forms
  of `LabeledContent` rows, so what they lacked was the style rather than
  the shape. This had said the dialogs and sheets "keep their bordered
  fields — Identities, Snippets, Import, SFTP's rename — since none of them
  is a grouped form of rows", and for those two that premise was simply
  wrong: both are. **So was the exemption it granted Import**, swept the
  same day at the owner's word: that sheet is a grouped form whose two rows
  are a label beside a field, so it took the style too, and its own comment
  claiming "a field beside its label, as every other in the app" had been
  stale since 2026-12-10. Its fields keep their fixed 260pt and the hidden
  `Choose…` twin that lines the two rows up; photographed after, both still
  end on one edge.
  **The rule the sweep settled on is about the row, not the window**:
  **borderless inside a labelled form row**, where `EditorRowStyle` hands
  the content the whole value column and the row is the hit area —
  **bordered where a field stands alone**, with no label column to give it
  one, since a lone borderless field reads as static text. That leaves
  SFTP's path field, in a header, and the jump host dialog's Other…, in a
  band above a footer, bordered on a reason that holds rather than on an
  exemption. Boxes keep their border either way (Tags, ssh options,
  the script box).
  **Settings is the one grouped form that is deliberately not in this
  family**, photographed 2026-12-11 to decide it: its rows are a sentence
  with a caption under it and the control at the trailing edge, which is
  what macOS System Settings draws, and a measured label column would clamp
  "Check for updates automatically" into about 120 points. It is a settings
  window rather than a record editor, and the shape follows that.
  **Two controls had to move with the fields.** The Identities dialog's
  Credential segmented control was pinned `.leading` and its Key row passed
  `aligned: .leading`, on the reasoning that "that dialog's controls start
  where its fields start"; once the fields end on a common right edge that
  reasoning inverts, so both hang `.trailing` now with `.fixedSize()`, which
  is what the host editor's own Credential row does. Leaving either would
  have drawn the fault `KeyPicker` already records once — a control lined up
  with nothing. **All three `KeyPicker` callers pass `.trailing` today**, and
  the parameter still has **no default**: what it guards is a fourth caller
  laid out the other way inheriting an edge it was never measured for.
  **The identity dialog styles its field sections one by one, never the
  form**, because its **Used by** rows are `LabeledContent` too and their
  labels are host names and group paths — a measured column would clip them
  to about 120 points. The snippet dialog, one row and no list, takes it
  form-wide. Driven and photographed 2026-12-11: `window-check` PASSED with
  both dialog arms green, the label trail reading
  `|New identity|Name|Username|Credential|Key|`.
- In a stack of bands, the one that should take the slack is the **long list**,
  not the text editor: give the editor a fixed height and the list
  `maxHeight: .infinity`, or the editor grows to fill and the list is clipped
  mid-row.
- A dialog that holds a long list and an editor gives each its **own
  scrolling band** rather than putting both in one Form, or the editor scrolls
  off the top behind two hundred rows.
- Transfers **queue**. `Core/TransferQueue.swift` holds the rule — which of
  the waiting ones start, given what is moving and how wide the queue is — so
  it can be tested without carrying a byte; the actor only obeys it. Width
  defaults to 2: one file's turn ends with a close and the next begins with an
  open and a stat, and a second transfer keeps the link busy across that gap,
  while many at once are back to competing for the one connection.
- **Carrying a file onto one already there asks first, once for the whole
  batch**, and a local copy that fails is filed as a failed transfer through
  `copyOnThisDisk`, never swallowed by a `try?`. `HostStore.preview(of:)`'s
  swallowed failure was weighed and left on purpose.
  → [replacing](docs/notes/sftp.md#replacing)
- `Core/Replacing.swift` holds which names clash, worked out from the
  listings **both panes already hold**, so it costs no round trip and is
  tested without carrying a byte — the shape `TransferQueue` has. One question
  for the whole batch, not one per file: forty answered forty times is a
  dialog nobody reads by the fourth.
- **Case matters and the two ends disagree.** This Mac's disk is
  case-insensitive by default and an SFTP server's usually is not, so `README`
  arriving beside `readme` replaces it here and sits next to it there.
  `clashes` takes `caseInsensitive` and `FilesModel` passes `target.isLocal`.
  Asked the wrong way round it either invents a clash — a file silently not
  carried is as bad as one silently overwritten — or misses the real one.
- The question carries the **continuation the copy is parked on**, and the
  dialog's dismissal answers Cancel as well as its buttons do. A copy waiting
  on a question no longer on screen is worse than one that overwrites.
- A queued transfer is **not finished**. `Transfer.finished` used to mean
  "not running", which read a transfer that had not started as one that had
  already ended — that single line is what made a queue impossible to add
  until it was fixed.
- Everything a drag asks for is handed to the queue **at once** and then
  waited on, rather than asked for one at a time. It runs the same either
  way; the difference is that the strip can say "1 moving, 39 waiting"
  instead of showing one file and looking hung.
- **Nothing here shells out to `ssh-copy-id`, and nothing should.** It is a
  script that builds its own ssh command line, which would be a second way of
  deciding a host's port, its jump chain, its `-o` settings and how it logs
  in — the thing `SSHArgs` exists to prevent. Putting a key on a host was
  built, as a short script sent over the connection the app already knows how
  to make, and it went with the cut; the pre-reset bundle has
  `Core/CopyID.swift` if it is ever wanted back.
- Adding a field to `Host` or `Group` takes **three** edits, not two: the
  model, a migration in `Core/Store.swift`, and the hand-written GRDB row
  mapping at the bottom of that file (`init(row:)` and `encode(to:)`). Miss the
  third and the field reads and writes as its default for ever, with no error
  anywhere — the import test that caught it is the only reason it was noticed.
- **`@AppStorage` is keyed by the bundle id, not by `--db`**: a scratch copy
  and the test host read and write the user's real preferences. Borrow the
  domain with `defaults export` and give it back with `import`, then compare;
  restore a single key with the type it had — `defaults delete` it first,
  since `write` keeps an existing key's type — and check `defaults read-type`.
  → [preferences](docs/notes/driving.md#preferences)
- **The test bundle is hosted by the app, so a test run launches it**:
  `LaunchOptions` sends a run under XCTest to a scratch store and a scratch
  config, and `TestRun` sends ssh's config there too, and the SFTP window's
  This Mac to a folder of its own. Keep it so, and check
  the real store's timestamp after touching that code; `--db` and `--config`
  still win when they are named. **Everything that reads ssh's config reads
  `SSHConfigFile.pathInUse`**: the import sheet and the welcome read the real
  one, and a drive's import sheet listed its user's own hosts. **So does
  every `ssh` a run starts**, handed it with `-F` (`TestRun.sshFixed`) at the
  front of a session's argv and every hop's, and of a file session's: ssh
  reads `~/.ssh/config` by itself otherwise. ssh keeps the last `-F`, so the
  suite's own `-F /dev/null` still wins; the line shown and copied has none.
  → [the hosted test bundle](docs/notes/testing.md#the-hosted-test-bundle)
- A palette is inherited like every other group setting: the host's own, then
  each group going up, then the one in Settings. Empty means "ask above";
  **"System" is not empty** — it means SwiftTerm's own colours, which is a
  different answer from "whatever Settings says". A name nothing answers to
  falls back rather than blanking the terminal, because a palette renamed in
  the settings file should not black out every host that named it.
- Changing a group's palette repaints the tabs **already open**, through
  `Sessions.repaint(from:)` on the host list changing. The Settings picker
  already worked that way and a group's doing something different would be the
  surprise. A session keeps the host it was opened with for its title and its
  argv; `adopt` only changes what it is drawn in.
- A group says where a host **lives** and passes its settings down; a tag says
  what a host **is**, cuts across the tree and carries nothing. Both ways of
  finding a machine are meant to be used at once, which is why the tag chips
  sit under the tree rather than replacing it.
- Chosen tags **narrow together**. Two chips mean "both", not "either":
  `web` and `eu` asks for the European web servers. Widening is what the
  search field is for.
- There is **no table of tags** — a tag exists because a host carries it. So
  renaming one rewrites every host that carries it, deleting one takes it off
  them, and both live on the chip rather than in a manager window. Renaming
  onto a tag that already exists merges the two, which is how a typo that has
  been spreading gets cleaned up; renaming to exactly the same string does
  nothing, while changing only the case settles the spelling everywhere.
  Deleting one **asks**, with the hosts it comes off (`Tags.deletionWarning`
  over `Tags.removing`'s count): it went from every host at once without a
  word. The chips **wrap** (`TagFlow`) rather than scrolling sideways, which
  clipped mid-word with nothing to say there were more.
- **Deleting a group says what moves and what goes** (`Validation
  .deletionWarning(for:groups:hosts:)`): the hosts filed in it, and the groups
  inside it with their own hosts, as `Store.deleteGroup` moves them, and
  what it gives the hosts beneath it — the user, the key, the palette — which
  goes with it. It said all seven of Production's hosts moved to the top,
  six staying in EU and US, and nothing of what they would lose. Where they
  land is named as the sidebar and the editors name it — into the group
  above, or with none, the hosts to Ungrouped and the groups each "a group
  of its own", Inside's words — where "the top of the list" named both and
  the hosts land at its foot. It ends as every deletion question does, "This
  cannot be undone.", which it alone left out — held whole, its spaces ones a
  line is not broken at (`Validation.cannotBeUndone`), where it broke before
  its last word and left "undone." alone on a line.
- **Deleting a host says what jumps through it** (`Validation.deletionWarning`),
  matched as the resolver matches a jump: a host counts if its jump field
  names it or a group above it does (`effective`), and the groups that name
  it are named — "the jump host for 2 groups" said nothing of the six hosts
  in them. Without it ssh is left to find a machine by that name on its own.
  **Renaming one takes them along** (`Validation.renaming`): every host's and
  group's jump field that named it is rewritten in the rename's own
  transaction, as renaming a tag retags its hosts, and the editor says so
  before Save. Nothing follows while another host still answers to the old
  name, which only a list from before names had to differ can hold.
- A hosting controller sizes its window to **the view's minimum**, throwing
  away the rect `NSWindow` was given — so `setContentSize` has to come after
  `contentViewController`, and `setFrameAutosaveName` after that, because
  setting the autosave name applies a saved frame at once and would otherwise
  be overwritten by the default size.
- `.help()` is a tooltip, **not an accessibility name**. An icon-only button
  with one still reads as "button": `Image(systemName: "plus")` carries no
  text. Every icon-only button gets `.accessibilityLabel` — seventeen of them
  across the views did not have one.
- **Don't check an accessibility name through System Events**: it reads every
  SwiftUI button alike, named or not, and cannot read the attributed
  description back. Accessibility Inspector or VoiceOver can. **A segmented
  picker's segments have no name there either** — `name` comes back `missing
  value` and the words are in `description`, where the Accessibility API by
  pid gives them titles — which is why `window-check.sh` matches a segment on
  its description and reads its `value` back, and why until 2026-12-04 it
  measured the host editor's General tab twice while printing the number
  under the word "Advanced".
  **A `Section` header's own words are drawn and not published either**,
  found 2026-12-11: the jump host dialog's "Your hosts" appears nowhere in
  the tree while the count beside it does, so an arm asserting the label
  failed against a correct build. Assert what is published — there, the
  number and the rows it counts.
  → [accessibility names](docs/notes/driving.md#accessibility-names)
- **A selectable text whose words can change in place is made with
  `.selectable(words)`**, which keys it by them (`.id`): the inspector's
  values and destination, SFTP's failures, the import's problem, the
  terminal's ssh line and host-key question, and Settings' trouble. A
  `.textSelection(.enabled)` text comes twice in the accessibility tree, and
  changed in place the first copy kept its first words: after a switch the
  inspector held the last host's user, address and jump host there while
  the screen showed this one's. Seen there, not yet elsewhere; text that
  never changes keeps plain `.textSelection(.enabled)`. System Events reads
  that much — a static text's value, which is not a button's name.
- **One shape for managing a list**, for whenever one is wanted again: the
  list beside the one selected, in an `HSplitView`, with `+` and `−` at the
  bottom left and Done at the right. Snippets, Credentials and Tunnels were
  all this before they were cut. Two of them started as a list that opened
  **a second sheet on top of itself**, which hid the list behind the thing you
  were editing and gave one dialog two footers.
- An **empty id must not match every record that names nothing**. A record not
  yet saved has no id, and the hosts that name none have none either —
  counting them would report a draft as used by the whole list. That trap bit
  twice, in what-uses-a-credential and in what-uses-a-key, and both are gone;
  it is written down because it is a property of "match by id", not of either.
- **`import Foundation` in a test file makes `Host` ambiguous**: leave it out,
  or spell the type `Shellhand.Host`, and leave the comment on the import
  saying why.
  → [Host and Foundation](docs/notes/testing.md#host-and-foundation)
- **A terminal that has heard nothing is blank, not empty**:
  `getBufferAsData` hands back its own blank rows, so the test for output is
  blank once whitespace is trimmed, or every session reads as connected on its
  first look. The rule and the buffer's blankness are pinned in different
  tests, since SwiftTerm may change the second.
  → [blank, not empty](docs/notes/terminal.md#blank-not-empty)
- **A host-key question is found however the terminal wraps it**: the
  tail is sixteen rows, rejoined before matching with whitespace dropped from
  both sides, and `question(in:)` finds where the warning and the fingerprint
  start, so the dialog shows them whole down to about three columns. The
  fixtures are OpenSSH's real question cut at real widths, never typed.
  → [wrapped questions](docs/notes/terminal.md#wrapped-questions)
- **A host-key question is live only while nothing follows its closing
  `?`**, since a pty echoes the answer onto the question's own row. An answer
  records the question it answered, and `SessionProgress.next` holds back
  that question, and only that one, until the session is through — so a jump
  chain's next hop is still asked.
  → [answered questions](docs/notes/terminal.md#answered-questions)
- **The host-key question names the machine by the route**: `HostKey.asked`
  reads the machine and the fingerprint out of ssh's question, with the
  whitespace out and a SHA256 fingerprint taken at its 43 characters, and
  `Route` — the resolver's own jump chain, in the order it is reached — says
  which hop it is. Return trusts and Esc does not. A question in a tab behind
  another says Needs you on the tab, since the far end gives up on it.
- **The watchdog's decision is `SessionProgress`; `watch()` is only the
  looking**, left open with `logPath` so a test can run the real loop on a fed
  view. `ticks` tells a watchdog that ran from one that never did, and `looks`
  one that read the screen.
  → [the watchdog's shape](docs/notes/terminal.md#the-watchdogs-shape)
- **A state is no promise about what is on the screen.** `.connected` means
  `heardFromTheFarSide`, and an answered host-key question leaves its own
  text there, which is what takes `.askingHostKey` to `.connected` — on
  purpose. So after a yes the session reads as through before the far side
  has said a word, and a test that asserts the far end's own words must
  **wait** for them (`TerminalOverSSHTests.screen(of:holds:)`) rather than
  read the screen at the transition. It held on loopback here and failed
  once on CI's slower runner, 975 of 976 — read first as the toolchain's and
  then as the known_hosts change, and neither: `LocalSSHD.isolation` pins
  `UpdateHostKeys=no` and `UserKnownHostsFile` and **leads**, so that change
  reaches no connection the suite makes.
- **A session says what it is doing in words and a symbol, never a colour
  alone** (`SessionStatus`): connecting shows where, the way there and the
  time so far, with Stop Connecting on ⌘.; an ending says whether it never
  connected, was lost, was stopped or simply ended, with ssh's own line and
  what it means (`SessionEnding`) — where "status 255" read the same as
  `exit`. **Through is no proof of logging in**: an answered question or a
  password prompt reads as through, so what ssh said decides first. **ssh's
  own warnings are no word from the far side** (`SessionProgress
  .heardFromTheFarSide`): it warns about a key file that is not there on the
  terminal, before its log takes over, and a hop's ssh writes everything
  there — read as output, a session still trying showed as connected.
  The cards hold at a side's width beside another tab: the connecting line
  breaks between its parts (`SessionStatus.connectingLines`) and an ending's
  buttons stack, where they broke inside a port and cut to "Recon…" — at one
  width, the widest's (`stackedButtonLabel`, the stack held to its widest),
  in SFTP's card too, where each stood at its own, 76, 77 and 72pt, and in
  the group inspector, whose New Host Inside… and New Group Inside… stood
  133 and 142pt — and
  ssh's line is as tall as its lines in both, as the sentence under it is:
  beside another tab at 1220pt it was held to one, "port 2…", its
  "Connection refused" cut, while a narrower side wrapped it whole. Whether
  the connecting line takes one row is asked once, at the longest it will
  be (`SessionStatus.longestWait`, "59 min 59 s"): asked each second, a
  line of one row at 9 s took three at 10, and the card jumped. **A card
  is drawn on the window's own ground, opaque, with a hairline round it**
  (`Card.ground`, `Card.edge`): a material let the terminal through, and
  over a black one came out mid-grey, 147, the red headline about 1.3:1
  on it and the secondary words 2.9:1, where on the window's ground they
  are 3.7 and 3.9, as anywhere else in the window, and the headline 14.9;
  and without the hairline, a card on SFTP's white side was white on
  white, its words standing alone. Their secondary words are the
  secondary label colour as itself (`Card.secondary`): as `.secondary`,
  the material drew them vibrant, over a black terminal darker than the
  headline, 20 against 44.
  **All three cards are one shape** — connecting, ended, and SFTP's
  refusal (`cardChrome`: 480 at most, left-aligned, 14pt in and 12 out) —
  so one state's card gives way to the next in place: the connecting card
  was 440 wide, centred, in 20pt margins, and jumped as it failed, and
  SFTP's was 460 in 24. In place to the point: over a pane with nothing on
  it a card's top stands a set way above the middle (`CardPlacement`,
  `Card.rise`), where centred, a refusal's top stood 28pt above the
  connecting card's it replaced, 154pt tall against 98 — rising from there
  only as far as keeps its centre within `Card.sink`, 24pt, of the middle:
  held to its place, a refusal beside another tab, 292pt tall with its
  buttons stacked, stood with its centre 78pt under the middle, and centred
  whenever it stood taller than twice the way up, the full-width refusal
  moved 9pt, 154pt tall but 178 with its margins; and a headline's
  icon stands in a slot of one width (`.cardHeadline`), where the words
  started 24 after a circle, 24.5 after the spinner and 25.5 after the
  triangle.
  → [blank, not empty](docs/notes/terminal.md#blank-not-empty)
- **The scrollback is 10,000 lines by default and a choice since
  2026-12-09**, at the owner's word (`TerminalSession.scrollbackSetting`,
  Settings ▸ Terminal ▸ History): 1,000 to 50,000, round numbers in a
  pop-up rather than a field to type into, since 7,342 lines is nobody's
  intention. **100,000 is not offered** though the old measurements reached
  it — a search that finds nothing takes 1–2 seconds there, and ⌘F over a
  session's history is something this app offers rather than an
  afterthought. **A session takes the number once, when it is made**
  (`TerminalSession.scrollback`, the instance): it is not followed in
  `takeSettings` as the font and Option are, because following it down
  means shrinking a live buffer, which is lines thrown away with nothing to
  say so — and **Clear Scrollback puts back that session's own number**,
  never Settings' as it stands now, or ⌥⌘K would quietly resize a tab
  somebody had changed the setting under. A number written into the
  defaults by hand is taken at its word between the ends, and a test pins
  those ends against the pop-up's own list rather than repeating them.
  **The picker groups in English** (`TerminalSettingsPane.grouped`): plain
  `.formatted(.number)` takes the Mac's locale and drew "10.000 lines"
  directly above a caption saying "10,000", two separators for one number
  on one page, photographed — and nothing in this app is localized.
- **The screen is read only around connecting**:
  `SessionProgress.watches` says yes while connecting, while a
  question is up and for `settling`, two minutes, after coming through. Every
  read is the whole history, since SwiftTerm 1.99's view gives the app no part
  of the buffer, and stopping at `.connected` would miss a jump chain's next
  hop. **It is what lets the scrollback be a choice at all**: raising the
  number waited on this, the watchdog having read the whole history five
  times a second before `watches` stopped it once a session settles.
  **Check what SwiftTerm's view exposes, not the class behind it.**
  → [the scrollback](docs/notes/terminal.md#the-scrollback)
- **Settings is a window this app makes**, `SettingsWindowController`, because
  the glass chrome needs `.fullSizeContentView` and a SwiftUI scene puts the
  window back; it sets `isReleasedWhenClosed = false`.
  → [the Settings window](docs/notes/window.md#the-settings-window)
- What the `Settings` scene gave for free was Shellhand ▸ Settings on ⌘,.
  `CommandGroup(replacing: .appSettings)` buys it back, in the place every
  Mac app keeps it. Check it after touching the scenes: there is nothing to
  warn you that the item has gone.
- The **back and forward buttons are load-bearing**. A `ToolbarItemGroup` is
  what makes AppKit give the window an `NSToolbar` at all, and with no
  toolbar the title bar does not get the glass treatment — so taking the
  history out would quietly take the chrome with it.
- Every pane carries three modifiers and each does a job: `.formStyle(
  .grouped)` for the inset sections, **`.scrollContentBackground(.hidden)` so
  the glass shows through** instead of an opaque sheet painted over it, and
  `.contentMargins(.top, 8, for: .scrollContent)` to keep the first section
  off the toolbar.
- **An `NSHostingController` owns its window's title**, and that is why the
  detail pane's `.navigationTitle` becomes the **window** title: it bridges
  the scene by default — `sceneBridgingOptions` reads **3**, `.title` and
  `.toolbars` — so `window.title` set in a controller is not merely
  overridden, it is **wiped to the empty string**, and a window whose view
  sets no title draws none at all. Measured 2026-12-10, after the host
  editor shipped a build with `window.title` set, the bar visible and
  nothing in it: probed with a hosting controller round a view of that
  shape, the title field reads `'' hidden=false alpha=1.0`, and with a
  `.navigationTitle` on the root view it reads the name. **So a window made
  this way is titled from its view**, Settings by its pane and the host
  editor by its record (`HostEditorView`'s `.navigationTitle`, which follows
  the Name field). Settings titling itself after the pane is what System
  Settings does. **The Window menu lists it as Settings all the same**
  (`NSApp.changeWindowsItem`, put back whenever the title changes, since
  AppKit lists a window afresh by its title): by the pane's name it read
  "SFTP" on its SFTP pane, beside the SFTP window.
- A sidebar footer goes in a **`safeAreaInset`, not a `List` row**: a row is
  indented for a selection it will never have, and the inset left so little
  width that the build number fell off the end of "Version 0.0.1 (1)".
- Settings is a **window**, like Files, so the three dialog widths below do
  not apply to it. It opens at 700×932, as tall as its tallest pane,
  General — **757, then 841, then 932, all on 2026-12-09**: a section costs
  General about 90pt, the Host keys row and then Restore Defaults each added
  one, and the number has now moved twice in a day. 932 fits the 1084pt
  screen it was measured on and would be clamped on a 13-inch laptop, where
  General scrolls — which is what `SheetHeight` does to the editors on
  purpose. **The next section added to General breaks the rule rather than
  the number**: "as tall as its tallest pane" runs out somewhere around
  here, and the answer then is to split General, not to grow the window
  again. The first of those two moves was when the Host keys row and the
  sentence about them took General's content from 736pt to 820, and 757
  then cut that sentence off mid-line at the window's foot. 841 is the
  old arithmetic on the new number: the content, the form's 20 under it,
  and a fraction more. It was photographed and the image scanned for the
  last section's edge, which is the only way to read it — a Settings pane
  has no `AXScrollArea` at any depth, so the editors' rule has no
  counterpart here. It will not go below 620×420 — made in the order the SFTP
  window's is: the hosting controller, then the size, then the autosave
  name, `SettingsFrame`. Before the controller they were undone by it:
  Settings opened at its minimum, 620×472, re-centred every time, no resize
  stuck, and General's last section and Terminal's Keyboard sat wholly
  below its edge. The old name's frames, all that minimum, are removed. At
  700×500 those two still sat below it, each pane ending on a whole section
  with room under it, which says there is nothing more where macOS shows no
  scroll bar until something scrolls; and at 756 General still scrolled, by
  under a point.
- **A stepper's number sits beside its arrows**, as Size's sits beside its
  slider — a `LabeledContent` around both, the stepper's label hidden.
  Written as the stepper's label, `Stepper { LabeledContent(…) }`, SFTP's
  "At once 2" sat with its label at the left and the arrows 330pt away.
  Both numbers are black, as a value set there is: grey, beside "SF Mono"
  and "System" in black, they read as inherited, which grey says here.
- **The host editor is 740 wide since 2026-12-10**, at the owner's word, and
  **the command's pane is gone**. It was 820 from 2026-12-07, where every
  other record editor is 560, because the command had moved out of its foot
  into a pane beside the form — a record beside its detail, which is what 820
  is for. The command is in the More menu now (Copy as ssh Command), the
  inspector still draws What will run for whatever host is selected, and what
  is left is the form's own 560 beside the pane list's 180. **The form column
  stays at 560**, exactly the width every field in it was measured at — the
  captions' column, the room kept for a field's menu, where the fields end —
  so it is the floor and a wider window gives the room to the form. It is a
  window of its own (`HostEditorWindowController`), so those numbers are what
  it **opens** at rather than what it is held to. **Its chrome is the
  Settings window's**, at the owner's word (2026-12-10): the same three lines
  on the window — `.fullSizeContentView` in the style mask, which is the one
  that matters, `toolbarStyle = .automatic` and `isMovableByWindowBackground`
  — so the title bar is the rounded translucent one macOS 26 draws. **The title is the
  bar's, drawn by macOS**, at the owner's word and after three tries at the
  other thing the same day: nothing hidden and no transparent bar, exactly
  as Settings has it. **It is set by the view**, since a hosting controller
  wipes a title the controller assigns (above) — which is one of the two
  faults that shipped a build with an empty bar; the other was a tidying
  edit that swallowed `title`, `toolbarStyle` and
  `isMovableByWindowBackground` whole, and compiled. In between it was `titleVisibility = .hidden` with the record's name
  drawn in the content, first as a `.headline` and then, the hosting
  controller given **no safe area** (`safeAreaRegions = []`) so the column's
  top was the window's top, as a 22-point bold pane title in the bar's own
  band, after DBngin's settings window. Each step answered a real complaint
  and the last one settled it: a window title is what macOS already draws, in
  one place, at the size this platform draws titles at. **What those passes
  are worth keeping for** is the mechanism, since nothing in the file shows
  it any more: `.fullSizeContentView` fills the window with the view, and
  SwiftUI is then handed the bar as a **safe area** and lays everything out
  below it — so content meant to stand in that band needs
  `safeAreaRegions = []`, and a sidebar beside it then needs its rows inset
  by the bar's own height, **asked of AppKit**
  (`NSWindow.frameRect(forContentRect: .zero, styleMask: [.titled])`, which
  answers **32** on macOS 27.2 where this was first written as 28) rather
  than written as a literal, and asked with `[.titled]` rather than this
  window's own mask, since `.fullSizeContentView` makes the content rect the
  frame rect and the same call then answers 0. What stays in the content is
  the sentence about where empty fields come from, which is about the form
  rather than about the record. **None of the day's passes has been looked
  at from here**: a photograph is what would settle any of it.

  **And the title it settled on was drawn over the pane list, which is what
  a two-column window does with a leading title** (found 2026-12-11, by the
  owner looking at it; fixed the same day at their word). macOS draws a
  window title at the leading edge of the titlebar, and
  `.fullSizeContentView` makes that edge the editor's own 180pt sidebar — so
  "New Host" stood over the panes with the form's top band empty. **Probed
  rather than reasoned about**, in a window of this one's exact shape: as the
  `HStack` it was, the title draws at **x=82**, inside the 0–180 the sidebar
  holds; as a `NavigationSplitView` with `.navigationTitle` on the **detail**
  column, at **x=198**, past the divider. `window.title` reads the record in
  both, so this is where macOS *draws* it and not what it is — the Window
  menu and accessibility are untouched, and none of the content-drawn title
  that was tried and abandoned on 2026-12-10 comes back.
  **The sidebar toggle is the price, and it cannot be refused**: what moves
  the title is the tracking separator in the toolbar SwiftUI gives a split
  view, and the toggle comes from the same toolbar — `.toolbar(removing:
  .sidebarToggle)` takes the whole toolbar away and the title goes back to
  **x=157**, over the panes. So `columnVisibility` is bound to real state
  rather than a constant, since a toggle that looked live and did nothing
  would be the one control this app refuses to draw; the way back from a
  collapsed pane list is that same button, where Mail and Finder put it.
  **What the toggle does when pressed is not measured**: a synthetic press
  through the toolbar item never landed (`pressed: false`), so that run says
  nothing either way, and a drive is what would settle it.
  **It costs the form 20 points of height**, measured the same way: at
  740×650 the detail column hands the form **557** where the `HStack` handed
  it **577**, the difference being that toolbar's inset. **Driven
  2026-12-11** on the worst-case seeding, both tabs still read
  `form 516 fits pane 549` at 740×650 — where before the change they read
  `form 536 fits pane 569`, both numbers down exactly the 20 the probe
  predicted. So the rule holds and nothing was traded for the title's
  position.
  **What that reading does not give is slack, and this paragraph claimed it
  did.** `form` and `pane` are two **sibling scroll areas** — the form and
  the pane list beside it — not a content height against the room it has, so
  569 − 536 was never 33 points of spare and the "13 left" written here
  before the run was arithmetic on a misreading. The arm says **whether** a
  form fits and never by how much, which is what this file already recorded
  the day before and what the next paragraph still says. How far either
  editor could shrink is still unknown.
- **Dialogs come in three widths**, `Views/DialogSize.swift`: 460 for one
  question, 560 for a record or a plain list, 820 for a list beside its detail.
  Width only: each dialog measures its own height.
  → [dialog widths](docs/notes/window.md#dialog-widths)
- **Quick Connect is a palette, not a dialog**, and is deliberately outside
  that grid: ⌘K, type, return, the shape Spotlight has, where a footer would
  be noise. What a palette does owe you is a way out, and with no button bound
  to `.cancelAction` nothing answers Escape — `onExitCommand` is what does.
  Its highlighted row is drawn by hand, in the accent with every word in the
  selection's text colour, as a list in use draws its chosen row: as the
  list's own selection it was grey, a list not in use, since the keyboard
  stays in the field, and its lesser words as `.secondary` on the accent
  came out a pale blue, 2.5:1.
- **⌘K's typed row says what it is**: "Not in your list", or — where a saved
  host is that very machine — "As typed, without web's settings"
  (`QuickConnect.typedCaption`). It said "Not in your list" under the host
  it named.
- **⌘K connects to machines not in the list** — `host`, `user@host:port`,
  `[v6]:port` or an `ssh://` link, read by `QuickConnect.destination` and
  ranked by `QuickConnect.rows`. Nothing typed may start with `-`, which ssh
  would read as an option. The machine is a `Host` with an empty id, which
  keeps it out of the list, the inspector and the OS question.
  → [typed destinations](docs/notes/window.md#typed-destinations)
- A button on `.cancelAction` is **the Escape key**, so it must say what
  leaving means. Copy Key and Import both labelled theirs "Done" while sitting
  beside the button that actually does the thing, so Escape claimed something
  had happened when nothing had. They say "Cancel" until it has.
- **The host editor has two panes, and the line between them is what the
  fields are for, not what ssh calls them.** General is what you call the
  host, how to reach it and where you file it; Advanced is what happens once
  you are on it. An earlier cut — Machine / Logging in / Filing — was
  ssh-shaped and wrong at the first row: a name is not a fact about the
  machine, so it does not belong beside the address. **They are a sidebar
  since 2026-12-10**, at the owner's word, where they were a segmented
  control over the form; the group editor keeps its segments, so the two
  editors are different shapes and the `window-check.sh` arm that measures
  them reaches Advanced two ways — a click there, an arrow here. **Group and
  Tags moved into the first section the same day**, beside Name and Connect
  to, so the top of the form is what this host is and where it sits and
  `Connect with` under it is how you get in; `File it under` stopped being a
  section, which is one of the five names this form was written in.
- **The destination is two rows since 2026-12-11**, at the owner's word:
  **Address**, and **Port** under it, each an ordinary row of the form. It
  was **one row**, `host:port`, "because that is one place — two rows said
  the same and left you to infer they belonged together", which is the
  reason it was built that way and is written here so that the reversal is
  not mistaken for an oversight. The `:` between the fields and the port's
  48pt frame went with it, so the port takes the value column as every other
  row does. **The rename closed a split rather than opening one**: the
  inspector has drawn `ValueRow("Address", …)` all along, so the editor
  saying "Connect to" was one setting under two names, which the rule below
  exists to stop. `EditorLabel.all` lists both new labels — it is what
  measures the label column, so a rename that missed it would have moved
  every row silently; "Agent forwarding" is still the widest, so the column
  did not move. **It cost 26 points of window**, driven: see the heights
  below.
  **The user has a line of its own above the key**, at the owner's word
  (2026-11-08), where it can be typed or an identity picked in its place
  (`UserField`). It was the third part of `user@host:port`, as ssh is typed,
  which left no room to pick an identity there, nor to say where an
  inherited user came from but a caption under the row.
- Advanced carries a **mark when what is wrong is on it**, worked out by asking
  whether the problem survives clearing the ssh options. A greyed-out Save with
  nothing visible to explain it is what tabs cost if you don't do this.
- **A mark in a segmented picker's label is a character, not an SF Symbol**: an
  `Image` there collapses to U+FFFC and draws nothing, while accessibility
  still reads it back. **The group editor is where that still applies**: the
  host editor's panes became list rows on 2026-12-10, and a row draws a real
  symbol, so its Advanced mark is one again after a year of being a `!`.
  → [marks in a segment](docs/notes/window.md#marks-in-a-segment)
- **Test connection is an answer, not an action** (`Core.test`,
  `ConnectionTest`, 2026-12-07), which is what Proxyman's "Test your Rule"
  is: the editor asks whether what has been typed would work and says so,
  where connecting would dismiss the form and leave somebody reading a
  terminal. It is **plain ssh running `true`**, never the sftp subsystem
  `osOf` uses, which would fail every host with that subsystem off and give
  a false answer to the question being asked; and the host is **resolved as
  typed**, since for one already in the list that is not what the store
  holds and for a new one there is nothing in the store at all. Every hop
  gets `SSHArgs.testing(at:)` — a bounded wait, and never a prompt, because
  the editor is a sheet with nowhere to answer ssh — through
  `SSHArgs.running`, which is `subsystem` with the `-s` off and matters for
  the reason that one does: without `each`, a bastion logging in with a key
  in front of a host taking a password is told to try nothing but a
  password. **255 is ssh's own failure and anything else is the far side's**,
  so a status that is neither 0 nor 255 is a login that worked and a command
  that did not — a `ForceCommand`, a shell that will not run one — which is
  still a host reached. **What ssh said is read by `SessionEnding`**, the
  terminal's own interpreter, so the same sentence cannot be explained two
  ways; what this adds is the way **forward**, which differs, since a tab can
  answer a host-key question and a test has nowhere to put a fingerprint.
  **A password typed into the form is not tried**: the keychain files one
  under the id a host only gets when it is written, and "Permission denied"
  is exactly what that looks like, so the refusal says so. **It sits in the
  footer since 2026-12-10**, at the owner's word, beside the More menu: it
  was under the command in the pane, on the reasoning that the footer holds
  Delete, Cancel and Add, which commit or abandon the form where a test does
  neither — and that reasoning lost to the pane being removed, since the
  command it sat under is no longer on screen to sit under. Its answer is
  beside the button, held to one line (`ConnectionTest.headline`), with what
  it means and what ssh said behind an info button. Driven against macOS's
  own `sshd`:
  reached, refused, and a port with nothing on it, which is also what shows
  it cannot hang at a prompt.
- **A host nobody names is called an adjective and a noun** (`Core/Naming.swift`,
  2026-12-10, at the owner's word): the Name field's placeholder was an
  example — the first unused of `web`, `mail`, `files`, `backup` — and is now
  a **proposal**, the name the host takes if Add is pressed with the field
  empty. That makes it the one placeholder in either editor that is a value
  rather than an illustration, so the form says so rather than letting it be
  found out. **It avoids tags as well as names**, which the example did too,
  but here it is load-bearing: two hosts cannot share a name and the jump
  field is where a name is used. **No word in either list may read as a
  role** — no `bastion`, `gateway`, `proxy`, `tunnel`, `relay`, `edge`,
  `node` — since `swift-bastion` reads as a bastion in an app with a jump
  host field; a test holds both lists disjoint from that set. **It is minted
  once, in the editor's `init`**, never in `body`: this form rebuilds its
  preview on every keystroke, so a name drawn at draw time would change under
  the person reading it. It takes the generator as a parameter so the suite
  can seed it and pin the string, where the only other assertion available is
  that something came back. **A host that already has a name is not
  renamed**: the fallback is `isNew` only, so clearing the name of db-01
  leaves Save greyed as it always did.
- The problem and the preview command are **both shown**. The problem used to
  replace the command, which took it away exactly when you wanted to see what
  was wrong with it.
- **A greyed Add says why from the start** — in the group editor and both
  manager dialogs: a record nobody has typed into says what it needs quietly,
  in grey with an info mark, and as a warning only once something has been
  typed. New Host said nothing, leaving Add greyed with no reason, while New
  Group warned before anything had been typed. **The host editor says nothing
  about an empty field since 2026-12-10**, at the owner's word: the row is on
  screen beside the greyed Add, and the name cannot be missing at all now,
  since an empty one takes the name the field proposes. What is **wrong** is
  still said, in orange — a name already taken, a port out of range, an ssh
  option that will not parse — and `Validation.needs` is what tells the two
  apart (`shownProblem`). The store refuses both exactly as before: this is
  about what a form repeats, not about what may be written. A dialog of one
  field keeps its quiet line, having no row to look at.
  **Its two asterisks went on 2026-12-11**, found by photographing the form
  for the first time: the group editor dropped its one on 2026-12-10 for the
  reason above and the host editor kept `needed("Name")` and
  `needed("Connect to")`, so two changes made the same day disagreed. The
  Name one had also become **false** — `Naming.suggest` fills that field, so
  an empty one takes the proposed name and the single field a form marked as
  required is the one that cannot be missing. The helper went with its two
  callers.
- **A grouped `Form` right-aligns what it is given, and that reaches inside a
  `.roundedBorder` field**: every placeholder sat against the right edge of
  its own box. That was read as a fault and `.multilineTextAlignment(.leading)`
  was the fix, until 2026-12-10 made it the **intended** look in the editors
  (above). The half that still holds is the mechanism — alignment reaches
  inside a bordered field, so it must be said rather than assumed, and **a
  plain field inside a view of its own needs it said too**: `TagField`'s
  typing field went without it through two walks, "add a tag" floating off
  the last token. And a placeholder of "—" for "nothing inherited" reads as a
  value — an example of what belongs there does not, **and the Name field's
  proposal is a value on purpose**, which is the one exception and says so.
- A label that is only a placeholder **disappears exactly when it is needed**.
  Two bare fields side by side in a row said which was which until both were
  filled, and then nothing did. Every field gets a label beside it, in the
  same `LabeledContent` + `.roundedBorder` row the rest of the app uses, and
  **asks for a modest width and takes what there is** (`idealWidth` with
  `maxWidth: .infinity`): a grouped form puts the label above a field that
  wants more than the room beside it, and a field wants its text's width —
  the import's File, holding a long path, sat under its label. Two fields
  one above the other in a sheet stand in one column instead, one fixed
  modest width: the import's File took all there was after its short label
  while its group field sat 125pt off its own, and the group field keeps an
  unseen twin of File's Choose… beside it to match — on every tab, so it
  stays put as the tab changes: on SSH Config's alone, it moved 88pt
  sideways. Its Choose… is one size wherever it stands, the drop area's as
  File's, where it was small on two tabs.
- **The group editor's tabs divide what a group is from what happens on its
  hosts.** **Nothing trails Advanced in either editor since 2026-12-11**, at
  the owner's word, in two steps the same day: the `•` first — on a group,
  something being set over there is the ordinary case rather than news, so it
  marked most groups permanently — and then the `!`, since the footer already
  says what is wrong, in orange, whichever pane is shown. What the mark
  bought was *which* pane, judged not worth a character glued to a label.
  `optionsProblem` was its only reader in both editors and went with it.
  **The history is worth keeping though the code is gone**: as a *segment*
  that mark had to be a character, a segmented picker taking a label string
  and an interpolated `Image` collapsing to U+FFFC — which drew nothing for a
  year — where the host editor's list row could draw a real symbol, which it
  did for one day.
  **Its General tab was reworded and reshaped on 2026-12-10**, at the owner's
  word, mostly by taking words out: the Name row's **asterisk is gone**,
  since Save is greyed until there is a name and that says the same thing
  where somebody is looking; **Inside is Group** in this row (File's New
  Group Inside Production… keeps Inside, which is where a group *sits*); the
  parent pop-up's empty answer is **None**, where it read "Nothing — a group
  of its own"; the second section is **Authentication**, where it was
  "Passed down, unless something beneath says otherwise"; and the button is
  **Save** on a new group as well as an old one, where it was Add. **The
  footer says only what is wrong** (`shownProblem`), as the host editor has
  since earlier that day: a name not yet typed is said by the greyed Save
  beside the empty row, while a name already taken, a group inside itself
  and an ssh option that will not parse are still said in orange — so
  `isUntouched` and the `needed` asterisk helper went with that line, and
  `IdentityDialog`'s comment about the quiet-line rule points at
  `SnippetDialog` now. **An identity picked disables the three rows it
  fills** — Username, Credential and Key or Password — since the identity is
  the login written once and a row still taking a value beside it was two
  answers to one question; clearing the identity gives them back with
  whatever was typed still in them. **And they show the identity's own
  answers while it is picked** (`shownKind`, `shownKindChoice`), which the
  first cut did not: the segmented control drew the *group's* answer and the
  row under it followed that, so a group whose own answer was "a password"
  showed a dead Password row beside an identity that logs in with a key —
  a row nobody could type into for a password nothing would have used — and
  the Key pop-up read "None" beside a caption crediting the identity for a
  key it was not showing. Which row is drawn follows the identity now, and
  the pop-up shows its key, without writing either into the group. **So a
  group's own password is typed with no identity picked**, which is what
  "an identity fills these in" means.
  → [the group editor](docs/notes/window.md#the-group-editor)
- **Both editors are sized so that neither tab ever scrolls**, and sized for
  **editing** rather than for a new record: an editor opened on something has
  a Delete in its footer, which costs the form 23pt.
  **The claim lapsed between 2026-12-07 and 2026-12-09 and holds again
  since.** A row whose pop-up has Other… under it is **two controls tall**,
  and both editors have two such rows: the jump host from 2026-12-07 and the
  Key row from 2026-12-09. With a jump host only ssh knows and a key kept
  off `~/.ssh`, the host editor's General read `SCROLLS short by 23` after
  the first and 46 after the second, and the group editor's 38. Neither was
  caught, because `window-check.sh` seeded three hosts with no jump host at
  all and one key that `~/.ssh` really holds — so its fit arm measured the
  **shortest** shape these forms take and reported that they fit.
  **The worst case is seeded now**, on every one of the five records that
  script writes, since the arm opens whichever host the pane landed on and
  whichever group the arrow walk stopped at: on one record the measurement
  would fall back to the best case and say nothing. The numbers then moved
  to the readings rather than by eye — **770** for the host editor, one
  height for both tabs, and **629** for the group editor, each the shortfall
  read off the scroll bar's thumb plus six points against that read's own
  rounding, and each confirmed by a run where both tabs of both editors come
  back `fits`. What a store cannot carry is still unmeasured: New group…
  draws a name field under the Group row, so the host editor has a taller
  state than this one and only a click reaches it.
  **700 was the arithmetic later that day**, when the panes became a sidebar
  and Group and Tags joined the first section: a sidebar costs no height
  where the segmented control cost 38, and one section fewer saves a header
  and its gap, about 37. Everything after it cancelled out — the title left
  the content for the bar, and the bar took its band back as a safe area —
  so the worst case still lands on about 700.
  **It opens at 650, and that is the first number here that is deliberately
  not the worst case**, at the owner's word (2026-12-10) that the window was
  too big: 52 points is what the worst case costs over an ordinary host's
  General — the jump and Key rows each drawn two controls tall — and 650 is
  700 less that. **The trade it was expected to cost has not been spent.**
  This said a host with both of those rows open would scroll, against the
  rule this whole section keeps, and the fit arm says it does not: driven
  2026-12-10 on the very host the script seeds with both — a jump host only
  ssh knows and a key off `~/.ssh` — the window reads **741×650 with General
  and Advanced each `form 536 fits pane 569`**, no scroll bar on either. So
  the rule holds at 650 and nothing was traded for the smaller window.
  **676 since 2026-12-11**, when the destination became Address and Port:
  the arm answered `General form 516 SCROLLS short by 20 pane 549` on the
  worst-case seeding — Advanced still fitting, the new row being on
  General — so 650 + 20 is 670 and 676 leaves the six allowed against the
  thumb reading's own rounding. Re-driven at 676: **`740×676`, both panes
  `form 542 fits pane 575`**. **A row cost 26 points here, where a row has
  been priced at about 41 in this file**, which is one more reason not to
  price one by arithmetic — and the reason this change was not committed
  until the arm had answered. The
  52 points were arithmetic off arithmetic: the 700 they were taken from was
  itself derived, a reading of an earlier layout with a sidebar's saving and
  a section's subtracted from it, where the fit arm is one measurement of
  the form as drawn. **Read the arm, not this paragraph** — which is what
  the paragraph already said, and is the reason it was worth driving.
  **At 770 no sheet could be given the host editor whole, so it is a window
  now** (2026-12-10, `HostEditorWindowController`): 1106×720 leaves 668 below
  its toolbar and the README's 1220×798 leaves 746, which 718 still fitted,
  so in the worst case its General scrolled on both — breaking this very rule
  in the shipped app from the day the Key pop-up landed. A window opens at the
  height the form was measured to need and keeps it. **The group editor stays
  a sheet**, 629 fitting the 668 the default window gives — **at the owner's
  word (2026-12-10)**, asked when the host editor left. **Symmetry is
  not a reason to move it**; what would is its own form coming back `SCROLLS
  short by` on a tab, which is a measurement rather than a preference.
  **That premise lapsed on 2026-12-11, and the window is right anyway**,
  which is a different sentence and the one now written in
  `HostEditorWindowController`. The jump and startup rows became buttons
  opening dialogs, one control tall where each had been two, and the fit arm
  reads `form 536 fits pane 569` in a window of 650 against the group
  editor's 484 in a sheet of 629 — so the 118 points that forced the move
  are gone and probably reversed. **A sheet height computed from 536 is not
  the answer either**: this form has a sidebar the group editor's has not
  and no segmented control where it has one, and arithmetic off arithmetic
  is exactly what produced 700, then 650, and what the arm then
  contradicted — the measurement would be to make it a sheet, run the arm
  and read the number. What keeps it a window is **three things it does and
  the group editor does not**: two open at once, which is what Duplicate
  Host… is for, since that opens the editor on a *copy* and the ordinary
  case is the copy beside the original (there is no Duplicate Group…,
  deliberately); being opened from the **SFTP window** by `Places.trouble`'s
  `HostRequest`, where a sheet would pin the window somebody is only passing
  through; and a footer holding **Test connection**, which runs a real `ssh`
  on a bounded wait, and **Copy as ssh Command**, whose line is pasted into
  a terminal tab in this same app. And what modality would buy, this form
  does not need: `windowWillClose` records that Add and Save are the only
  things reaching the store, so closing abandons a half-typed host exactly
  as Cancel does. **One editor per record**, since two on one row would be two windows
  racing to save their own copy of it, and a window of its own for each new
  host, there being no id to key those on — and a second editor steps down and
  right from the first, which otherwise lands on its remembered frame exactly
  on top of it. Shrink the window below the form and the form scrolls, which
  has a scroll bar to say so; **650 is `HostEditorView.opening`**, beside the
  measurements it comes from — 770 until 2026-12-10 and written here as
  though it still were, in the same paragraph that says the rule holds at
  650.
  **The numbers that follow are the history they were measured as**, not
  what the code holds. The host editor's General needed **765** and its
  Advanced 640 while the command sat in a box along its foot — room for its
  six lines and one more, a problem or a rename note — and the two became a
  single 718 when it moved into a pane beside the form (2026-12-07). It was
  **741** while the inherited user's caption sat under Connect to and an
  Identity row headed Connect with; both went into the User row above the
  key (2026-11-08). Driven from outside, the build before and the build
  after on one host behind a jump host, db-01's General went from 28.5pt to
  spare at the six lines — what it was tuned to — to 45.5, so it was 724;
  measured again at 724, a user typed, an identity picked and one logging in
  as another user all left 28.5. The Password row under the key
  (2026-11-10) is one more row, 41pt, and at **765** db-01 with a password
  kept and web-01 with none leave 28.5 again. The group editor's is
  **517**, General's with the
  footer's problem line up, where 570, measured when it
  had rows since gone, left General 137pt of empty form and Advanced 160.
  **736 and 486 were those numbers before identities**, and the row each
  gained was first allowed for by eye at 766 and 516. Driven from outside,
  766 left db-01's General fitting with **87pt** of empty form under its last
  row — 53 once normalised to the six lines `commandRoom` allows, against the
  28 it was tuned to — so the host editor's is 741, measured; the group
  editor's 516 came back at 46pt under Production's last row on both tabs and
  stood. Its Identity row went into its User row too (2026-11-09), 40pt:
  driven before and after, Edge and Lab had 46.5pt under General's last row
  at 516 and 86.5 after, and Advanced 108 in both — not the 46 recorded
  for Production's, though its ssh options box is a fixed 64pt — so
  General is still the taller tab and 476 gave it its 46.5 back; its
  Password row is 41pt, and at 516 both had 45.5, so it is 517. **A row's
  worth added by eye is a band of nothing shipped**: read it off the form's
  own scroll area instead — which `window-check.sh` now does on every run,
  so this rule is checked rather than remembered.
  **The group editor is 585 since 2026-12-07**, and Advanced is its taller
  tab now: a `FieldHelp` line under agent forwarding and under the startup
  snippet, each wrapping to two lines, took Advanced to `SCROLLS short by
  62`, so 517 + 62 is 579 and 585 leaves six against the rounding in that
  read. General fits at 368 in the 436 it then has, which is not a band of
  nothing — the sheet is drawn at its taller tab's height on both, so the
  height follows whichever tab needs more, and the help lines are on
  Advanced. **And 629 since 2026-12-09, General being the taller tab
  again**: its jump and Key rows both double in the worst case, which took
  it to `SCROLLS short by 38` where Advanced still fitted at 440, so 585 +
  38 is 623 and 629 leaves the same six. Which tab governs has changed twice
  in three days — read it off a run rather than off this paragraph. **The Startup snippet row
  (2026-12-07) moved neither height**, which is the one outcome worth
  measuring rather than assuming: it lands on Advanced in both, where the
  host editor's General was already the taller tab by over 80pt and where
  the group editor had 45.5pt of spare against a row's 41. Driven that day
  with each segment's click read back, both fit on both tabs — 765pt,
  General form 526 and box 82, Advanced the same; 517pt, both tabs' form
  368.
  **Each editor is drawn at its taller tab's height on both tabs**: a
  sheet is centred on its window, so one that changed height with the tab
  moved the tab control under the pointer, 7pt in the group editor and 27
  in the host editor. The earlier 500/490 and 600/480 were measured against **new**
  records and scrolled on every tab but one as soon as a real host or group
  was opened in them; 650/570 was 41pt short on both tabs once the command
  was drawn a line an argument.
- **A sheet over the host window is no taller than the room below its
  toolbar** (`SheetHeight`, the room read off the window's
  `contentLayoutRect` by `MeasuresRoom` — SwiftUI's geometry took the toolbar
  off twice — and held in `SheetRoom`, so a resize redraws an open sheet
  rather than the whole window and its menus): the group
  editor and the import are what they were measured to need where that fits,
  and otherwise the room less a margin, **with the form scrolling**.
  **Driven for the first time on 2026-12-11**, and the capping had never
  executed in any run before it: the fit arm sets the window to 1220×1000 so
  the cap cannot bite, which is right for measuring a form and leaves this
  branch dark. The new arm shrinks the host window to **620** and opens the
  group editor over it, reading `capped window 620 sheet 552 overhang -16
  scrolls true uncapped 629` — 552 being exactly
  `min(629, max(400, 568 - 16))`, and the −16 being `margin`, so the formula
  is confirmed by measurement rather than by arithmetic. **What it asserts
  is not that the sheet fits**, which past the cap it must not: that the
  sheet **shrank**, which is the premise without which the rest passes over
  a window that refused to resize, and that its foot stays inside the
  window's, which is the whole of what this code is for. Scrolling is
  reported, not asserted. The uncapped height is handed in from the arm
  above rather than written down, so a group editor that grows recalibrates
  this one instead of leaving a stale literal.
  **Watched failing first**, on a build whose `fitted` returned `wanted`
  whatever the room: `NOT-CAPPED window 620 sheet 629 overhang 61`, the
  sheet hanging 61 points below the window's foot. It tripped the premise
  rather than the `HANGS` branch, because a sheet that hangs must also have
  failed to cap — which is the better diagnosis, naming the cause. **`HANGS`
  is still reachable and guards something else**: a sheet that caps against
  a stale `SheetRoom` would be shorter than uncapped and still hang, which
  is the one way the room-measuring itself can go wrong.
  **Read a failure in the arms before this one against the banner's
  `frontmost:`** — a green build failed the ⌘W arm the same day with
  `frontmost: Slack`, which is the recorded way a menu read behind another
  app hands back the titles for no key window, and is why that line is
  printed. **The
  host editor left this rule on 2026-12-10** and took a window of its own,
  having outgrown what a sheet here can be given at all — **and would fit
  one again since 2026-12-11**, so what keeps it out is what that editor
  does rather than its height (above); `SheetRoom` and
  `MeasuresRoom` stay for the two that are still sheets. New group…'s
  name sits in the Group row under its menu, not a row of its own: given one,
  the form scrolled 39pt at the window's default size with its Tags under the
  foot. **Two things used to give way and the order between them was a
  machine**: the host editor's command sat in a box along its foot and gave
  up room before the form did, but only what the form could not spare, read
  off the form as drawn. All of it went on 2026-12-07 with the box itself —
  the command is a pane beside the form now, so one thing gives way and it is
  the one with a scroll bar to say so.
  → [the editors' heights](docs/notes/window.md#the-editors-heights-and-the-command-that-used-to-ration-them)
  At 720, 0.1.7's host editor hung below
  the window at its default
  1100×720, where every check had run at the README's 1220×798. **Check a
  sheet at the window's default size as well.**
- **A list cut short ends partway down a row, never on its edge**
  (`PalettePicker.height`): macOS shows no scroll bar until something
  scrolls, so a scroll area that ends on a row's edge says it holds nothing
  more. Settings' picker showed five palettes of six and nothing of the
  sixth. **The host editor's command had the same rule and no longer needs
  it**: cut on a line's edge it showed three lines that read as the whole
  command, the ProxyCommand and the destination out of sight beneath — and
  since 2026-12-07 it is a pane as tall as the sheet, with an honest scroll
  bar when it overflows.
- **Whether a form fits is its own scroll area** — the sheet's direct child,
  not a recursive search — where no scroll bar means it fits, and a thumb's
  size gives the missing height in one pass. **`window-check.sh` reports
  that number since 2026-12-07** (`SCROLLS short by 62`), the thumb read
  against its bar: a check that only says "too short" costs a second run of
  a script that takes the screen to find out by how much, and the first
  thing it measured was the group editor it had just failed.
  → [does it fit](docs/notes/driving.md#does-it-fit)
- **Focus the outline once, then arrow**: re-focusing before each press puts
  the selection back where it started. Group rows are reachable that way;
  `click at` reaches nothing. **A drive that only needs a row picked can
  leave the copy in the background**: the outline's `AXSelectedRows`, set
  through the Accessibility API by pid, picks a row the sidebar shows, and
  the title and the inspector follow, with no key sent and nothing
  frontmost — seen on top-level groups (2026-11-10), with the copy opened
  by `open -g -n` while the Mac was in use.
  → [arrowing](docs/notes/driving.md#arrowing)
- **Where an inherited value comes from is a caption beside the field**, not
  part of the placeholder, which is the inherited value or an example — never
  `—`. The caption says "from Production" in every editor: the host
  editor's said "Production" alone up to 0.1.5, which read as a value. Its
  row is set on the field's baseline (`.firstTextBaseline`), which is where
  the form sets the label: centred, the row's baseline was the caption's,
  and the label stood 1.5pt above the field's words. The captions stand in
  one column, as wide as the widest an editor shows (`FromCaption`), and
  every such row keeps the room of the widest field menu **where a menu
  stands in it** (`FieldMenu.room`: the jump host's and the tags'), so the
  fields end at one edge: each caption at its
  own width, the jump host's field ended 2.5pt short of the key's above it —
  "from Production" against its menu and "from US" — near enough a line to
  read as a slip; and with the captions lined up and not the fields, the
  menu's arrow ended 7pt short of the key's border, a borderless menu
  padding its glyph.
  **The room was kept beside every field in those rows until 2026-12-10**,
  menu or no menu, on the reasoning that the *fields* then ended at one edge
  with the menus beyond them. What it actually did was leave the rows with
  no menu — the Key row in both editors, and the group editor's jump host
  once that stopped being a pop-up — ending **42 points short** of every
  other control in the form, since a pop-up or a field in a row the helper
  does not draw ends at the trailing edge. Found by the owner looking at it.
  The edge is the **row's** trailing edge now, and the last thing in a row
  reaches it, menu or not. **`PasswordField` had it too**, found the same
  way an hour later: its room holds the bin that forgets a password this Mac
  keeps, and a record with none kept drew the room empty. There the room
  follows **`keeps`** rather than whether the bin is drawn — the bin goes as
  soon as something is typed, since what is typed replaces the one kept, and
  a room that came and went with it would move the field 42 points sideways
  under the person typing into it, where `keeps` is the record as it was
  opened and cannot change while the editor is up.
  The user says it beside a line of its own, as the key does — "from
  Production", or "from the deploy identity" — where as part of Connect to
  it said it under the row for want of room, and before that said nothing
  at all. An inherited
  palette reads the same way, value first — "Gruvbox Dark from Production",
  "System from Settings" (`Effective.inherited`) — where it said "From
  Production — Gruvbox Dark", and the group inspector "As in Settings"; and
  the host inspector's Colours row draws it as its neighbours do, the palette
  with "from Production" in grey beside or under it
  (`Effective.inheritedPaletteParts`), where the one sentence wrapped a word
  to a line in full-size type, the label centred against it. So
  does agent forwarding — "Carried from Production", or "Not carried by
  default" where nothing says (`Effective.agent`) — in both editors and both
  inspectors, where it read "From Production — carried", "Not carried
  (nothing says)" beside the group inspector's "—", and the host inspector
  had no row for it — in the **inspectors**, which state a fact. **In both
  editors it is a switch** (`AgentSwitch`, 2026-12-06, at the owner's word),
  where it was a menu of three: inherit, carried, not carried, which is a
  selection for a setting with two answers. Beside it, where the record says
  nothing of its own, is where the position came from — "from Production",
  or "by default" where no group above says either way, which is ssh's
  answer and nobody's choice — drawn at the size the palette's "System from
  Settings" is drawn at in the row above, since a smaller grey beside a
  larger grey reads as a different kind of thing. A `Toggle` in a grouped
  form is a **checkbox** by default on macOS and `.toggleStyle(.switch)` is
  what makes it the thing asked for; it shipped as a checkbox for the length
  of one screenshot. **"by default" was questioned on 2026-12-11 and kept**:
  it is drawn only while the record has set nothing itself (`AgentSwitch
  .source` returns "" the moment it does), so it is doing the
  inherit-versus-set work the rest of the form does. Without it, off because
  nobody said looks exactly like off because you said.
  A host's inherit rows are read off its groups
  (`FromAbove(of: host)`), not off what it resolves to, which has its own
  choice in it. **An
  example never names something in the list** (`HostEditorView
  .jumpExample`, `.userExample`, `.keyExample`, `.nameExample`,
  `GroupEditorSheet.nameExample`) — New Host's name "web" was a tag three
  hosts carried, the one example nothing checked: "bastion"
  in Production's Jump host, with bastion filed there, read as Production
  going through it, and "Production" over "Inside: Production" as the name
  already chosen — in the host editor's New group… as well, under a menu
  listing Production; "deploy", Production's user, sat grey in a user field
  inheriting nothing, and "~/.ssh/id_ed25519", Production's key, in a new
  host's key field — a key compared as a path, tilde expanded and `.pub`
  dropped (`settledKey`). The tag field asks "add a tag", empty or not, where
  "web, eu" named two tags in use in the comma form it turns into tokens.
- **A setting that would be got wrong gets a line under it**
  (`FieldHelp`, `FieldHelpText`), and only those: agent forwarding, because
  it lends this host the keys on your Mac and anyone with root there can use
  them while you are connected — ssh's own manual warns about it and nothing
  here said so — and the startup snippet, because it is typed at a prompt
  and a prompt this app does not recognise means it is not sent at all,
  which is what somebody stares at an unchanged terminal wondering. **Not
  the rest**: Colours is a swatch you choose by looking at it, and the user,
  key and password rows already say where their value came from, so a line
  under those would be a sentence about a feature rather than about this
  host. The idiom is `SSHOptionsField`'s own, which has had one since it was
  drawn — `.caption2`, secondary, wrapping rather than truncating — and the
  wording lives in one place because both editors show both settings, which
  is the same reason one setting has one name. **It is a row of its own,
  never inside the `LabeledContent`**: a grouped form trailing-aligns what it
  is handed, so a caption in the value column comes out right-aligned, and
  leading-aligning the stack to fix that drags the control over with it —
  the fight the segmented "Logs in with" already lost once.
- **A fourth was renamed on 2026-12-11**: the host editor's **Connect to**
  is **Address**, which is what both inspectors already called it — so this
  one was a rename back into line rather than a change of mind, found while
  splitting the row.
- **One setting has one name** wherever it is shown: Jump host and Agent
  forwarding, in both editors and the inspectors, and Colours in Settings as
  well. **Two were renamed on 2026-12-10**, at the owner's word, and the rule
  is what carried each past the one editor it was asked about: **User is
  Username** — both editors, the Identities table and dialog, and both
  inspectors, with `EditorLabel.column`'s list of measured labels following
  it — and **"Logs in with" is Credential**, one word asked for and this
  one suggested, in both editors, the Identities table and its dialog. A
  rename that stops at one of the places a setting is drawn is how a setting
  comes to have two names. The host editor called the first two Through and Agent up to 0.1.5,
  and Settings the last Palette, under a header saying Colours, where an
  inspector's "System from Settings" sent you. **The jump host is typed or
  picked from your hosts in both editors** (`JumpHostField`,
  `JumpHostMenu`): the group editor's was a field alone, though a group
  needs the menu as much as a host — EU and US send all six of their hosts
  through bastion.
  → [where a value comes from](docs/notes/window.md#where-a-value-comes-from)
- Tags are **tokens you can take off**, not a line of commas, and the value
  underneath is still the comma form so nothing below the view knows. Their
  field is drawn with a border — **and "like every other" stopped being true
  on 2026-12-10**, when `View.editorField()` made the editors' one-line fields
  borderless and left this box and the ssh options box the only bordered
  things in either form. Photographed on 2026-12-11, an empty Tags box among
  borderless rows is the one thing in the form that looks like a control.
  What still argues for the border is that both of them are **boxes rather
  than fields**: they wrap, so neither can borrow a field's frame, and an
  empty borderless row would not say it can be typed into. **That is the
  answer, at the owner's word (2026-12-11)**: the border stays, and the
  reason is now the box rather than the company it keeps. So the two editors
  draw one-line values borderless and boxes bordered, which is a rule rather
  than a leftover — and a one-line field that acquires a border is the thing
  to object to, not these two. Had it gone the other way it would have cost a
  re-measurement: the row's baseline is `borderedBaseline` against
  `fieldBaseline`, so going borderless moves a layout tuned to the point.
  The original reason, kept because it is still the fault to avoid: a row
  that is a field and does not look like one reads as decoration — drawn as macOS 26 draws a
  rounded field, a 24pt frame with its border 1pt outside it, and ending
  where the fields above it end, its menu in the room every field's menu
  stands in (`FieldMenu.room`): drawn inside its frame at 3pt of padding,
  it stood 1pt in at the left, 2pt short at the right and 2pt taller. **Its
  first line's baseline is the row's** (`FlowLayout`'s `explicitAlignment`),
  the typing field's said by hand where AppKit puts a borderless field's
  (`TagField.fieldBaseline`): asked from inside a custom layout, a text field
  answered 8pt down a 22pt field, above its words at 13, and "Tags" stood
  5pt above "add a tag" — with a token first, it lined up. An offscreen form
  drew that row 2.5pt apart from the app's; measure the app.
- **The window can be driven through System Events, keyboard paths
  included**: walk with `UI elements` and `role of`, never the per-class
  accessors, and `repeat with x in y`, never `item 1 of y`. `select` on a row
  and `click at` do nothing here — focus the outline once and arrow instead —
  and a row's context menu cannot be opened from a script. Drive connecting
  against `127.0.0.1` port 1 — **picking the host by searching for it, and
  pressing Connect only once the title names it**: an arrow walk that missed
  connected whatever it stopped on. ⌘B connects SFTP to the host selected,
  so clear the selection before pressing it. Pin every preference an
  assertion leans on. A shell whose command line names the app's path trips the
  "another copy" guards, so run a drive or `window-check.sh` from a file.
  **Compile every helper with `osacompile` before a drive**: one that does
  not compile returns nothing, and AppleScript keeps words a helper reaches
  for — `middle`, `items`, `times`, `buttons`, `row`, `th`, `my`; inline
  ones too, or the shell does arithmetic on the error. Read `front window` again
  after anything that retitles it: a reference held from before names the
  old title and no longer resolves.
  → [System Events](docs/notes/driving.md#system-events)
- **A key path is spelled however it was typed**, so anything comparing two
  must settle both first — tilde expanded, `.pub` dropped
  (`HostEditorView.settledKey`). **`KeyChoice.of` is the first caller**
  (2026-12-09), matching a stored path against the keys found in `~/.ssh` so
  that `~/.ssh/id_ed25519`, the expanded path and the `.pub` are one key
  rather than three; the line here used to say nothing compared them and to
  write the settling again rather than comparing strings.
  → [key paths](docs/notes/cuts-and-sweeps.md#key-paths)
- **A screenshot needs the app frontmost**: ScreenCaptureKit refuses a freshly
  built tool. Check who is frontmost first, and skip rather than take focus
  while somebody is typing. While the Mac is in use, check a layout by
  rendering the view's own code with `ImageRenderer` from a script, which
  needs no window and no focus — as far as it goes, which is SwiftUI's own
  drawing and not a field or a segmented control.
  → [capturing](docs/notes/driving.md#capturing),
  [0.1.2](docs/notes/releases.md#every-release)
- **A locked screen looks exactly like an app that failed to launch**:
  System Events sees no windows and every menu item disabled, and the app in
  front still reports as frontmost. Check `CGSSessionScreenIsLocked` in
  `ioreg` before a drive and before every key — **inside `IOConsoleUsers`,
  where a `-k` filter never reaches it**, so parse the plist as
  `window-check.sh` does rather than matching a top-level key, which prints
  nothing and reads as unlocked — and conclude nothing from behind a lock.
  → [the lock](docs/notes/driving.md#the-lock)
- **`screencapture -R` takes the screen at a rectangle, not a window**, so
  check the app is frontmost before and after; `-l` takes one window alone,
  given its `kCGWindowNumber`.
  → [screencapture](docs/notes/driving.md#screencapture)
- One rule for reading tags, in `Core/Tags.swift`: a comma, a semicolon, a bar
  or a space all separate — `Tags.separates` for one character, `Tags.clean`
  for a string. The editor's field asks the first to know when what has been
  typed is finished and the CSV importer asks the second, so neither writes the
  rule out again, because a tag typed by hand and a tag imported from a sheet
  coming out spelled differently is the kind of bug nobody reports.
- A sidebar row drags as a **`ListItem` with its own UTType**, not as a String.
  A String would accept any text dragged in from another app as a host, and
  would not say whether what arrived was a host or a group.
- Dropping a group into one of its own descendants is refused by
  `HostStore.move(group:toParent:)`, which asks `Validation.possibleParents`.
  The rule about loops is written once, where the move happens, rather than in
  each thing that can start one.
- A host list arrives three ways — OpenSSH's own config, a CSV, and this
  app's own YAML — and all three become a `Portable.Document`, so the merge,
  the dry run and the apply are one path rather than three. The preview is the
  plan the import applies, not a second implementation that predicts it.
- **Import runs on exactly what was previewed** (`ImportPlan`): the source,
  the path, the text and the group it was made of. A path edited and
  Returned imported a file nobody had looked at, a group typed after the
  preview imported into one it had not shown, and a second press reported
  the first's count. A preview that comes back after the window has moved on
  is let go; the plan says what it would do (`MergeResult.plan`); a missing
  file is said as one. **What an ssh config holds is said one way**
  (`ImportPlan.configSays`) — "No file at ~/.ssh/config", or what it names
  — on the welcome and once in the sheet, under its field: the three said
  it three ways, two of them at once, and a file naming no machine
  (`Core.sshConfigHosts` gives nought, not nil) was said to be no file. A
  path typed there is settled before it is read (`SSHConfigFile.settled`),
  its `~` expanded: the field's own example, typed, found no file — and the
  field is filled the way the line under it spells the path, "~/.ssh/config",
  where it held /Users/…/.ssh/config over "~/.ssh/config names 12". What
  each source is called and what it is read the same on the welcome and on
  its tab — the name atop the tab as atop its card, and its line under
  (`ImportSheet.Source.name`, `.about`): the tabs were headed by one card's
  name and two cards' lines, the CSV tab said "A sheet" — inside a sheet —
  where the welcome said a spreadsheet, and the ssh config's tab "The
  machines OpenSSH already knows about", where the welcome calls it Your
  SSH config. The file is spelled "SSH config" wherever the app names it —
  the tab, its heading and the inspector's "from your SSH config" — where
  it read SSH Config, SSH config and ssh config.
- **The group typed into an import files only the hosts it adds**
  (`Portable.merge(newHostsIn:)`): a host already in the list stays where it
  was filed, and one the file files goes where the file says. The group was
  given to every loose host before the merge could tell new from old, so
  importing an ssh config again with a group typed moved hosts filed in
  Production into it, under a field that said "Put new hosts in". A CSV's
  guide to its columns comes before that field, under the file it is about,
  where the field stood between them; and the caption under it says "already
  in your list", where "already in it", after "this group", read as the group.
- **Read YAML through `Core/YAMLDocuments.swift`**, never
  `try load_all(…).compactMap { $0 }`: Yams's sequence keeps a scan error in
  its `error` and simply ends, so that expression reads a broken file as no
  documents — which is how `Config.parse` and `Portable.parse` read one, in
  every release up to 0.1.0.
  → [YAML that is not YAML](docs/notes/engine.md#yaml-that-is-not-yaml)
- **A settings file that cannot be used is said, not dropped**:
  `LaunchConfig.read` keeps the problem and the window puts it up, in state of
  its own because a refresh that works clears `store.lastError`. The launch
  read was a `try?` in every release up to 0.1.0 — a `try?` whose fallback is
  a plausible value reads as handling a failure rather than dropping it.
  → [the settings file](docs/notes/engine.md#the-settings-file)
- **The settings file has one name, and Settings makes it**: Create Settings
  File writes `Config.template` — every setting explained and commented out,
  its example held by a test to parsing — and never over a file already
  there. It was sent to as "ssh options", "Settings" and "your settings
  file", and nothing made it. Where it is not there yet Settings says so,
  "No file at" before its path, as the import says an ssh config that is
  not: its path showed as one would be, beside a greyed Reveal in Finder
  that said nothing of why.
- **Swift reads CRLF as ONE `Character`.** `"\r\n"` is a single grapheme
  cluster, so a parser that matches `"\r"` and looks ahead for the `"\n"`
  matches neither: the lookahead eats the next value and the row never ends.
  Match `"\r\n"` as itself, beside `"\n"` and `"\r"`.
- **A field removed from the model stays accepted by the importer**, its value
  dropped and the host noted, or every export written before is refused whole —
  as `forwards`, `credentials`, `snippets`, `credential` and `startup` are.
  → [removed fields](docs/notes/cuts-and-sweeps.md#removed-fields)
- A column a CSV names that nothing can be made of is **passed over and
  reported**, not refused — the opposite of the settings file's rule, and for
  the opposite reason. That file is written by hand, where a typo doing
  nothing silently is the one outcome worth ruling out; a CSV comes out of
  another program, and a Password column beside a Notes column is the normal
  case. Saying which columns went nowhere is what keeps it from being silent.
- `.sheet(isPresented:)` builds its content from **the view as it was before
  the flag flipped**, so a sheet that reads other state set in the same gesture
  gets the stale value — pressing CSV on the welcome opened the sheet on the
  ssh config every time. Carry what the sheet needs in the binding itself and
  use `.sheet(item:)`.
  **And a field commits on its way out, after the flag has gone down**
  (2026-12-09, reported by the owner): both manager dialogs are held up by
  `editing != nil` and write through a binding straight at it, so the value a
  text field commits as it loses focus landed *after* Cancel had set that to
  nil — and put a blank record back, which the same `isPresented` reads as
  "still editing". Cancelling or closing Edit showed the form again,
  **empty**, over the list. The binding drops writes while nothing is being
  edited (`if editing != nil`), and `window-check.sh` reads it: Edit…,
  Escape, and the sheet count must be 0 with the table drawing its rows
  again. **Driven both ways the same day** — with the guard taken out the
  same run reads `afterEscape=1` and the sheet says "An identity needs a
  name.", which is the blank form itself.
  **And the dialog outlives `editing` by one animation** (2026-12-10,
  reported by the owner): Cancel sets it to nil, the sheet begins to
  dismiss, and SwiftUI goes on drawing the sheet's content until the
  animation ends — so a form whose binding read `editing ?? Identity()`
  **emptied itself on screen and only then slid away**, which reads as
  Cancel having wiped the record before closing it. Each model keeps the
  last record it was editing (`lastShown`) and offers `shown`, which is
  what every read the dialog makes **for drawing** goes through; only the
  binding's `set` still asks `editing`, since that one is about whether a
  write is still wanted rather than about what to put on the screen.
  **It is pinned in the suite rather than driven**, because the frame is
  shorter than anything here can photograph: the accessibility tree reports
  the sheet gone the instant Cancel lands, and a `screencapture` started
  beside the click arrives after the animation either way — two tries and a
  burst of eight frames came back byte for byte the same, all of them the
  dialog still whole. Both tests were watched failing against the old
  fallback before the fix was kept.
- **A button whose label is a stack needs `.accessibilityLabel`**, placed
  before its background and border — never `.accessibilityElement(children:
  .ignore)`, which leaves a button that does nothing when pressed.
  → [naming a stack](docs/notes/window.md#naming-a-stack)
- **A palette is eighteen colours**, kept in `Core/Theme.swift` and pasted
  under `themes:` in the config. A channel is multiplied by **257**, not 256; a
  palette missing a colour is refused whole; and "System" means SwiftTerm's own
  colours, left alone.
  → [palettes](docs/notes/terminal.md#palettes)
- **The app icon is an Icon Composer bundle**, `Shellhand.icon`, written by
  `tools/icon.py`; `ASSETCATALOG_COMPILER_APPICON_NAME` must be set, or the
  build ships the generic icon without a warning.
  → [the icon bundle](docs/notes/releases.md#the-icon-bundle)
- An icon is judged at **16pt**, not at 512: that is where it fails, and a
  mark that works at 512 says nothing about it. `tools/icon-preview.sh` writes
  a loupe — 16 and 32 blown up with the pixels kept square — because smoothing
  a 16pt icon makes it look better than it is. It renders by asking
  NSWorkspace for a stub app's icon rather than by rasterising the SVG, since
  the squircle, the gradient, the shadow and the specular are the system's
  half of the picture.
- **A copy of the app launched from the build products the test host wants
  can stop `xcodebuild test` before it starts** — *"Failed to send resume to
  target process"* and `Executed 0 tests` — while the installed copy in
  `/Applications` can stay open. Quit the copy built to `build/` first.
  When that copy is somebody's and in use — a session open in it — give the
  run a `-derivedDataPath` of its own instead: the usual run rebuilds the
  very program that copy is running from.
  → [a copy in the way](docs/notes/testing.md#a-copy-in-the-way)
- `Executed 0 tests, with 0 failures` is the **XCTest** counter, and every test
  here is swift-testing, so that line says nothing either way — grepping for it
  reports an empty run as a pass. Ask the result bundle instead:
  `xcrun xcresulttool get test-results summary --path build/Logs/Test/*.xcresult`
  gives `passedTests` and `failedTests` as numbers.
- **That glob is a trap after the second run.** A derived data path keeps one
  bundle per run, and the shell hands `--path` whichever the glob expands to
  first — so the numbers come from an earlier run and a new test file looks
  like it never ran. It reported 391 when the answer was 401. Sort and take
  the last:
  `--path "$(ls -1d build/Logs/Test/*.xcresult | sort | tail -1)"` — the
  timestamps are in the names, so sorting by name is sorting by time.
- **`-only-testing` with an identifier that matches nothing says "0 tests
  … passed" and exits 0.** A swift-testing id is
  `ShellhandTests/SuiteType/function()` — **with the parentheses** — and
  without them the filter matches the suite and runs none of it: "Test run
  with 0 tests in 3 suites passed after 0.001 seconds", exit 0, which is the
  counter's trap above again in words that read even more like success. Read
  the count back whenever you narrow a run. Met 2026-12-06 driving a control
  for the suite audit.
- **A generator whose `next()` is constant hangs the standard library, and
  overriding `next(upperBound:)` does not save it** (2026-12-10). A test
  helper answering 0 for ever, so that `randomElement` would take index 0 and
  a name could be pinned as a literal, spun inside `Naming.suggest` for 36
  minutes — twice — with no failure and no output: the bounded draw is
  rejection sampling, `repeat { random = next() } while random < range`, and
  0 is never accepted. **Implementing `next(upperBound:)` on the conforming
  type changes nothing**: `RandomNumberGenerator` requires only `next() ->
  UInt64`, the bounded call lives in a protocol **extension**, and an
  extension method is not a witness — so stdlib code calling it on a generic
  generator takes the extension's own loop whatever the type writes. Seed a
  real generator (SplitMix64 is four lines), draw once to learn what the seed
  gives, and assert the **property** rather than a literal. **A hung test
  passes nothing and fails nothing**, which is this project's "passing on
  silence" rule from a new direction: `xcodebuild` reported exit 0 because
  the command line ended `; echo`, the only result bundle on disk was an
  older run's, and that read back as 1109 green. Read the bundle's own
  timestamp, and read the count: 1109 where the new tests should have taken
  it past 1115 is the thing that gave it away.
- **Sparkle's helpers are signed again by the release script**, not a build
  phase, which cannot be ordered after a package's frameworks are embedded; the
  app is then re-signed with `--preserve-metadata`.
  → [Sparkle's helpers](docs/notes/releases.md#sparkles-helpers)
- **The app is not sandboxed, so Sparkle's XPC services go and
  `SUEnableInstallerLauncherService` is not set.** Sparkle ships both for
  sandboxed apps; shipping them unsandboxed means notarizing code nothing
  runs. Sparkle's own sample Info.plist sets that key — it is wrong for this
  app, and the release script deletes `XPCServices` to match.
- **Ordinary builds have no secure timestamp, and notarization takes nothing
  without one.** `OTHER_CODE_SIGN_FLAGS="--timestamp"` on the release build is
  what adds it. The script then checks for `Timestamp=`, the hardened runtime
  flag, a Developer ID authority and the absence of `get-task-allow` on every
  piece of code it is about to ship, because each of those is a rejection that
  otherwise arrives from Apple ten minutes later with no line number.
- **A dry run and a real run share `build/release/DerivedData`**, and the build
  service holds its database after a build ends: leave a moment between runs,
  or give one its own `-derivedDataPath`.
  → [a locked build database](docs/notes/releases.md#a-locked-build-database)
- **`release.sh` reads the desktop app's untracked `.claude/` as a dirty
  tree**, since it counts anything `git status --porcelain` prints. Pass
  `--allow-dirty` only once that says exactly `?? .claude/`, so the DMG is
  still the commit its tag names.
  → [every release](docs/notes/releases.md#every-release)
- **Never name a shell variable `status` in zsh**, where it is read-only: a
  wrapper died that way while its release ran on. A stale log beside a running
  process means two runs — check `ps -o pid,ppid,etime,command`.
  → [a wrapper's status](docs/notes/releases.md#a-wrappers-status)
- **`SUFeedURL` is permanent for a build's life**, so the feed is `appcast.xml`
  on `main` and the DMGs come from GitHub releases; the release script refuses
  to build with any other address.
  → [the feed's address](docs/notes/releases.md#the-feeds-address)
- **The feed and the tap's cask sit behind a CDN that caches a path for
  five minutes**, but only a path something fetched lately, so an instant
  answer after a push may only mean nobody had looked. Ask what `main` holds
  through the API — the blob's sha against `git rev-parse HEAD:appcast.xml` —
  rather than pushing again. → [the CDN](docs/notes/releases.md#the-cdn)
- **Back up the EdDSA private key**, under the account `shellhand` in the login
  keychain, or every shipped app is stranded: nothing else can sign an update
  they will take. **Every Sparkle tool here takes `--account shellhand`**, and
  this Mac's keychain holds a second, unrelated EdDSA key under Sparkle's
  default account: called bare, `sign_update` signs with that one and
  `--verify` then rejects a perfectly good feed, which cost two readings
  before 0.6.0 went out. With the right account the signature verifies and
  re-signing reproduces it byte for byte, so **read a failure there as the
  account before reading it as the key** — and a `generate_appcast` run
  without it would sign with a key no shipped app accepts.
  → [the EdDSA key](docs/notes/releases.md#the-eddsa-key)
- **Nothing about updates runs in a Debug build.** Sparkle would offer a
  Debug build the newest release DMG and install it over itself. `start()`
  and `check()` return early and `canCheck` is false, so Check for Updates…
  greys out while developing rather than looking live and doing nothing.
- **The appcast is written from a folder**, so `release.sh` fetches past
  DMGs back first, and `generate_appcast` retires all but the newest few by
  itself, ordered by the integer build rather than the version string. Its
  "failed to move" warnings about `old_updates` are local housekeeping.
  → [the appcast](docs/notes/releases.md#the-appcast)
- **`Updates` deliberately does not bridge `canCheckForUpdates`.** Sparkle's
  own sample publishes it through Combine, which costs an `ObservableObject`
  in a codebase that is otherwise `@Observable` and a KVO callback that has to
  hop to the main actor to be legal under Swift 6 — all to grey the menu item
  out for the second a check is already running, which is harmless to ask
  twice. The menu reads it when it is built, which is often enough.
- **The updater starts a turn of the run loop late**, through
  `DispatchQueue.main.async` from `ShellhandApp.init()`, which runs too early
  in launching to check.
  → [the updater's start](docs/notes/releases.md#the-updaters-start)
- **notarytool's retry matches a failed transport by a wide pattern**,
  case-insensitively, and echoes what notarytool said: it words a timed-out
  upload more than one way, and matching one wording cost 0.0.5 a whole
  signed build. **A third wording cost 0.7.0 one on 2026-12-09**:
  `HTTPError(... NSURLErrorDomain Code=-1005 "The network connection was
  lost." ... LQM: moderate ...)`, which matched neither "timed out" nor
  "HTTPClientError" nor `connection (lost|refused|reset)` — "connection
  **was** lost" has a word in the middle. It gave up after one attempt and
  threw away a build whose app had already come back `Accepted`, leaving a
  0-byte stderr beside the app's zip and 872 bytes beside the DMG, which is
  how the two were told apart. **The pattern matches the error's domain
  now, not its wording**: every transport failure here arrives as a
  URL-loading error carrying `NSURLErrorDomain` or
  `kCFErrorDomainCFNetwork`, while a rejection of what is being shipped
  never does — that comes back as a submission that *succeeded*, with
  `"status": "Invalid"` in the JSON written beside the complaint. The old
  wordings stay behind the domains, since each has been seen for real, and
  both patterns were run against the saved stderr before and after: the old
  one does not match it and the new one matches on three tokens.
  → [notarytool's retries](docs/notes/releases.md#notarytools-retries)
- **No binary deltas**: they are named for build numbers the per-version URL
  rewrite cannot place. `--maximum-deltas 0` stops new ones; delete
  `build/updates/appcast.xml` to evict one, and keep the guard that catches an
  unplaced URL.
  → [deltas](docs/notes/releases.md#deltas)
- **A restored window title is not evidence of a connection**: AppKit brings an
  old session's title back for a moment. `pgrep -P <pid>` is — no `ssh` child,
  no connection.
  → [the restored title](docs/notes/driving.md#the-restored-title)
- **Sparkle's preferences share the bundle-id domain**, and this Mac sets
  `SUAutomaticallyUpdate`, so updates install here unasked; don't read this
  machine's update behaviour as the product's.
  → [Sparkle's preferences](docs/notes/releases.md#sparkles-preferences)
- **`auto_updates true` in the cask is doing a job.** The app updates itself
  past whatever version brew installed, so `brew list` goes on reporting its
  own record — 0.0.1 after the app has reached 0.0.2 — and brew correctly
  does not call it outdated. That is intended; don't "fix" the discrepancy.
- **The published history is one commit**, re-rooted when the repository
  went public; the 118 commits before it are the pre-reset bundle,
  `~/Projects/shellhand-history-9e19a70.bundle`, which `git clone` reads and
  nothing pushes. **Don't re-root a history anyone has pulled.**
  → [the history](docs/notes/cuts-and-sweeps.md#the-published-history)
- Commit messages are one line, no trailer. Don't push; that is the user's call
  each time.

## Where it stands

**This is cut back to an MVP.** Keys and credentials were built and have been
taken out again; the convention above says what went and what it costs. What
is left is the host list, the editor, tabs on real `ssh`, files over SFTP,
import and export — and, back at the owner's word, identities, passwords and
snippets.

**The newest of it is the group editor's jump host dialog** (2026-12-10),
reworked after Proxyman's "Add favorite app or domain": a title, a search
through the sidebar's own `matches`, a count on the header, the OS mark on
each row, and where the host is filed after its address. Reading it to
propose the change turned up a defect nobody had seen — the dialog told a
group that inherits a jump host that it connects to nothing — so the row
that opens it and the row inside it are now one pair of rules, held to
agreeing by the suite. Other… left the list for a band above the footer,
which is what takes the dialog's height out of play.

**It was photographed and then driven** (2026-12-11), and both found
something. The photograph found what no test can see a colour of: the
Other… placeholder drawn as a live `mailto:` link, Markdown having autolinked
a string literal — the convention above says what that is and what the cure
is. The drive is the arm in `window-check.sh`, on a group that inherits
beside one that does not, and it earns its place on a build where **all 1130
tests pass and the arm still fails**: the wiring from editor to dialog is
what no unit test reaches. **Both themes have been looked at**, the dark one
after two failed attempts and a probe that said why (the convention below).
Each is verified as the theme it claims by sampling the dialog's own ground
rather than by eye: light `rgb(255,255,255)`, dark `rgb(42,40,38)` — the two
earlier "dark" runs read white, so this is the difference between a dark
reading and a dark reading that passed. The 520 it opens at is still
arithmetic, and the arm covers what the dialog **says**, never Choose
writing the value.

**Before it was the host editor, reworked three times in one day**
(2026-12-10, after 0.10.0 went out, all at the owner's word). The third pass
is what the form looks like: **the fields are borderless with their words at
the trailing edge**, as macOS draws a grouped form now, which reverses a rule
of this project's own (`View.editorField()`, both editors); and the footer
**stops saying what is merely empty** — "A host needs an address." beside a
greyed Add and an empty row said nothing you could not see — keeping only
what is wrong, which `Validation.needs` is what tells apart.

The second
pass came from another app's connection editor: the two tabs became a
**sidebar** of two panes, Group and Tags joined Name and Connect to in the
first section, **What will run was taken out altogether** — the command is
Copy as ssh Command in a new **More** menu, which also holds Delete — and
**Test connection moved into the footer** beside it, with its answer on one
line and the detail behind an info button. Losing the pane takes the window
from 820 wide to 740, and the opening height from 770 to 700. The Name field
now proposes an **adjective-noun** name (`Core/Naming.swift`) and uses it if
you add a host without typing one. **None of that has been driven**: the
suite covers `Naming`, and the window itself wants `window-check.sh`.

**The first pass was the window itself**: that editor had outgrown the sheet. Its
measured 770 points need 786 of room and the default window gives 668, so in
its worst case — a jump host only ssh knows beside a key kept off `~/.ssh`,
both rows drawn two controls tall — General scrolled wherever it was opened,
against the standing rule that neither tab of either editor ever scrolls. It
is `HostEditorWindowController` now, one editor per record, opening at
740×650 after the two passes below — **and remembering no frame**, where the other four windows do: an autosaved
one would break the very rule this change is for, since shrinking the editor
once would leave every later open a scrolling form with the measurement still
true of the size it was measured at. The group editor stays a sheet, 629
fitting the 668 it has, and stays one at the owner's word the same day.
**The height that moved the host editor has since lapsed** — its form
measures 536 where it needed 770, the jump and startup rows having become
one-control buttons — so the question was put again on 2026-12-11 and
answered the same way for different reasons: two editors open at once for
Duplicate Host…, being opened from the SFTP window, and a footer holding
Test connection and Copy as ssh Command, none of which the group editor
has. The two are different shapes deliberately, not by oversight. The view is `HostEditorView`, since it is
not a sheet any more, and `ContentView` opens it through `openEditor` where it
held an `editing` state and a `.sheet`.

**Its check is driven since 2026-12-10, and the first run failed on the check
rather than on the app.** `window-check.sh`'s fit arm reads a window for the
host editor now — found as the front window that is neither the host window by
title nor one holding an outline, its name read back and asserted to be the
record's — and its scroll-area walk stopped depending on depth at the same
time, since what that walk was really for is excluding the ssh options editor
rather than counting levels. The ⌘N arm's `elsewhere` reading was counting
**sheets** on other windows, which a host editor opening as a window would not
have moved at all, so it counts windows too and says `same` rather than a
hard-coded nought. All three of the readings this said to distrust hold:
`holder 741x650 <web-1>`, `elsewhere=same (1)`, and the form fitting on both
panes. The run before them had been impossible rather than red — the shell it
was written in had no Accessibility grant, so every reading came back empty,
which is the "passing on silence" rule from the other side, and a copy of the
app was running besides.

**What the first real run found was two faults of the script's own.**
`arrowToAdvanced` pressed the arrow and returned the word "Advanced" without
reading the pane back, while the comment above it claimed the very check the
code left out — so `ADVANCED-NOT-TAKEN` could not fire for this editor at all.
And the one thing standing in for that premise was `SAME-PANE`, the two
readings differing, **which they cannot**: each editor is drawn at one height
for both panes, so the form's scroll area keeps its frame whichever pane is
shown, and a correct build reads `form 536 fits pane 569` twice over — the
group editor's sheet reads 484 twice the same way. It failed as the app's
defect. **The premise is the pane read back now**, by two reads either of
which settles it and both of which are printed: which row of the pane list is
selected, counted from 1, and the words under it. `SAME-PANE` is a note rather
than an assertion.

**Driven both ways on 2026-12-10.** With the arrow's key press taken out the
arm reads `ADVANCED-NOT-TAKEN SEGMENT-NOT-TAKEN <rows 1->1 words
General->General>`, which is the same run that says the retired guard could
never have told that case from a correct build: it printed its marker for
both. The first crafted run also caught the failure in the **catch-all**,
"could not read whether the host editor fits", because the marker was matched
with `is` where the switch now hands back the reading beside it — `starts
with`, and both arms name the reading they failed on. The suite is green at
1118, and the build is clean.

**Before that were the two manager windows** (2026-12-09, after 0.7.0 went
out), at the owner's word after reading Proxyman's. Identities came first:
its Key row is a pop-up of the keys actually in `~/.ssh` rather than a field
with a guess for a placeholder, and the list beside a detail pane became a
**table** of four columns whose `+` opens a dialog. Then its footer gained a
More menu and three keys — ⌘N, ⌘↩, ⌘⌫, named on a line above the row — and
**Snippets was made to match**, table and dialog and footer alike, with
plain ⌫ taken off both lists. Both editors' Key rows followed the pop-up, so
all three places that take a key path now offer the same one. **Both
editors were then re-measured against their worst case**, which that pop-up
and the jump pop-up before it had quietly broken: `window-check.sh` seeds a
jump host only ssh knows and a key off `~/.ssh` on every record now, and the
heights moved to 770 and 629 on what its fit arm read rather than by eye.
The dialog is what took the inline draft
away, and the debounce, the flush on close, the `−` that meant Discard here
and Delete there and the password belonging to a row with no id yet went with
it — a dialog has two answers and no middle, so none of those states exist to
get wrong. **Both went out in 0.8.0** (2026-12-09), with the editors'
heights measured against their worst case for the first time.

**Before that was a handful of Settings** (2026-12-09, below), which is what
0.7.0 carries. Before them came snippets (2026-12-07), at the owner's word, in
Termius' shape: a script kept by name, run in the session in front from
Terminal ▸ Run Snippet or pasted onto its prompt, and attached to a host or a
group as the one typed as soon as it connects — inherited as everything else
is, with `-` for a host that runs nothing under a group that runs something.
The manager is File ▸ Snippets…, a window like Identities. The hosts a
snippet remembered running on did not come back, nor Termius' snippet
packages, nor variables, which Termius does not have either.

**Both editors were reworked beside it** (2026-12-07), from Proxyman's
layout: a measured label column, so a grouped `Form` can no longer hand the
labels half the sheet; the host editor's command in a pane beside the form
instead of a box rationed along its foot, which took eight constants and a
`formRoom` dictionary out with it; **Test connection**, which answers whether
what has been typed would work rather than connecting; Identity back on a row
of its own; a jump-host pop-up that still takes a machine only ssh knows;
Duplicate Host… on ⇧⌘D; and a host logging in with a key **or** a password,
whose migration backfills every record whose only credential was a password.

**0.6.0 is what carries both** — fourteen commits, out on 2026-12-07.

**0.7.0 is Settings** (2026-12-09), four things the owner asked for after
reading another app's settings window. **Host keys** are listed in "Where
things are", which is the one path nobody could guess — they have lived
beside the host list rather than in `~/.ssh/known_hosts` since 0.4.0 and
nothing anywhere said so. **The scrollback is a choice**, 1,000 to 50,000,
where it was fixed at 10,000; a session takes the number once, when it is
made. **Show hidden files** is remembered rather than forgotten with the
window. And each pane has a **Restore Defaults** that removes only its own
keys — never `hostInspector` or `libraryLayout`, which are where a window
was left rather than anything chosen.

Three things that release taught, none of them about the features.
**Raising the window's height reached nobody** until the autosave name moved:
a saved frame is applied the moment `setFrameAutosaveName` is called, so
every copy that had opened Settings kept the old height and went on cutting
the sentence the new height was for. **A locale-formatted number drew
"10.000 lines" above a caption saying "10,000"** — nothing in this app is
localized, and that was visible only in a photograph. And **the window has
now been 757, 841 and 932 in one day**: a section costs General about 90pt,
and the next one added to it should split the pane rather than grow the
window a fourth time.

Two things in it are worth knowing before touching it. **The cut
implementation's startup snippet was a password given away**: it typed 400ms
after the session read as through, and "through" here is satisfied by an
answered host-key question and by a banner the far side prints *before*
authentication — so the script's first line could be handed to ssh's next
password prompt, in plain text, with the only trace a failure in that host's
auth log. It waits for a shell prompt now, which nothing prints before
authentication is done. And **the store never dropped the old tables**: a list
from 0.0.x still holds its snippets and its `startup` names, so v16 finds them
there and translates the names into ids rather than handing somebody their
scripts back with nothing attached to anything.

**Before that was a sweep over the window** (2026-12-06), at the owner's
word, and the first thing it did was take **syncing between Macs out**. It
was built on 2026-11-30 and shipped in 0.3.0 and 0.4.0: a file in a folder
they choose, or on one of their own hosts over SFTP, folded back in when it
changed. It was never proven between two actual Macs — nothing it did ever
crossed a network, an iCloud Drive or a git remote — and it is the one
feature in this app that can lose somebody's host list. Gone with it: the
fold, the watcher, the Settings pane, four test files, and `SFTPClient.put`.
Left behind: two columns nothing writes, because migrations are append-only,
and a parser that still reads a version 6 file so that anybody who did sync
can still import what they have. **The whole story is kept in
`docs/notes/syncing.md`** rather than deleted — read it before building this
again.

Three smaller things went with it, all of them things you can see. **Picking
a host no longer opens the inspector**, so closing it sticks; it is ⌥⌘I and
the toolbar button and nothing else, and the preference remembers it as it
always did. **A row's mark survives being picked**: All Hosts' glyph was
held to the accent colour, which is exactly what macOS fills a selected row
with, so it disappeared on the one row people pick most — and the pane's
folders and the plain server behind an unasked host went the same way, three
sites and one defect (`RowMark`). **Agent forwarding is a switch**, where it
was a menu of three; inheriting survives two positions because moving the
switch back to what inheriting gives goes back to inheriting
(`AgentForwarding`).

**Host keys being this app's own came before it** (2026-12-01): they are
recorded beside the list rather than in the `~/.ssh/known_hosts` your own
shell reads, seeded once from yours so nothing you already trust is asked
about again. It went out in 0.4.0 with the sidebar starting at All Hosts
(2026-12-04), and the convention above says what ssh had to be told by name
for a rotation to still be noticed.

**Identities and passwords are what came back**, at the owner's word: a named
user and key, pointed at from hosts and groups; then a password, kept in this
Mac's keychain — an identity's, and since 2026-11-08 a host's or a group's own,
inherited as the user is. **Where a forced askpass puts the host-key question
was measured first**, against macOS's own `sshd` under a pty, and it decided
the shape of both halves. With `SSH_ASKPASS_REQUIRE=force` the helper is
handed that question and the pty sees none of it, so `HostKey.swift` never
fires and a yes writes `known_hosts` with nobody having seen the fingerprint;
a helper that declines ends the connection rather than handing the question
back; and without `REQUIRE`, with a pty, the helper is never called at all. So
an **unattended** child forces it safely, having no pty — the SFTP window's —
while a **tab** types the password onto ssh's own prompt on the pty instead,
once, and never forces askpass. Password auth itself still cannot be held by
this suite, since it validates against the real system and `LocalSSHD` has no
test user to give a password to: the tab's typing is held against a terminal
fed by hand, and the real thing is proved by hand.
→ [a forced askpass](docs/notes/terminal.md#where-a-forced-askpass-puts-the-host-key-question)

The engine behind it is Swift. The terminal takes a palette — five ship, and
the config can add more. A fresh install lands on a welcome that counts the
machines in `~/.ssh/config` and offers them, a CSV, or a YAML file. Hosts are
filed by dragging them onto a group, and found by tag as well as by name —
several tags at once, narrowing. A group can set the terminal's colours for
everything beneath it, so production need not look like staging, and passes
down the user, the key, a password, the jump host and an identity to
everything under it;
an identity is a login written once, so rotating a key is one edit rather than
one per host. Transfers
queue rather than all starting at once, a couple at a time, with the rest
shown waiting their turn, and carrying a file onto one already there asks
first.

A host that takes only a password connects in a tab, where ssh asks on the pty
and a stored one — the host's own, its group's or its identity's — is typed
there once, the person typing it if it is turned down; and **in the SFTP window
too**, where the app is run as ssh's own askpass helper to hand it over. That
is the capability the MVP cut took away, back. What a stored password does
**not** get past is a host key this Mac has never seen: the question comes
before authentication, a tab puts it to the person with the app's own dialog,
and there is nowhere to put a fingerprint in a window with no terminal, so
`Places.trouble` sends you to a tab once first.

It has an icon: a shell prompt, chevron and block cursor, as an Icon Composer
bundle that macOS composites into the Tahoe squircle. `docs/app-icon.md` has
the directions that lost and why this one did not.

Release packaging is built: `scripts/release.sh` takes it from `xcodebuild`
to a notarized, stapled DMG, a signed appcast and an updated cask, and the app
checks for its own updates through Sparkle. Hopmeter's `scripts/release.sh` in
`~/Projects/nettoolbox` was the model, and most of what is worth knowing about
it is in the conventions above.

**0.0.1 through 0.11.0 are out**, each tagged at the commit its DMG was built
from, with the appcast on `main` and the cask in `cuonggt/homebrew-tap`, whose
clone on this Mac is Homebrew's own, under `/opt/homebrew/Library/Taps`:
fast-forward it before copying a cask in — it was two versions behind when
0.4.0 went out, and two behind again at 0.6.0, still naming 0.3.0, where
copying over it would have clobbered both the commits it had missed. **At
0.7.0 it was level with its remote**, so the fast-forward found nothing to
do — which is what the check is for, not a reason to stop making it. **And level is read
off a ref that can be as stale as the clone**: on 2026-12-09 that clone sat
at "Update the shellhand cask to 0.5.0" with `git status` showing no
divergence, which was taken here for the tap being two versions behind —
wrong, since one `git pull --ff-only` fast-forwarded it through 0.6.0 to
0.7.0 and the tap's history holds every release from 0.3.0 on. **An
unfetched clone agrees with itself**, so fetch before reading either its
branch or its cask, and do not conclude anything about what the tap serves
from a clone nobody has fetched.
**Both were there for 0.11.0**, the notary profile answering at the step
that needs it after a dry run from here could not check it at all — the
only way to is the tool this Mac's hook blocks, so `--skip-notarize` proves
everything *except* that one thing, and the real run is where it is learned.
**0.11.0 shipped a warning, and it is fixed since** (2026-12-11):
`TagField.swift`'s box read `Self.borderedBaseline` **inside** its
`alignmentGuide` closure, which is `Sendable`, so a main-actor property was
being read from one. It had shipped in 0.9.0, 0.10.0 and 0.11.0, that file
being untouched since the 0.8.0 walk. **The cure was already in the same
file, two lines up**: `fieldBaseline` was hoisted into a `let` in `body`
with a comment saying why, and the box's was left behind — one of two fixed,
and the warning went on being printed by the line nobody had looked at.
Both are hoisted now, and the closures capture a `CGFloat`, which is
`Sendable`. **The layout cannot move**: the same `static let` is read, one
scope out, so the guide returns the identical number.
**Watched both ways**, since "no warnings" is the shape that passes on
silence: without the fix the Debug build prints it **twice**, with it
**none**. It had only ever been seen in the Release build, because the
Debug ones were incremental and never recompiled that file — which is why
a warning can hide for three releases.
**What made it look worse than it is**: xcodebuild wraps a warning-only
compile in `error: the following command failed with exit code 0 but
produced no further output`, which reads as a failed build and is not one;
both the dry run and the real run went straight on to a signed universal
binary. **Only three `alignmentGuide` closures exist in the app** and the
other two read captured locals, so the sweep is done rather than owed.
**Check both release credentials before a release rather than reading a line
here saying they are there**: each has gone missing from this Mac's login
keychain once, the EdDSA key between 0.2.0 and 0.3.0 and the notary
profile `Shellhand` before 0.4.0, where it stopped the run at notarization
after the build, the signing and the checks had all passed. Both were there
for 0.5.0 and the run went straight through, and for 0.7.0 — where the run
failed anyway, at the upload rather than the credentials. **Read a failure
there off the files the script leaves beside the DMG**: 0 bytes of stderr
next to the app's zip and 872 next to the DMG said the app had been
`Accepted` and only the second submission dropped, which rules the profile
out in one look, where the failure's own message offers it as a
possibility. Neither is
visible until the step that needs it. Only the key is irrecoverable —
without it every shipped app is stranded, so it is also backed up off this
disk — while the profile is re-stored with an Apple ID and an app-specific
password, which the owner must do themselves. Release notes live at
`docs/release-notes/<version>.md` — write one per version or the update
window comes up blank. **Updating is proven end to end**, the dialog a new
user meets included. Every release is checked the same way before and after
publishing: hash a download as it streams, compare a release page's notes
as JSON, and fetch the tag `gh release create` made before comparing the
release's target to it. A DMG that grew more than its changes explain is
mounted beside the last one and compared file by file before it goes out.
**The run itself is the owner's to start, not the assistant's.** An
account-level `PreToolUse` hook on this Mac blocks any shell command naming
Apple's notary tool, reading it as an App Store submission — which for a
Developer ID app it is not, notarization being Gatekeeper's own scan, but
the hook cannot tell and a safety hook is not something to switch off.
`--skip-notarize` proves everything up to that point from here; the real run
goes in a terminal, where no hook applies, and everything after it — the
release, the feed, the cask, the tap and the checks — comes back here.
Don't predict when a release will reach an installed copy, and never
trigger Check for Updates from here.
→ [every release](docs/notes/releases.md#every-release)

**The README's picture is `scripts/readme-picture.sh`**: a scratch copy on a
host list of its own, ssh's config kept out by `XCTestSessionIdentifier`, the
window sized to 1220×798 points and photographed alone with `screencapture -l`
on a real CoreGraphics window number. It presses the list/grid switch rather
than trusting `libraryLayout`, and clicks the breadcrumb's All Hosts after
picking db-01, since a group picked in the sidebar is gone to. **It takes the
screen for a minute and the lock will end a run that began unlocked**, so run
it when the Mac is free. The site's images are remade from it afterwards
(`swift tools/site-images.swift <icon-preview dir>`); the three icon files
come out a few bytes different with nothing changed, so keep those out of the
commit.
→ [how it is taken](docs/notes/driving.md#taking-the-readmes-picture)

**Installing from the tap needs `brew trust` first.** Since Homebrew 7 a cask
from a tap outside Homebrew's own must be trusted once before it will load,
because casks can carry install scripts. This one carries none, but the gate
applies anyway, so the README spells the step out rather than letting an
install fail with an error that reads like the cask is broken.

# Syncing: how the file and the fold came to be what they are

> **Syncing was taken out of Shellhand on 2026-12-06**, at the owner's word.
> It shipped in 0.3.0 and 0.4.0 and is gone from the app: `Core/Syncing.swift`,
> `Model/SyncFile.swift`, the Settings pane, four test files and
> `SFTPClient.put`, which existed to write that one small file. What stayed is
> schema — the `revised` column and the `deletions` table, written by nothing,
> because migrations here are append-only — and a parser that still reads a
> version 6 file, so that anybody who did sync can still import what they have.
>
> **This page is kept whole on purpose.** None of it stopped being true: the
> fold's rules, the traps the tests found, and the two days it took to learn
> that a pointer is not an id are the same traps anybody rebuilding this would
> meet. The one thing it never had is the thing that decided its removal — it
> was never run between two actual Macs, so nothing here ever crossed a
> network, an iCloud Drive or a git remote. Read this before building it
> again. Names in it are names of code that no longer exists.

Moved here word for word from `CLAUDE.md`, which keeps each rule in a line or
three and links to the story it came from. Where a story says "above" or
"below", it names a rule that stayed in `CLAUDE.md`.

## A file, not a server

Sync was asked for as "sync data between machines", which has at least three
readings, and three plans that share almost no code. What was weighed:

- **A replace-mode import.** Export, commit, pull, import on the other Mac,
  with the import allowed to delete and to blank for once. Days of work, and
  honestly most of the value for two Macs used one at a time. Its cost is that
  a rename still lands as a delete and an addition, and whoever imports last
  wins the whole list rather than record by record.
- **A file the app watches** — what was built.
- **CloudKit.** Ruled out, and not on effort: it needs an iCloud container in
  the provisioning profile, so anybody who builds this from source gets an app
  that cannot sync. In a GPL app shipped as source *and* as a notarized DMG
  that splits the product in two.
- **A server of this project's own.** Against everything else here: the README
  promises nothing to configure and no server, and the app drives the `ssh`
  already on the Mac.

So: Shellhand writes `shellhand-sync.yml` into a folder the user picks and
folds it back in when it changes. **Which folder is their business** — iCloud
Drive, Dropbox, Syncthing, a git repository. The app has no opinion and no
account.

Syncing **through a host over SFTP** is the obvious next one, since the app
already speaks SFTP to the user's own machines, and it needs everything here
first. It is a phase, not an alternative.

## What already existed, and the one thing that blocked it

Half of sync was already built. `Portable.export` writes the whole list as
YAML, `Portable.merge` folds a document into a store keeping ids so nothing
hanging off a record is orphaned, and `ImportPlan` previews exactly what the
apply will do. Put that file in a dotfiles repository and a list already
travelled.

What blocked it is one paragraph in `Core/Merge.swift`, and it is there on
purpose: **the merge contains no deletion and no blanking.** Its own comment
says why — it is what lets an ssh config be imported twice without the second
pass wiping a user or a tag added here in between. For sync that rule is
exactly wrong. Import one Mac's file on the other and a host deleted there
stays here, a field cleared there keeps its old value, and a host renamed
there arrives as a **second** host, since matching is by name.

So the additive merge was left alone and the fold was written beside it,
`Core/Syncing.swift`, as a second mode rather than a change to the first.
Both land through `Store.apply`, so one transaction writes an import and a
fold alike.

## Matched by id, which an export refuses to carry

The export names records rather than carrying ids, deliberately: *"an id means
nothing outside the store that minted it"*, and a file meant for a dotfiles
repository should read as the list rather than as bookkeeping. That is still
true of the export, and it is why **the sync file is a different file**:
version 6, with an `id` and a `revised` stamp on every record and a `deleted`
section, written by the same writer behind one flag.

Matching by name cannot tell a rename from a delete-and-add, and that is the
whole of why the ids are there. The cost is stated plainly: **a version 6 file
will not import into any copy of Shellhand before sync**, because the parser
refuses a key it cannot account for. File ▸ Export… goes on writing 5 or
below.

Three readings were considered for the first fold, when two Macs that each
built a list of their own have no ids in common:

1. **Keep local ids and translate** through a mapping table. No id ever
   changes, so the keychain is safe — but every read and write translates, for
   ever, with its own staleness bugs.
2. **Keep local ids and write them out.** Not convergent: each Mac hands its
   own ids back and the file's ids ping-pong on every write, for ever.
3. **The file's id wins, once.** Converges in one round, keeps one id space,
   and costs a one-time rewrite.

The third was taken. A record whose id is unknown here but whose **name**
matches exactly one local record — whose own id is not in the file either —
is the same record, and the local one is rewritten to the file's id
(`Syncing.Adoption`). Only once: after that the two agree.

Two guards on that match, both deliberate. Two local hosts called `web` cannot
say which the file means, so neither is adopted. And a local id that the file
*also* lists is a record of its own, so the name match must not claim it.

## The stamp means "somebody changed it"

`revised` is whole seconds since 1970 on every host, group and identity, and
`Store.save` sets it — but **only where somebody really changed something**
(`Syncing.edited`).

The trap is `learnOS`. Asking a host what system it runs saves the host again,
once a day, and a stamp on that would make every host look edited every day:
it would win every fold and rewrite the file each morning for nothing. So
`os`, `osSeen` and `osName` are left out of what counts as an edit, and a
record arriving from the file keeps whatever this Mac learned rather than
taking the other Mac's answers.

Seconds rather than a `Double` like `osSeen`: it goes into YAML, where a float
is a formatting question nobody needs, and two edits inside one second on two
Macs is not a case worth a decimal point.

**A tie goes to the file.** That is not arbitrary and it is not "last writer
wins" sloppiness — with seconds' resolution a tie happens, and "keep mine" on
both sides never converges, because each Mac hands its own copy back and the
file flips between them for ever. Taking the file's copy settles it in one
round, and where the two are the same record it changes nothing.

**A later stamp is itself worth writing**, even where the content reads the
same. Taking the content alone would leave this Mac's older stamp behind, the
next write would hand it back, and the two would trade stamps for ever with
nothing changing.

## Deletions need a tombstone, and must not beat a later edit

Without one, a record somebody deleted and a record the far Mac has never
heard of are the same thing — absent from the file — and the far Mac hands it
straight back as something new. So `deleteHost`, `deleteGroup` and
`deleteIdentity` write a row into `deletions` in the transaction they already
use, and the sync file carries them.

A tombstone **does not beat a later edit**: a record changed after the
deletion's stamp comes back, and the tombstone is dropped. Otherwise the last
word would go to whoever deleted rather than whoever acted last.

The deletions that re-file rather than delete need their own care.
`deleteGroup` hands what was under it to the group above and `deleteIdentity`
clears every pointer, and **each row that moves is an edit of its own**,
stamped so the re-filing crosses with the deletion. A Mac told only that the
group is gone would leave its hosts pointing at nothing.

Tombstones the file carries and this Mac has not got are kept
(`Plan.remember`), so the next write passes them on to a third Mac that has
not folded yet.

## Nothing about a password travels, not even that there is one

This was the one rule the first plan proposed relaxing, and relaxing it was
wrong.

The idea was that the sync file could carry the bare fact — `password: kept` —
so the far Mac's editor could say "this host keeps a password on another Mac,
type it in here". But `hasPassword` is exactly what the resolver reads to say
whose password reaches a host *without a keychain read per row*, and the rule
everything that writes one keeps is that **the list never claims a password
the keychain refused**. A `true` arriving from another Mac is a claim this
Mac's keychain cannot back: a tab would think it had one to type and an sftp
child would wait for one the helper cannot give.

So the flag is local, like `os`. A record taken from the file keeps the flag
this Mac already had, and `Syncing.edited` leaves it out — which makes typing
a password in a purely local change: no stamp, and no file written.

The one place a password does move is an **adoption**, because a host's,
a group's and an identity's are filed under the record's **id**
(`Keychain.account`). The item is moved before the row, keychain first as
everywhere else, and a move that fails clears the flag rather than leaving the
list claiming a password nothing can read.

## The bug the tests found: a pointer is not an id

`settle` is the pass that leaves nothing pointing at a record that will not be
there — the care `deleteGroup` and `deleteIdentity` take inside their own
transactions, taken across a fold, which writes and deletes at once.

It worked out what the list would hold once the plan was applied, and it
rewrote each record's **own** id through the adoption map. It did not rewrite
the pointers *at* an adopted record. So a host filed in Production, whose
group had just been adopted to the file's id, still named the **old** group id
— which `settle` then read as dangling and cleared, writing a host filed
nowhere over the row `Store.apply` had just put right.

`Syncing.adopting` now rewrites the whole snapshot, pointers included, the
same rewrites `Store.apply`'s SQL makes. What `settle` is measured against has
to be the list that will really be there, not the one that is there now.

Two things made this findable. The test that caught it has the **file's copies
older than this Mac's**, so nothing of the file's content is written and the
ids move on their own — the case where the adoption SQL is the only thing
putting the pointers right. And a first attempt used stamps like `9_000`,
which read as 1970 and lost to everything a real store writes, so two tests
passed for the wrong reason until the stamps were made real epoch seconds.
**A sync test whose stamps are not real seconds is testing 1970.**

## The loop guard, where two Macs can build a loop neither has

Every walk over the group tree carries a guard because a group that became its
own ancestor hangs the window. A fold is the one place a loop can appear that
neither Mac holds: move A under B here, B under A there, and the file plus the
list make a cycle. `settle` checks the tree as it will stand and refuses the
whole fold.

## Watching the folder, not the file

Whatever syncs the folder usually lands a new copy by **renaming** it into
place, which a descriptor on the old file sees as a delete and then never
hears from again. A descriptor on the **folder** outlives every one of those.

`O_EVTONLY | O_CLOEXEC`, like the store's own watcher: this is held for the
app's whole life, and SwiftTerm forks without closing anything, so every
terminal's `ssh` would otherwise carry a descriptor on the sync folder.

The loop guard is **the text itself**. Writing the file wakes our own watcher,
and folding what we just wrote would write again. `lastSeen` holds the file as
this Mac last read or wrote it, and nothing is folded or written where the
text is the same. The store's own watcher closes that window with 400
milliseconds of `ignoringChanges`, which is a guess that happens to hold;
comparing the text is exact.

A fold writes to the store, and **writing to the store while a list is drawing
crashes the table view reading it**. The debounce is what keeps a fold off the
frame that asked for it: 500 milliseconds after the last event in a flurry.

## The first fold is the one that asks

After that, a fold is as quiet as the store's own watcher. But two lists built
apart meet exactly once, and that is the moment a host can be lost — so
choosing a folder that already has a file, on a Mac that already has a list,
runs the fold as a dry run and puts what it would do in the Settings pane,
naming what this Mac would lose, before anything happens. Nothing there yet,
or nothing here yet, means nothing to lose and nothing worth stopping for.

The preview is the plan, not a second implementation that predicts it — the
rule the import sheet already set.

## The preference is never written by a test run

`UserDefaults` is keyed by the bundle id rather than by `--db`, so a run that
persisted the folder would set the user's own choice, and one that read it
would fold **the user's own sync file into a scratch store**. The folder and
the "has folded once" flag are held in memory and persisted only outside a
test run, so the suite can still drive a folder of its own. Checked after the
run, as the store's modification time is: neither key exists in the real
domain.

## What driving the window found

The one end-to-end check gained a Sync section, and getting it to say
something true took five runs. Each finding is here because none of them is
specific to sync.

**`--db` would have written a drive's hosts into the real sync file.**
`window-check.sh` launches a **real** app, not one under XCTest, so
`TestRun.active` is false and `UserDefaults` is the user's own domain. A
scratch copy would have read the folder chosen for the real list, folded the
user's sync file into its seeded store, and written that store straight back
out. The guard is one line — the preference is read and written only when
`dbPath == Store.defaultPath` — and it closes the same hole for anybody who
runs the app with `--db` for any reason. Checked after the run: the key does
not exist in the real domain.

**`titled` and `bottom` are kept words.** `set titled to name of w` is read
as setting a property of the process, and the run dies with "Can't set titled
of process"; `set bottom to …` is an assignment to a constant. The first gets
through `osacompile` and fails at run time, the second fails at compile.
Compiling a helper first is necessary and not sufficient.

**A Settings pane cannot be read for fit the way an editor can.** The editors'
rule — a form fits when its own scroll area has no scroll bar — rests on the
form being an `AXScrollArea` two levels inside a sheet. Walked to depth 14
there is **no** `AXScrollArea` anywhere in the Settings window.

**And geometry is no way round it.** `position` and `size` do not resolve
through a recursive walk: a reference gathered across levels of `repeat with
child in UI elements of el` becomes a specifier whose `size` is itself a
list, and the read either dies with "Can't make item 1 of size of item 1 of
every UI element of … into type specifier" or, inside a `try`, answers
nothing. `value of el` is fine at any depth, which is why dumping the words
works and measuring them does not.

That last one produced the worst kind of failure, and it is the lesson worth
keeping. The first geometric version walked for the lowest static text, found
none, and reported `0` — which came out as the pane ending **872pt above the
foot of a 757pt window**, and the check passed. A number that cannot be true
passing a comparison is exactly the shape of grepping for `Executed 0 tests`
and reading an empty run as green. The version that replaced it fails when it
finds nothing; the version that shipped asks a different question altogether.

**So the pane's height is read by photographing it**, `screencapture -l` on a
real CoreGraphics window number, the way the README's picture is taken. The
Sync pane ends about 300pt above the window's foot — slack every pane but the
tallest has, since Settings is sized to General. What the script asserts
instead is what it can: the sidebar arrow reaches Sync (the window retitles,
which is also the proof the selection reached the app), the pane comes up
**off** whatever the user has chosen, and it says no password travels.

**A button's name is not readable.** System Events hands back `missing value`
for every SwiftUI button in the pane, so the check recognises it by a static
text instead — the rule this repository already had about accessibility names,
met again from the other side.

## Two Macs over one folder, for real

Everything up to here is held by rules and by a store: the fold with no disk
at all, and the store's side calling `fold()` and `write()` itself. Neither
says the two ever **talk** — that a change on one Mac wakes the other without
anybody asking it to. A documented capability with nothing calling it reads
as working code, which is the trap `FilesModel.close()` and `withAliases`
both sat in, so `Tests/SyncFileTests.swift` stands up two stores and two
`SyncFile`s over one real folder and touches only one of them.

A host added, renamed and deleted on the first reaches the second each time,
because the file changed and the watcher noticed. The rename is the one worth
having: by name it is a deletion and an addition at once, and without the ids
the far Mac would end with two hosts.

The second test is the loop guard end to end. Each Mac's own write wakes its
own watcher, and two Macs whose files differ by a byte would hand the file
back and forth for as long as the app is open — folding, rewriting, folding.
So the file is read twice with three seconds between: once the two agree, it
has to stop changing. Five runs out of five, about 7.8 seconds each.

Polling is what this suite otherwise avoids, and here there is no choice: a
file-system event has no continuation to hang off, and its arriving is the
thing being tested. The deadline is what keeps a failure a failure rather
than a hang, with `.timeLimit(.minutes(1))` over the suite in case the guard
ever does spin.

Writing it found one more thing. `start()` returned at once and did its work
in a `Task`, which left a window between folding and watching where the other
Mac's write was simply missed — until whatever changed the file next. It is
awaited now, and the watcher is up before it returns; the window's own
`.task` is async anyway, so nothing was bought by not waiting.

**What none of this proves is two actual Macs.** Nothing here has crossed a
network, an iCloud Drive or a git remote. The latency, and the half-written
file a real sync service leaves while it lands a new copy, are still theory —
`fold` says a broken file rather than dropping it, and that is the path to
watch first.

## Through a host, which was always the next one

The folder is somebody else's software doing the carrying. The other way was
named from the start and built after: the file lives on **one of your own
machines**, over the SFTP this app already speaks. No third party at all,
and nothing new below `Core` — `SFTPClient` already had `openFile`, `read`,
`write`, `rename` and `mkdir`, and `Core.osOf` was already the pattern for a
connection of its own opened for one small file, with a `fixed:` seam the
suite reaches through.

**A folder is watched; a host is asked.** There is nothing to watch on a host
short of a connection held open or a timer, and a list that changes a few
times a day earns neither. So a host is read when the app opens, when the
list changes here, when Sync Now is pressed, and when this Mac is come back
to — that last one floored at five minutes, because switching apps happens
all day and a connection each time would be a connection all day.

**The file is written beside its name and moved onto it.** The other Mac may
be reading while this is being written, and a file half replaced is broken
YAML. Writing in place leaves a window as long as the upload; a rename is the
far end's own, a system call wide. The name has to be taken away first, since
SFTP 3 has no rename that replaces — OpenSSH refuses `SSH_FXP_RENAME` onto a
path that exists, and the extension that would not is not on every server.
Whatever goes wrong, the `.new` beside it is cleared up: litter on somebody's
home directory is theirs to work out.

`~` is expanded here rather than handed over. It is the **shell's** doing and
an sftp subsystem has no shell, so a path beginning `~/` would reach a folder
of that name — the kind of thing somebody finds months later.

### The bug this half had, which the test found at once

**The host you sync through is usually in the list you are syncing.** It is
one of your machines; of course it is in there. So the first fold — the one
that matches by name and takes the file's id — can hand that host the *other*
Mac's id, after which the sync is pointed at a record that no longer exists
and every sync from then on fails with the host no longer in the list.

The test caught it on its first run, because the two Macs in it both hold the
machine they sync through. `SyncFile.fold` now reads the adoption and follows
it. It is worth noticing that nothing about the fold was wrong: the adoption
did exactly what it should, and what was missed was a pointer kept somewhere
the fold does not know about — the same shape as `settle` rewriting ids and
not the pointers at them, one layer further out.

### What the suite had to give up to test it

`LocalSSHD` runs its sftp subsystem with `-R`, read-only, on purpose: the
session starts in the real home directory with no jail round it, so a stray
path in a test should fail rather than write. Testing a write needs that off,
so it is now a `writable:` on the harness, off by default and awkward to ask
for. The suite that turns it on owes every path being absolute and under
`TestScratch` — the rule `SFTPRealServerTests` already keeps, met from the
writing side.

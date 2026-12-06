# The suite: how its rules were found

Moved here word for word from `CLAUDE.md`, which keeps each rule in a line or
three and links to the story it came from. They stand in the order they stood
there, so "above" and "below" mean in this file, unless a story names a rule
that stayed in `CLAUDE.md`.

## The suite's harnesses

That matters because of what it replaces. Three shell harnesses once covered
this — the terminal on a real pty, the window from store to sidebar, SFTP
against a loopback server — and went with the loopback servers and the flags
the app published for them. They are in the pre-reset bundle, 532 lines across
six files, and restoring one costs three things the code size does not show: a
**Go toolchain** as a prerequisite (`spike/go.mod` wants Go 1.26 with
`creack/pty`, `gliderlabs/ssh` and `pkg/sftp`); flags that are gone
(`--seed`, `--selftest`, `--uicheck`, `--scratch`, `--hold`, `--ssh-key`,
`--ssh-port` — though `--db` and `--config` are **still** accepted); and, for
the window one, features that no longer exist, since it logs in with a
password, exercises copy-id and drives snippets. Worst of all, `--uicheck` was
not external driving at all: the app checked **itself** and wrote a JSON
report, so restoring it means test-only code back inside the shipping binary.
Driving from outside costs the app nothing, which is why this is the shape to
extend rather than the bundle.

A **local shell on a real pty** is covered too: it opens one and asks the
shell itself where it started. **SFTP against a real server is covered now**,
and without the Go server this paragraph used to call the honest answer:
`/usr/libexec/sftp-server` is the binary `sshd` execs at the far end of every
`ssh -s sftp`, it speaks the protocol on stdin and stdout, and
`SFTPClient.speaking(to:from:)` was already the seam for exactly that — no
toolchain, no network, no keys, no `sshd`. **And `ssh` itself is covered
now**, in `Tests/SSHTransportTests.swift`, without the bundle's Go server:
macOS's own `/usr/sbin/sshd` runs as you, not root, on `127.0.0.1` and a free
port, with keys made for each test in `TestScratch`. Each test gets a server of
its own, read-only, for as long as it runs. It drives the real
`SFTPClient.connect` — the argv `SSHArgs` builds, `ssh -s sftp`, `begin` — and
covers what that path does for real: a session that lists and downloads
600 KB byte for byte; a key the server will not take, which comes back as
ssh's own *"Permission denied"* through the stderr branch that once had to let
the client go first; an unknown host key refused with *"Host key verification
failed"* and nothing written; and a jump host gone **through**, proven by two
logins in `sshd`'s own log where a bypass would show one. It needs nothing
switched on — Remote Login stays off, since this is a server of its own, and
the firewall cannot prompt for Apple's signed `sshd`. One line in its log looks
alarming and is not: *"BSM audit: setaudit_addr failed"* is a non-root process
refused an audit session, and the login goes through regardless.
**Every connection is kept off its user's own `~/.ssh`, and that is most of
the care the suite takes.** `connect(_:fixed:)` takes extra settings nothing
may override; the app passes none, and the suite passes `LocalSSHD.isolation`:
`-F /dev/null`, so `~/.ssh/config` and every `Host *` in it — a
`ProxyCommand`, a `ControlMaster`, a `Match exec` that runs a program — is
never read; `UserKnownHostsFile` in scratch with `GlobalKnownHostsFile` off;
`StrictHostKeyChecking=yes` and `UpdateHostKeys=no`, so a broken isolation
fails at the door instead of writing a key anywhere; `IdentityAgent=none` and
`IdentitiesOnly`; and control sockets off. The app names a `known_hosts` of
its own now (`KnownHosts.options`), and the isolation still wins: the app's
goes in after a host's own settings while the isolation leads as `fixed`, and
ssh keeps the first value it is given. `LocalSSHD.session` takes a `fixed:` of
its own for a test that needs a setting the isolation does not offer —
`accept-new`, so that a key can be written down at all, which is how
`KnownHostsTests` asks a real `ssh` which file it writes. Because `fixed`
leads every hop, the jump's own `ssh` gets all of it too — and the jump test
passing **proves it did**, since the hop could only have verified the server
against the scratch known_hosts: the real one has never heard of that port or
that key.
**Two settings are left out on purpose.** `fixed` leads, so `ProxyCommand=none`
would beat the very `ProxyCommand` that `SSHArgs` spells a jump with, and
`ClearAllForwardings` could take the hop's `-W` with it; `-F /dev/null`
already keeps out every forward a config holds.
**Checked from outside the suite, not only from inside it:** `~/.ssh/known_hosts`
had the same size and modification time before and after a full run with
`SSHArgsTests` changing the global options alongside, and `~/.ssh` gained and
lost nothing — the last test checks the same, every run. And checked the way
round that matters **without touching `~/.ssh`**: stripping the isolation to
show it matters would have made `ssh` read your files, which is the one thing
this suite promises not to do, so the check made `SSHArgs` skip the hop
instead — and the jump test failed with *"sshd let somebody in 1 times"*.
**One gap this turned up, closed since:** the test host sent the *store* to a
scratch path under XCTest but still read the **real** Shellhand config,
`~/Library/Application Support/Shellhand/config.yaml`, whose ssh options become
every connection's global options. There was no such file, so it was harmless
that day; a config with a `ProxyCommand` in it would have reached every
non-jump connection this suite makes, since `isolation` cannot set that keyword
without breaking jumps. `LaunchOptions` sends the config to scratch now, the
way it sends the store — see the note on the test bundle being hosted.
**And the terminal over real `ssh` is covered too**, in
`Tests/TerminalOverSSHTests.swift`, against the same server running a forced
command — it says it is ready, once, and waits — so nothing of yours runs
interactively, and logging in quietly, with no last-login line and no message
of the day, so the screen holds exactly what the test chose. A real login
reaches connected; a refused one **never reads as connected, even for a
tick** — 0.0.5's blank-screen promise held against the thing it was for, ssh
sending its own complaints to `-E` so the screen stays blank; OpenSSH's own
host-key question is seen with its fingerprint; and answering it both ways is
checked, the key landing in scratch on a yes and nowhere on a no. **Its first
run found a real bug**, recorded beside the wrapped-question one.

## A test that cannot fail

Asked, after the three in `window-check.sh`, whether the Swift suite had any
of the same — tests that pass whatever the code does. 992 tests in 99
suites, swept mechanically rather than read, which is the only way a number
that size is honest.

What came back first was reassuring, and worth recording as the baseline:

- **Nothing lacks a failure mechanism.** Three tests hold no `#expect` or
  `#require` at all — `KeychainTests.forgettingNothing`,
  `KnownHostsTests.knownIsEnough`, `SFTPChurnTests.manyAtOnce` — and all
  three are sound: the first two fail by throwing, which is the assertion,
  and the third records an `Issue`.
- **No test hides its assertions behind an `if`.** Not one of the 992 has
  every assertion inside a conditional, which is the shape that passes when
  the condition is false.
- Twenty keep every assertion inside a loop, but sixteen iterate a literal
  array, which cannot be empty. The four that iterate real collections —
  `Themes.builtIn`, `Themes.names`, `Config.example`, `OnFill.grounds` —
  each have the collection's non-emptiness pinned by a **sibling** in the
  same suite: empty `Themes.builtIn` fails `lookup()`, which asks
  `Themes.named("Nord")?.name == "Nord"` and gets nil; an empty
  `Config.example` fails the test above it, which parses it and compares
  what came out.
- Every `try?` is a sleep, a cleanup, or a helper handing back a sentinel.

So the suite is built the right way round, and `ThemeTests.namesAreDistinct`
is the one to keep in mind for the shape rather than the defect:
`Set(names).count == names.count` is `0 == 0` over nothing. It is covered,
but it is covered by accident of another test existing.

**Four were not covered.** One shape, four instances: a **negative**
assertion over something real machinery produced, with nothing pinning that
the machinery produced anything.

```swift
@Test("the export carries no password, nor that there is one")
func exportKeepsItOut() throws {
    …
    let records = text.split(separator: "\n").filter { !$0.hasPrefix("#") }
    #expect(!records.contains { $0.lowercased().contains("password") })
}
```

An export that wrote no host and no group carries no password either, and
satisfies that line while saying nothing about the rule. This is the one
that mattered: "nothing about a password travels, not even that there is
one" is a security property of this app, and its test passed over an empty
file. `IdentityFileTests.keyKindIsNotWritten` is the same and worse: both its
assertions hold for an export that wrote no identity — nothing contains
`kind:`, and `identities.first?.kind == nil` is nil comparing equal to nil
— and a key identity is precisely the kind that writes no `kind:`, so it is
the one an export could drop in silence. `KnownHostsTests.configSaysWhere`
makes two `contains` over an argv it never checks was built.

`ThemeInheritanceTests.absent` is where the control corrected the reading,
and the correction is the rule worth having: only its first line was
vacuous. `first?.theme == ""` **fails** on an empty list, because the chain
is nil and nil is not the empty string. So

```
#expect(foo?.bar == nil)   passes when foo is nil   — vacuous
#expect(foo?.bar == "")    fails  when foo is nil   — sound
```

which is why a sweep for `?.` beside `== nil` is the right grep and a sweep
for `?.` alone is not. It was written here the wrong way round first, and
breaking the export is what said so.

Each now names its premise first, so the negative means something.

**Measured, and the measurement is unusually clean**, because the old
assertions are still in these tests beside the new ones. With
`Portable.export` stubbed to write no records at all, the run says:

```
Test "a key identity does not write its kind" recorded an issue: read.count == 1
Test "a key identity does not write its kind" recorded an issue: read.first?.name == "deploy"
Test "the export carries no password"        recorded an issue: records.contains { $0.contains("db-01") }
Test "the export carries no password"        recorded an issue: records.contains { $0.contains("Production") }
```

Four issues, all of them the new lines. `!text.contains("kind:")`,
`read.first?.kind == nil` and `!records.contains { … "password" }` recorded
nothing — they passed, against an export writing nothing whatsoever. Both
arms in one run.
`configSaysWhere` is reasoned rather than driven: breaking `SSHArgs.build`
enough to empty an argv fails hundreds of tests, so there is no clean arm
for it.

The one near-miss worth naming: `ClosingTests.guardAsksAboutItsOwn` has
`#expect(guarding?.question(confirming: true) == nil)` — the same optional
chain, passing if `guarding` is nil — and the line directly above it is
`#expect(guarding != nil, "nothing stood in front of the window's
delegate")`. Somebody had already thought of it there. That is what the
other four were missing, and all it took was a line.

## Scratch paths

**Every scratch path in the suite goes through `Tests/TestScratch.swift`**,
which keeps **one root per run** and removes it with `atexit`. Before that
each test made its own directory in the temporary one and left it there for
ever: a day of runs left **4,843 directories and 185MB**, which is harmless
right up until somebody goes looking for where the disk went. There were
**nine** such sites across **eight** files, every one with its own
hand-rolled `NSTemporaryDirectory() + "prefix-\(UUID())"`.
The shape was picked for the size of the diff. A `defer` per test meant
editing dozens of call sites; class suites with `isolated deinit` — which is
the idiomatic swift-testing teardown, and available, since `TerminalSession`
already uses one — meant turning eight structs into classes. Routing the
helpers instead changed **one line each and no call site at all**. `atexit`
is known to fire in this test host, not assumed: a temporary probe printed
from one earlier. A crash skips it, so the worst case is one directory per
run rather than one per test — and this suite does crash sometimes, so that
matters. **No test makes a scratch path of its own any more; they all go
through `TestScratch`.** The symbol itself appears once more, in
`LaunchOptionsTests`, which asserts that a path *is* under the temporary
directory rather than making one there — checked, because a convention
stated more broadly than it holds is one nobody can follow.
Two things to know before sweeping that directory by hand. The prefix
`shellhand-ssh-` is **both** kinds: `SSHConfigFileTests` left *directories*
and a running app writes `shellhand-ssh-<uuid>.log` *files* for live
sessions, so sweep by `-type d` or you delete the log a session is still
writing to. And `shellhand-under-test` is **not** litter — it is the store
`LaunchOptions` sends an XCTest run to, one directory reused, which is the
only reason a run does not open the real list.

## The hosted test bundle

The test bundle is **hosted by the app**, so running the suite launches it.
With no `--db` that opened and migrated the real host list. `LaunchOptions`
sends a run under XCTest to a store in the temporary directory; keep it that
way, and check the real store's timestamp if you ever touch that code. It
is the only reason `LaunchOptions` reads the environment at all.
**The config goes to scratch the same way**, and for a reason as large: its
ssh options become every connection's, so a run reading the real one would
take whatever is written there — a `ProxyCommand` included — into every
connection the suite makes to its own `sshd`. Nothing writes the scratch
config, and a missing one reads as empty, so a run's ssh options are none.
`--db` and `--config` still win when named; `window-check.sh` relies on the
first. Touching this code was checked as the note above asks: the real store
kept its size and modification time across a full run, and the real config,
absent before, was still absent after. `LaunchOptionsTests` pins the
decision rather than the files, so neither real file is touched to check it —
and its config test compares the path *actually read*, because the empty
path that means "the default" would have let the obvious comparison pass
with the redirect taken out. It did, the first time.

**ssh's own config goes to scratch too, and the import sheet and the welcome
start there.** `SSHConfigFile.pathInUse` sent the resolver to it from the
start, but `Core.defaultSSHConfigPath`, which the import sheet opens on, and
the welcome's count both read `~/.ssh/config` itself. Nothing in the suite
put either up, so nothing noticed, until the look before 0.1.3 opened File ▸
Import… on a scratch copy and its preview listed two of its user's own hosts.
Nothing was imported and the picture was deleted; both now read
`pathInUse`, and `SSHConfigReachTests` checks that the count and a dry-run
import read the run's own file. A path that means "the default" has to be
followed to every place that reads it, not only the one it was written for.
**And ssh reads its config by itself.** With every one of those pointed at
scratch, the `ssh` a scratch copy started still read `~/.ssh/config` on its
own, so a drive that connected — to `127.0.0.1` port 1, as the rules say —
took its user's `Host *` along, a `ProxyCommand` included. `TestRun.sshFixed`
hands every ssh a run starts the run's own config with `-F`, or `/dev/null`
where there is none, since ssh refuses a `-F` it cannot open: at the front of
a session's argv, carried into every hop's `ProxyCommand`, and of a file
session's. ssh keeps the **last** `-F` it is given — `ssh -F <missing> -F
/dev/null -G` reads the second, and the reverse fails on the missing one — so
the suite's own `-F /dev/null`, which comes later, still wins. The line the
inspector shows and Copy gives carries none of it, or the README's picture,
taken under test, would show a scratch path — and it leaves out this app's own
`known_hosts` for the same reason, an absolute path off this Mac that is the
same for every host.

## A copy in the way

`xcodebuild test` launches the app, so **a second copy of the same bundle
stops the suite before it starts**: it fails with "Failed to send resume to
target process", `** TEST FAILED **`, and `Executed 0 tests` — which reads
like a broken test run rather than a launch that never happened. Build the
copy you want to look at to a derived data path of its own and quit it before
testing.
**The rule is narrower than "a copy is running", and 0.0.6 showed how
much.** `brew install --cask shellhand` leaves a copy at
`/Applications/Shellhand.app` for good, and the suite has passed with it
merely sitting there — but it has now also passed **twice with that copy
running**, 421 tests each time, having just updated itself underneath. So
what stops a run is not any live Shellhand: it is one launched from the same
build products the test host wants, which is the copy you have been looking
at in `-derivedDataPath`. Quit that one; the installed copy can stay, open
or shut.
**When that copy is in use, build the run somewhere else.** Before 0.1.4 the
copy built to `build/` was open with an ssh session in it, and quitting it
was not the run's to do. The usual run would have rebuilt the app in
`build/`, replacing the program that copy was running from under its
session. `-derivedDataPath build/separate` gave the run a build of its own —
the packages built again from nothing, a few minutes more — and all 746
passed beside the open copy, which was left as it was. Delete the folder
afterwards: it is 1.4 GB, and a second copy of the app for LaunchServices to
find.

## A copy beside the run

**A copy running from the build products did *not* stop a suite run**, which
is narrower than this file has been claiming. The note above says what stops
`xcodebuild test` is "one launched from the same build products the test
host wants — the copy you have been looking at in `-derivedDataPath`".
Today a copy from exactly that path was running, with a live `ssh` under it,
and the run came back **539 passed**. So that is not the condition, or not
the whole of it. What *is* still true is that **`window-check.sh` cannot
run beside another copy** — System Events addresses a process by name and
two make every lookup ambiguous — and that refusal is the thing to work
around, by addressing the copy by its **`unix id`** rather than by name.

## HostStore

**`HostStore` is testable because every call carries its own `db:`.**
`Core.shared` is a singleton actor, but nothing about it is pinned to one
database — `snapshot(db:)`, `save(db:…)` and the rest take the path per
call, so a `HostStore(dbPath: <temporary file>)` reaches nothing of the
user's and needs no fake. `Tests/HostStoreTests.swift` uses that, and the
rule it most wants covered is `move(group:toParent:)` refusing a group into
its own descendant: that is the write that would create the very loop the
guards in `Tree` exist to survive.
Check the real store's timestamp after touching any of this. It is one
`stat` and it is the only thing that proves a run stayed in the temporary
directory — the suite opened and migrated the real host list once already.

## Host and Foundation

`import Foundation` in a test file makes **`Host` ambiguous** with
`Foundation.Host`, so `Tests/ValidationTests.swift` deliberately does not
import it. If something there needs `UUID`, give it a literal id instead.
The other way out, where the import is genuinely needed — `TerminalSessionTests`
writes an ssh log to disk — is to spell the app's own type `Shellhand.Host`,
exactly as `SwiftUI.Group` is spelled out elsewhere. Leave the comment on the
import saying why, or the next person deletes it and the file stops building.

## CI

The workflow came in on 2026-10-30, when the suite had only ever run on the
maintainer's Mac, signed with the Developer ID. Before it was pushed, the
command it runs was tried here, into a derived data path of its own
(`build-ci`): 643 of 643 passed in 116 seconds, with the app and the test
bundle signed ad hoc and no team.

The control was the same run with `ENABLE_HARDENED_RUNTIME=NO` left out,
expected to fail with a hardened app refusing an ad-hoc test bundle. It passed
too, 643 of 643, for a reason worth knowing: Xcode 27.1 signs an ad-hoc *app*
without `-o runtime` whatever the setting says, while the test bundle does get
the flag, and library validation is enforced only in a hardened process. The
setting stays in the workflow because the runner's Xcode had not been tried,
and on one that hardens an ad-hoc app the suite would be refused at load.

GitHub's `macos-26` image carried Xcode 26.0.1 to 26.6 and no 27, while the
releases are built with 27.1. A failure that shows only there may be the
compiler or the SDK rather than the code.

The first run, on Xcode 26.6, did not compile, and the code was at fault
rather than the runner: four errors that 27.1 lets through. The two GRDB
record extensions in `Core/Store.swift` marked every member `nonisolated` but
not the extension, and Swift 6.2 puts a conformance declared in an extension
that is not on the main actor, where a database read cannot use it. And
`TransferQueue.summary` declared `let failed` by comparing against the
constant `failed`, which 6.2 reads as the count being declared. The fix is the
way the engine already writes things: the extensions `nonisolated` as a whole,
the constant as `Self.failed`.

## The privacy prompt

On 2026-10-30 every file-pane test that pointed a pane at this Mac timed out
at its one-minute limit, thirteen of them, in a suite that had passed twice
that morning; xcodebuild restarted the test host after each and it timed out
again. The first theory was XCTest's: `-only-testing` runs swift-testing
inside an `XCTWaiter`, and these are main-actor tests. It was wrong. The whole
suite hung the same way.

The TCC log had it: `AUTHREQ_PROMPTING` for `com.shellhand.Shellhand` against
Desktop, Documents and Downloads, after "Failed to match existing code
requirement". `FilePlace.use(nil)` went to the home directory, and listing it
reads every entry's attributes, Desktop's included, which macOS holds behind a
prompt when the process's signature is not the one its grant was recorded
for. The CI-style runs that morning, signed ad hoc under the app's own bundle
id, had been asked and answered, so the grants now named the ad-hoc signature;
the Developer ID test host no longer matched, and its read waited on a prompt
on the screen of whoever was at the Mac.

A test has no business in the user's home directory anyway. `FilePlace` and
`FilesModel` take `home:`, defaulting to the real one, and the suite passes a
scratch directory. With that the file-pane tests took seconds again, and the
whole suite 49.

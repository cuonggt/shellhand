# Driving the app from outside: how its rules were found

Moved here word for word from `CLAUDE.md`, which keeps each rule in a line or
three and links to the story it came from. They stand in the order they stood
there, so "above" and "below" mean in this file, unless a story names a rule
that stayed in `CLAUDE.md`.

## Driving a SwiftUI form

Three things cost a go each, driving the Identities window on 2026-12-06.

**Setting `AXValue` on a SwiftUI `TextField` does not fire the binding.** It
writes the `NSTextField`'s string and nothing else: the model keeps the old
value, so the list row beside the field goes on showing what was there before.
A first attempt at proving that closing the window flushes a half-typed name
set the value this way, saw the name in the window, closed it, found nothing in
the store, and read as a bug in the flush. It was a bug in the test. **Type
with `CGEvent`s** — `keyboardSetUnicodeString` per character, posted to
`.cghidEventTap`, with the field focused through `AXFocused` first — and the
row updates, which is the premise to pin before reading anything else.

The check that passed wrongly is worth keeping as a shape: it searched the
whole window for the typed string. The text field itself answers to that. **Ask
the element that is drawn from the model** — here the outline's rows — and
nothing else.

**`entire contents` does not resolve `role of`.** `every text field of entire
contents of window "Identities"` is not a specifier at all ("Can't make ... into
type specifier"), and walking `entire contents` and asking each item's role
inside a `try` finds nothing, silently — the same shape as `size` not resolving
through a recursive walk. Walk with `UI elements` a level at a time, or use the
Accessibility API by pid, which resolves everything.

**`open` is shadowed in this shell.** A bare `open -n ...` exits **127** and
prints nothing, which reads exactly like a launch that failed; `/usr/bin/open`
works. Name it by path, as `sed` and `paste` already have to be.

Doing it in **one process** is what made the flush provable: focus, type and
press the close button from a single binary, so the gap between the last
keystroke and the close is microseconds and the 500ms debounce cannot have
fired. Anything reaching the store after that came from `windowWillClose`.

## Preferences

**`@AppStorage` is keyed by the bundle id, not by `--db`.** A run against a
scratch store still reads and writes the user's real preferences, so anything
automated that touches one has to read it first and put it back.
**And putting it back is not symmetrical.** `defaults export` saves the
domain, and a single key is still easy to restore wrongly:
`SUAutomaticallyUpdate` was boolean `true` and a restore with `-int 1`
leaves an integer. **`-bool true` will not change it back**, because
`defaults write` keeps an existing key's type and coerces the value into
it — the rewrite comes back as an integer however many times it is tried.
`defaults delete` the key first and then write it, which does give a
boolean. Measured, with a scratch key proving `-bool` worked in that domain
all along; and **quitting the app has nothing to do with it**, which was the
first guess here and cost a pointless restart of somebody's app.
Harmless in itself, since `bool(forKey:)` reads an integer 1 and a boolean
true the same way and Sparkle is no exception — but restore a key with the
**type** it had, and check it with `defaults read-type`, since
`defaults read` prints `1` for both and cannot tell you.

## System Events

**The whole window can be driven through System Events, sidebar included** —
but only if you ask the right way, and asking the wrong way makes the app
look like it publishes nothing.
- Walk with `UI elements` and `role of`, **not** System Events' own class
  names. `outlines of x`, `groups of x` and `rows of x` return 0 at levels
  where `UI elements of x` returns children, so a per-class walk hits what
  looks like an empty branch and stops. That is what made the host list
  appear to be an accessibility dead end for three sittings; it is not.
- Address by `repeat with x in y`, never `item 1 of y` — the latter fails
  with "Can't get window", which reads like the app has quit. Elements from
  `entire contents` cannot be dereferenced here at all.
- The sidebar is `AXScrollArea → AXOutline` (described "Sidebar")
  `→ AXRow`, each row readable, which is six levels down from the window.
- **`select` on a row does not select anything.** It sets `AXSelected`, and
  the row reports `selected=true`, but SwiftUI's `List(selection:)` binding
  never hears about it, so every menu gated on the selection stays grey —
  a convincing false negative. The row offers no `AXPress` either.
  What works is `set focused of <the AXOutline> to true` and then arrow
  keys, which is the same path a person on the keyboard takes. After that
  `hasHost` is true and `Edit Host…` opens on the right host.
- **`click at` is inert here too, and that was proven with a control rather
  than assumed.** Clicking the exact centre of a real `AXRow` — geometry
  read off the element, 28pt high — left the inspector empty, which looked
  exactly like the double-click gesture on those rows stealing the click
  that selects. The same click against a build with **no gesture attached**
  did nothing either. So a click probe here cannot tell a working click from
  a broken one, and any conclusion drawn from one is worth nothing. **What
  that costs is real:** whether a click selects is not checkable from a
  script in this app, so anything riding on it cannot be settled here at
  all. The pane's double-click went through `onTapGesture` and then
  `simultaneousGesture` on that reasoning, and in the end came out
  altogether — not because it stole the click, but because it **delayed**
  every one of them, which is a thing no script here could have seen and a
  user saw at once. When a question is only answerable by a hand on the
  mouse, ask for the hand rather than building around the gap.
- **An `AXOutline`'s children include an `AXColumn`**, whose centre is the
  middle of the whole list — four hundred points below the rows on a short
  one. A first pass clicked it and read the empty result as a broken click.
  Filter to `role is "AXRow"`, and sanity-check the height: a row is tens of
  points tall, the column is hundreds.
- **Keyboard paths, though, are fully drivable — including connecting.**
  Arrow to a host in the pane's list, press Return, and a session opens:
  seen as the **Terminal** menu's gate going false to true, the same trick
  `Edit Host…` is read with. Drive it against a host at **`127.0.0.1` port
  1**, which refuses instantly with status 255 and reaches nothing — the
  rule this file already sets for Quick Connect, and the reason a check can
  exercise connecting at all. Checked the way round that matters: with the
  `onKeyPress(.return)` handler taken out, the gate stays false.
- **A row's context menu cannot be opened from a script.** The row
  publishes `AXShowDefaultUI` and `AXShowAlternateUI` and nothing else —
  no `AXShowMenu` — and a control-click at the middle of its own reported
  bounds opens nothing, with no new window and no menu anywhere in the
  tree. So an item that only exists in a context menu cannot be driven from
  a script at all — `--uicheck` used to reach past it by calling the action
  the item calls, and with that gone `newHostInGroup` and its like are
  checked by using them.
So everything behind `hasHost` **is** verifiable on screen, with no source
edit and no preference to put back.
**`scripts/window-check.sh` is that walk written down**, and three things
cost a run each. An AppleScript **handler is top level**, so it is outside
any `tell application "System Events"` — and `UI elements of el` is that
app's terminology, so a handler using it fails to compile with *"Expected
end of line but found identifier"*, pointing at the `repeat` rather than at
the missing context. Wrap each handler's own body in the tell.
**Folded is correct.** The first version asserted the whole tree flat and
failed: `Tree` decides the fold the sidebar opens on, so a group keeps its
row and loses what is under it. Assert the folded shape, then open it — that
tests more, and the opened order is the documented one, groups before hosts
at every level.
**Refuse to run beside another copy.** System Events addresses a process by
name, so two copies of Shellhand make every lookup ambiguous; the check
names the other one and stops rather than driving the wrong window, and
never quits the user's. It borrows the whole preference domain with
`defaults export` and gives it back on an EXIT trap, because `@AppStorage`
is keyed by the bundle id and a scratch store does not protect it.
**It covers the pane and the inspector too**, since the host list stopped
being swapped out for a host's details: that the pane holds an `AXOutline`
of its own with rows in it, and that *"What will run"* — drawn by
`HostDetailView` and nothing else — is on screen, which proves in one
string that the inspector is open and describing a host rather than on
"Nothing selected". Checked the way round that matters: with the pane put
back to swapping itself for the details, it fails with *"the pane has no
list of its own"*.
**And it has to choose the layout, which is the `@AppStorage` trap wearing
a new hat.** Only list mode is a `List` with a selection — a `LazyVGrid`
has none, so grid mode is buttons and no outline at all. This machine's
preference is `grid`, so the first run of that assertion failed against a
build that was perfectly correct. The check writes `libraryLayout` itself
now; the domain is already borrowed and given back, so it costs nothing.
**And then the identical trap sprang a second time the same day**, which is
why this says *every* preference rather than naming one: `hostInspector`
decides whether the inspector is on screen, a user who shuts it hands the
check a window with no inspector in it, and the assertion failed against a
build that was — again — perfectly correct. Pin everything the assertions
lean on, and do it the moment an assertion starts leaning on something.
**Give a text probe room.** The first one stopped at depth 8 and the dump
ended at "Jump host", so an inspector drawing everything read as one that
had not filled in. Depth 16 reaches the bottom of it. A probe that cannot
see the thing it asserts on is worse than no probe — it fails against
working code, which is the most expensive kind of wrong.
**A handler may return one element reference, but not a list of them.**
`findOutline` returns a single `AXOutline` and always has; collecting
several into a list and returning that fails, which is why `findNthOutline`
counts through a `property` instead. Ungated routes are still the cheapest
when they fit: `New Group…` opens the group editor with nothing selected,
and Shellhand ▸ SFTP opens without a selection.
**A helper that does not compile returns nothing, which reads as an app that
did nothing.** In the drive of 0.1.3's SFTP work the window "did not open",
call after call, because the helper looking for it named a variable
`middle`, which AppleScript keeps for itself — and the first theory, that the
menu had been pressed too early, was wrong. `items`, `times` and `buttons`
are taken too, the last by System Events' dictionary. Pull each helper out
of the script and run `osacompile` on it before driving; it takes a second.
**A window reference goes stale when the title changes.** System Events
names a window by its title, so a `w` taken before a row is picked no longer
resolves once the title is that row's name, and a pick that had worked
reported an error. Read `front window of p` again each time instead. And
not every window's list is the same outline: the Settings window's sidebar
is its first, where the host window's pane is its second.
**Pick a host to connect by searching for it, and connect only once the
title names it.** The ⌘W drive before 0.1.5 meant to connect a listener of
its own on `127.0.0.1` and arrowed up the pane to find it — from a row below
it, so the walk went the other way, ran out of tries on api-eu-2, and the
drive pressed Connect anyway: a session to `198.51.100.22` through
`192.0.2.10`. Both are documentation addresses nothing answers on, and the
run's ssh read its own config, so nothing was reached — but it broke the
drive's own rule, and only luck made it harmless. The drives after it type
the host's name into the sidebar's search, so the pane holds that host
alone, arrow to it, and refuse to connect unless the window's title then
names it. **A guard can catch the shell that runs it.** `window-check.sh`
refused to start, "another copy of Shellhand is running", and the copy it
had found was the shell running the command, whose own command line named
the app's path in a `pgrep` beside it. Run a drive from a file.
**⌘B connects too.** With a host selected, ⌘B opens SFTP on that host and
connects at once. The check of the inconsistencies fixed after 0.1.5 pressed
it with db-01 still selected from looking at its editor, and the right side
went to `192.0.2.21` through `192.0.2.10` — documentation addresses nothing
answers on, ended a few seconds later when the copy was quit, but past
loopback all the same. Press Escape in the list first, so nothing is
selected and SFTP asks which host.

## Addressing a copy by its unix id

`window-check.sh` refuses to run beside another copy, because System Events
addresses a process by name. A drive **can** run beside one — the user's
installed copy, say — but only if it addresses its own by `unix id`, and
only if the pid is written into the script text as a **literal**.

Two forms look equivalent and are not. Measured side by side against one
running app, with its editor open:

    tell (first application process whose unix id is 12014)
      → AXGroup AXToolbar AXButton AXButton AXButton AXStaticText AXSheet

    repeat with q in application processes
      if (unix id of q) is 12014 then set p to contents of q
    tell p
      → AXGroup AXToolbar AXButton AXButton AXButton AXStaticText

The held reference **sees the window and not its sheet**, and `front window`
through it reports the whole screen's rect rather than the window's. Nothing
errors; every sheet simply reads as "no sheet", which looks exactly like a
dialog that failed to open — and that is three passes of a drive spent
debugging the app rather than the script. A `whose` filter holding a script
**variable** rather than a literal fails the same quiet way, which is why the
pid goes in by string interpolation from the shell.

**And the literal holds only for lines written inline under it.** Every
element System Events hands back — `window 1`, each item of `UI elements
of` — comes back named by the process's **name**, "window "Hosts" of
application process "Shellhand"", so a handler walking what it was handed
is walking whichever copy that name finds first. Measuring the host
editor's User row (2026-11-09) beside the user's own Debug copy, a walk in a
handler — `findOutline(window 1, 0)`, as `window-check.sh` writes it —
failed on its first step with *"Can't get window "Hosts" of application
process "Shellhand""*, while the same window's top levels, read inline
under the literal pid, came back whole. What worked beside a copy was the
Accessibility API itself, by pid: a tool built from the shell, which the
shell's Accessibility grant covers, taking `AXUIElementCreateApplication`
for reading, setting `AXFocused` and pressing, and `CGEvent.postToPid` for
keys, so nothing reaches the other copy whichever app is in front.

## A window retitled by its own selection

The host window's title carries what is picked — "Hosts – db-01 ·
Production" — so it changes on **every arrow press**. That makes `front
window` worse than the general warning about stale titles suggests: a
reference taken at the top of a statement and dereferenced further down
fails with *"Can't get window \"Hosts – db-01 · Production\""* even inside
one script, and a handler that takes an element and walks it fails the
moment the selection moves under it. Address `window 1` instead of `front
window` when more than one reference is taken, and do the arrowing and the
reading in the same statement where you can.

**One editor per launch.** The window opens with the keyboard in the
sidebar's host list, which is the only dependable way into it: once a sheet
has been open the keyboard is elsewhere, and walking the tree to focus the
outline hits the stale-title problem above. Relaunching is cheaper than
getting focus back.

## Does a form fit, with a band of nothing under it?

`Does it fit` below says how to tell scrolling from fitting. It does not say
how to tell **fitting** from **fitting with too much room**, which is the
other half of the editors' rule — and the half a guessed height gets wrong.
Walk the form's scroll area's own children, take the lowest bottom edge that
is still inside it, and subtract: that is the empty band. 87pt under db-01's
last row is what a row allowed for by eye left behind; 28pt, normalised to
the six lines the command box may take, is what the host editor was tuned
to.

## The lock

**A locked screen looks exactly like an app that failed to launch.** With
`loginwindow` up, System Events reports `count of windows` as 0 for every
process, `set frontmost to true` quietly does nothing, and `front window`
fails with "Invalid index" — so a perfectly healthy window reads as no
window at all, and the next guess is that the last edit broke the scene.
Ask CoreGraphics instead: `CGWindowListCopyWindowInfo` lists the window
with `onscreen=true` whatever the lock is doing, and an on-screen-only
listing shows `loginwindow` sitting at layer ~2004 over everything. Check
that before suspecting the app, and do not try to screenshot past it.

**The key is not where a top-level query looks.** `CGSSessionScreenIsLocked`
is not a property of the `Root` node: it sits inside each session dictionary
of `IOConsoleUsers`, so `ioreg -n Root -d1 -k CGSSessionScreenIsLocked`
matches nothing and prints nothing — which reads exactly like an unlocked
screen. Parse the plist and walk `IOConsoleUsers`, as `window-check.sh` does.
Read with the `-k` filter instead, a screen locked for hours came back free,
and the drive launched into a lock it had just been told was not there; the
script's own guard caught it, which is the only reason it cost nothing.
**It hides one more probe than that, found proving the update dialog:** a
menu item's `enabled` reads **false** whether or not it is, because AppKit
validates a menu when it is about to be displayed and nothing can display
behind a lock. `Check for Updates…` read `enabled=false` on a **Release**
build, which looks exactly like the Debug guard firing on the wrong build.
Conclude nothing about a menu from behind a lock. Note also that the lock
leaves whatever was frontmost **reporting** as frontmost, so that check does
not give the lock away either — only the window count and
`CGSSessionScreenIsLocked` do.
**`window-check.sh` carried a guard against this that could not fire**, and
it is the `FilesModel.close()` lesson again: the comment said *"Ask
CoreGraphics, which answers through the lock"* while the code asked System
Events for the frontmost app and failed only on an **empty** answer — which
a lock never gives. So the run passed the guard and died further down on the
zero windows, reading as a launch that never happened, which is the exact
confusion the guard existed to prevent. It reads
`CGSSessionScreenIsLocked` out of `ioreg` now, and the walk is checked
against fixtures of all four shapes — key true, key absent, key false, no
session dictionary — because a guard nobody can make fire is worth nothing.

## Taking the README's picture

**It is `scripts/readme-picture.sh` now**, which seeds the list, sizes the
window, picks db-01 and takes the photograph, so the five things below are
handled rather than remembered. Retaken that way on 2026-11-03 for 0.2.0's
look — the list drawing every row's columns the same, the grid's cards, All
Hosts marked by weight, the sidebar heading its tree Groups. Three traps came
out of scripting it, all of them in the driving rather than the app:

- **A reference System Events hands back is spelled through `window "Hosts"`,
  and picking a host retitles the window**, so every reference taken before
  the first selection stops resolving — the outline included, not just the
  window it came from. Find it again each pass. Re-*focusing* is the thing
  that must not be repeated, since that puts the selection back at the first
  row; re-finding costs nothing.
- **The pane in grid mode has no list to drive at all.** A `LazyVGrid` has no
  `AXOutline` and no rows, so a drive looking for the pane's list finds one
  outline where it expects two and reads exactly like a pane drawing no
  hosts. `libraryLayout` is written before the copy launches and still came up
  a grid, so the script presses the list/grid switch — an `AXRadioGroup`, list
  first — rather than trusting the preference.
- **A group picked in the sidebar is gone to, so walking down to db-01 leaves
  the pane inside US**: two hosts and a screenful of nothing, which is a worse
  picture than the one it replaced. Where the pane looks is kept apart from
  what is selected, so the fix is to click the breadcrumb's All Hosts — an
  `AXLink`, the first in the window — after picking. The selection stays.

**And the screen locks mid-drive.** Three runs failed in a row with
`NOT-FOUND`, one outline where there should be two, and `could not create
image from window`; all three were the lock, which reports no windows for any
process. The guard catches it at the start of a run, but a run that begins
unlocked can still end behind one, so a retake wants the Mac left alone.

**The picture was retaken on 2026-10-31, for 0.1.3's look** — the
bolt, no strip holding a lone Hosts tab, inherited values said "from
Production", What will run one argument a line — the same way as on
2026-10-29: from a scratch copy on a host list of its own, Production with
EU and US inside it, Staging, a few ungrouped machines, the marks of eight
distributions and one host never asked, all on documentation addresses —
and `db-01` in the inspector, since it inherits its user, key and palette
from Production and its jump host from US. The site's images are made from
it again afterwards (`tools/site-images.swift`); a re-rendered icon comes
out a few bytes different with nothing changed, so keep those out of the
commit. Five things to know before taking it again:
- **Quit every other copy first**, the user's own included, with their
  word: they share the preference domain the run borrows and gives back.
  Launch with `-ApplePersistenceIgnoreState YES` too, so nothing an earlier
  copy saved about its windows comes back over the frame it is given.
- **Launch it with `XCTestSessionIdentifier` set**, which is `TestRun`'s
  switch. A copy launched the ordinary way reads the real `~/.ssh/config`
  into the inspector, and a `Host *` there would put somebody's own bastion
  or `ProxyCommand` into a public image. The switch sends ssh's config to an
  empty scratch file and changes nothing else that `--db` and `--config` do
  not already override.
- **Arrow Up through the pane, not Down.** Its list leads with its groups,
  and arrowing onto a group goes into it — Down from nothing walked into
  Production, then EU. Up from nothing starts at the last host and climbs
  through hosts alone, so the pane stays on all of them.
- **The inspector's header wrapped inside an address**, which is why that
  picture's addresses are short. Its subtitle shared a row with Edit and
  Connect, so `deploy@203.0.113.21 port 2222` broke as `deploy@203.0.113.2` /
  `1 port 2222`. **Fixed since**: the destination has a full-width line of
  its own under the name and the buttons, keeps to one line and is cut in
  the middle when longer, with the whole of it on the tooltip; the name
  beside the buttons is cut the same way. `DestinationLine` is its own view
  so `HostHeaderTests` can render it at 200pt and measure one line's height —
  with a control first, plain text that long wrapping at that width, since
  without it a renderer handing back one fixed size would pass for nothing.
  Checked the way round: with `.lineLimit(1)` taken off, only the long
  destination's check fails. The README's picture was taken again after the
  fix, with the same list and drive, so it shows the header as it is now.
- **Size the window before arrowing**, through System Events, at
  1220×798 points — the old picture's — or it comes up at whatever frame
  this Mac last saved. The preference domain is borrowed for the run anyway,
  for `libraryLayout` and `hostInspector`.

## Quick Connect

**Driving Quick Connect against a real host list connects to a real
machine.** Return activates the highlighted match, and synthetic keystrokes
here are not reliable — they get dropped (three arrows moved the highlight
one row at one-second spacing, all three at two seconds) and they arrive
late, so a Return meant for one step can land in another. That is how a
session to a live host opened during a check nobody asked to connect.
Escape is **not** the culprit: it dismisses and never activates, measured
six times. Give the scratch store a host pointing at `127.0.0.1:1` and
drive that instead — it fails instantly with status 255 and reaches
nothing.

## Accessibility names

**Don't try to check that through System Events.** It reports every SwiftUI
button as `description=[button]` whether or not it has been named, with
`AXDescription` empty and only `AXHelp` carrying the tooltip — and
`Label(…, systemImage:).labelStyle(.iconOnly)` reads back exactly the same,
so swapping to it proves nothing either. The name lands in
`AXAttributedDescription`, which is in the button's attribute list — but
reading it fails with "AppleEvent handler failed" **whether or not a label
has been set**, because System Events cannot marshal an attributed string
back at all. That was checked by stripping the label from a button and
getting the identical error, so the probe distinguishes nothing. AppKit's own controls in the same
window (a scroller's "increment arrow button") do report theirs, which is
what makes the silence look like a bug rather than a blind spot.
Accessibility Inspector or VoiceOver is the only way to see these.

### A segmented picker's segments have no name there either

The same blind spot, one step further, and it cost `window-check.sh` every
reading of the editors' **Advanced** tab it has ever claimed to take. The
host editor's General/Advanced picker is an `AXRadioGroup` of two
`AXRadioButton`s, and the two ways of looking at it disagree — one sheet,
read both ways in the same sitting (2026-12-04):

    the Accessibility API, by pid:
      AXRadioGroup
        AXRadioButton  AXTitle "General"
        AXRadioButton  AXTitle "Advanced"

    System Events, the same sheet:
      AXRadioGroup
        seg: role=AXRadioButton name=missing value value=1 desc=General
        seg: role=AXRadioButton name=missing value value=0 desc=Advanced

So `name of seg starts with "Advanced"` can never fire through System
Events, and the `try` a walk needs round that read swallows the failure: the
segment search found nothing, the click was never made, and the step that
followed measured **General twice** while printing a number under the word
"Advanced". The 0.3.0 walk suspected it and left the question open with a
loud `NO-ADVANCED-TAB`; this is the run that settles it — the click had
never fired, in any run.

Match on **`description`**, and read `value` back: it is 1 on the segment
chosen and 0 on the others, so the click is confirmed rather than hoped for.
With that, both editors measure for the first time, and both tabs fit —
765pt for the host editor, 517 for the group editor, the heights they were
tuned to by eye.

**And raise the copy before every menu read, not once at the top.** Raised
once and then driven for a minute — clicks, arrows, a picker opened and shut
— it does not stay in front, and a menu read behind another app hands back
the titles and enabled states for no key window. One run reported File ▸
Identities… as greyed, which is `actions == nil`, which is "the host window
is not in front"; the run before it, on the same build, passed that very
assertion.

## Passing on silence

Asked, after the scroll areas above, which other check could be passing for
free, and this is what the sweep found: of every assertion in
`window-check.sh`, exactly one passed on the **empty string**.

```
tabbing=$(osascript -e "$TABBING" 2>/dev/null)
[ -z "$tabbing" ] || fail "macOS's own window tabs are on: $tabbing"
```

It asked the View and Window menus for four names — "Show Tab Bar", "Show
All Tabs", "Merge All Windows", "Move Tab to New Window" — and objected to
finding any. But empty is also what you get when the process is not found,
when the menu bar is not built yet, when the copy is behind another app, and
when `osascript` fails with its stderr sent to `/dev/null`. The helper could
not tell "read both menus, found none of the four" from "read nothing at
all", and the shell asked it for nothing.

**The control was its neighbour.** `IDENTITIES_ITEM`, forty lines down,
reads a menu item the same way and ends `[ "$identities_item" = "true" ]`.
Point both at a process that does not exist and the difference is the whole
finding:

```
TABBING         -> []   then: PASSES ("macOS's own window tabs are off")
IDENTITIES_ITEM -> []   then: FAILS, correctly
```

Same substitution, opposite outcomes, and nothing between them but what the
shell asked for. `IDENTITIES_ITEM` also returns `"missing"` of its own
accord when the loop finds no such item — a word it chose, rather than the
absence of one.

So `TABBING` returns one of three words now: `OFF` with the tally it read
them from, `ON` with what it found, `UNREAD` with the menu it could not read
at all. Pointed at the nonexistent process it answers `UNREAD View` and the
check fails. Keeping stderr (`2>&1`) puts an osascript error in the variable
where the case statement says it rather than reading it as agreement.

**The same sweep found a second one, by reading the script's order rather
than by substituting anything.** The narrowest-window check arrows the
sidebar and asked only that the window's title mention Production somewhere
in the trail — but the step right before it, `PICK_GROUP`, arrows *until
Edit Group… is enabled*, so a group is already selected when it begins and
the title already says Production before the first key is pressed. Had the
arrows done nothing at all, the trail would have said it anyway, and the
`kill -0` beside it would then have proved only that the app survived doing
nothing — where the crash it guards happens on **picking** a group while
already narrow. The setup guaranteed the assertion.

This one needed no control to find and none could have been built from
outside: nothing it returns distinguishes the two cases, because the
evidence was discarded on success. An assertion whose trail is printed only
when it fails cannot be audited by reading the log of a passing run.

It counts both states now. Each press reads Edit Group… back out of the
Host menu, as `PICK_GROUP` does, and the run has to show it both enabled
and disabled: standing still gives one value sixteen times, whichever it
is. The menu is the app's own answer, so it is also the proof the arrows
reached SwiftUI rather than only the outline — which is what the title
trail was there for, and that is kept beside the counts.

Driven after the change: `971 offGroup=12 onGroup=4`, which is what the
seeded sidebar should give — six selectable rows, of which Production and
EU are the two groups, so eight presses up sit mostly on All Hosts and
eight down pass through both groups. Before it, a run that pressed nothing
would have read `offGroup=0 onGroup=16` and passed.

**And a third, in the file the sweep had not reached.**
`scripts/askpass-helper-check.sh` could not fail. It is `set -uo pipefail`
without `-e`, and every assertion was an `if`/`else` that printed a tick or
a cross before the run went on, so the exit status came from whatever ran
last — a `pgrep` with an `|| echo` after it, which always succeeds. A cross
on the stored-password answer, which the script's own header calls the
riskiest unproven part of the SFTP password path, exited 0.

`CLAUDE.md` claimed more for it than it could give, in two places: that it
"proves" the helper answers without opening a window. Compare
`askpass-probe.sh` beside it in the same list, honestly labelled "Not a
check: it answers a question the suite cannot". One reported and said so;
the other reported and claimed proof.

Its last check had the window-tabs shape exactly, too: `pgrep -lf
'Debug/Shellhand.app/Contents/MacOS/Shellhand'`, hardcoded, in a script
whose third line honours `SHELLHAND_APP`. Pointed elsewhere it looked for a
process that was never started and reported success — absence read as a
pass. It matches on the binary the run actually drove now.

Eight checks, a failure count and a non-zero exit. Each stream is kept
apart, because which one an answer came out of is the point: ssh takes
whatever it finds on **stdout**, so a complaint written there would be
handed over as a password. `Askpass.complain` writes to stderr and exits 1,
which is what lets the no-password case be pinned three ways rather than
printed — nothing on stdout, non-zero, and a word about why. And
`SHELLHAND_HELPER_CHECK_MUST_FAIL` adds one deliberate failure, which is
the only thing that shows the script can report one: the two arms give
`passed — all 8 checks`, exit 0, and `FAILED — 1 of 9 checks`, exit 1.

The general rule, which is the third time it has been paid for here — after
the Advanced segment that was never clicked and the scroll areas that could
not have reported a bar: **ask what would have to be true for this assertion
to fail, and then make that happen.** A check nobody has seen fail is a
check nobody has seen.

### Two menu reads that were never raised

A fourth of the same family, found on 2026-12-07 by auditing every
`osascript -e` in `window-check.sh` for a `raise` since the last read: the
arrow walk to a group before the group editor had none, and neither did the
one at the narrowest window. Both of them read the **Host** menu after every
key press, and behind another app the two halves fail together — `AppActions`
is nil with no key window, so every `Edit Group…` reads as disabled, while
the keys go to whatever is in front and the selection never moves. So the
first answers

    could not arrow to a group for the group editor: no group

which is word for word what a sidebar with no groups in it would say. It did
exactly that against a build whose sidebar had drawn Production and EU twenty
lines above, the run having been started with iTerm2 in front; with a `raise`
in front of each, the same run on the same build passes. This is not the
empty-string shape — the answer is a word of the helper's own choosing, as
the rule asks — but it is the same defect one level up: **a word that is
right for the wrong reason.** The reader has to be unable to be wrong about
its own premise, and "the app is in front" is a premise, so `raise` either
holds it or fails saying so.

`PICK_GROUP` had gone without one since it was written, in every version of
the script. Checked rather than remembered, over all 27 commits that touch
the file: the nearest `raise` above that line is 56 lines away in the
earliest version that has it and 64 in the newest, and both times it is the
one belonging to the host editor's fit check before it. `fb0f5f0` — the
commit whose own message is "raise before every menu read" — added five, four
of them on the line immediately above a read, and this one was the menu read
it walked past. The other, at the narrowest window, read no menu at all then;
it gained its `Edit Group…` poll a release later, in `5baf250`, and went in
without one.

That is exactly why nothing showed: a step that only passes when the step
before it happened to leave the app in front looks like a step that passes.

## Does it fit

The test for "does it fit" is the form's scroll area — the `AXScrollArea`
that is a **direct** child of the sheet's top group, not a recursive search,
because the ssh options text editor is itself a scroll area and reports an
overflow that is not there. No `AXScrollBar` among its direct children means
it fits. If there is one, its `AXValueIndicator` gives the answer in one
pass rather than by bisecting heights: content height is the form's height
times track ÷ thumb, so a 284pt thumb in a 333pt track over a 331pt form
means 388pt of content and 57pt missing.

**Two scroll areas are direct children of the host editor's sheet, and only
one of them is the form** — measured 2026-12-06, the app driven from outside
at two window heights, because `window-check.sh` had been reading "fits
fits" per tab for releases without anything saying what the second reading
was about.

The form is 560×553 at the top of the sheet and the command's box 528×59
under it, the same on both tabs — the sheet is drawn at its taller tab's
height — while the group editor, which draws no command, has the form alone
at 560×372. So **the form is the taller**, and that is how they are told
apart: a box is never taller than `HostEditorSheet.commandRoom`'s 116 and a
form never shorter than 370, which holds however much of the command the box
shows. At a 700pt window the box came back 528×**0**, having given way
altogether, and the form still towered over it.

Telling them apart matters because **the box scrolls on purpose**:
`commandShown` cuts the command partway down a line past the cap, so the
line cut off says there is more. A seventh line of a jump chain's command
puts a live scroll bar in it with nothing wrong anywhere — and read as the
form's, that bar fails a correct build. Nothing had noticed because the
seeded host's command is three lines in a box that holds six.

The same run settled a second thing this note could not say before it:
**`size of b` does resolve here, so the SCROLLS branch really fires.** The
worry was the rule above — that `position` and `size` do not resolve through
a recursive walk — reaching a bar three levels down inside a `try`, which
would have left every area reading "fits" unconditionally. Capped to a 632pt
sheet, General's form reported its bar as 19×481 and the check failed as it
should. It was not passing for free. What does not resolve is a reference
gathered by a recursive handler; a bar reached by nested `repeat with x in
UI elements of y` is fine.

The box's own bar, at a height of 0, comes back 19×**2** — wider than it is
tall, so the vertical test drops it. That is the right outcome by the wrong
route, which is why the handler now ranks the areas by height and says which
reading is which rather than counting the word "fits".

## A Settings pane, and the words a helper cannot have

Found adding a Sync section to `window-check.sh`; the story is in
[syncing](syncing.md#what-driving-the-window-found) and the short of it is
here, because none of it is about sync.

**A Settings pane cannot be read for fit the way an editor can.** Walked to
depth 14 there is no `AXScrollArea` anywhere in the Settings window, where an
editor's form — in a sheet — is found two levels down. Its height is read by
photographing the window instead.

**`position` and `size` do not resolve through a recursive walk.** A
reference gathered across levels of `repeat with child in UI elements of el`
becomes a specifier whose `size` is itself a list: the read dies with "Can't
make item 1 of size of item 1 of every UI element of … into type specifier",
or, inside a `try`, answers nothing. `value of el` is fine at any depth. The
editors' fit check gets away with `size of b` because `b` is one level down
from the sheet. A first attempt that measured through a walk found nothing,
reported `0`, and so claimed a pane ended 872pt above the foot of a 757pt
window — **and passed**. Make a helper that finds nothing fail.

**Depth was only half of it: `size` must evaluate before it is indexed.**
Measuring the Identities footer, two levels down, `size of b as text` came
back fine — "4024", the list run together — while `item 1 of (size of b)`
beside it died with

    Can't make item 1 of size of «class butT» 1 of «class sgrp» 1 of
    window "Identities" of «class pcap» "Shellhand" into type text

because `item 1 of …` makes the whole thing one specifier for System Events
to resolve rather than a list to index. `set {bw, bh} to size of b` is the
shape that works — which is what the editors' fit check already does, as
`set {sw, sh} to size of sheetEl`, so the idiom was there to copy and the
rule above read as being about depth alone. It is about both: **destructure
it, at whatever depth.**

**A handler is the other half.** Passed into one of its own —
`on describe(el, depth)` wrapping a `tell application "System Events"` —
`size of el` is an error for *every* element, the window included, while
`role`, `description` and `AXHelp` all answer. A tree-printing helper
written that way reported `size=ERR` down the whole walk, which reads as
the rule above when it is only the handler. Read geometry where the
reference was made.

**`titled` and `bottom` join the kept words** — `middle`, `items`, `times`,
`buttons`, `row`, `th`, `my` — **and so do `beside` and `named`**. `set
titled to …` is read as setting a property of the process ("Can't set titled
of process") and gets through `osacompile`, failing only at run time; `set
bottom to …` is an assignment to a constant and fails at compile. `beside`
is a parameter name — "Expected expression but found parameter name" — and
`named` a property or key form, both at compile. This project's own
vocabulary is full of both (`shownBeside`, `Show Beside`, "named by"), so
they are easy to reach for; compiling first is necessary and not sufficient.

## Arrowing

**Arrow keys do reach a group row — focus the outline once and then
arrow.** Re-focusing it before each press puts the selection back where it
started, so a loop that focuses, presses Down, and checks never gets past
the first row; that is what made group rows look unreachable and `Edit
Group…` look permanently disabled. One `set focused of <the AXOutline> to
true`, then as many `key code 125` as you need, and the selection walks the
list — groups included. A synthetic `click at` genuinely does nothing here,
which is the part that is true.

### The menu lags the selection

**`Edit Group…` read off the Host menu runs nought to two presses behind
the sidebar's selection, erratically** — and that, not focus, is what made
`window-check.sh`'s walk to a group flaky. It answered "no group" twice on
2026-12-07 and then passed with nothing functional changed, then three runs
in a row on 2026-12-08.

Two causes were recorded here before it was measured and **both were
wrong**. Not a sheet left open: `SHEET-IN-THE-WAY` and `SHEET-LEFT-OPEN`
were added for exactly that and stayed quiet through every run. And not the
app being out of front, which is what this file said next — `raise`
asserts frontmost-ness itself and fails in its own words, so a run that got
as far as "no group" had already proved the app was in front.

What settled it was a **title trail with both menu items read at each
stop**, the walk made to run all twenty presses instead of returning on the
first yes:

| stop | window title | `Edit Group…` | `Edit Host…` |
| --- | --- | --- | --- |
| 1 | `Hosts – web-1 · Production` | false | true |
| 2 | `Hosts – edge-1 · Production / EU` | false | true |
| 3 | `Hosts – Production / EU` — **a group** | **false** | **true** |
| 4 | `Hosts – Production` — a group | true | false |
| 14 | `Hosts – edge-1 · Production / EU` — **a host** | **true** | false |

Stop 3 stands on the group EU and answers as the host below it; stop 14
stands on that host and answers as EU. So the menu is not disabled, it is
**late**, and by a varying number of presses. The walk stands on a group at
four of its twenty stops, so a run whose reads are stale at all four says
"no group" about a sidebar drawing two of them.

Three other readings came back `?` in the first probe — `focused of side`,
`count of UI elements of side`, `AXSelectedRows of side` — while everything
not going through `side` answered. That is the stale title above biting
again: `side` came from a walk rooted at `front window`, and the first
arrow press retitles the window out from under it.
→ [a window retitled by its own selection](#a-window-retitled-by-its-own-selection)

**The cure is the shape `NARROWEST` always had**, which is why that walk
has never flaked though it reads the same menu sixteen times: read the menu
**either side of the press**, with the title read between them as the
settle, and **confirm a yes with a second look**. A stale yes cuts the
other way — it stops the walk on a host, and the group editor then does not
open at all, which reads as a broken editor rather than as a bad read.

**And "no group" is gone as an answer**, because it said two different
things: `the selection never moved` is the keys not reaching SwiftUI, and
`the selection moved and the menu never named a group` is this app's own
gating. Only the second would be a bug in the app, and the old wording
could not tell you which you had. The passing line names the row it stopped
on, so a run that passes is auditable too.

**The arm that cleared the suspect.** The flake surfaced in the sitting
that added 310 lines to this script, so the first question was whether the
new lines caused it. Running the **previous commit's copy of the script**
against the same build, in the same sitting, answered "no group" word for
word — which exonerated the new lines in one run and cost less than reading
them. Reach for that arm before theorising about an episodic failure.

## Capturing

Capturing a window **without** taking focus does not work here: the modern
way is ScreenCaptureKit (`CGWindowListCreateImage` is now unavailable, not
merely deprecated), a plain command-line tool needs `NSApplication.shared`
before it or CoreGraphics trips `CGS_REQUIRE_INIT`, and then
`SCScreenshotManager` still fails with -3811 because Screen Recording is
granted per binary and a freshly built one has not been granted it. So
screenshots need the app frontmost — which means **not while the user is
typing in another app**. Check who is frontmost first and skip rather than
fight for it.

## screencapture

A screenshot taken with `screencapture -R` captures **the screen at that
rectangle, not that window** — if the app loses focus between reading its
bounds and capturing, you get whatever is on top, which may be the user's own
work. Check the app is frontmost immediately before and after, and throw the
capture away if it was not. **`-l` does photograph one window alone** — the
window and nothing over it, transparent corners and all — but only given a
CoreGraphics window number: `kCGWindowNumber` out of
`CGWindowListCopyWindowInfo`, filtered to the process's pid and layer 0.
This file used to say `-l` falls back to the whole screen; that was
measured with some other number, and a window id from System Events is
not one. Proven taking the README's picture on 2026-10-29.

## The restored title

**A restored window title can read as a live connection.** On launch the
window briefly carries the title of a session from a previous run — a real
shell prompt, `root@ip-…: ~`, with the host as the subtitle — before
SwiftUI's own `.navigationTitle` overwrites it with the truth. It is state
AppKit restores, not a session: nothing has connected, and in the same
moment there is no `ssh` child process and no established socket. This cost
two separate alarms in one sitting, both of them a production hostname that
was never contacted. **The title is not evidence.** `pgrep -P <pid>` is:
this app connects by spawning `ssh` on a pty, so no child means no
connection.

## A crash's notice

**A scratch copy that crashes leaves "Shellhand quit unexpectedly" on the
screen**, and it stays there through every drive after it: `screencapture -R`
photographs the screen's rectangle, so the notice sat over the middle of
every later photo of the second walk, and its reviewers had to read the text
dumps and crop around it. After a crash, check for the notice before the next
drive, or ask whoever is at the Mac to dismiss it.

**A drive's window is shaped by the preferences it borrows.** The split's
column widths are saved under the bundle id like the window's frame, so a
drive inherits its user's sidebar — 432pt on this Mac, against a fresh
install's 280 — and every width it measures is that sidebar's. Say so beside
any width written down, and take a fresh install's own by deleting the frame
key inside the borrowed domain, which is given back whole.

# Identities

The stories behind the identity rules in `CLAUDE.md`. Both of the ones below
were found by reading the sheet rather than by using it, and both are the same
kind of fault: a value that goes on acting after the thing that would show it
has gone.

## A window, not a sheet

Identities was a sheet over the host window until 2026-12-06, when it became a
window of its own at the owner's word -- the shape SFTP has, and for a related
reason. A sheet pins the window it is over, and an identity is a thing you want
to look at **beside** the hosts that use it: the form's own "Used by" section
names them, and a sheet is the one shape that will not let you go and look. The
sheet was also capped by whatever room the host window had under its toolbar
(`SheetHeight.fitted`), so on a short screen it gave rows up. A window keeps a
size, and `IdentitiesWindow` remembers it between launches.

`IdentitiesWindowController` is `FilesWindowController` with the SFTP parts
taken out: one at a time, `front()` needing no store so the menu item stays
live while this is the window in front -- `AppActions` is nil whenever the host
window is not key, and that includes standing in the very window the item is
about -- `isReleasedWhenClosed = false` because the controller owns the window,
and the three calls in the order the SFTP and Settings windows both learned:

    window.contentViewController = ...
    window.setContentSize(...)
    window.setFrameAutosaveName(...)

A hosting controller sizes the window to its view's minimum and throws away the
rect `NSWindow` was given, and setting the autosave name applies a saved frame
the moment it is set, so it comes last.

**What moved out of the view is the point.** As a sheet, the row being edited,
the password typed into it and the writes still waiting all sat in `@State`,
and `.onDisappear { flush() }` wrote them out. A window closes through its
controller, and a controller cannot reach a view's state -- so they live in
`IdentitiesModel` now, and `windowWillClose` calls `close()`. That is the split
`FilesWindowController` and `FilesModel` already have, for the reason the SFTP
note records: a window that lets go without being asked leaves work undone.
Here that work is the last few characters of a name and a password typed and
not Set, which is the one thing in this window worth not losing. It also made
the decisions testable without a view.

**Done went with the sheet.** A window closes with its own button or `⌘W`, so a
Done at the bottom right is a dialog artefact; `+` and `-` keep the bottom left
and the right-hand end is empty, as a Finder-shaped list editor's is.

**Driven on 2026-12-06**, on a scratch store, with the preferences borrowed and
given back byte for byte. What it showed: the window comes up titled, 820x552
with the title bar, and the host window reports **0 sheets** beside it; both
footer buttons measure **40x24**, which is what the offscreen rig predicted;
`-` reads "Delete this identity" over a saved row and **"Discard this
identity"** over a draft, and pressing it there drops the draft and writes
nothing; asking for Identities twice leaves **one** window; and the one key the
run added to the user's own preferences was `NSWindow Frame IdentitiesWindow`,
which is `setFrameAutosaveName` working.

And the thing worth the whole drive: **closing writes a half-typed name.** A
draft was given a name with real key events, the row in the list changed to
prove the binding had fired, and the window's close button was pressed from the
same process microseconds later, well inside the 500ms debounce. The store had
it. That is `windowWillClose` -> `IdentitiesModel.close()` -> `flush()`, which
is the path the model exists for and the one the suite cannot reach.

**Most of it is checked on every run since 2026-12-07**, in
`window-check.sh`, which until then asked only that File ▸ Identities… was
there and live -- satisfied by an item that opens nothing at all. It presses
it now and reads, off one look: that the process has **two windows**, one of
them titled Identities, and that **no window has a sheet** -- the two counts
are each other's premise, since as a sheet this would be one window with one
sheet on it, so a failed read gives `windows=0` and fails the first rather
than passing on the silence that "no sheet" would otherwise be; that both
footer buttons are **40x24**; that the menu item **stays live with Identities
in front**, which is `isOpen`, and that asking again gives one window, not
two; and that closing it leaves the host window alone and the app alive. The
line is printed on a pass as well as a failure:

    Identities — FOOTER windows=2 identities=1 sheets=0 plus=40x24 minus=40x24
      minusSays=[Delete this identity] seen=[Identities sheets=0][Hosts – web-1 · Production sheets=0]
    Identities — AGAIN identities=1 afterClose=0 left=1 front=[Hosts – web-1 · Production]

**It was driven both ways.** With the glyphs' 16pt box taken off and the app
rebuilt, the same run read `plus=37x20 minus=37x11` and failed on the
difference -- the defect's own shape, which is the point of a check written
after the fix. The size floor is `>= 40x24` rather than an equality with it,
so a macOS that pads a bordered button differently does not fail this while
one that shrinks the target does, and its comparison was driven on its own
over 40x23, 39x24 and 40.5x24.5.

Two things it does **not** hold: the `-` button's two titles over a draft,
which needs a draft made, and the flush on close, which needs real key events
inside the debounce. Both are the drive above, by hand. And the host window is
found by elimination rather than by name: asking it for its sheets **by
title** is what the check did first, and it failed against a build that was
perfectly correct, because with a host picked that window is
`Hosts – web-1 · Production` and not the bare "Hosts" the Window menu lists.

## "Logs in with" is a segmented control

A pop-up menu of two is a click to open and a click to choose, for a setting
with two named answers -- the shape agent forwarding was given up for in 0.5.0,
where it was a menu of three for a setting with two. It was also the one
control in this form that did not start where the fields start: read off the
window, the menu was 118pt wide sitting at the right-hand end of a value column
running x=1002.5 to 1244.0, while Name, User and Password all began at 1002.5,
so the column read ragged.

Segmented, "A key on disk" and "A password" measure 209pt together, which the
241.5pt column holds with 32 to spare, so the labels did not have to be
shortened to fit.

**A segmented control will not stretch, and `maxWidth: .infinity` centres it.**
That was only found by driving the window: given the column's width the control
keeps its own 209 and sits in the middle of what is left, which read off the
window put it at **x=1019.0** against the fields' 1002.5 — lined up with
nothing, where the menu it replaced at least shared their right-hand edge. So
it is `.frame(maxWidth: .infinity, alignment: .leading)`: told where to sit in
the room it does not use, it starts at **1002.5**, where Name, User and Key all
start. The right-hand edges still differ, 1211.5 against 1244, and that is the
control's own width rather than a choice.

## The footer's buttons

The sheet's `+` and `-` were never a pair, and the measurement is the whole
story. `minus` is a bar four points tall where `plus` is thirteen, and a
bordered button is as tall as its label -- so read off the window itself, with
the sheet open and the Accessibility API by pid, they came back

    +      x=466.0   y=801.0   w=37.5  h=20.5
    -      x=511.5   y=805.5   w=37.5  h=11.5
    Done   x=1206.0  y=799.0   w=56.0  h=24.0

Three heights in one footer. The `-` is nine points shorter than the `+` it
stands beside and floats in the middle of its height, its top edge 4.5pt
lower; and eleven and a half points is a small target for the button that
deletes things. Holding each glyph to a 16pt box makes both buttons 40x24,
which was Done's own height while there was a Done to match — it went when
this became a window — and is a comfortable target now there is not.

The offscreen rig that chose 16 runs about half a point over what the window
draws -- `plus` measured 21.0 in an `NSHostingView` against the window's
20.5 -- so the candidates were picked on agreeing with **Done**, which does
not drift: 24.0 both places. An `NSHostingView` of the footer has no
`NSButton` subviews to walk, so each button was measured as the `fittingSize`
of a hosting view holding it alone.

**`-` now discards a draft.** It was `.disabled(editing == nil || isDraft)`,
so pressing `+` and changing your mind left a row called "New identity" that
could only be got rid of by picking another row -- and on a list with no other
row, which is where somebody meets this sheet for the first time, the only way
out of a draft nobody wanted was Done. Nothing is written for a draft, so
there is nothing to ask about; a saved identity still asks, since deleting one
takes the user and the key off everything pointing at it. The button says
which of the two it would do (`IdentitiesModel.lessTitle`), because "Delete
this identity" over a row that was never saved claims more than happens.

**Deleting leaves something selected.** The pane flipped to "Nothing selected"
after every delete, which over a list that still has rows reads as the
selection having been lost rather than as one row having gone -- and left the
next delete needing a click first. `IdentitiesModel.next(after:in:)` takes the
row under the one going, or the one above it where it was last, and nothing
where it was the only one, which is the one case that should leave the pane
saying so. It is read before the delete lands, so the row going is still in
the list to count from.

**Escape left the sheet**, through `onExitCommand` as the palette picker's
does, since this was the one dialog in the app with no keyboard way out -- the
host editor, the group editor, the import sheet and the terminal's card all
bind Cancel to `.cancelAction`, and Identities had neither. That went with the
sheet: a window closes with its own button or `⌘W`, and Escape closing one is
dialog behaviour. `⌫` on the list does what `-` does, and is handed nil with
nothing picked, as the SFTP window's Delete is.

## A password identity hands no key down

`Identity` carries a `keyPath` whatever its kind, and the sheet hides the Key
row when the kind is "A password". So the obvious thing happens: type a path,
switch the kind, and the path stays in the record with nothing on screen
showing it.

Four places treated it as inert —

- the sheet hides the Key row (`if identity.kind == .key`),
- `Identity.saysNothing` ignores the path for a password identity,
- `Identity.summary` appends "password" and never the path,
- `Validation.deletionWarning` switches on the kind and says such a host
  loses "the user and the password", never the key,

— and three did not: `Resolver.take(identity:)`, the walk up the groups in
`FromAbove`, and the group editor's own Key row (`passedKey`), which read the
path straight off the identity and so said a group passes down a key its hosts
never log in with. The deletion warning is the one that mattered: it
understated what deleting the identity costs those hosts, and that is the one
place somebody is being asked to decide something.

**The one test that would have caught it held over nothing.** It read

    @Test("a password identity fills in the user and leaves the key alone")
    func passwordFillsTheUser() {
        let switches = Identity(id: "i4", name: "switches", kind: .password, user: "root")
        ...
        #expect(out.keyPath == "")

and `switches` carries no key path at all, so the assertion is satisfied by an
identity that had no key to give. Its **name** claimed the kind was what kept
the key out; its body only ever said that nothing comes from nothing. That is
the shape of the four swept out for 0.5.0 — "a negative assertion needs its
premise pinned, or it holds over nothing" — and this one was found by reading
for that rule, not by the app misbehaving.

It was proved before it was fixed. The same claim with the path pinned failed
exactly as it should:

    Expectation failed: out.keyPath == ""
    out.keyPath → "~/.ssh/left-over"

The rule now lives in one place, `Identity.keyGiven` — the path for a key
identity, the empty string for a password one — which the resolver, the group
walk and the group editor's Key row all read. **The field keeps whatever was
typed in it**, so switching the kind back restores the path; what changed is
only what reaches a host. That also makes `SSHArgs.answering` more nearly
right, since it leads with `publickey` "where the host has a key", and a host
whose only key came from an identity that logs in with a password has none.

**It is a change to what reaches a host**, so it is worth saying what happens
to a list that relied on the old behaviour: a host whose key came only from an
identity marked "A password" stops being handed `-i`. That needs somebody to
have set the kind to a password while depending on the key, which the form has
been calling a password login all along — and the way out is one click, since
the path is still in the field: set the kind back to "A key on disk". Say so in
the release notes rather than leaving it to be found by a connection that stops
working.

Each of the three is held with a key identity beside it as the control, so a
resolver that had simply stopped carrying keys would fail too — and it was
driven both ways. With `keyGiven` put back to handing the path on whatever the
kind, the three tests fail at seven assertions between them: the model's own
rule, the resolver's `keyPath` and `keyPathFrom`, the absence of `-i` from the
argv, and the group walk's two.

One line did **not** fire under the break, and the reason is worth keeping.
`key.value == out.keyPath` holds the group editor's row and the resolver to
**each other**, which is what `passedPassword`'s comment asks of it — and
under the defect both were wrong together, so they agreed. A row told only to
agree is not pinned at all, so the test now pins its value as well, and
`passedKey` was lifted out of the view (as `passedPassword` already was) so
there is something to call.

## The pending password's owner

`IdentityDetail` held the password being typed in its own `@State`, beside

    .task(id: identity.id) {
        stored = !identity.id.isEmpty && Keychain.has(identity.id)
        password = ""
        ...
    }

and a draft's id changes from `""` to a real one the moment its name first
saves. So: press `+`, pick "A password", type the password, then type the
name — and half a second later the field empties itself. Nothing is said, and
the next thing that goes wrong is a connection refused with "Permission
denied", which reads as a wrong password rather than as no password at all.

The guard written for exactly this failure sat four lines below it:

    // **Typed and not Set was typed and lost**, in silence
    .onDisappear { if !password.isEmpty { set() } }

It never fires, because the view does not disappear. The row under it is the
same row, gaining an id.

**The password now belongs to `IdentitiesModel`**, which is the thing that
knows when a row is really being left — and, since this became a window,
the thing the controller can reach on the way out.
`IdentitiesModel.flushPassword` writes it under the row it was typed on, and
does so **before** the record's own guard can return early: an identity whose
name has just been cleared is not written, and the password typed on it still
belongs under the id it already has. `IdentitiesModel.filedUnder` says where
that is — the identity's own id, or nothing for a draft, which has no id to
file under yet, and nothing for a record that logs in with a key, so one typed
before the kind was changed is not filed against it. A row deleted, or a draft
discarded, **drops** the password rather than writing it, since a keychain item
filed under an identity nothing names any more is one nobody can ever reach.

The `"" -> id` transition now writes nothing at all: the password stays in the
field with Set live beside it, in plain sight. It is written when the row is
left or the window closes, so it cannot be lost either way.

**This half is not driven.** The suite can hold the decision (`filedUnder`)
but not the wiring, which is SwiftUI's lifecycle; the sequence that lost a
password wants walking by hand once.

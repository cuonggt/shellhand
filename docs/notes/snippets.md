# Snippets

Snippets came back on 2026-12-07, at the owner's word, after being cut with
keys and credentials in the MVP sweep. `CLAUDE.md` keeps the rules; this is
how each was arrived at, and what went wrong first.

The ask was Termius' shape: manage snippets the way it does, and let each host
attach one as its startup snippet.

## What came back, and what did not

The cut implementation is in the pre-reset bundle
(`~/Projects/shellhand-history-9e19a70.bundle`), and most of it was worth
having again. `Core/Snippets.swift` is largely its own work: the newline rule,
the warning about pasting several lines, the draft that is dropped when nobody
typed into it, and the idea that a snippet is used two ways that are not the
same thing.

What was **not** brought back is the `targets` field -- the hosts a snippet
remembered running on -- and with it `plan(targets:open:)`, `RunPlan` and the
multi-host run. That was the owner's call when the feature was scoped: the
manager, the startup snippet, and running one in the session in front. The old
code for it is in the bundle if it is ever wanted, and its one good idea is
worth repeating here, because it is not obvious: it ran the snippet in the
session **already open** on each host and opened nothing, since that shell may
have changed directory, hold variables, or have `sudo` still cached, and a
connection made fresh for the script has none of it.

Termius' own snippets have two things this does not: **packages**, which are
folders for them, and nothing at all for **variables** -- its docs say so
outright, "Termius does not support variables in the snippet editor yet". A
handful of snippets needs no folders, and a script with no substitution in it
is a script, so neither was built.

## A prompt, not a timer

This is the one that matters, and the cut implementation had it wrong.

It typed the startup snippet 400ms after the session reached `.connected` and
then sent it, with a comment explaining that the delay was for the banner. The
delay was indeed cosmetic; the problem is what `.connected` means here.

`.connected` is `SessionProgress.heardFromTheFarSide`, and that is true of
plenty that happens **before** authentication finishes:

- A host-key question and its echoed answer sit on the screen, and neither is
  one of ssh's own warnings, so a session reads as through the moment one is
  answered. `SessionProgress` does that on purpose and says so.
- A `Banner` is printed by the far side *before* authentication. It really is
  the far side talking, so no rule about whose words these are can discount
  it -- which is what killed the first fix attempted here, a rule that
  subtracted the host-key exchange the way `heardFromTheFarSide(typed:)`
  already subtracts a password prompt the tab typed into. That closes the
  host-key hole and leaves the banner one wide open.

In both cases ssh's password prompt may still be seconds away. **Characters
typed at a pty before a prompt appears are buffered and handed to it when it
comes**, with echo off -- so the script's first line goes to the far end as a
password attempt, in plain text, and the only trace is a failure in that
host's auth log. Nobody would ever find it from this end.

Nothing noticed in the cut era because a tab typing a password did not exist
then: that came in on 2026-11-08, long after this code was written and shortly
before it was deleted.

Three ways out were weighed:

1. **A longer settle.** Not a fix. There is no delay that distinguishes
   "banner, then shell" from "banner, then password prompt"; it only moves the
   race.
2. **ssh's own log.** The real signal: `-v` makes ssh log *Authenticated to*
   and *Entering interactive session*, and the app already captures ssh's
   stderr with `-E logPath`. This was the most honest answer and it was turned
   down on cost: `diagnostics` is that log, and `SessionEnding` reads its last
   words to say what a failure meant. Filling it with `debug1:` lines means
   filtering it, and the failure cards are among the most-walked parts of this
   app. A safety fix that risks those is a bad trade.
3. **A shell prompt.** What shipped. Nothing prints one before authentication
   is done, so it is a real signal rather than a guess about timing.

`StartupSnippet.looksLikeAPrompt` reads the **last** non-blank row, drops its
trailing whitespace, and asks whether it ends on one of five characters:
`$ # % > ❯`. The set is deliberately short, because every character added is
one more thing a banner could end a line with -- and the two kinds of wrong
here are not equal. A false positive is the failure this rule exists to
prevent. A false negative is a snippet that does not run: nothing happens,
nothing was sent anywhere, and the person can run it from the Terminal menu.
So an exotic `PS1` costs the startup snippet, and that is the way round to be
wrong.

Beside it, `readyToType` still asks that no host-key question and no password
prompt is up. `(yes/no/[fingerprint])? ` ends on a `?` and `password: ` on a
colon, so neither would pass the prompt test anyway -- they are read for
themselves rather than trusted to fail it by luck.

The rule is asked **every look** rather than once, and `startupSent` is set
only when the script has really gone. A script held back by a prompt therefore
goes as soon as the shell is there, rather than being abandoned. Past
`SessionProgress.settling` -- two minutes -- the watchdog stops reading the
screen and so stops asking, so a connection that spent that long
authenticating types nothing.

## By id, and the word for nothing

The cut implementation had a host name its startup snippet **by name**, which
is why `Snippets.problem` refused a snippet called `-` and why names had to be
unique. Identities, built since, point **by id**, so that renaming one takes
nothing with it and there is no rename to follow. This follows identities: the
store holds an id, the file holds a name.

That leaves the opt-out needing a representation. Empty already means "ask the
group above", so a host under a group that attaches to tmux has no way to say
it runs nothing -- and it needs one, which is the whole reason this is not a
plain pointer. `Snippets.nothing` is `-`, stored where an id goes. No id can
collide with it: `Store.newID` writes sixteen hex characters, which
`SnippetsTests.sentinelIsSafe` pins rather than assumes.

The unique-name rule survived the move to ids, for a reason that is now the
file's rather than the store's: the export writes `startup: '-'` for the
opt-out in the very field that otherwise names a snippet, so a snippet called
`-` could not be told from it. `Validation.problem(with: Snippet)` says so in
those words.

Three states means three places read the raw pointer rather than the resolved
name: `FromAbove.startupId`, so an editor can tell "nothing said" from "a
group said nothing runs"; `Resolved.startup`, which is empty for both, because
running nothing is running nothing; and the editors, which word the two apart.

## Two Nothings in one menu

Found by using the app on the day it shipped, which is the thing none of the
checks above could have done.

The group `capichi-dev` had no group above it naming a startup snippet, so its
Startup snippet menu read:

    Nothing
    ---
    capi
    ---
    Nothing

The first is what inheriting gives -- `inheritedTitle` with nothing above
reads "Nothing" -- and the last is the opt-out. Two items, the same word, no
way to tell them apart.

Wording them apart was the obvious fix and the wrong one. Where nothing above
names a snippet the two choices have the **same effect**, and they differ only
in what happens later: the opt-out pins the record to running nothing, so a
group given a snippet afterwards would not reach it, while inheriting follows.
One of the two is strictly better, so the menu should offer only that one --
which is exactly the rule agent forwarding already keeps, where moving the
switch back to what inheriting gives goes back to inheriting rather than
writing the same answer by hand.

So `Snippets.offersTheOptOut(inherited:)` is the gate, and it is one line: the
opt-out appears where inheriting would otherwise run something. A group that
itself opts out is the same case -- what reaches the record below is no
snippet -- and there the words do differ ("Nothing from Production"), so that
one is told apart by wording as well as by the same reasoning.

A record already holding the opt-out keeps it. Nothing rewrites it, the row
still reads Nothing, and picking the one Nothing on offer moves it to
inheriting, which is where it wanted to be.

## Version 3, which was never reused

A new field in the file usually means a new document version, and this one did
not need any. `Portable`'s own comment had already recorded why: "2 and 3 were
the credential and snippet sections, which this app no longer writes. The
numbers are not reused: a file announcing 3 means those sections wherever it
came from, and the sections are still read."

So the snippet section goes back to being a 3. Three consequences:

- Nothing had to be added to the reader's accepted range, which already took
  `1...syncFrom`.
- Every export written before the cut imports now, snippets and all, where
  until 2026-12-07 those sections were accepted, dropped, and reported in
  `passedOver`.
- `Portable.version` became the **highest** version of anything the list uses
  rather than a cascade, since a list can hold snippets (3) and settings (4)
  and identities (5) at once. A list with no snippets is still a 1 or a 4, as
  it was.

The section is **not** gated on the version, where identities are. That gate
exists because `identity` changed meaning at 5; `snippets:` has meant the same
thing wherever it appears, and a hand-written 1 that carries one is better read
than refused.

## macOS was rewriting the script

A `TextEditor` is an `NSTextView`, and an `NSTextView` has the system's "Smart
quotes and dashes" on by default. So `"` becomes `"`, `'` becomes `'`, and
`--` becomes an en dash -- as you type, in a box whose whole purpose is shell
script. A script with a curly quote in it fails on the far side with a message
about an unexpected token, several hops from the window that typed it, and
nothing on this Mac would ever show why.

SwiftUI has no modifier for it on macOS. `textInputAutocapitalization` is
iOS-only -- it is what the build failed on first -- and
`autocorrectionDisabled` reaches spelling rather than substitution. So
`ScriptEditor` is an `NSViewRepresentable` that makes the text view itself and
throws six switches: the three substitutions, spelling correction, continuous
spell checking and grammar.

Its one trap is in `updateNSView`: assigning `string` on every update rewrites
the document as somebody types in it, which sends the insertion point to the
end and loses the undo stack. Guarded with `!=`.

Being AppKit-backed, it cannot be checked with `ImageRenderer` like the views
this app renders in tests -- anything AppKit backs comes out a yellow
placeholder there. What is worth holding is out in `Snippets` instead.

## The script takes the slack

The detail pane holds a name, the script, and who runs it. An earlier draft
put all three in one `Form` with "Used by" listing every host, the way the
Identities window lists what points at an identity -- and that is the shape
`CLAUDE.md` already warns about: a dialog holding a long list **and** an
editor gives each its own band, or the editor scrolls off the top behind two
hundred rows.

So the script is a band of its own that takes whatever the window has, and
what runs it is one sentence underneath (`Snippets.runBy`). The window opens
at 820×600 rather than Identities' 820×520 for the same reason: at 520 the
editor had room for about eight lines.

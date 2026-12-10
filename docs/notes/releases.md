# Releases: how their rules were found

Moved here word for word from `CLAUDE.md`, which keeps each rule in a line or
three and links to the story it came from. They stand in the order they stood
there, so "above" and "below" mean in this file, unless a story names a rule
that stayed in `CLAUDE.md`. The last section is every release's own record,
from the first that proved an update end to end.

## The CDN

**The feed is served through a CDN that caches it for five minutes, so
pushing the appcast does not change what Sparkle sees.**
`raw.githubusercontent.com` answers with `cache-control: max-age=300`, so
for up to five minutes afterwards the live feed goes on naming the
**previous** version. Measured on 0.0.8: the appcast was pushed, `main`
held it, and the feed still offered 0.0.7 at `source-age: 267`; it turned
over about three minutes later, so the window is real but short. Checked
straight after publishing that reads exactly like a push that did not
land, and the next move looks like pushing again. Ask what `main` holds
instead — the blob sha through the API, against
`git rev-parse HEAD:appcast.xml` — which is the same question with no
cache in front of it. A cache-busting query string would dodge it and
prove nothing, since Sparkle asks the plain URL. Harmless in itself: an
app checking inside that window hears on its next check.
**Two corrections from 0.0.9, both of which had been read the wrong way.**
The **tap's cask is behind the same cache** — served from
`raw.githubusercontent.com` too — and on 0.0.8 it looked instant, which
read as casks being exempt. They are not. The rule is **per path, and only
for a path something fetched recently**: on 0.0.8 nothing had asked for the
cask before the push, so there was nothing cached to serve; on 0.0.9 the
previous release's own verification had warmed it, and it served 0.0.8 for
minutes after 0.0.9 was pushed. So a verification that passes straight
after a push may only mean that nobody had looked before — which is the
weaker claim. Both turned over about 200 seconds after the push on 0.0.9,
measured. **On 0.0.10 both came back at `source-age 0` at once**, which is
the same rule from the other side: nothing had asked for either path for
hours, so there was no stale copy to serve. An instant verification is not
evidence that caching is absent — only that nobody had looked lately.

## The appcast

**The appcast is written from a folder, so the folder has to hold every
version still being offered.** `generate_appcast` does not amend an
appcast; it rewrites it from the DMGs it is given, so a folder holding only
the new one produces a feed that has forgotten every earlier release. The
DMGs live in the GitHub releases, so the script fetches the past ones back
before generating. One `--download-url-prefix` covers the whole folder while
GitHub puts each version behind a tag of its own, which is why the enclosure
URLs are rewritten per version straight afterwards, from the version in each
filename.
**It also prunes, and 0.0.4 was the first release with enough history to
show it.** `generate_appcast` retired `Shellhand-0.0.1.dmg` into
`build/updates/old_updates` by itself — nothing here passes
`--maximum-versions` — so the feed carries the most recent few rather than
every release ever made, and 0.0.4's appcast lists three items, not four.
That is harmless: Sparkle offers the newest item, an app never needs a feed
entry for the version it is already on, and the retired DMG is still served
from its own GitHub release. Worth knowing before it looks like a version
has gone missing.
**And it orders and prunes by the integer build, not by the version
string** — which 0.0.10 was the first release able to show, since `0.0.10`
sorts **below** `0.0.9` as text. Had anything compared the short version as
a string the feed would have offered the wrong release, and an app on 0.0.9
would never have seen anything newer. It does not: the feed came out builds
10, 9, 8, newest first, with 0.0.7 retired and 0.0.8 kept. Checked rather
than reasoned, because the appcast step is skipped in a dry run and this was
the one release where a string comparison could have surfaced.

## notarytool's retries

**notarytool words a timed-out upload more than one way, and matching one of
them is as good as no retry at all.** The retry loop tested for the literal
string `timed out`. 0.0.4's run printed *"The request timed out"* and
recovered, which looked like proof the loop worked; 0.0.5's printed
`Error: HTTPClientError.connectTimeout` from the same flapping route, which
contains no such phrase, so it gave up after **one** attempt and threw a
whole signed build away. It matches a transport pattern now
(`timed out|timeout|httpclienterror|could not connect|connection
(lost|refused|reset)`, case-insensitively) and echoes what notarytool
actually said, so the next wording is visible rather than silent. A rejection
from Apple is about the thing being shipped and reads nothing like these, so
widening this does not risk retrying a real refusal. The second run then went
through on the first attempt, which is what a flapping route looks like.
**0.0.9 is where that widening paid for itself**, and it needed both halves
of it: **six** failed attempts in one run, three per submission, in **two**
wordings — `_kCFStreamErrorDomainKey=4` for the app and
`HTTPClientError.connectTimeout` for the DMG, the second being the exact one
that cost 0.0.5 a signed build. Matching either alone would have thrown this
release away twice. The echo is worth as much as the retry: both wordings are
in the log, so the pattern can be widened again from evidence rather than
from a guess at what Apple might say next.

## Every release

**0.0.1 through 0.0.12, then 0.1.0 through 0.1.7, and 0.2.0, are out**, each
tagged at the commit its DMG was built from, with the appcast on `main` and
the cask in `cuonggt/homebrew-tap` — whose clone on this Mac is Homebrew's
own, under `/opt/homebrew/Library/Taps`; see 0.0.12 for what it needs before
a cask is copied in.
The notarytool profile `Shellhand` is stored, the EdDSA key is backed up off
this disk, and release notes live at `docs/release-notes/<version>.md` —
write one per version or the update window comes up blank.

**Updating is proven.** An installed 0.0.1 found 0.0.2 on the live feed,
offered it with the release notes carried inside the appcast, downloaded it,
checked the EdDSA signature and installed it — and what landed verifies,
staples and passes Gatekeeper. 0.0.2 was cut for that purpose and earned it
twice over: it also exposed the delta bug above, which is unreachable on a
first release because there is no earlier version to make a delta against.
An installed 0.0.3 then took 0.0.4 the same way, from the menu item: what
landed is 0.0.4 (4), hardened, secure-timestamped, stapled, accepted by
Gatekeeper and verifying `--deep --strict`, with Sparkle relaunching the app
on a new pid and `brew info` dropping its upgrade arrow once the app matched
the cask. **But nobody was asked**, because this machine carries
`SUAutomaticallyUpdate = 1` while the shipped `Info.plist` sets neither that
key nor `SUEnableAutomaticChecks`. So that run proves the feed, the signature
and the install, and says **nothing** about the dialog a new user meets — the
"offered with the release notes, then installed on a click" half is still
proven only by 0.0.2.
**0.0.6 did it again, unasked and unwatched.** It was published, and minutes
later the installed copy at `/Applications/Shellhand.app` had replaced itself
— bundle mtime 06:34:24, its process started 06:34:26 — reporting 0.0.6 (6),
hardened, carrying the release build's own `Timestamp=27 Oct 2026 at
06:11:12`, `stapler validate` intact and Gatekeeper calling it a *Notarized
Developer ID*. Sparkle will not install an update whose EdDSA signature does
not check out, so that path is proven for 0.0.6 end to end: feed, signature,
download, install, relaunch. `brew list --cask --versions` still says
**0.0.1**, which is `auto_updates true` working as intended rather than a
discrepancy to fix. And **nobody was asked**, again, because this machine
carries `SUAutomaticallyUpdate = 1` — so the dialog a new user meets is
*still* proven only by 0.0.2, and no amount of updating on this Mac will
change that. Put the key aside first or it proves nothing — which was done
for 0.0.8, below.
**0.0.7 had not reached this machine's copy an hour after it went out — and
then it arrived at an hour and a quarter, which killed the explanation.** The
release was published at 10:49:45 on 2026-10-27 and the feed naming it pushed
at 10:50:06. The copy in `/Applications` had been relaunched at 09:02, Sparkle
looked then (`SULastCheckTime` 09:02:46 local), found 0.0.6 current, and —
with no `SUScheduledCheckInterval` set — was taken to be waiting its default
of a day. It was not. At **12:04:42** the bundle replaced itself with 0.0.7
and relaunched on a new pid at 12:04:44: hardened, stapled, Gatekeeper calling
it a *Notarized Developer ID*, carrying 0.0.7's own build timestamp. So 0.0.7
is proven end to end here as well — feed, signature, download, install,
relaunch — and **nobody was asked**, for the third time.
**What was wrong is the model, not the observation**, and this file has
already warned twice about building one from a single sighting. **Then it was
done again, in this very paragraph, within the hour** — which is why the
mistake is left in rather than tidied away. The first version of these lines
read *"Sparkle checks shortly after a launch, since the relaunch at 12:04:44
was followed by a check at 12:04:55"*, and reasoned on to a relaunch somewhere
between 09:02 and 12:04. That is one correlated pair turned into a rule, and
it is **false**: the same copy was quit and relaunched twice that afternoon
and `SULastCheckTime` stayed at 15:56:34 through both. The 12:04:55 check
followed an **update install**, which is not an ordinary launch. Nothing
replaces it — no account of when Sparkle looks is established here, and with
`SUScheduledCheckInterval` unset its documented default of a day is the only
answer anybody has. **Don't predict when a release will reach an installed
copy.** What is safe is the pair of bounds, both now seen on this Mac: a copy
may take one within ten minutes, and a copy that has just checked may not
hear for a day. The consequence is the certainty — an install relaunches the
app under whatever sessions are open — which is why **Check for Updates… is
still not triggered from here**. That is the user's call, and this arrival
shows it can happen without anyone making it.
What 0.0.7 shipped is the host-key fix — a question answered on a quiet
server no longer comes straight back, and a second Accept no longer types
`yes` into the shell — with the descriptor leak into terminals behind it.
**0.0.8 went out seven seconds after that install finished**, published at
12:04:49 at `8c83bb3` — close enough to be worth saying plainly: the copy
took 0.0.7, not 0.0.8, from the feed as it then stood. It leads with the folder
fix — a folder from a host arrived without its empty folders, and an empty
folder arrived as nothing while the transfer reported success — and carries
the two host-key ones behind it, a question wrapped across a narrow window
going unasked and an answered one coming back for an instant. The suite went
448 → 459. Verified before publishing and again after: `stapler validate` and
Gatekeeper on the DMG and on the app inside it, the DMG fetched back from
GitHub hashing to the digest in the cask, every appcast URL answering 200 with
the length the feed claims, all three items' notes byte-identical to their
`docs/release-notes` files, and the signature **reproduced** by re-signing the
DMG — Ed25519 is deterministic, so that is a check and not a second guess.
**And it arrived here nine minutes later**, unasked, which is the fourth time
running. The copy in `/Applications` replaced itself at 12:14:03 and
relaunched at 12:14:05, `SULastCheckTime` 12:14:04, carrying `Timestamp=27 Oct
2026 at 11:59:10` — the same secure timestamp read out of the DMG's own app
before publishing, so it is that build rather than a version string taken on
trust. The feed had turned over about three minutes after the push, and the
copy had it some seven minutes after that. So 0.0.8 is proven end to end as
well: feed, signature, download, install, relaunch. It is the sharpest
arrival yet, and it is what tightened the bound above from an hour to ten
minutes — written the same morning, on one sighting, and already too loose.
**The dialog a new user meets is proven now, on 0.0.8 — and it needed no
release.** Every version's DMG is still on disk, so the experiment is to
`ditto` **0.0.7** from `build/release/0.0.7/` over `/Applications`, put
`SUAutomaticallyUpdate` aside, and let the live feed — already offering 0.0.8
— do the rest. Sparkle's default is to **ask**, so an install that happens at
all has been through the dialog. It was, with the **release notes shown**:
offered, installed on a click, relaunched at 15:56:34 on 2026-10-27 as
0.0.8 (8) carrying `Timestamp=27 Oct 2026 at 11:59:10` — the same secure
timestamp as the app inside the published DMG, so it is that build —
hardened, verifying `--deep --strict`, stapled and accepted by Gatekeeper.
One release now holds the whole path instead of it being split across two:
feed, signature, the notes in the dialog, a click, install, relaunch.
**Nothing was published to do it and the app ended where it started**, which
is what makes it repeatable. The costs are the two to know about: quitting the
app drops any live session it is holding — check `pgrep -P <pid>` first, and
`lsof -a -p`, because `lsof` ORs its selectors without `-a` and will otherwise
list the whole machine's sockets — and borrowing the preference domain has a
trap of its own, noted above.

**0.0.9 carries the two transfer fixes that 0.0.8's folder work turned up**,
published at `bc3f309` and live on every surface — release, feed, cask and
tap. It leads with symlinks: left behind entirely coming down, and going up
turned into a copy of the target's bytes, an empty folder, or nothing at all.
Behind it is the folder whose `mkdir` was refused and said nothing about it.
The suite went 459 → 466. Verified the same way as 0.0.8, before publishing
and again after: `stapler validate` and Gatekeeper on the DMG and on the app
inside it, the DMG fetched back from GitHub hashing to the cask's digest,
every appcast URL answering 200 with the length the feed claims, all three
items' notes byte-identical to their `docs/release-notes` files, and the
signature reproduced by re-signing. **The `mkdir` fix waited a release on
purpose** — one conditional fix is a thin release, and holding it until the
symlink work gave it company made a note about one thing rather than two.

**0.0.10 is the host window's shape rather than a fix**, published at
`87ba111` and live on release, feed, cask and tap. Picking a host no longer
takes the list away: the list stays with the host highlighted, its details
moved to the inspector, and where the pane is **looking** came apart from what
is **selected** — see the `Browsing` note above, and do not put them back
together. The suite went 466 → 479. Verified the way 0.0.8 and 0.0.9 were,
before publishing and again after, with the one addition this release needed:
the feed's ordering, since `0.0.10` sorts below `0.0.9` as a string.
**What it cost to get right is worth more than the feature.** A double-click
to connect went in, was made a `simultaneousGesture` to stop it taking the
click, and came out altogether a day later because it made **every** single
click wait out the system's double-click interval. No probe here could have
seen that — a synthetic click does nothing in this app, proven with a control
— and a user felt it on the first click. Ask for a hand on the mouse when the
question is only answerable by one.

**0.0.11 finished what 0.0.10 started**, published at `3f8e02d` and live on
release, feed, cask and tap. Clicking a host opens the panel on the right, two
clicks connect, a right-click gives the sidebar's own menu acting on the host
clicked rather than the one selected, the arrow keys reach the list in rows or
cards with Return connecting, and a file dropped from Finder that cannot be
copied says so. The suite went 479 → 495. Verified the way the last three
were, and Apple's notary route was flapping again — a credentials check timed
out and answered on retry, and the DMG's submission needed one attempt before
it went through, which is the widened pattern earning its place for the second
release running.
**Every one of those five came from somebody using the app**, not from a test
or a sweep: the layout change shipped in 0.0.10 and the gaps in it showed up
within a day of real use. The double-click alone took three attempts — see
the pane's own note — and two of them were handed over as done before a hand
on the mouse said otherwise. **The suite is 495 checks and it could not have
found any of this.** That is not an argument against the suite; it is the
reminder that what it covers and what a user meets are different sets, and
this release is entirely the second one.

**0.0.12 is the first release that reads your machines and your ssh config,
not only your list**, published at `86b345d` and live on release, feed, cask
and tap. It leads with the marks: a host is drawn with its distribution's own
logo — 30 of them, generated by `tools/osmarks.swift` from the CC0 sources in
`tools/logos/` — learned by reading the host's own `/etc/os-release` over a
connection of its own, and asked again once a day so a rebuilt machine
corrects itself. Then what ssh's own config does to a host, all of it built,
drawn and tested in earlier releases and never handed anything to work with:
the clash warning fires, the jump host row stops saying a host has none while
ssh takes it through a bastion, a `ProxyCommand` gets a row of its own, and a
host named for an entry on the same machine is reached by that name. Behind
those, four fixes — Option types characters, with Meta a switch in Settings;
closing, reconnecting or quitting asks before it drops a live session; an
`Include` that branches back into its own folder no longer holds the welcome
and the import up for a minute; and a local shell opened on a fresh install is
no longer hidden behind the welcome — with the palette picker in the inspector
and the inset terminal beside them. The suite went 495 → 570.
Verified the way 0.0.8 to 0.0.11 were. **Before publishing:** Gatekeeper,
`codesign --deep --strict` and `stapler validate` on the app **inside** the
DMG as well as the one in the build products; the DMG's staple; all three feed
items' notes identical to their `docs/release-notes` files; the 0.0.12 item's
length equal to the DMG's size; and the signature reproduced by re-signing.
**After:** every appcast URL answering 200 at the length the feed claims; the
DMG fetched back from GitHub hashing to the digest in **both** casks, this
repository's and the tap's as GitHub serves it; the feed's blob on `main`
matching the local one through the API; and the release page's notes identical
to the file. Apple's notary route held this time — both submissions went
through on the first attempt — and the CDN in front of the feed had nothing
cached, serving 0.0.12 at `source-age 0`: nobody had asked lately, which is the
0.0.10 rule again.
**Hash the DMG as it streams, not from a saved copy.** The first after-check
deleted a scratch folder and wrote the DMG to disk, and it was refused;
`curl -sL <url> | shasum -a 256` asks the same question and needs neither.
**The tap is Homebrew's own clone, at
`/opt/homebrew/Library/Taps/cuonggt/homebrew-tap`, and it was three commits
behind its remote**: 0.0.9 to 0.0.11 had been committed outside it, so a cask
copied straight in would have been committed on a stale base. Fetch and
`git merge --ff-only origin/master` first; once the cask is copied in, the diff
should be the `version` and the `sha256` and nothing else. Every cask update
has used the message "Update the shellhand cask to <version>".
**Two of its fixes came from reading, not from use and not from the suite.**
The close switch had done nothing since 0.0.1 and Option had been Meta in every
release, and neither showed from where anybody stood: the suite presses no
keys and reads no preferences, and on a US keyboard Option-as-Meta looks like a
feature. A review that grepped one preference key and read SwiftTerm's
`keyDown` found both in one sitting. And the drive that proved the closing
questions on screen corrected a claim the code and this file had both just
made — that ⌘W with the Hosts tab in front closes the window. It closes
nothing.

**0.1.0 is what people expect of a terminal before they expect anything
new**, published at `00c7b77` and live on release, feed, cask and tap. It
leads with Quick Connect reaching machines that are not in the list —
`user@host:port`, a bare host, `[v6]:port` or an `ssh://` link, offered as one
more row and opened as a `Host` with an empty id, so nothing is saved. Then
the tabs: ⇧⌘] and ⇧⌘[, and ⌃⇥ and ⌃⇧⇥, step through the strip, ⌘T opens
another of the session in front rather than the host selected, and a tab has
a menu of its own. Behind those, the terminal's font can be any monospaced
family installed, Clear Scrollback is on ⌥⌘K, Export… and a Help menu are
where people look for them, and the inspector's destination has a line of its
own instead of breaking inside an address. The suite went 570 → 622.
Verified the way 0.0.12 was, and everything passed both times. **Before
publishing:** Gatekeeper, `codesign --deep --strict` and `stapler validate`
on the app **inside** the DMG as well as the one in the build products; the
DMG's staple; all three feed items' notes identical to their
`docs/release-notes` files; the 0.1.0 item's length equal to the DMG's size;
the signature reproduced by re-signing; and the cask's digest the DMG's.
**After:** every appcast URL answering 200 at the length the feed claims; the
DMG streamed back from GitHub hashing to the built one and to **both** casks,
this repository's and the tap's as GitHub serves them, which say 0.1.0 and
are the same file; the feed's blob on `main` matching the local one through
the API; and the release page's notes byte-identical to the file. Both
notarizations went through on the first attempt again, the CDN had nothing
cached for the feed or the tap's cask and served 0.1.0 at `source-age 0`, and
the tap's clone was level with its remote this time — 0.0.12 was committed
from it — so the cask went straight in, its diff the `version` and the
`sha256` and nothing else.
**The first version past 0.0.x, and nothing in the pipeline leaned on the old
shape**: the per-version rewrite put `Shellhand-0.1.0.dmg` under `v0.1.0`,
and the feed came out by build — 13, 12, 11 — with 0.0.10 retired as old
versions are. As text `0.1.0` sorts above `0.0.12` anyway, so this release
could not have caught a string comparison; 0.0.10 was the one that could, and
it held.
**`gh … --jq .body` reads one line longer than the notes it came from**, and
that is the check, not the release. The body keeps the file's own final
newline and `--jq` prints one more, so a `cmp` against the file fails on a
blank last line that nobody wrote. Compare the exact string instead — `body`
out of `gh api repos/cuonggt/shellhand/releases/tags/v<version>`, read as JSON
— which came back identical, 2,954 characters each.
**The copy in `/Applications` was still on 0.0.11 half an hour later**, and
that was no delivery failing: its `SULastCheckTime` was 23:26 on 28 October,
before 0.0.12 went out at 10:18 the next morning, so it had not looked since
either release existed. Nothing here asked it to, which is still the rule.

**0.1.1 is the first release from the list for a second user, and most of it
is things that used to fail without a word**, published at `4a1a8a3` and live
on release, feed, cask and tap. A terminal keeps 10,000 lines, which waited
on the watchdog reading the screen only around connecting — see its note
above, and the jump-chain catch that shaped it. A settings file that cannot
be used is named by an alert when the window opens, where every release before
ignored it, and a YAML import with a mistake in it is refused with the line
and column instead of arriving as an empty list. Settings ▸ General has a
switch for asking hosts what they run, on as before, and Report a Problem…
opens the issue form, with Discussions on for questions. The suite went
622 → 643.
Verified the way 0.1.0 was, and everything passed both times. **Before
publishing:** the script's own checks — signed, timestamped, universal, 0.1.1
(14), both notarizations accepted on the first attempt, Gatekeeper accepting
the app and the DMG — and on top of them Gatekeeper, `codesign --deep
--strict` and `stapler validate` on the app **inside** the DMG; the DMG's
staple; all three feed items' notes identical to their files, each served
from its own release; the 0.1.1 item's length equal to the DMG's size; the
signature reproduced by re-signing; and the cask's digest the DMG's.
**After:** every appcast URL answering 200 at the length the feed claims; the
DMG streamed back from GitHub hashing to the built one and to **both** casks,
which say 0.1.1 and are the same file; the feed's blob on `main` matching the
local one through the API; and the release page's notes byte-identical to the
file, compared as JSON this time. The CDN had nothing cached for either path
again, and the tap's clone was level with its remote, so the cask went
straight in, its diff the `version` and the `sha256`.
**Warnings, and one false alarm, none of them the release's.**
`generate_appcast` printed ten "failed to move" warnings: it retires every DMG
past the feed's few into `build/updates/old_updates`, and copies of them from
earlier runs sit both there and in the folder, so every move collides. It is
local housekeeping, and the feed checked out. The false alarm was the
pre-publish check calling the signature mismatched when it was identical:
**a base64 signature ends in `=`, so a greedy `sed 's/.*="//'` runs on to its
padding and leaves nothing.** Anchor the extraction at the attribute's name.
It is the `--jq` lesson in another key — when a check fails, read both values
before believing either.
**One thing it ships is still unseen working**: the issue form's version
fields arriving filled in rests on GitHub's documentation, since nothing here
could open the page signed in. The Hosts section was looked at after
publishing, on a scratch copy opened with `open -g` and Settings opened by
AXPress on its menu item: the switch, its caption and the corrected "read
each time Shellhand opens" all read back, and the window photographed as
built. **System Events would not name that window**: matching `name of` it
against "General" found nothing and `size of` it failed, while
`value of attribute "AXTitle"` said "General". Find a Settings window by
that attribute or by what it holds.
**The copy in `/Applications` still has 0.0.11, and that is no puzzle any
more**: it is not running, and Sparkle only looks while the app is open — its
`SULastCheckTime` was still 23:26 on 28 October after 0.1.1 went out.

**0.1.2 is what a walk through the whole interface found**, published at
`d497184` and live on release, feed, cask and tap. It leads with an SFTP pane
that could delete a file on this Mac while it named a host — up to 0.1.1 a
Delete made while a pane was connecting, or after its host refused, went to
the same path here — and with deletes on this Mac going to the Trash. Behind
those, the other bugs the walk turned up: SFTP errors drawn nowhere,
transfers stopped without a word by closing the window, a group's menu acting
on another group, and the host editor losing its edits on a failed save. Then
the host list telling the truth about what it holds, with a way back to All
Hosts; menus acting on the session in front; one spelling of a destination;
and an inspector for a group, a local shell and a ⌘K machine, which can now
be saved as a host. The suite went 643 → 677, and CI passed it on GitHub's
Mac, with Xcode 26.6, at `f858355` — the tagged commit's code with the feed
and cask on top, since the run for `d497184` itself was cancelled by that
push.
Verified the way 0.1.1 was, and everything passed. **Before publishing:** the
script's own checks — signed, timestamped, universal, 0.1.2 (15), both
notarizations accepted, Gatekeeper accepting the app and the DMG — and on top
of them Gatekeeper, `codesign --deep --strict` and `stapler validate` on the
app **inside** the DMG; the DMG's staple; all three feed items' notes
identical to their files, each served from its own release; the 0.1.2 item's
length equal to the DMG's size; the signature reproduced by re-signing; and
the cask's digest the DMG's. **After:** every appcast URL answering 200 at the
length the feed claims; the DMG streamed back from GitHub hashing to the built
one and to **both** casks; the feed's blob on `main` and the tap's cask blob
on `master` matching the committed ones through the API; and the release
page's notes identical to the file, compared as JSON, with the tagged commit
as its target. The tap's clone was level with its remote, and the cask's diff
there was the `version` and the `sha256`. The DMG's first notarization could
not reach Apple and the retry took it thirty seconds later, and
`generate_appcast` printed eleven "failed to move" warnings, the housekeeping
described above.
**Looking before building found what the suite could not.** A scratch copy,
driven through eight states on the README picture's host list, showed three
things wrong: What will run wrapping the end of a `ProxyCommand` back to an
argument's indent, where its jump host read as a second destination; a label
halfway down a value with its caption under it; and a tab opened from ⌘K
reading "root@127.0.0.1:1 — 1", the port taken for a folder. The first two
were new in this release and the third as old as ⌘K's typed machines; all
three were fixed before the build, in `d07d413`.
**The Mac was in use, and that decided how the fixes were seen.** An idle
wait came true once, but behind a locked screen, and the drive's lock check
refused; after that the Mac never sat untouched for ten seconds in ten
minutes — the trackpad, by the `UserIsActive` assertion WindowServer held for
it — and the drive lost the front twice. Rather than take it a third time, the layout was
checked by rendering the same SwiftUI — `ValueRow` cut verbatim from the
source, the What will run block as written — with `ImageRenderer` from a
script, which needs no window and no focus. That checks the layout, not the
running app; the group inspector's stacked buttons were photographed in the
app itself.
**The desktop app's `.claude/` made the tree dirty to `release.sh`**: it
keeps its `launch.json` and its worktrees there, untracked, and the script
counts anything `git status --porcelain` prints. The build ran with
`--allow-dirty` once the porcelain said exactly `?? .claude/` and nothing
else, so the DMG is still the commit the tag names.

**0.1.3 is the UI/UX review's last three phases**, published at `7e2c548`
and live on release, feed, cask and tap. Phase 3 made a session say what it
is doing: the route and the time while connecting, with Stop Connecting on
⌘.; an ending in words, with ssh's own line explained; a host-key sheet that
names the hop; tab states as a symbol and words; and Reconnect in place.
Phase 4 made SFTP lead somewhere: a host it cannot open says why, with Open
in Terminal and Try Again; the window answers to its own keys; and transfers
say which way they go and can be retried. Phase 5 made the app consistent:
palettes chosen by looking everywhere, an import that runs on exactly what it
previewed, one settings file that Settings can make, deletes that say what
else goes, ⌘F for hosts, a tag bar that wraps, and no strip holding a lone
Hosts tab. The suite went 677 → 737, and CI passed it on GitHub's Mac at
`7c36c21` — the tagged commit's code with the feed and cask on top, the run
for `7e2c548` itself again cancelled by that push.
Verified the way 0.1.2 was, and everything passed. **Before publishing:** the
app inside the DMG accepted by Gatekeeper as notarized, stapled, 0.1.3 (16),
with the hardened runtime and a timestamp; the DMG's staple; all three feed
items' notes identical to their files, each served from its own release; the
0.1.3 item's length the DMG's size; the signature reproduced by re-signing;
and the cask's digest the DMG's. **After:** every appcast URL answering 200
at the length the feed claims; the DMG streamed back from GitHub hashing to
the built one and to both casks; the feed's and the tap's cask blobs matching
the committed ones through the API; and the release page's notes identical
to the file, with the tagged commit as its target. Both notarizations went
through the first time, and `generate_appcast` printed twelve "failed to
move" warnings, the housekeeping described above.
**Fetch the tag before comparing the release's target to it.** `gh release
create` makes the tag on GitHub, not in this clone, so the after-check's
`git rev-list -n1 v0.1.3` found nothing and reported the release's target as
a mismatch against an empty string. Once `git fetch origin tag v0.1.3` had
brought it here, the tag named `7e2c548` and everything matched.
**Looking before building found two things, and one was the look's own
doing.** The first drive of Phase 5's screens, on a scratch copy, found the
delete warning calling bastion "the jump host for 2 groups" when six hosts
go through it — it counted jump fields rather than what reaches each host.
It also found File ▸ Import… opening on its user's own `~/.ssh/config` and
listing two of their hosts in its preview: the resolver read the run's own
ssh config under test, but the import sheet and the welcome still read the
real one. Nothing was imported, and the picture was deleted at once. Both
were fixed before the build, in `0795548`, and the second drive read the
import sheet's file field before photographing it, ready to stop without a
picture had it named anything under `.ssh`. The Mac sat idle through both
drives, so this release was looked at in the app itself rather than
rendered.

**0.1.4 is what came after 0.1.3**, published at `dc2a447` and live on
release, feed, cask and tap. Renaming a host now takes the jump fields that
named it along, in the rename's own transaction, and the editor says what
will follow before Save — a gap written down since 0.1.3's delete warning;
the window opens with the keyboard in the host list, where every release
had given it to the search field; and a host called bastion is no longer
offered itself as the Through field's example. Behind those, every `ssh` a
run under test starts is handed the run's own config, and the README's
picture and the site's images were retaken for 0.1.3's look. The suite went
737 → 746, and CI passed it on GitHub's Mac at `7504dbe` — the tagged
commit's code with the feed and cask on top, the run for `dc2a447` itself
cancelled by that push — as it had the code's last change, `f735ae1`.
Verified the way 0.1.3 was, and everything passed, with the tag fetched
before the after-check this time, so the release's target matched on the
first run. Both notarizations went through the first time, and
`generate_appcast` printed thirteen "failed to move" warnings.
**Nothing was driven for the release itself**: each change had been seen on
a scratch copy as it was made — the rename note in the editor's footer, the
keys at launch before and after, the new picture — so the build followed the
notes and the bump directly. The user's own Debug copy was open twice along
the way: quit with their word, by `tell application` with the build's path,
which asks before dropping a session as ⌘Q does, for the picture; left
alone, with a session in it, for a suite run built elsewhere.

**0.1.5 is what a walk through the whole window found after 0.1.4**,
published at `d3da461` and live on release, feed, cask and tap. Four bugs,
each fixed on its own and checked on a scratch copy: ⌘W closing the whole
window since 0.1.3, because the system's own Close had taken the key from
Close Tab; a session shown connected as soon as ssh printed a warning —
a key file that was not there — while it was still trying; Show Beside
widening the window past the screen, because the `HSplitView` sized its
sides from the terminal views' own frames; and an import moving hosts
already filed into the group typed for new ones. The suite went 746 → 753,
and CI passed it on GitHub's Mac at `e600ac3` — the tagged commit's code
with the feed and cask on top, the run for `d3da461` itself cancelled by
that push. Verified the way 0.1.4 was, and everything passed, the tag
fetched before the after-check; both notarizations went through the first
time, and `generate_appcast` printed fourteen "failed to move" warnings.
**How the walk went.** Four drives on a scratch copy, built apart in
`build/walk`: the host window with both editors and every menu, sessions
against a silent listener and a refusal on loopback, the SFTP window, and
Settings, import, export and the welcome — 34 photographs, with every static
text and every menu item dumped beside them, and the preferences given back
byte for byte each time. Four reviewers read one drive each, and every
finding ranked was checked against its photograph, its menu dump or the
code before it was. The ⌘W finding was read off the menus, where Close Tab
had no key, and confirmed with one ⌘W pressed as a key. That confirming
drive also connected a documentation address by mistake (the driving notes
have why), and its screen is how the connecting bug was found. **Still open
from the walk**: two sessions of one name sharing a ⌘ number in the Window
menu; menu items enabled with SFTP or Settings in front that do nothing;
Delete Group saying its hosts move to the top of the list when most stay in
the groups inside it, and not that what it passes down goes too; the
palette picker running off the bottom of Settings; and macOS's own window
tabs still offered in View and Window.

**0.1.6 is the rest of what the walk found**, published at `8fb0482` and
live on release, feed, cask and tap: the five bugs 0.1.5 left open, and
the three inconsistencies first in line after them. The menus offer only
what works — File's New items, Import and Quick Connect greyed away from the
host window, SFTP with nothing to open it from, Reconnect on a local shell
— with macOS's own window tabs switched off and sessions of one name told
apart in the Window menu; Delete Group says what moves and what goes; the
palette picker fits the window it opens over; the SFTP window opens with the
keyboard in This Mac's list; and the host editor says "from Production" and
calls the jump host and agent forwarding what everything else calls them.
The suite went 753 → 756, and CI passed it on GitHub's Mac at `ccc51ae` —
the tagged commit's code with the feed and cask on top, the run for
`8fb0482` itself cancelled by that push — as it had the code's last change,
`2a5a468`.
Verified the way 0.1.5 was, and everything passed, the tag fetched first;
both notarizations went through the first time, and `generate_appcast`
printed fifteen "failed to move" warnings. **The DMG grew 434KB with little
code to show for it**, so before publishing it was mounted beside 0.1.5's
and the two compared file by file: the same 87 files, the app's binary 52KB
bigger and nothing else changed. The rest was compression.
**Each fix was checked on a scratch copy as it was made**, by reading the
menus, the editors' words and what holds the keyboard, and once more after
all of them. One of those checks pressed ⌘B with db-01 still selected, and
SFTP connected to its documentation address through bastion's; nothing
answered, and the driving notes have the rule it cost. **What the walk still
has**, smaller than all of the above: SFTP's empty side saying "0 items" and
"Copy to Choose a host"; Quick Connect's "Not in your list" under a host
that is in it; "Show Beside" while a pane is beside; the import's group
field looking like a value already chosen; the editor's command still on
one line; New Host's greyed Add with no reason given; and the polish after
those.

**0.1.7 is the last of what the walk found**, published at `f6ae472` and
live on release, feed, cask and tap: the six smaller things 0.1.6 left. An
SFTP side pointed nowhere counts nothing, and the other side's Copy is plain
Copy; ⌘K's typed row says "As typed, without web's settings" under the
saved host it reaches; ⌘D's item says Hide Beside while a tab is beside;
the import's group is a field beside its label; the host editor draws its
command one argument a line, as the inspector does, in a box that hugs it
up to six lines and scrolls past that; and New Host says what it needs from
the start, quietly, as New Group now does too, rather than as a warning.
The suite went 756 → 759, and CI passed it on GitHub's Mac at `5c9cab1` —
the tagged commit's code with the feed and cask on top, the run for
`f6ae472` itself cancelled by that push — as it had the code's last change,
`6b57bfb`.
Verified the way 0.1.6 was, and everything passed, the tag fetched first;
both notarizations went through the first time, and `generate_appcast`
printed sixteen "failed to move" warnings. The DMG came out 25KB smaller
than 0.1.6's, so there was nothing to compare file by file.
**Each fix was checked on a scratch copy as it was made**, and the host
editor's new height was measured rather than reasoned: at 695/615 both tabs
fitted a host behind a jump host with 4pt to spare, and a problem along the
foot then overran them by 19, where 650/570 had held one line there. So it
is 720/640, checked with nothing scrolling as opened, with a problem
showing, and on a host whose command passes six lines. **The walk's list is
empty.**

**0.2.0 is the second walk's release**, published at `1a18cca` and live on
release, feed, cask and tap. It carries 156 commits, which is why it is a
minor rather than a patch. Two of them are things a user could have hit: at
the window's narrowest, picking a group in the sidebar aborted 0.1.7 and
everything before it, and at the default window size 0.1.7's host editor hung
below the bottom edge with Save under it. The rest is the host list under a
narrow pane, the tab strip sharing its room by what each name needs, the
inspector describing a machine typed into ⌘K and a local shell — it said
"Nothing selected" for both, so a ⌘K machine could not be saved from anywhere
— SFTP's refusal drawn as the terminal's card for the same failure, the
controls that stood live and did nothing, one name per setting wherever it is
shown, and a long tail of alignment. The suite went 759 → 806; `window-check`
passed, the narrowest-window probe included, which crashed 0.1.7 three times
in three; and CI passed on GitHub's Mac at `cd0be27` — the tagged commit's
code with the feed and cask on top, the run for `1a18cca` itself cancelled by
that push.
Verified the way 0.1.7 was, the tag fetched first, and everything passed: the
tag, the release's target and the bump commit all resolve to `1a18cca`; the
DMG hashed as it streamed to `00efdc3e`; the release notes compared as JSON,
identical but for a trailing newline; `appcast.xml` and the cask compared on
`main` through the API against `git rev-parse HEAD:<path>`, both matching;
every enclosure in the feed fetched, 302 then 200 at the length the appcast
claims; the feed read at the address a shipped build asks for, offering 0.2.0
first; and the tap's cask read through the API rather than the CDN, the same
blob as this repository's and naming the DMG's digest, with `brew info`
resolving it to 0.2.0 beside its own install record of 0.0.1 — which is
`auto_updates` doing its job, not a discrepancy to fix. Both notarizations went through the first time, and
`generate_appcast` printed seventeen "failed to move" warnings while moving
two files. The DMG came out 245KB larger than 0.1.7's, +1.69%, against 3,236
lines added and 806 removed across 42 files with six new views, doubled by a
universal binary — proportionate, so there was nothing to compare file by
file.
**The published notes say "Two walks through the whole window after 0.1.7"
where it was the second walk**, the first having been after 0.1.4 and emptied
by 0.1.7. The appcast's copy is signed, so it was left as it stands.

**0.3.0 is syncing, and the logins that had to come first**, published at
`2807f05` and live on release, feed, cask and tap. It carries 18 commits,
which is why it is a minor rather than a patch: a host list can now follow
you between Macs, through a folder something else carries or through one of
your own hosts over SFTP, and on the way there identities, a password kept
for a host or a group, and an SFTP window that can log in with one all
arrived at the owner's word.

**No walk ran in this cycle**, and the release record is the first since
0.1.2 that is not a walk's list. A walk wants reading by somebody other than
whoever built the thing, which was not available; `window-check.sh` was
extended instead, and now drives Settings as well as the window — it reaches
the Sync pane by arrowing the sidebar, and holds that the pane comes up off
whatever the user has chosen for their own list. That last one is a guard
rather than a nicety: a copy opened with `--db` used to read the real sync
folder and would have written a drive's seeded hosts into the user's own
file.

**Verified before it went out**: the DMG grew from 14.38MB to 15.23MB, and
the two were mounted side by side rather than the growth being taken on
trust — identical inventories, every file the same size but the binary,
34.39MB to 36.51MB, which is the new Swift and nothing else. **And after**:
the tag resolves to the commit the release names, the download hashes to the
`ad56cd0b…` the cask carries, the appcast blob on `main` matches what was
pushed rather than a CDN copy of something older, and the feed's first URL
answers 200 with the asset's own length.

**What is still unproven is two actual Macs.** Nothing in the suite has
crossed a network, an iCloud Drive or a git remote: the fold is driven as a
rule, through a real folder with a real watcher, and through macOS's own
`sshd` on loopback. The latency, and the half-written file a real sync
service leaves while it lands a new copy, are theory. `Syncing.fold` says a
broken file rather than dropping it, and that is the path to watch first.

**0.4.0 keeps its own record of host keys, and closes the walk after 0.3.0**,
published at `ed40872` and live on release, feed, cask and tap. Seventeen
commits of its own, past the two that closed 0.3.0 out.

The one thing in it that is not the walk's is that record: host keys go in a
file of this app's own beside the store, seeded once from
`~/.ssh/known_hosts` so a machine your shell already trusts is not asked
about again, and after that one copy nothing of yours is read or written.
Trusting a host here used to write the file your own shell reads, which made
a rotated key the same warning in two places, each waiting for the other to
be put right. The quoting, asking for `UpdateHostKeys` by name, and giving
every hop its own were all found rather than designed —
[its own known_hosts](engine.md#its-own-known_hosts) has them — and the line
the window shows and copies leaves the setting out, at the owner's word,
since it says nothing about the host and would carry an absolute path off
this Mac into every screenshot anybody shares.

The sidebar is the rest of what a user sees, all of it at the owner's word:
Hosts heads the tree, All Hosts is the row under it, and the groups and
Ungrouped are inside All Hosts, one level in as a group's own hosts are.
**All Hosts is a row the list selects**, where it had been a button since
0.1.2 precisely so that the selection could only ever be a host or a group —
so the third case had to be answered everywhere `Selection` is switched on,
and each answer was a decision. Each group's row says how many hosts are
beneath it, as All Hosts says its own. And the pane lists **every** group at
All Hosts, named by its path, which is the walk's first named-and-left
finding fixed.

**The suite went 958 → 988**, and five of this cycle's commits are
`window-check` guards rather than features. It settled the walk's open
question — whether either editor's Advanced tab has ever been read — by
finding that it had **not**: System Events gives a segmented picker's
segments no name at all, so the match could not fire, the `try` round it
swallowed the miss, and "Advanced fits" had been General measured twice for
as long as that line existed. It says which bundle it is driving and what
version that bundle thinks it is, after a run against a stale **0.2.0**
build was read as Settings having lost its Sync pane. It raises its own copy
before **every** menu read rather than once at the top. And it waits on the
**last** migration table when seeding rather than the first, where the app
was killed mid-migration and the run reported the schema as broken against a
build that was correct — read first as this cycle's own change and then
probed, which found every table there inside a second. CI passed at
`2c6526d`, the tagged commit's code with the feed and cask on top, the run
for `ed40872` itself cancelled by that push — the same shape as 0.2.0's.

**The release run stopped at notarization**: *"No Keychain password item
found for profile: Shellhand"*. The profile was simply gone — the login
keychain was unlocked and held no notarytool saved-creds item at all. That
is the **second** of the two release credentials to vanish from this Mac,
after the Sparkle key between 0.2.0 and 0.3.0, and the line in this
repository saying so asserted both were in place. **Check them before a
release rather than reading that line** — it says to check now. Re-stored by
the owner, who is the only one who can since it asks for an app-specific
password, the run went straight through, both notarizations first time.

**Verified after it went out**, every link against GitHub rather than a
local exit code: the tag fetched back resolves to `ed40872f0213…`, which is
the release's target; the DMG hashed to `fb2a4626…` as it streamed from the
release, matching both what was built and what the cask carries;
`appcast.xml` and the cask compared on `main` by blob sha through the API
against `git rev-parse HEAD:<path>`, which is what sidesteps the CDN; and
the feed's own URL answered 302 then 200 at 16,004,243 bytes, the asset's
own length. The published notes differ from `docs/release-notes/0.4.0.md` by
one trailing blank line GitHub added. The DMG grew 30KB, +0.19%, against
1,962 lines added and 313 removed across 52 files — proportionate, so there
was nothing to mount and compare.

**The tap's clone was two versions behind**, at 0.2.0 while the remote
already had 0.3.0. Fast-forwarding `e1a2566..926b5fe` before copying the
cask in is what kept 0.3.0's commit from being clobbered, and the diff that
then went in was exactly two lines, the version and the digest moving
together.

**Named and left**, each real and below the threshold:

- **Ungrouped carries no count** where every group now has one. Its row is a
  `header`, the case shared with "Hosts" and "Matching", so giving it one
  means an optional count on a case that mostly should not carry one.

  **Fixed since (2026-12-06), and the reason written here for leaving it was
  the wrong way round.** An optional count on `header` would indeed have
  been wrong — but that was never the choice, because Ungrouped is not a
  header. It is a **place**: a host dropped on it is taken out of its group,
  which is how one is unfiled by hand, where "Hosts" heads the tree and
  "Matching" labels a search and neither of those is anywhere. Being built
  as a header is also why the view had to match on its row id to know it
  took a drop. So it has a case of its own, `ungrouped(count:)`, and the id
  match is gone with it. The count is the loose hosts' own number and not
  the tree's at `""`, which is the parent id of every top-level group as
  well as the group id of a host filed nowhere, and so answers with the
  whole list. Its row became `UngroupedRow`, a view like its three
  neighbours rather than a `Text` built inline, which is what let the counts
  be read off the render (`Tests/SidebarCountsTests.swift`): All Hosts', a
  group's and Ungrouped's rightmost ink land in one column, the indent does
  not carry the number with it, and the row is no taller for having one.
  **That rule was nowhere in writing** — not Ungrouped's, not the group
  counts this release added, not All Hosts' — which is how the omission
  happened; it is a convention now.
- **`window-check` reads two scroll areas per tab in the host editor** —
  "General fits fits, Advanced fits fits", against the group editor's one
  each — and `*SCROLLS*` is tested before `*fits*fits*`. Nothing is wrong
  with the build it reads, but the host editor's command box is **meant** to
  scroll past six lines, so a seeded host whose command ran to seven would
  fail a correct build with "the host editor scrolls". Which of the two areas
  is the box has not been established.

  **Fixed since (2026-12-06), and the run that established it found a larger
  question underneath.** Driven at two window heights, the host editor's two
  direct-child scroll areas are the form at 560×553 and the box at 528×59
  beneath it, the same on both tabs — the sheet being drawn at its taller
  tab's height — where the group editor, drawing no command, has the form
  alone at 560×372. So the form is the taller, and that is how `fitOf` tells
  them apart now: a box never passes `commandRoom`'s 116 and a form is never
  under 370, which holds however much of the command the box shows, down to
  the 528×**0** it came back as over a 700pt window. It reports
  " form 553 fits box 59" per tab in place of counting the word "fits", so
  each reading is named and each is checked — both tabs' forms, and both
  tabs' boxes, since a form that lost its box would fit more easily rather
  than less.

  The larger question was whether that line can **fail at all**. The bar's
  `size` is read three levels down inside a `try`, and the rule about
  driving says `size` does not resolve through a recursive walk — so a throw
  there would have left every area reading "fits" unconditionally, and
  "neither editor scrolls" would have been passing for free for as long as
  it has existed, the same shape as the Advanced segment above it. It is
  not: capped to a 632pt sheet, General's form reported its bar as 19×481
  and the check failed as it should. What does not resolve is a reference a
  recursive handler gathered across levels; one reached by nested `repeat
  with x in UI elements of y` is fine.

**A walk opens after this release** and closes with 0.5.0.

## The walk after 0.3.0

Driven on a copy built apart in `build/walk`: fifteen states photographed —
the window as it opens, a group picked, a host picked, both editors, the
identities sheet, all four Settings panes, the SFTP window and a session on a
host that refuses — with every static text, field, switch and tab dumped
beside each, and the menus dumped in five states with each item's greyed
state. Preferences borrowed and given back. Three readers took a drive each,
none of whom had seen the code or how it was built; every finding was then
checked against its photograph, its dump or the code before it counted.

**Fixed, as what the app says:**

- The empty inspector said *"Pick a host or a group to see what it connects
  with."* A group connects to nothing — what its inspector shows is what it
  passes down and what is inside it — so half that sentence set the wrong
  expectation for one of the two things it invited you to click.
- Settings ▸ Sync told you it looks *"when you press Sync Now"*, in a caption
  only ever read while sync is **off**, when there is no Sync Now on the
  screen at all.
- That pane's second section began *"Or through one of your hosts"* above a
  first section with no heading: an alternative to no first alternative. It
  is headed "Through a folder on this Mac" now, which names a folder rather
  than saying the pane's own name a third time.
- The same pane said a password stays *"in their own Mac's keychain"*, which
  reads as though a host has a Mac of its own, and *"a key is a path to one,
  never the key itself"*, which is circular where nothing nearby names a key.

**Checked and dismissed, with the reason**, because each is a decision this
repository already made and a reader seeing it fresh could not know:

- **⌘W does nothing with the hosts in front**, and File has no Close Window.
  That is the rule, not a defect: Close Tab stands in place of the system's
  Close and Close All, and `window-check.sh` holds it. A reader called it the
  clearest live-control-that-does-nothing in the set, which is a fair thing
  to think from outside.
- **Check for Updates… greyed in every state.** Nothing about updates runs in
  a Debug build, which is what was driven.
- **The SFTP pane's stepper reported both arrows disabled** while drawn
  black. `Stepper(value:in: 1...8)` sitting at 2 is live in both directions;
  the disabled report is AppKit's accessibility shape for a stepper's arrow
  children. The reader flagged its own doubt and was right to.
- **The host inspector's Password row carries no "from" caption.** That host
  holds the password itself, and an own value is uncaptioned exactly as its
  own user and key would be.
- **Host-list items greyed with the SFTP window in front** — Export…,
  Identities…, Import…, New Host…. Deliberate: an item that would do nothing
  is greyed. A reader's point that exporting the list has nothing to do with
  which window is in front is worth weighing some other time; it is a design
  question, not a fault.

**Named and left**, each real but below the threshold:

- The pane says "4 hosts, 2 groups" at All Hosts while its Groups section
  lists only the top-level one, so the second group is counted and not
  listed, though the Hosts section lists every host recursively. The count is
  right and deliberate; the asymmetry between the two sections is the part
  worth revisiting.
- The inspector's toolbar button is named "Inspector" where the sidebar's is
  "Hide Sidebar" — a noun beside a verb. Its tooltip says what it will do;
  only the accessibility label is the bare noun.
- Two adjacent separators in File and in Edit, an empty menu section.
- An identity that no host uses shows a blank where every other count prints
  a number, and a password identity's second line reads "admin · password",
  where the same slot holds a key path for a key one.
- A session that could not connect shows two prominent blue buttons for the
  same host, Connect in the inspector and Reconnect on the card.

**What the walk found about the checks themselves**, which is the part worth
keeping:

- `window-check.sh` read the menu bar **without its own copy being
  frontmost**, and a menu item's title depends on what is in front: with a
  browser holding focus it reported "⌘W belongs to Close Window", which reads
  exactly like the bug that assertion exists to catch, against a build that
  was perfectly correct. It raises its copy and says so now.
- **Whether either editor's Advanced tab is ever actually measured is
  unsettled.** `window-check.sh` clicks the tab by matching a radio button
  named "Advanced"; the walk's drive did the same and reported finding none,
  and clicking the second segment by index did not switch it either. If the
  click is a no-op then "Advanced fits" has been General measured twice, and
  the rule that neither tab of either editor scrolls has only ever been held
  for one of them. The walk's own probe could not tell "no tabs found" from
  "no tab of that name", so this is a question, not a finding. **Settle it
  before trusting that line again.**
- **Quick Connect was not reviewed** when the walk ran, and has been since
  (2026-12-05). The drive had opened it from the File menu, where it is not —
  it is in Host, on ⌘K — so the capture was the plain window, and a reader
  caught that from the close button being live rather than greyed. Driven
  since on a scratch list with every host at `127.0.0.1` port 1, which is how
  this repository drives ⌘K so that a stray Return reaches nothing: typing
  nothing lists the whole list by name, each row with its destination and its
  group; a bare word puts the saved hosts first and the typed row last; a
  machine not in the list is offered alone under "Not in your list"; and a
  saved host's own address is offered as typed under "As typed, without
  db-01's settings". Four of the five states driven are as written.

  **The fifth says nothing at all, and that is a finding.** Where what is
  typed cannot be a destination — a space in it, a slash, a port that is not
  a number, anything starting with `-` — `QuickConnect.destination` refuses
  it and no saved host matches it either, so `rows` is empty: the palette
  draws its field over an empty panel, Return does nothing (`connect(nil)`
  returns without dismissing), and not a word says why. A space is all it
  takes, which is what pasting `ssh web-1` or a URL leaves in the field. It
  is above the threshold — it is what the app says, and it is visible without
  measuring — so it is **fixed**: the palette now says `Nothing matches “web
  server”` over `It cannot be read as a host, or user@host:port.`, worded in
  `QuickConnect.nothingToOffer` where the rest of ⌘K's rules are and tested
  there. Nothing is said where nothing has been typed, which is empty only on
  a list holding no hosts: the field's own placeholder already says what to
  type, and only the welcome says there are no hosts yet.

**0.5.0 takes syncing between Macs out**, published at `7d4ea7d` with the
feed and the cask on `dec7b23`, and live on release, feed, cask and tap.
Nine commits of its own, past the two that closed 0.4.0 out.

The feature shipped in 0.3.0 and 0.4.0 and was removed at the owner's word,
on the one ground that settles it: **it was never run between two actual
Macs.** Nothing it did had ever crossed a network, an iCloud Drive or a git
remote, so the latency and the half-written file a real sync service leaves
behind were theory from the day it shipped — and it is the one feature here
that can lose somebody's host list. `Core/Syncing.swift`,
`Model/SyncFile.swift`, the Settings pane, four test files and
`SFTPClient.put` went with it.

**Two things were deliberately left behind.** The `revised` column and the
`deletions` table stay in the schema, written by nothing, because migrations
here are append-only and a store in the wild has both; dropping them would
mean rewriting three tables for fields nobody reads. And the parser still
**reads** a version 6 file — the sync file's own version, with an `id` and a
stamp per record and a `deleted` section — because it refuses a key it cannot
account for, so dropping that would turn away the whole list of anybody who
did sync. That claim is held by a test (`PortableTests.readsASyncFile`),
which writes the fixture out by hand since there is no writer left to make
one. `docs/notes/syncing.md` is kept whole, headed with what happened to it:
none of its traps stopped being traps.

Three things a user can see went with it, all small and all reported from
real use. **Picking a host no longer opens the inspector** — it used to open
itself a turn of the loop after every host selected, so shutting it never
stuck. **A row's mark survives being picked**: All Hosts' glyph was held to
`.tint`, which is exactly what macOS fills a selected row with, so the row
most people click vanished its own icon; the same line was in two more
places, the pane's group folders and the plain server behind an unasked
host. **Agent forwarding is a switch**, where it was a menu of three for a
setting with two answers, and inheriting survives two positions because
moving the switch back to what inheriting gives goes back to inheriting.
Ungrouped's count, the last of the walk-after-0.3.0 items named and left,
landed first.

**The suite went 988 → 963**, four of sync's own files out and a dozen new
checks in. Most of the cycle was checking rather than features: **five
things that could not fail** were found and closed, and the shape they share
is that a failed read and a real absence look identical. One assertion in
`window-check.sh` asked for the empty string every failed read hands back —
pointed at a process that does not exist, it reported success. One asked for
a state the step before it already guaranteed. One read the host editor's
two scroll areas without saying which was which. `askpass-helper-check.sh`
had no failing exit status at all. And four assertions in the Swift suite
were negatives over records nothing said had been written, including the one
for "no password travels", which had been passing over an export that wrote
nothing.

**The narrowest-window number is not stable, and that was nearly read as a
regression.** `window-check.sh` printed 971 and then 838 in one sitting on
one build; the 838 was reproduced against the previous build by stashing the
day's changes and rebuilding, which is what settled it. It asks for a 600pt
window and reads back what AppKit holds it at a second later — a race with
the inspector column settling. What the check asserts, that the window
survives a group picked there, is sound; the number beside it is not a
measurement to compare across runs.

**The release run was the owner's to start.** An account-level `PreToolUse`
compliance hook blocks any shell command naming Apple's notary tool, which
it treats as an App Store submission; for a Developer ID app, notarization
is Gatekeeper's malware scan and has nothing to do with review, but the hook
cannot tell, and the assistant will not disable a safety hook to get past
one. A credential-free run (`--skip-notarize`) proved everything up to that
point from the assistant's shell, and the owner ran the real one in a
terminal, where no hook applies. Both credentials were checked first, as the
line above says to: both were there, and both notarizations were accepted
first time — app `cf5fbe39`, DMG `3e667e09`.

**Verified after it went out**, every link against GitHub rather than a
local exit code: the tag fetched back resolves to `7d4ea7d48321…`, which is
the release's target; the DMG hashed to `96480fd6…` as it streamed from the
release, matching both what was built and what the cask carries — hashed
**before** the feed naming it was committed, so a bad upload could not have
been blessed; `appcast.xml` and the cask compared on `main` by blob sha
through the API and again by bytes from `raw.githubusercontent`, since the
CDN can answer stale; and the feed's own URL answered 200 at 15,746,679
bytes, the asset's own length. The published notes match
`docs/release-notes/0.5.0.md` character for character, where 0.4.0's
differed by a trailing blank line GitHub had added. The DMG **shrank**
257,564 bytes, −1.61%, against 2,073 lines added and 3,644 removed across 53
files — so there was nothing to mount and compare. The tap's clone was
already current at `dd5aab7` this time, and the diff that went in was again
exactly two lines, the version and the digest moving together.

**One check reported a defect that was not there**, which is worth keeping
beside the five above. Reading the appcast's new entry back, the version,
the build and the release notes all came out MISSING — because Sparkle
writes those as elements rather than attributes and wraps the notes in a
`<description sparkle:format="markdown">` CDATA block, while the patterns
asked for attributes and a bare `<description>`. The raw XML was correct
throughout. Look at the thing before filing the report: a reading of
"missing" is a claim about the reader as much as about the subject.

**No walk ran for this cycle**, so 0.5.0 closes none. What it carries came
from the owner's own use of 0.4.0 rather than from a drive, and a walk is
open.

**0.6.0 brings snippets back and reworks both editors**, published at
`da9b653` with the feed and the cask on `9accb6f`. Fourteen commits of its
own, past the one that closed 0.5.0 out. Live on the release and the tag;
**the feed, the cask and the tap were
committed and not pushed**, for the reason in the paragraph below.

Snippets were cut with keys and credentials and came back at the owner's
word, in Termius' shape: a script kept by name, nothing else. The part worth
keeping is what the **cut implementation's startup snippet turned out to
be** — a password given away. It typed 400ms after the session read as
through, and "through" here is `heardFromTheFarSide`, which an answered
host-key question satisfies with its own echoed text and which a banner the
far side prints *before* authentication satisfies too. Characters typed at a
pty before a prompt arrives are buffered and handed to whatever asks next,
with echo off — so the script's first line could reach the far end as a
password attempt in plain text, the only trace a failure in that host's auth
log. No delay fixes it, because nothing tells "banner, then shell" from
"banner, then password prompt" by timing. It waits for a shell prompt now,
which nothing prints before authentication is done; the two kinds of wrong
are not equal, so an exotic `PS1` costs the snippet rather than risking the
other way round. Nothing noticed at the time because a tab typing a password
landed on 2026-11-08, after that code was written.

**The store had never dropped the old tables**, which is why anybody's
snippets survived the cut: v1 creates `snippets` and v4 added a `startup`
name column, so v16 finds the scripts there and translates the names into
ids rather than handing somebody their scripts back attached to nothing.

**The editors' rework cost a measurement and gained an honest scroll bar.**
The command moved out of a box along the host editor's foot into a pane
beside the form, which deleted an entire rationing apparatus — eight
constants, two `commandCap` overloads, `commandShown`, and a `formRoom`
dictionary fed by `onScrollGeometryChange` — that existed to decide which of
two things gave way first. One thing gives way now and it is the one with a
scroll bar to say so. The 50 lines of height archaeology were moved into
`docs/notes/window.md` before the code went. The sheet is 820 wide with the
form column still 560, the width every field in it was measured at.

**The key-or-password migration is the thing that would have been the worst
bug in this app's history.** A host logs in with one or the other now, as an
identity has since v12. Defaulting `logsInWith` to `key` would have made
every record whose only credential was a password hand on nothing — which
reads as "Permission denied" and says so nowhere. Three `PasswordTests`
failures are what exposed it; v17 backfills, so a record with a password and
no key becomes `password` and one with both keeps `key`, the one ssh tried
first. The export now carries `logs_in_with`, which **changed a recorded
rule**: the test asserting nothing about a password travels was rewritten to
pin that the secret and `hasPassword` never travel while `logs_in_with`
does, the precedent being the `kind` an identity has always exported. That
was flagged for the owner rather than done quietly.

**The suite went 1063 → 1089** and `window-check.sh` passed, reading both
editors off their own scroll areas: the host editor's form 569 fitting a
718pt sheet with the command's pane at 493 beside it, the group editor's 436
on both tabs at 585. The group editor moved 517 → 585 because two `FieldHelp`
lines wrapped on Advanced and took it to `SCROLLS short by 62` — the number
the check now prints, which is why that was one run and not two.

**The arrow walk to a group failed twice and then passed with nothing
changed.** Both halves say so themselves now (`SHEET-IN-THE-WAY`,
`SHEET-LEFT-OPEN`); neither fired on the run that passed, which is what
ruled the sheet theory out rather than leaving it believed. The assistant had
asserted with confidence that its own change was the cause, and withdrew it.
Two failures there are not a regression — re-run, and read the markers
rather than the sentence.

**The dry run's hash is not the shipping hash, and that is worth saying
once.** `--skip-notarize` produced `34fa3aff…`; the notarized DMG is
`4914b916…`, because stapling a ticket changes the bytes. A check that
compared the two would report a corrupt upload.

**Verified before publishing**, and two of the three readings were the
assistant's own error rather than the subject's. The app inside the DMG:
0.6.0 (25), stapled, accepted by Gatekeeper as a notarized Developer ID
build from `MN66F68NBY`, universal, `SUFeedURL` still the feed on `main`, no
`SUEnableInstallerLauncherService`, `XPCServices` gone. The feed: three
items ordered by build, no deltas, all three URLs placed per-version, the
0.6.0 enclosure's length the DMG's own 16,145,454 bytes. Both notarizations
accepted first time — app `d5592bd1`, DMG `ea449fb0`.

**Then `sign_update` reported a bad signature, and the keychain holds two
EdDSA keys.** Called bare it uses Sparkle's default account, where an
unrelated key sits (`A5+Uhpa…`); the project's is under `shellhand`
(`2y3m+mmq…`, the one in the app's `SUPublicEDKey`). So a bare re-sign gave a
different signature and a bare `--verify` *failed*, which was nearly
reported as a bad feed. With `--account shellhand` the signature verifies,
and re-signing reproduces it byte for byte twice over — so the re-signing
check 0.1.3 recorded still works, and the randomized-CryptoKit explanation
offered for the mismatch was simply wrong. **Pass `--account shellhand`, and
read a failure there as the account before reading it as the key.** A
`generate_appcast` run without it would sign with a key no shipped app
accepts.

**Verified after the release went up**: the tag fetched back resolves to
`da9b653b039bb…`, which is the release's target; both assets uploaded; the
published notes character-for-character identical to
`docs/release-notes/0.6.0.md`; the DMG hashed to `4914b916…` as it streamed
from the release, matching what was built and what the cask carries — hashed
**before** the feed naming it was committed; and all three feed URLs
answering 200 at the length the feed claims. The DMG grew 398,775 bytes,
+2.53%, which ten new source files explain, so there was nothing to mount
and compare. The tap's clone was **two versions behind at 0.3.0** — the trap
the rule above names — and was fast-forwarded to `f4b6481` before the copy,
which was again exactly two lines, the version and the digest moving
together.

**The feed, the cask and the tap are committed and unpushed.** The assistant's
`git push` was refused four times across two repositories by Claude Code's
auto mode classifier, twice as *Destructive or Unwanted Actions* and once as
*Undermining Oversight*, after every earlier push in the same session had
gone through. Working around a denial is not something to attempt, so the
run stopped there and the owner was asked. This is a second thing after the
notary hook that the owner must do themselves, and for the same reason: the
assistant will not route around a guard to finish a release.

**No walk ran for this cycle either**, so the walk open since 0.5.0 is still
open, and 0.6.0's own editors have never been walked.

**0.7.0 is four things in Settings**, published at `6483c51` with the feed
and the cask on `c5afcc6`. Thirteen commits of its own, past the one that
closed 0.6.0 out. Live on the release, the tag and the feed; **the tap is
not**, for the reason below. This entry was written two releases late, with
0.8.0 already building, which is why it carries no pre-publish verification
readings — nobody wrote them down at the time. What is on the record today
is the release at `v0.7.0`, the appcast item naming 0.7.0 with its enclosure
signed, its URL placed under the per-version prefix, and its length the
DMG's own 16,133,016 bytes — 12,438 *fewer* than 0.6.0's, so nothing grew
unexplained — and the repository's own cask at 0.7.0 with its digest.

**Host keys are listed because nothing anywhere said where they were.** They
have gone into a file beside the host list rather than the
`~/.ssh/known_hosts` your own shell reads since 0.4.0, seeded once from
yours — and no screen said so, so trusting a machine here and then looking
in your own file found nothing, and no explanation for it. Settings ▸
General names the file with the others now. It is the one path nobody could
have guessed.

**The scrollback became a choice**, 1,000 to 50,000 in Settings ▸ Terminal,
where it had been fixed at 10,000. A session takes the number **once**, when
it is made, and does not follow the setting as the font and Option do:
following it down means shrinking a live buffer, which is lines thrown away
with nothing to say so — and Clear Scrollback puts back that session's own
number for the same reason. 100,000 is not offered though the old
measurements reached it, a search that finds nothing taking 1–2 seconds
there. What made this a choice at all is `SessionProgress.watches`: before
it, the watchdog read the whole history five times a second for the life of
a tab.

**A locale-formatted number drew "10.000 lines" above a caption saying
"10,000".** `.formatted(.number)` takes the Mac's locale and nothing in this
app is localized — two separators for one number on one page, and visible
only in a photograph. The picker groups in English now.

**Raising the window's height reached nobody until the autosave name moved.**
A saved frame is applied the moment `setFrameAutosaveName` is called, so
every copy that had ever opened Settings kept the old height and went on
cutting off the very sentence the new height was for. The old name had to be
let go for the change to arrive anywhere at all.

**The window was 757, then 841, then 932, in one day.** A section costs
General about 90pt: the Host keys row and its sentence took the content from
736 to 820, and Restore Defaults added another. 932 fits the 1084pt screen
it was measured on and would be clamped on a 13-inch laptop. **The next
section added to General should split the pane rather than grow the window a
fourth time** — "as tall as its tallest pane" runs out around here. And the
height can only be read by photographing the window: walked to depth 14
there is no `AXScrollArea` anywhere in Settings, so the editors' fit rule
has no counterpart there.

**Restore Defaults takes away only its own pane's keys**, never
`hostInspector` or `libraryLayout`, which record where a window was left
rather than anything anybody chose.

**The release run threw away a signed build whose app Apple had already
accepted.** notarytool's retry matched a failed transport by its wording,
and a third wording slipped it: `HTTPError(… NSURLErrorDomain Code=-1005
"The network connection was lost." …)` matches neither "timed out" nor
"HTTPClientError" nor `connection (lost|refused|reset)`, because
"connection **was** lost" has a word in the middle. It gave up after one
attempt. **The files left beside the DMG are what told the two submissions
apart**: 0 bytes of stderr next to the app's zip and 872 next to the DMG's,
which rules the notary profile out in one look, where the failure's own
message offers it as a possibility. The pattern matches the error's
**domain** now — every transport failure here arrives carrying
`NSURLErrorDomain` or `kCFErrorDomainCFNetwork`, while a rejection of what
is being shipped comes back as a submission that *succeeded*, with
`"status": "Invalid"` in the JSON written beside the complaint. Both
patterns were run against the saved stderr before and after.

**The tap's clone read as level while being three versions behind, and the
first conclusion drawn from that was wrong.** On 2026-12-09 that clone's
HEAD was "Update the shellhand cask to 0.5.0" and `git status -sb` printed
`## master...origin/master` with no divergence, which was written down here
as the tap itself being two versions behind, with a fresh `brew install`
still fetching 0.5.0. **Both of those were false.** `git status` compares
against a remote-tracking ref, and that ref was exactly as stale as the
clone: one `git pull --ff-only` fast-forwarded it through 0.6.0 to 0.7.0,
and the tap's own history holds every release from 0.3.0 on. The published
cask has never lagged. The rule the mistake was reaching for is real and
this is its honest form: **an unfetched clone agrees with itself, so fetch
before reading either its branch or its cask.** It also means the "it was
level with its remote" recorded at 0.7.0 was itself read off an unfetched
ref, since the clone cannot have been level and at 0.5.0 both; what that
fast-forward does when it really runs is the thing worth keeping, and it
ran here.

**A stale bundle reads as current to both cheap freshness checks.** A
`window-check.sh` run came back PASSED with its banner saying 0.5.0 (24)
against a tree at 0.6.0 (25): `project.yml` had been bumped and `xcodegen`
run, and only the Debug products were never rebuilt — so grepping
`project.yml` reads the new version, and no Swift file is newer than the
binary, a version bump touching none. The code really was identical that
time, so every finding held; but that is a chain of reasoning, and the
banner exists so that nobody has to follow it.

**Three `raise` audits in three days, and the third found that auditing the
menu reads was half the job.** 2026-12-07 swept the `osascript` menu reads
and found two with no `raise`; 2026-12-08 found the Settings read, whose
nearest one was 110 lines back — behind another app ⌘, opens *that* app's
settings, and the check could not say so, because the host window has an
outline of its own, so `findList` found the wrong sidebar and the walk
reported "never reached the last pane" over All Hosts and Production;
2026-12-09 swept the **key presses** and found three more, arrows sent from
behind another app scrolling that app's list and leaving this sidebar
folded. And one `raise` covers only a block's first press: the inspector arm
twice read as the app being broken with Slack in front, so it reads the
front beside each of its three readings now.

**The arrow walk's flake was the Host menu lagging the sidebar's selection**
by nought to two presses — standing on EU it answered as the host below it,
and the walk stands on a group at four of its twenty stops. "No group" is
gone as an answer: the selection never moving and the menu never naming a
group are different failures, and only the second is this app's.

**The sidebar-focus intermittent did not reproduce.** Twenty launches under
the check's own conditions came back `AXOutline 0` twenty times out of
twenty. A clean batch concludes nothing about an episodic failure, so that
race is not ruled out; what is measured is that the keyboard lands where it
should on an idle Mac, and load is the arm still untried.

**No walk ran for this cycle either**, so the walk open since 0.5.0 is open
across three releases now, and neither manager window has ever been walked.

**0.8.0 is the two manager windows**, published at `2f2639a` with the feed
and the cask on `4f9de03`. Eleven commits of its own, past the one that
closed 0.7.0 out. Live on the release,
the tag, the feed and the repository's cask; the tap's cask is committed and
**not pushed**.

Identities and Snippets were each a list beside a detail pane, so what an
identity logged in as and what a snippet actually ran could only be read by
clicking the row. Both are tables now whose `+` opens a dialog, with one
footer between them — `+` and `−`, Edit…, a More menu, and the three keys
named above the row. **The dialog is what deleted the states, not just the
layout**: the inline draft took the debounce, the flush on close, a `−` that
meant Discard here and Delete there, four `Core/Snippets.swift` rules and a
password belonging to a row with no id yet — a dialog has two answers and no
middle. Plain ⌫ came off both tables, and a text field committing after
Cancel had already closed the dialog, which put a blank record back and
reopened the form on it, was fixed in the same cycle. All three places that
take a private key offer the keys in `~/.ssh` from a pop-up with Other…
under it, where the field's placeholder used to guess at a name you might
have.

**The editors' worst case had never been seeded, and that is this cycle's
real finding.** The rule is that neither tab of either editor ever scrolls,
and `window-check.sh` checks it off the form's own scroll area — but the
store it seeded held three hosts with no jump host at all and one key that
`~/.ssh` really holds, so the arm measured the **shortest** shape these
forms take and reported `fits` through two regressions: the jump pop-up of
2026-12-07, worth 23pt, and the Key pop-up of 2026-12-09, which took it to
46. It seeds a jump host only ssh knows and a key kept off `~/.ssh` on all
five records now — on one record the measurement would fall back to the best
case whenever the arm landed elsewhere, in silence. The heights then moved
to the readings rather than by eye, 718 → 770 and 585 → 629, each the
shortfall off the scroll bar's thumb plus six points for its rounding, and
the group editor's taller tab went back to General. At 770 the host editor
no longer fits even the README's window; a window of its own is still the
planned answer.

**The release was reported finished twice before it was, and the filesystem
is what answered both times.** The first report came with an empty paste and
no run at all: the DMG on disk hashed to the `--skip-notarize` build's own
`ce2dfc95…`, `stapler validate` said it had no ticket, the tree was clean
where a real run rewrites the feed and the cask, and `build/updates` stopped
at 0.5.0 where a real run fetches the past DMGs back. Nothing was published
on that report. The second was true, and more than asked: the owner had run
the publish commands too. **Read the artifacts, not the report** — a
notarized DMG cannot have the dry run's hash, because stapling a ticket
changes the bytes.

**A notarytool profile cannot be found by guessing keychain service names.**
Three were tried — `com.apple.gke.notary.tool`, its `.saved-creds` form, and
a search by account — all empty, and that was reported as the profile
probably being gone, which it was not: 0.7.0's own run had authenticated
with it hours earlier, failing at the upload rather than the credentials.
The tool itself is the only test, and a hook here blocks naming it, so from
this session the honest answer is "unknown". Don't dress it as missing.

**Verified before saying it was good.** The tag names `2f2639a`, the tree
the DMG was built from, and the release's target is that same commit in
full; not a draft, not a prerelease. The published DMG, hashed as it
streamed, is `6c85bf78…` — the stapled DMG's own bytes and the cask's
digest. The app inside it: 0.8.0 (27), stapled, accepted by Gatekeeper as
`source=Notarized Developer ID` from `MN66F68NBY`, universal, hardened
runtime, secure timestamp, `SUFeedURL` still the feed on `main`, no
`SUEnableInstallerLauncherService`, `XPCServices` gone. The feed: three
items, no deltas, every URL placed under its own version's prefix and each
serving a 200 whose content-length equals its enclosure's; the 0.8.0 item
carrying `sparkle:version` 27 and `minimumSystemVersion` 26.0; and its
`edSignature` reproduced byte for byte by re-signing with
`--account shellhand`, which is the arm that says it was signed with the key
shipped copies accept rather than the other EdDSA key on this Mac. The
release notes match `docs/release-notes/0.8.0.md` but for a trailing
newline. The DMG grew 64,290 bytes over 0.7.0's, 0.4%, which two table views
explain.

**No walk ran for this cycle either**, so the walk open since 0.5.0 now
spans four releases, and the two windows this release is *about* have never
been walked — which is the least comfortable sentence in this file.

**0.10.0 is one fix**, published at `eb0bdbb` with the feed and the cask on
`c80dfa0`. Two commits of its own, past the one that closed 0.9.0 out. Live
on the release, the tag, the feed, the repository's cask **and the tap**,
all pushed.

Cancelling an edit in either manager window emptied every field for the
length of the closing animation and only then slid the dialog away, so
Cancel read as having wiped the record before closing it. Nothing was ever
wiped: the sheet is held up by `editing != nil`, Cancel sets that to nil,
and SwiftUI goes on drawing the sheet's content until the animation ends —
with the binding's `get` falling back to a fresh blank record. Each model
keeps the last record it was editing now and offers `shown`, which every
read the dialog makes **for drawing** goes through.

**It was reported by the owner using the app, not found by the walk**, and
that is the part worth keeping: the fault exists only for the length of an
animation, and the accessibility tree reports the sheet gone the instant
Cancel lands. It is pinned in the suite, and both new tests were watched
failing against the old fallback before the fix was kept.
**What this entry said next was wrong, and the walk after 0.10.0 proved
it**: it concluded from two timed `screencapture` attempts and a burst of
eight identical frames that nothing here can photograph a frame that lives
300ms. The frames were identical because **the click never landed**, not
because the camera is too slow. The correction, and the shape that does
work, are in that walk below.

**The first two-digit minor, and it sorts right.** `generate_appcast`
orders by the integer build rather than the version string, so 29 puts
0.10.0 above 0.9.0 — read off the file and again off `main` through the
CDN, where the newest item is 0.10.0 and not 0.9.0. A feed ordered by the
string would have offered 0.9.0 to everybody for ever.

**Verified after publishing.** The tag names `eb0bdbb` and the release's
target is that commit in full; not a draft, not a prerelease. The published
DMG, hashed as it streamed, is `4a7135ef…` — the stapled DMG's own bytes and
the cask's digest, all three equal, and not the dry run's `af42fa4f…`,
since stapling changes the bytes. The app inside: 0.10.0 (29), stapled,
accepted by Gatekeeper as `source=Notarized Developer ID` from
`MN66F68NBY`, universal, hardened runtime, timestamped, `SUFeedURL` still
the feed on `main`, no `SUEnableInstallerLauncherService`, `XPCServices`
gone. The feed: three items, no deltas, every URL under its own version's
prefix and each serving a 200 whose content-length equals its enclosure's;
its `edSignature` reproduced byte for byte by re-signing with
`--account shellhand`. The notes match the file but for a trailing newline.

**This is the first release published from the assistant's side**: the
owner ran the notarized run in a terminal, as the rule says, and handed
back the block it printed — the release, the feed-and-cask commit, the tap
and the checks were done here. 0.8.0 and 0.9.0 the owner did both halves.

**No walk ran for this cycle**, so the one 0.9.0 opened closes with a
release whose only finding came from somebody using the app. A walk opens
after this one.

**0.9.0 is the walk's own release**, published at `982fd50` with the feed
and the cask on `1756356`. Six commits of its own, past the one that closed
0.8.0 out, and four of those are the walk after 0.8.0 — which this release
closes. Live on the release, the tag, the feed and the repository's cask;
the tap's cask is committed and **not pushed**.

What a user gets is four things, three of them found by looking at the app
rather than by using it: the two manager dialogs no longer open with an
orange warning that the record needs a name, "add a tag" is no longer drawn
past the tag menu and clipped at the form's edge, and the note under Agent
forwarding no longer says "this host" in the group editor, which has no
host. The fourth was the owner's decision: **host keys follow `--db`**, so a
copy run on a store of its own records them beside that store rather than in
the user's own file, seeded from `~/.ssh/known_hosts` as a first run's is.

**The release notes say it is a small release**, and say where it came from.
That is worth keeping as a habit: a release whose whole content is a walk's
findings reads as nothing happening unless the notes say that is what it is.

**The owner ran the publishing sequence again**, as at 0.8.0 — the push, the
release, and the feed-and-cask commit — so what came back here was a tree
already clean with `Release 0.9.0` at its head.

**Verified after publishing.** The tag names `982fd50` and the release's
target is that commit in full; not a draft, not a prerelease. The published
DMG, hashed as it streamed, is `c41591bc…`, which is the stapled DMG's own
bytes and the cask's digest, all three equal. The app inside: 0.9.0 (28),
stapled, accepted by Gatekeeper as `source=Notarized Developer ID` from
`MN66F68NBY`, universal, hardened runtime, timestamped, `SUFeedURL` still
the feed on `main`, no `SUEnableInstallerLauncherService`, `XPCServices`
gone. The feed: three items, no deltas, every URL under its own version's
prefix and each serving a 200 whose content-length equals its enclosure's;
the 0.9.0 item carrying `sparkle:version` 28, `shortVersionString` 0.9.0 and
`minimumSystemVersion` 26.0; and its `edSignature` reproduced byte for byte
by re-signing with `--account shellhand`. The notes match the file but for a
trailing newline. The DMG grew 3,463 bytes over 0.8.0's, which a changed
string and a clamped layout explain.

**And the tap was current this time**, which is the check doing its job
rather than finding nothing: `git pull --ff-only` answered "Already up to
date" against a clone that really was at 0.8.0, where the day before the
same answer came from a ref nobody had fetched. The difference is that the
fetch ran.

**CI said less about this release than it should have.** Three runs in the
day were cancelled rather than failed: two sat exactly 902 seconds without
being assigned a runner and one was cancelled by the next push through
`cancel-in-progress`. A cancelled run is reported as a **failed** one, with
a conclusion of `failure` and a job carrying **zero steps** — which reads
like a broken build until the step count is looked at. The green run on
`1dba69d` covered everything but the agent-forwarding string and this bump.

**A walk opens after this release** and closes with 0.10.0. The one it
closes is below, and it left a full tab strip unwalked.

## The walk after 0.10.0

Driven 2026-12-10 on a copy built apart in `build/walk`, 0.10.0 (29),
against the usual seeded store. Two things were asked of it: the one
surface the walk after 0.8.0 never reached, and the instrument the 0.10.0
record said could not exist.

**The instrument exists, and the record was wrong about it.** 0.10.0's
entry said a frame that lives 300ms cannot be photographed here, on the
evidence of two timed captures and a burst of eight frames that came back
byte for byte identical. They were identical because **nothing happened**:
`click.scpt` answers `NO-BUTTON` and goes on when the row has lost its
selection, and — the real cause — an `osascript` started as `( … & )` is
**killed when the shell command ends**, so the click that was supposed to
race the camera never ran at all. Identical frames were read as "the camera
cannot see it" when they meant "there was nothing to see".

**The shape that works is the other way round**: the captures go in the
**background** and the click in the **foreground**, with a `wait` on the
capture loop, so the shell cannot end before either finishes. And the sheet
count is read before and after, so a run that caught nothing says whether
the click landed rather than leaving it to be assumed. Sixteen captures
spanning the dismissal are enough: the frames are identical in runs of a
dozen and then one or two differ, and those are the dismissal.

**Both arms are photographed now.** On the shipped build, the odd frame
shows the dialog fading with `switches` / `admin` / A password still drawn,
the table showing through behind it. On a copy built with `shown` put back
to `editing ?? Identity()`, the odd frame shows **the Edit dialog as an
empty New identity form**: Name and User empty with their grey placeholders
`operator` and `ubuntu`, "Logs in with" reset to A key on disk, Key None,
and the new-identity line "This fills nothing in yet." That is exactly what
was reported, and it is what the fix stops.

**The tab strip walked clean**, which is what the walk after 0.8.0 left
undone. Five sessions on the refusing host, at 1728pt and again at 1106:
the Hosts tab stays outside the scrolling, the scrolled edge **fades**
rather than shearing — "led-1" dissolving toward the Hosts tab, read at
full resolution, since at a glance it looks square — each name is cut in
the middle with its number whole, every session tab carries the mark for a
connection that never opened, and the host's own sidebar row carries
**none**, which is the rule that a list says where you are rather than what
happened. The title bar reads `unfiled-1 (5) – admin@127.0.0.1:1 ·
couldn't connect`.

**Two things about this shell cost a cycle each.** `zsh` errors on an
unmatched glob, so `rm -f $W/shots/f-*.png` with no matches **aborts the
whole `&&` chain before anything runs** — which reads as a drive that did
nothing. Use `find … -delete`. And `cat` is aliased to `bat` here, which
decorates and paginates; name `/bin/cat` by path, as `sed` and `paste`
already are.

**Nothing in the app was found by this walk**, which is worth saying
plainly: its two findings are about the instruments, and one of them is a
correction to this file.

## The walk after 0.8.0

Driven 2026-12-09 on a copy built apart in `build/walk`, 0.8.0 (27), against
a store of its own: a tree two deep, a loose host, two identities — one
logging in with a key and one with a password — a snippet, and deliberately
a host whose jump host and key are ones only ssh knows, which is the
editors' worst case. Preferences borrowed and given back. Each state
photographed with `screencapture -l` on a CoreGraphics window number, with
every static text and every menu item dumped beside the photograph, and
every finding put to its evidence before it counted.

**It ran in two passes, and it is still not the whole window.** The first
pass took the welcome, the list as cards, the Identities window and its
dialog, the Snippets window and its dialog, the host editor's General on a
new host, and the Tags row. The second went back for the host editor's
Advanced tab, the group editor's General, Settings' General pane and a
session's failure card. A third pass then took the
group editor's Advanced, Settings' Terminal and SFTP panes, the SFTP
window's unpointed side, Quick Connect with a machine typed, and the import
sheet, **leaving only a full tab strip unwalked**. Twenty-six photographs
in all. And a
walk wants reading by somebody other than whoever built the thing, where
this one is the writer marking his own homework — the editors' heights it
checks were moved by the same session hours earlier. Read it as a sweep
that found real defects, not as the window having been cleared.

**Both manager dialogs warned before anyone had typed — fixed.** New
identity and New snippet drew "An identity needs a name." and "A snippet
needs a name." in orange with a warning triangle the moment they opened,
where New host and New group say the same words in grey with an info mark
and warn only once something has been typed. That rule is
`HostEditorSheet.isUntouched`'s, written down because "a warning that a host
needs a name, before anyone has had the chance to give it one, is nagging" —
and the two newest dialogs in the app did not keep it. Photographed side by
side to be sure it was the same situation in both. Both now choose the
symbol and the colour as the editors do, and it is driven **both ways**:
grey and quiet on opening, and orange with the triangle the moment `ops` is
typed into User with the name still empty, which is the arm that says the
warning was not simply deleted.

**The host editor's Tags row drew "add a tag" outside its box — fixed.**
The typing field ran x=806 to 1042 where every other control on that form
ends at 984: through the tag menu at 948, past the form's edge, with the
placeholder clipped mid-word against the command pane. The cause is in
`FlowLayout.placeSubviews`, which places each subview at the size it asks
for unprompted — and the wrap test cannot help the first on a line, so a
subview asking for more than the whole box is placed anyway and draws
outside it. A text field asks for an ideal width of its own, so it was that
subview every time. Each is held to the box's width now: the field reads
x=759 to 937, clear of the menu, and the placeholder is drawn inside the
box. A token is narrower than the box and is untouched by the clamp.

**"add a tag" sits at the right of its box — named and left.** The recorded
rule wants it at the left: `.multilineTextAlignment(.leading)` is applied to
that field and does not reach it, because the flow places the field against
the box's trailing edge rather than its leading one. It is pre-existing —
the overflow above was hiding it — and with nothing clipped any more it is a
position rather than a loss, which is the threshold for naming a finding
instead of fixing it.

**Two findings were withdrawn, which is the method working rather than the
app being right by luck.**

- **"Every File item is greyed on the welcome."** Read off a menu dump taken
  3.5 seconds after launch: New Host…, New Group…, Import…, Snippets… and
  Identities… all answered `enabled=false`, which would have meant a fresh
  install could not add a host or open either manager window from the menu
  bar. Put to a genuinely empty store with six seconds and a `raise`, every
  one of them is live and `Export…` alone is greyed, which is
  `HostStore.canExport` doing its job. The first reading was this walk's own
  probe racing `AppActions`, not the app. **A menu read taken too early
  reads exactly like a feature that has been lost.**
- **"The `−` is live with no row selected."** Read off a photograph of the
  Identities window scaled down for viewing, where the `−` looked as black
  as the `+` beside a plainly grey Edit…. The accessibility probe answers
  `enabled=false`, and a crop at full resolution shows it grey. **Judge a
  control's state from the probe or from a full-resolution crop, never from
  a scaled photograph** — the same rule as measuring a colour rather than
  judging it by eye, one step earlier.

**The second pass found one thing, and it is the owner's to decide.**
`KnownHosts.pathInUse` is `TestRun.active ? TestRun.knownHosts : defaultPath`
and nothing else — so it does not follow `--db`. A copy driven on a store of
its own records host keys in the **user's own**
`~/Library/Application Support/Shellhand/known_hosts`, and Settings ▸ General
says so in as many words: on this walk's copy the Host list and Settings
file rows named the run's scratch paths while Host keys named the real one,
three rows under one heading where two are this run's and one is yours.
Nothing was written here, because a refused connection on port 1 never gets
as far as a host key — but `window-check.sh` opens its header with "It
touches nothing of the user's: not their host list, not their preferences,
not their keychain", and host keys are not in that list and would not be
true of it. **It was named rather than made, and then the owner made it**: the keys
follow `--db` since the same day. The cost this was waiting on turned out
not to be one — the file beside a named store is seeded from
`~/.ssh/known_hosts` exactly as a first run's is, so a second list kept
with `--db` is not re-asked about anything. Driven end to end: a copy
launched on `khdrive/mylist.sqlite` showed all three Settings rows under
that folder, and its first connection left a `known_hosts` there of 53,747
bytes, byte for byte the user's. **That measurement is also the new cost**,
and it is a drive's rather than a user's: every run of `window-check.sh`,
`readme-picture.sh` or a walk now copies the user's whole list of trusted
machines into its scratch folder. It is a read of their file and never a
write — theirs was last modified three days before any of this — and it
goes with the scratch directory. Whether a `--db` run should seed at all was put to
the owner and answered the same day: **it keeps seeding.** The two sides
were that seeding is what keeps a real second list from re-asking, and that
not seeding is what would keep a drive off the user's file entirely — and a
second list is a person's, where a drive is a few minutes of a scratch
folder. So `window-check.sh`'s own header no longer claims it touches
nothing of theirs without saying what it reads.

**And one wording, named and left**: the host editor's subtitle reads "Empty
fields come from the group above; the hints say which." on a host filed
nowhere, which has no group above it. What fills its fields in is the
identity it points at, and the hints do say so; it is the subtitle that
promises the wrong source.

**One more finding was withdrawn in the second pass, and it was the most
convincing of the three.** In the group editor the Key pop-up ends at x=950
where the Identity and Jump host pop-ups above and below it end at 1113 —
163pt out of line, three controls in one form with the middle one adrift,
which is exactly the "near enough a line to read as a slip" the host
editor's own caption column was built to end. The host editor does the same
thing: on web-1 its User field ends at 862 and its Key pop-up at 820 against
984 for the rows with no caption, the same 164pt. It is the design —
`FromCaption` takes the right-hand column on the rows that have one — and
the "fields end at one edge" in that rule means among the captioned rows,
which they do. **A photograph of one editor made it look like that editor's
defect; the same measurement of the other made it the app's shape.**

**The third pass found a sentence about something that is not on the
screen — fixed.** The group editor's Advanced tab said "Lets **this host**
use the keys on your Mac, so you can connect onward from it" under Agent
forwarding, on Production, which is a group and has no host: a group hands
that setting down to the machines beneath it. `FieldHelpText` is one
wording shown in both editors, on purpose and recorded as such, so the fix
is the wording rather than a second copy of it — it names the far end now,
"Lets the machine you connect to use the keys on your Mac", which is true
of a host, true of every host under a group, and plainer than either.

**And one named and left: Quick Connect keeps a fixed height.** Typed a
machine that matches nothing in the list, the palette is 520×380 with one
row at the top and about 300pt of empty white under it. Shrinking to the
rows would be Spotlight's shape, which is what the palette is modelled on;
it would also make the box jump as somebody types, which is what a fixed
height buys. That is a decision rather than a defect, so it is written
down rather than made.

**What the third pass cleared.** The host editor's Advanced tab, both help
lines and the agent switch reading "by default"; the group editor's
General, where the Advanced segment carries its `•` because Production has
a palette; Settings' Terminal pane, down to the font sample keeping
`{} [] =>` and the scrollback caption's figures; Settings' SFTP pane; the
SFTP window's unpointed side, which draws the question alone on the
table's ground with its path field, its arrows and its … menu all greyed;
Quick Connect's highlighted row, both lines of it in the selection's own
text colour as `OnFill` asks; and the import sheet, which says what the
config holds in one phrasing and names a count rather than the machines.
None of those is a finding, and saying so is the point of walking them.

**Two traps in the harness, both of which read as the app being broken.**
The seed has to go in **between two launches**: the app loads the list once
at launch, so rows put in behind a running copy are not drawn, and the first
run of this showed the welcome over a store holding three hosts. And the
wait before seeding must be on the **last** migration, not a middle one:
`identities` is v11 and `snippets` is v16, so a poll that breaks on the
first kills the app with the rest half run, and the seed then fails on
columns that do not exist yet — which reads as a broken seed rather than a
broken wait. `window-check.sh` waits on `identities` for its own reasons and
is unaffected, since it seeds nothing from v16.

**Two more about driving, from the second pass.** **`second` is an
AppleScript kept word** — `set second to missing value` dies at compile with
"Expected class name but found “to”", which names neither the variable nor
the line's purpose; it belongs with `words`, `after`, `before`, `back`,
`titled`, `bottom`, `beside` and `named` on the list this project already
keeps. And **the editors' Cancel cannot be found by its label**: a SwiftUI
button in these sheets reads `name = missing value`, so a click on
`button "Cancel"` finds nothing and the sheet stays up — after which every
arrow key goes into the sheet and the sidebar never moves, which reads as
the keyboard not reaching the window. It is clicked by position instead:
the second-rightmost button in the footer band, Delete being leftmost and
Save last.

## The walks

**A walk is a drive over the whole window on a scratch copy, read by somebody
other than whoever built it.** Drives on a copy built apart in `build/walk`,
photographed, with every static text and every menu item dumped beside the
photographs and the borrowed preferences given back byte for byte; reviewers
read a drive each; and every finding ranked was checked against its
photograph, its menu dump or the code before it counted. That is what found
⌘W closing the whole window in 0.1.3 and 0.1.4, a session reading as connected
while ssh was still trying, and — the walk after 0.1.7 — the app aborting on
the first group picked at its narrowest, which had shipped in every release.

**It is capped at one per release, because left alone it feeds itself.** The
walk after 0.1.7 ran into 0.2.0 as 156 commits over two days. One was the
crash. One was the host editor hanging below the window at its default size
with Save under it. The rest ran down to a grid card's folder 2pt right of the
marks, a sidebar group's user 1pt above its name's baseline, and a greyed
placeholder reading 128 where the buttons beside it read 192 — each one real,
each one measured, and not one of them a thing anybody would have reported. A
walk that keeps looking keeps finding, because the measuring is finer than the
drawing.

**So the threshold is what the app says or lets you do, and whatever is
visible without measuring.** A control that stands live and does nothing, a
word that is wrong, text cut so that it loses the thing it was there to show
— "Connection refused" gone from a refusal, `{} []` gone from the font sample
— a sheet hanging below the window's edge, a crash: those are fixed. A finding
whose whole statement is a number of points is **named in the release record
and left there**, which is what "Still open from the walk" and "What the walk
still has" already were. The record is the list; there is no second one to
keep.

A walk opens after a release and closes with the next one. Nothing says it has
to find nothing before a release goes out.

## The icon bundle

The app icon is an **Icon Composer bundle**, not an appiconset:
`Shellhand/Resources/Shellhand.icon`, written by `tools/icon.py`. It is a
directory of text — `icon.json` beside an SVG — and XcodeGen knows the
extension, so it lands in the resources phase as one `wrapper.icon` with no
help from `project.yml`. What does have to be set is
`ASSETCATALOG_COMPILER_APPICON_NAME`. Without it the build still succeeds
and the bundle yields **nothing at all** — no `Assets.car`, no `.icns`, no
`CFBundleIconName` — with no warning anywhere, which is exactly how an app
ends up shipping the generic icon.

## Sparkle's helpers

**Sparkle's helpers have to be signed again after the build, from the
release script rather than a build phase.** Xcode signs
`Sparkle.framework` as it embeds it but leaves `Autoupdate` and
`Updater.app` inside exactly as Sparkle shipped them, and notarization
refuses those: they need this project's Developer ID, the hardened runtime
and a secure timestamp. It cannot be a build phase, because Xcode embeds a
**package's** frameworks outside the build phases, so no phase can be
ordered after that embedding — one tried, and raced it. The app is then
signed again over the changed framework, with
`--preserve-metadata=identifier,entitlements,requirements,flags` so that
re-signing does not quietly drop what the build decided.

## A locked build database

**A dry run and a real run share `build/release/DerivedData`, and the build
service outlives the build.** `SWBBuildService` keeps `build.db` open after
its `xcodebuild` has exited, so starting the second run too soon after the
first fails with *"unable to attach DB … database is locked. Possibly there
are two concurrent builds running in the same filesystem location."* and
`** BUILD FAILED **`. The failure is real and that run dies; a later run,
once the lock is free, builds fine. Either leave a moment between runs or
give one its own `-derivedDataPath`.

## A wrapper's status

**A wrapper around the release script can hide which run you are looking
at.** In zsh `status` is read-only — it is an alias for `$?` — so
`status=$?` kills the wrapper while the script it launched carries on, and
whatever was watching the wrapper reports the release as failed when it is
running perfectly well. Name the variable anything else. What that cost
here was worse than the lost wrapper: a dead run's 337-byte log sat beside a
live `release.sh` from a *later* invocation, and the live process was read as
the dead one recovering — `BUILD FAILED` explained away as an internal
retry, which `xcodebuild` does not do. A log is written per invocation, so a
stale log next to a running process means **two runs, not one that is
retrying**. Check `ps -o pid,ppid,etime,command` and compare the elapsed
time against when you started it before concluding anything either way.

## The feed's address

**`SUFeedURL` is permanent for the life of a build.** An app in the wild
asks the address it was born with, for ever, and there is no correcting it in
the field. So the feed is `appcast.xml` on this repository's `main` branch
and the DMGs come from GitHub releases: nothing a shipped build depends on
needs a domain, a host or a renewal. If a domain ever arrives, new builds can
be born with a new address while the old ones go on asking GitHub. The
release script refuses to build if the plist's feed is not that URL.

## The EdDSA key

**Back up the EdDSA private key or every shipped app is stranded.** It lives
in the login keychain under the account `shellhand`, and
`generate_keys --account shellhand -x <file>` is the only copy there will
ever be. Without it, nothing can sign an update those apps will accept —
there is no re-keying a build that is already out, and no recovery. The
public half is in `project.yml`; the release script refuses to build an
appcast if the keychain's key is not the one the app checks against.

**It is not the only EdDSA key in this keychain, and the other one reads as a
broken feed.** Sparkle's tools default to their own account name, and an
unrelated key sits there (`A5+Uhpa…`) beside the project's (`2y3m+mmq…`).
Called bare on 0.6.0's DMG, `sign_update` produced a different signature and
`sign_update --verify` *failed* — which was nearly reported as a bad feed,
and was explained away first by a wrong claim that Sparkle's signing is
randomized. With `--account shellhand` the feed's signature verifies, and
re-signing reproduces it byte for byte on repeated runs, which is also the
check 0.1.3's record describes. So the signing here **is** deterministic,
and a verification failure is a question about the account before it is a
question about the key.

## The updater's start

**The updater starts a turn of the run loop late, from before there was an
app delegate.** Sparkle wants its controller made before any window, which
is `ShellhandApp.init()` — but that runs *during* launching, too early to
start checking. `start()` hops through `DispatchQueue.main.async`, the same
deferral the inspector needs, rather than adding an `AppDelegate` to reach a
single notification. There is one now, `ShellhandAppDelegate`, for ⌘Q; the
hop works, so it was left where it is.

## Deltas

**No binary deltas, and the reason is in `scripts/release.sh`.** Sparkle
makes them as soon as the updates folder holds two versions, and a delta is
named for the **build** numbers it spans — `Shellhand2-1.delta` — so nothing
in the filename says which release should serve it and the per-version URL
rewrite cannot place it. `--maximum-deltas 0` stops new ones. It does **not**
evict one already in the appcast: `generate_appcast` updates an appcast in
place and keeps what it finds, so delete `build/updates/appcast.xml` and let
it rebuild from the DMGs. The guard that catches an unplaced URL fired twice
on 0.0.2 before this was understood, and it is the reason nothing broken
reached the feed — **keep it**.

## Sparkle's preferences

**Sparkle's preferences share the bundle-id domain with everything else**,
which is the `@AppStorage` trap again with teeth. This machine carries
`SUAutomaticallyUpdate = 1`, so an update installs here with nobody
clicking Install Update — while neither that key nor
`SUEnableAutomaticChecks` is in the shipped `Info.plist` or set anywhere in
the source, so a new user gets Sparkle's own default and is asked first.
Don't read this machine's update behaviour as the product's. The same
domain still holds window frames for `SpikeView` and `snippets`, both gone
for weeks, which is how old it is.

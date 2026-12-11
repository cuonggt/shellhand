#!/bin/bash
# Does a window load a store and draw it? The one thing no unit test can say.
#
# The suite reaches everything below the window — the store, the rules the
# sidebar flattens, the panes — but nothing checks that a real window, given a
# real store, comes up and shows it. This drives the window the way a person
# on the keyboard does, through System Events, against a scratch store it
# seeds itself. It changes nothing of the user's: not their host list, not
# their preferences, not their keychain.
#
# **One thing of theirs it reads.** Since the host keys follow `--db`
# (2026-12-09), this run's scratch folder gets a `known_hosts` of its own,
# seeded from `~/.ssh/known_hosts` as any first run's is - about 50KB of the
# machines they trust, copied in, never written back, and thrown away with
# the scratch directory. Said here because the line above used to claim
# nothing of theirs was touched at all, and that stopped being true the day
# the keys started following the store.
#
#   ./scripts/window-check.sh [--keep]
#     --keep   leave the window open and the scratch directory behind
#
# Nothing here needs Go, a loopback server, or a flag the app does not already
# publish. `--db` is the whole of what it asks for. The three shell harnesses
# this replaces wanted `--seed`, `--selftest` and `--uicheck`, the last of
# which was the app checking *itself* and writing a report — test-only code in
# the shipping binary. Driving it from outside costs the app nothing.
set -uo pipefail
cd "$(dirname "$0")/.."

keep=0
[ "${1:-}" = "--keep" ] && keep=1

app=${SHELLHAND_APP:-build/Build/Products/Debug/Shellhand.app}
binary="$app/Contents/MacOS/Shellhand"
fail() { echo "window-check: $*" >&2; exit 1; }

[ -x "$binary" ] || fail "no build at $app — build the Debug scheme first"

# **Say which app this is driving, and what version it thinks it is.** The
# path is overridable with `SHELLHAND_APP`, and every assertion below is
# about whatever answered — so a run against yesterday's bundle reads as the
# app having lost a feature. It did: a run reported Settings with no Sync
# pane at all, which was a 0.2.0 build answering, sync having landed after
# it — and sync has since been taken out, so that reading would be right
# today and was wrong then, which is the point. The version comes from the
# bundle's own Info.plist, the same thing the Settings footer reads.
app_version=$(/usr/bin/defaults read "$PWD/$app/Contents/Info.plist" \
    CFBundleShortVersionString 2>/dev/null || echo "?")
app_build=$(/usr/bin/defaults read "$PWD/$app/Contents/Info.plist" \
    CFBundleVersion 2>/dev/null || echo "?")
echo "window-check: driving $app — version $app_version ($app_build)"

# --- guards, each of which has cost somebody an afternoon ------------------

# `pgrep Shellhand` matches every copy, the user's own included, and System
# Events addresses a process by name — so two copies make every lookup below
# ambiguous. Refuse rather than drive the wrong one, and never quit theirs.
running=$(pgrep -f 'Shellhand.app/Contents/MacOS/Shellhand' | wc -l | tr -d ' ')
if [ "$running" -gt 0 ]; then
    pgrep -lf 'Shellhand.app/Contents/MacOS/Shellhand' >&2
    fail "another copy of Shellhand is running. Quit it first: with two, System
       Events cannot tell which window it is looking at."
fi

# A locked screen reports zero windows for every process and fails
# `front window` with "Invalid index", which reads exactly like an app that
# never launched.
#
# This guard used to ask System Events for the frontmost app and fail only if
# the answer came back empty — while its comment claimed it asked
# CoreGraphics. It never fired: behind a lock the app that *was* frontmost
# goes on being reported as frontmost (measured, with `loginwindow` at layer
# 2004 over everything and another app still named). So the run went through
# the guard and died further down, on the zero windows, reading as a launch
# that failed. A comment is evidence of what somebody intended, never of what
# the code does.
#
# The window server's own session dictionary is the thing that answers through
# the lock: `CGSSessionScreenIsLocked` is present and true while locked and
# absent otherwise.
locked=$(/usr/bin/python3 - <<'LOCKED'
import plistlib, subprocess

raw = subprocess.run(
    ["/usr/sbin/ioreg", "-n", "Root", "-d1", "-a"], capture_output=True).stdout


def locked(node):
    if isinstance(node, dict):
        for session in node.get("IOConsoleUsers") or []:
            if isinstance(session, dict) and session.get("CGSSessionScreenIsLocked"):
                return True
        return any(locked(value) for value in node.values())
    if isinstance(node, list):
        return any(locked(value) for value in node)
    return False


try:
    print("yes" if locked(plistlib.loads(raw)) else "no")
except Exception:
    print("unknown")
LOCKED
)
[ "$locked" = yes ] && fail "the screen is locked. Behind the lock System Events
       reports no windows for any process, so this check cannot see the window
       it drives — and the failure would read as the app never launching."
frontmost=$(osascript -e 'tell application "System Events" to return (name of first application process whose frontmost is true)' 2>/dev/null)
echo "window-check: locked: $locked; frontmost: ${frontmost:-unknown}"

# --- the user's preferences, borrowed and given back ----------------------

# `@AppStorage` is keyed by the bundle id, not by `--db`, so a run against a
# scratch store still writes the real preferences — window frames, the list
# layout, Sparkle's own keys. Take the whole domain and put it back.
scratch=$(mktemp -d /tmp/shellhand-window-check.XXXXXX)
saved="$scratch/defaults.plist"
defaults export com.shellhand.Shellhand "$saved" 2>/dev/null || :
restore() {
    if [ -f "$saved" ]; then
        defaults import com.shellhand.Shellhand "$saved" 2>/dev/null || :
    fi
    [ "$keep" -eq 1 ] || rm -rf "$scratch"
}
trap restore EXIT

db="$scratch/shellhand.sqlite"

# --- a store of its own, made by the app and seeded behind it -------------

# The app creates and migrates the store, so the schema is whatever this
# build's migrations make rather than whatever this script believes. Then the
# rows go in with sqlite3: every column added since v1 has a default, so
# naming four of them is enough.
#
# Seeding directly is deliberate. The old harness went through the app's own
# import because it was testing the import; this is testing whether a window
# draws a store, and putting the import in the way would mean a failure could
# be either.
#
# Both launches ignore the window a copy left behind, for the reason given
# at the second.
"$binary" --db "$db" -ApplePersistenceIgnoreState YES >/dev/null 2>&1 &
first=$!
# **Waited on the last migration's table, not the first's.** `hosts` is v1 and
# `identities` is v11, so a poll that lands between them breaks the loop and
# kills the app with the migrations half run — and the check below then
# reports the schema as broken, which is what a run here did against a store
# that was perfectly fine a second later. Waiting on `identities` costs
# nothing when the migrations are quick, which they are.
for _ in $(seq 1 50); do
    [ -f "$db" ] && sqlite3 "$db" '.tables' 2>/dev/null | grep -q identities && break
    sleep 0.2
done
kill "$first" 2>/dev/null
wait "$first" 2>/dev/null
sqlite3 "$db" '.tables' 2>/dev/null | grep -q hosts || fail "the app never made a store at $db"
# The identities table is the v11 migration, and this is the only place it is
# checked against a store the **app** made rather than one a test opened: a
# migration that did not run leaves every INSERT below failing instead, which
# reads as a broken seed rather than a broken schema.
sqlite3 "$db" '.tables' 2>/dev/null | grep -q identities \
    || fail "the app's own store has no identities table — the v11 migration did not run"

# Every host here takes its login from one identity, two of them through the
# group that points at it and one pointing at it itself, so the inspector
# says the same thing whichever the pane lands on.
#
# **And every record carries the editors' worst case**: a jump host only ssh
# knows, and a key kept off `~/.ssh`. Each of those rows is a pop-up with
# Other… under it, which is **two controls tall**, and a row that can double
# is the whole of what makes one of these forms too short for what it holds.
# The jump pop-up cost the host editor's General 23pt on 2026-12-07 and the
# Key pop-up took it to 52 on 2026-12-09, and neither was caught here,
# because what this seeded was three hosts with no jump host at all and one
# key that `~/.ssh` really holds — so the fit arm below measured the
# **shortest** shape these forms take and reported that they fit.
#
# **On all five records, not one.** That arm opens whichever host the pane
# landed on and whichever group the arrow walk stopped at, so a worst case
# seeded on a single row would fall back to the best case whenever it landed
# elsewhere, and say nothing — which is this script's own rule about an
# assertion passing on silence.
#
# Seeded rather than clicked, because a stored value is the same every run
# where two pop-up menus driven from outside are not. What a store cannot
# carry is still unmeasured: New group… draws a name field under the Group
# row, so the host editor has a taller state than this one, and only a click
# reaches it.
sqlite3 "$db" <<'SQL' || exit 1
INSERT INTO identities (id, name, user, keyPath)
  VALUES ('i-deploy', 'deploy', 'deploy', '~/.ssh/id_ed25519');
INSERT INTO host_groups (id, name, parentId, identityId, identity, proxyJump)
  VALUES ('g-prod', 'Production', '', 'i-deploy',
          '/Volumes/keys/deploy_ed25519', 'deploy@bastion.example.com');
-- **EU names no jump host of its own, on purpose**: it inherits
-- Production's, which is the one state the jump host dialog was wrong about
-- and the only way to seed it. Its Key row still carries a key off ~/.ssh,
-- which is where the group editor's worst case now comes from — that form's
-- jump row stopped being a pop-up with Other… under it on 2026-12-10 and is
-- one control tall whatever it holds, so nothing is lost from the fit arm.
INSERT INTO host_groups (id, name, parentId, identity)
  VALUES ('g-eu', 'EU', 'g-prod', '/Volumes/keys/deploy_ed25519');
INSERT INTO hosts (id, name, addr, groupId, identity, proxyJump)
  VALUES ('h-web', 'web-1', '198.51.100.1', 'g-prod',
          '/Volumes/keys/deploy_ed25519', 'deploy@bastion.example.com');
INSERT INTO hosts (id, name, addr, groupId, identity, proxyJump)
  VALUES ('h-edge', 'edge-1', '198.51.100.2', 'g-eu',
          '/Volumes/keys/deploy_ed25519', 'deploy@bastion.example.com');
INSERT INTO hosts (id, name, addr, groupId, identityId, identity, proxyJump)
  VALUES ('h-loose', 'unfiled-1', '198.51.100.3', '', 'i-deploy',
          '/Volumes/keys/deploy_ed25519', 'deploy@bastion.example.com');
SQL
echo "window-check: seeded an identity, 2 groups and 3 hosts into a store of its own,
             each with a key off ~/.ssh and all but EU with a jump host only ssh
             knows — the editors' worst case, and in EU a group that inherits"

# The pane draws rows or cards, and only the rows are a `List` with a
# selection of its own — a `LazyVGrid` has none, so grid mode has buttons and
# no `AXOutline` at all. This machine's preference happens to be `grid`, which
# is exactly how the pane-list assertion below first failed against a build
# that was perfectly correct. The whole domain is already borrowed and given
# back, so choosing here costs the user nothing.
defaults write com.shellhand.Shellhand libraryLayout -string list
# And the inspector, for the same reason and the same trap twice in one day:
# `hostInspector` is a preference like any other, so a user who shut the
# inspector hands this check a window with no inspector in it and the
# assertion below fails against a build that is perfectly correct. Pin every
# preference the assertions depend on, not just the one that bit first.
defaults write com.shellhand.Shellhand hostInspector -bool true

# --- the window, driven the way a person on the keyboard drives it ---------

# A fresh window, never the one the last copy left. A copy killed at the end
# of a run comes back at the next launch as it was left, and this store has
# the same ids every run: run straight after another, this check came up with
# the tree open where the last run had opened it, and failed its first look —
# "EU is drawn while Production is folded" — whichever build. In one sitting
# on one build, without this flag: a pass, then a failure straight after it;
# with it, two passes, the first straight after that failure; then without
# it, a failure again. So a run with it still leaves its window behind.
"$binary" --db "$db" -ApplePersistenceIgnoreState YES >/dev/null 2>&1 &
window_pid=$!
stop() {
    kill "$window_pid" 2>/dev/null
    wait "$window_pid" 2>/dev/null
    restore
}
if [ "$keep" -eq 0 ]; then trap stop EXIT; fi

for _ in $(seq 1 60); do
    n=$(osascript -e 'tell application "System Events" to tell process "Shellhand" to return (count of windows)' 2>/dev/null)
    [ "${n:-0}" -gt 0 ] && break
    sleep 0.25
done
[ "${n:-0}" -gt 0 ] || fail "the window never came up"

osascript -e 'tell application "Shellhand" to activate' >/dev/null 2>&1
sleep 1

# The keyboard starts in the sidebar's host list, so the arrows and Return
# work before anything is clicked. Left alone, macOS hands a window's keyboard
# to its first text field, which is the sidebar's search — where ↓ and Return
# reached nothing until the list was clicked, in every release up to 0.1.3.
# The sidebar's list is the outline at the window's left edge; the pane's
# starts past the sidebar.
for _ in $(seq 1 12); do
    focused=$(osascript -e 'tell application "System Events" to tell process "Shellhand"
        set el to value of attribute "AXFocusedUIElement"
        set {fx, fy} to position of el
        set {wx, wy} to position of front window
        return (role of el) & " " & ((fx - wx) as integer)
    end tell' 2>/dev/null)
    case "$focused" in AXOutline\ [0-9]|AXOutline\ [0-9][0-9]) break ;; esac
    sleep 0.25
done
case "$focused" in
    AXOutline\ [0-9]|AXOutline\ [0-9][0-9]) echo "window-check: the window opened with the keyboard in the host list" ;;
    *) fail "the window opened with the keyboard elsewhere (${focused:-nothing}), not in the sidebar's host list" ;;
esac

# **Frontmost before any menu is read.** A menu item's title depends on what
# is in front — File's last item is Close Tab with the host window key and
# Close Window without it — and `tell process "Shellhand"` happily reads the
# menu bar of an app that is not frontmost, handing back the no-key-window
# titles. With a browser holding focus this check reported "⌘W belongs to
# Close Window", which reads exactly like the bug it exists to catch, against
# a build that was perfectly correct. Raise it, and say so rather than
# asserting into the dark.
#
# **Before every menu read, not once at the top.** Raised once and then
# driven for a minute — clicks, arrows, a palette picker opened and shut —
# this copy does not stay in front: a run that read Identities… as greyed,
# which is `actions == nil`, which is "the host window is not in front",
# passed the very same assertion in the run before it. A menu read behind
# another app is a false negative that reads exactly like the bug it is
# looking for, so each read raises first and says so if it cannot.
raise() {
    osascript -e 'tell application "System Events" to set frontmost of (first process whose unix id is '"$window_pid"') to true' >/dev/null 2>&1
    sleep 0.8
    front=$(osascript -e 'tell application "System Events" to return name of first application process whose frontmost is true' 2>/dev/null)
    [ "$front" = "Shellhand" ] \
        || fail "this copy could not be brought to the front (${front:-nothing} is), and a menu
       read behind another app hands back the titles for no key window"
}

# ⌘W is Close Tab's, and nothing else in File holds it. Beside the system's
# own Close, SwiftUI gave the key to that one from 0.1.3, and ⌘W closed the
# whole window; the system's Close and Close All are replaced for it now.
# Read into a variable first, as WALK is below: bash 3.2 cannot parse a
# here-document holding an apostrophe inside $(…).
raise
read -r -d '' CLOSERS <<'APPLESCRIPT'
tell application "System Events" to tell process "Shellhand"
	set out to {}
	repeat with i in (every menu item of menu 1 of menu bar item "File" of menu bar 1)
		try
			if (value of attribute "AXMenuItemCmdChar" of i) is "W" and (value of attribute "AXMenuItemCmdModifiers" of i) is 0 then set end of out to (name of i as text)
		end try
	end repeat
	set AppleScript's text item delimiters to "|"
	return out as text
end tell
APPLESCRIPT
holders=$(osascript -e "$CLOSERS" 2>/dev/null)
[ "$holders" = "Close Tab" ] || fail "⌘W belongs to ${holders:-nothing}, not to Close Tab alone"
echo "window-check: ⌘W is Close Tab's alone"

# macOS's own window tabs are off: sessions are a strip inside the one window,
# and left on, View and Window offered tab bars and merging, and a second Show
# Next Tab on the strip's own key.
#
# **It says how many items it read, and that is the point.** This asked for
# four names and objected to finding any, so it passed on the empty string —
# and the empty string is what *every* way of failing hands back: the
# process not found, the menu bar not built, the copy behind another app,
# `osascript` erroring with its stderr sent to `/dev/null`. Proven
# 2026-12-06 by pointing this very helper at a process that does not exist:
# it printed nothing and the check said the tabs were off. `IDENTITIES_ITEM`
# below survived the same substitution, because it asks for "true" rather
# than for silence — which is the difference, and the shape to copy.
#
# So it returns one of three words. OFF carries the tally it read them from,
# ON the items it found, UNREAD the menu it could not read at all; and
# stderr is kept, so an error lands in the variable and is said rather than
# read as agreement.
read -r -d '' TABBING <<'APPLESCRIPT'
tell application "System Events" to tell process "Shellhand"
	set found to {}
	set tally to ""
	repeat with barName in {"View", "Window"}
		set howMany to 0
		try
			repeat with i in (every menu item of menu 1 of menu bar item (barName as text) of menu bar 1)
				set howMany to howMany + 1
				try
					set n to name of i as text
					if n is in {"Show Tab Bar", "Show All Tabs", "Merge All Windows", "Move Tab to New Window"} then set end of found to n
				end try
			end repeat
		end try
		if howMany is 0 then return "UNREAD " & (barName as text)
		set tally to tally & " " & (barName as text) & "=" & howMany
	end repeat
	if (count of found) > 0 then
		set AppleScript's text item delimiters to "|"
		return "ON " & (found as text)
	end if
	return "OFF" & tally
end tell
APPLESCRIPT
raise
tabbing=$(osascript -e "$TABBING" 2>&1)
case "$tabbing" in
    "OFF "*View=*Window=*) ;;
    "ON "*) fail "macOS's own window tabs are on: ${tabbing#ON }" ;;
    UNREAD*) fail "the ${tabbing#UNREAD } menu read back no items at all, so nothing here
       was measured — and until 2026-12-06 that is exactly what this check
       passed on" ;;
    *) fail "could not tell whether macOS's own window tabs are on: ${tabbing:-nothing}" ;;
esac
echo "window-check: macOS's own window tabs are off — $tabbing"

# Walk with `UI elements` and `role of`, never System Events' own class names:
# `outlines of x` and `rows of x` return 0 at levels where `UI elements of x`
# returns children, which is what made the sidebar look like a dead end for
# three sittings. `entire contents` is no use either — elements from it cannot
# be dereferenced here at all.
#
# **Every handler wraps its own body in `tell application "System Events"`.**
# A handler is top level, so outside that block `UI elements of el` is not
# terminology AppleScript knows and the whole script fails to compile with
# "Expected end of line but found identifier" — pointing at the `repeat`, not
# at the missing context.
read -r -d '' WALK <<'APPLESCRIPT'
on findOutline(el, depth)
	if depth > 10 then return missing value
	tell application "System Events"
		try
			if role of el is "AXOutline" then return el
		end try
		try
			repeat with child in UI elements of el
				set found to my findOutline(child, depth + 1)
				if found is not missing value then return found
			end repeat
		end try
	end tell
	return missing value
end findOutline

on textsIn(el, depth)
	set out to {}
	if depth > 6 then return out
	tell application "System Events"
		try
			if role of el is "AXStaticText" then
				set v to value of el
				if v is not missing value then
					if (v as text) is not "" then set end of out to (v as text)
				end if
			end if
		end try
		try
			repeat with child in UI elements of el
				set out to out & my textsIn(child, depth + 1)
			end repeat
		end try
	end tell
	return out
end textsIn

on joinText(lst, sep)
	set out to ""
	repeat with i from 1 to (count of lst)
		if i > 1 then set out to out & sep
		set out to out & (item i of lst)
	end repeat
	return out
end joinText

tell application "System Events"
	tell process "Shellhand"
		set side to my findOutline(front window, 0)
		if side is missing value then return "NO-OUTLINE"
		set rowTexts to {}
		repeat with r in UI elements of side
			set t to my textsIn(r, 0)
			if (count of t) > 0 then set end of rowTexts to my joinText(t, " / ")
		end repeat
		return my joinText(rowTexts, linefeed)
	end tell
end tell
APPLESCRIPT

read_rows() { osascript -e "$WALK" 2>&1; }

rows=$(read_rows)
[ "$rows" = "NO-OUTLINE" ] && fail "found no AXOutline under the window"
echo "window-check: as it comes up, the sidebar draws --"
echo "$rows" | sed 's/^/    /'

# **Folded is correct.** `Tree` decides the fold the sidebar opens on, and a
# folded group keeps its own row and loses what is under it — so Production is
# there and EU and web-1 are not. Expecting the whole tree flat was the first
# version of this check and it was wrong about the app, not the other way
# round.
for want in Production Ungrouped unfiled-1; do
    echo "$rows" | grep -q "$want" || fail "the folded sidebar is missing $want"
done
# **Hosts heads the sidebar, All Hosts is the row under it, and the groups
# are inside All Hosts.** The row is ordinary content now rather than a
# button — the list selects it — so its own words are in this walk, where a
# SwiftUI button's name would not have been readable here at all.
first_row=$(echo "$rows" | head -1)
[ "$first_row" = "Hosts" ] \
    || fail "the sidebar opens on '$first_row', not the Hosts heading"
second_row=$(echo "$rows" | sed -n 2p)
case "$second_row" in
    "All Hosts"*) ;;
    *) fail "the row under the Hosts heading is '$second_row', not All Hosts" ;;
esac
for unwanted in EU web-1 edge-1; do
    echo "$rows" | grep -q "$unwanted" && fail "$unwanted is drawn while Production is folded"
done
echo "window-check: folded as expected — nothing under Production is drawn yet"

# **Every way into the list says what it holds**, and this walk already had
# the numbers in it — a row reads "Ungrouped / 1" — without ever checking
# one. Printing is not asserting: the sidebar counted on All Hosts alone
# until 0.4.0 gave the groups theirs, Ungrouped then stood bare past that
# release for having been built as a `header`, and either regression would
# have been dumped here and passed. Seeded: three hosts, two of them under
# Production with one of those inside EU, and one filed nowhere — so these
# are the numbers a correct build draws, EU's being a row down from here
# while Production is folded.
for want in "All Hosts / 3" "Production / 2" "Ungrouped / 1"; do
    echo "$rows" | grep -qF "$want" || fail "the sidebar does not say '$want'.
       Every way into the list says what it holds, in one column: All Hosts
       the whole list, a group everything beneath it, Ungrouped the hosts
       filed nowhere."
done
echo "window-check: All Hosts, Production and Ungrouped each say what they hold"

# Now open it. Focus the outline **once** and walk down pressing Right:
# re-focusing before each press puts the selection back at the first row,
# which is what once made group rows look permanently unreachable.
read -r -d '' OPEN <<'APPLESCRIPT'
on findOutline(el, depth)
	if depth > 10 then return missing value
	tell application "System Events"
		try
			if role of el is "AXOutline" then return el
		end try
		try
			repeat with child in UI elements of el
				set found to my findOutline(child, depth + 1)
				if found is not missing value then return found
			end repeat
		end try
	end tell
	return missing value
end findOutline

tell application "System Events"
	tell process "Shellhand"
		set side to my findOutline(front window, 0)
		if side is missing value then return "NO-OUTLINE"
		set focused of side to true
		delay 0.4
		repeat 7 times
			key code 124
			delay 0.2
			key code 125
			delay 0.2
		end repeat
		return "OK"
	end tell
end tell
APPLESCRIPT

# **Frontmost before every key press, not only before every menu read.**
# `keystroke` and `key code` go to whatever is in front, whatever process the
# `tell` names — so arrows sent from behind another app scroll that app's own
# list and leave this sidebar folded, which reads word for word as a tree the
# keyboard cannot reach. Found 2026-12-09 by auditing every key press in this
# script against its nearest `raise`, the way the menu reads were audited
# three times before it: three of the nine blocks that press keys had none,
# and this was the first of the three.
raise
opened=$(osascript -e "$OPEN" 2>&1)
[ "$opened" = "OK" ] || fail "could not drive the sidebar: $opened"

rows=$(read_rows)
echo "window-check: with the groups opened, the sidebar draws --"
echo "$rows" | sed 's/^/    /'
for want in Production EU web-1 edge-1 unfiled-1; do
    echo "$rows" | grep -q "$want" || fail "after opening the groups, $want is still missing"
done
echo "window-check: the whole tree is reachable from the keyboard"

# And a nested group counts what is beneath **it**, not what is beneath its
# parent: EU holds one of Production's two.
echo "$rows" | grep -qF "EU / 1" \
    || fail "with the tree open, EU does not say the one host inside it"
echo "window-check: a group inside a group counts its own"

# The selection has to actually reach the app, which is the half a screenshot
# cannot tell you. `select` on a row sets AXSelected and SwiftUI's binding
# never hears it, so the Host menu stays grey — a convincing false negative.
# Focusing the outline once and then arrowing is the path a person takes; and
# re-focusing before each press puts the selection back at the first row,
# which is what made group rows look unreachable.
read -r -d '' PICK <<'APPLESCRIPT'
on findOutline(el, depth)
	if depth > 10 then return missing value
	tell application "System Events"
		try
			if role of el is "AXOutline" then return el
		end try
		try
			repeat with child in UI elements of el
				set found to my findOutline(child, depth + 1)
				if found is not missing value then return found
			end repeat
		end try
	end tell
	return missing value
end findOutline

tell application "System Events"
	tell process "Shellhand"
		set side to my findOutline(front window, 0)
		if side is missing value then return "NO-OUTLINE"
		set focused of side to true
		delay 0.4
		repeat 3 times
			key code 125
			delay 0.3
		end repeat
		set m to menu 1 of (first menu bar item of menu bar 1 whose name is "Host")
		repeat with mi in menu items of m
			try
				if (name of mi) starts with "Edit Host" then return (enabled of mi) as text
			end try
		end repeat
		return "NO-ITEM"
	end tell
end tell
APPLESCRIPT

raise
picked=$(osascript -e "$PICK" 2>&1)
case "$picked" in
    true) echo "window-check: arrowing the sidebar reached the app — Edit Host is live" ;;
    false) fail "a row is highlighted but the app does not think anything is selected" ;;
    *) fail "could not read the Host menu: $picked" ;;
esac

# --- the pane and the inspector -------------------------------------------

# The pane keeps the host list and the **inspector** says what a host is —
# before that, selecting a host replaced the pane with its details. Two things
# make this checkable from outside, and the first is the discriminator: the
# pane now holds an `AXOutline` of its own, where it used to be a scroll area
# full of `AXButton`s. So a window with fewer than two outlines in it is the
# old layout, and this section cannot pass against it.
#
# `findNthOutline` counts through a **property** rather than threading a
# counter, because a handler here may return a single element reference —
# `findOutline` above does — but a **list** of them does not survive the
# return. That cost an afternoon to learn the other way round.
read -r -d '' PANE <<'APPLESCRIPT'
property seen : 0

on findNthOutline(el, depth, want)
	if depth > 12 then return missing value
	tell application "System Events"
		try
			if role of el is "AXOutline" then
				set seen to seen + 1
				if seen is want then return el
			end if
		end try
		try
			repeat with child in UI elements of el
				set found to my findNthOutline(child, depth + 1, want)
				if found is not missing value then return found
			end repeat
		end try
	end tell
	return missing value
end findNthOutline

on textsIn(el, depth)
	set out to {}
	-- Deep enough to reach "What will run", which sits below the facts grid.
	-- At 8 the dump stopped at "Jump host" and the assertion below failed
	-- against an inspector that was in fact drawing everything.
	if depth > 16 then return out
	tell application "System Events"
		try
			if role of el is "AXStaticText" then
				set v to value of el
				if v is not missing value then
					if (v as text) is not "" then set end of out to (v as text)
				end if
			end if
		end try
		try
			repeat with child in UI elements of el
				set out to out & my textsIn(child, depth + 1)
			end repeat
		end try
	end tell
	return out
end textsIn

on joinText(lst, sep)
	set out to ""
	repeat with i from 1 to (count of lst)
		if i > 1 then set out to out & sep
		set out to out & (item i of lst)
	end repeat
	return out
end joinText

tell application "System Events"
	tell process "Shellhand"
		set seen to 0
		set pane to my findNthOutline(front window, 0, 2)
		if pane is missing value then return "NO-PANE-LIST"
		set rowCount to count of UI elements of pane
		set focused of pane to true
		delay 0.4
		repeat 2 times
			key code 125
			delay 0.4
		end repeat
		delay 0.8
		set said to my joinText(my textsIn(front window, 0), " | ")
		return (rowCount as text) & linefeed & said
	end tell
end tell
APPLESCRIPT

# It presses keys, so frontmost first — the rule at `OPEN` above. Its
# `focused of pane` is an AX write and lands either way, which is why the
# four inspector arms under it passed in the run that found this: they read
# the host the **sidebar** had selected, so they hold over this block's
# arrows never landing.
raise
paned=$(osascript -e "$PANE" 2>&1)
case "$paned" in
    NO-PANE-LIST*)
        fail "the pane has no list of its own — it is drawing host details, not the hosts" ;;
esac
pane_rows=$(printf '%s' "$paned" | head -1)
pane_said=$(printf '%s' "$paned" | tail -n +2)
[ "$pane_rows" -gt 0 ] 2>/dev/null || fail "the pane has a list with no rows in it: $pane_rows"
echo "window-check: the pane holds a list of its own, $pane_rows rows"

# "What will run" is drawn by `HostDetailView` and by nothing else, so seeing
# it proves both halves at once: the inspector is open — it comes up open now,
# since the details have nowhere else to be — and it is describing a host
# rather than sitting on "Nothing selected".
printf '%s' "$pane_said" | grep -q "What will run" \
    || fail "the inspector is not describing a host: $pane_said"
echo "window-check: the inspector is open and describing the host selected"

# The OS row, which is the one thing beside the mark that says what a host
# is running. These seeded hosts have never been connected to, so it reads
# as a dash — and that is the case worth pinning: the row has to be there
# before anything is known, because a dash beside the generic icon is what
# explains the generic icon.
printf '%s' "$pane_said" | grep -q "OS" \
    || fail "the inspector does not say what the host is running: $pane_said"
echo "window-check: the inspector names the operating system row"

# The palette picker, which is the one control among the facts — and the
# only one of these rows that is not a `ValueRow`, so nothing else proves
# a `GridRow` holding a control still lands in that grid.
printf '%s' "$pane_said" | grep -q "Colours" \
    || fail "the inspector has no palette picker: $pane_said"
echo "window-check: the inspector offers the palette picker"

# The identity rows. Every seeded host takes its login from one identity —
# two through the group that points at it, one pointing at it itself — so
# this holds whichever host the pane landed on above.
#
# **"from the deploy identity" is the assertion that matters.** A group holds
# the pointer and the identity holds the value, so a User or Key row credited
# to Production rather than to the identity would send somebody to the wrong
# editor to change it, and nothing else here would notice.
printf '%s' "$pane_said" | grep -q "Identity" \
    || fail "the inspector has no Identity row: $pane_said"
printf '%s' "$pane_said" | grep -q "from the deploy identity" \
    || fail "the inspector credits something other than the identity for what it fills in: $pane_said"
echo "window-check: the inspector names the identity and credits it for the login"

# --- and picking a host does not open the inspector -----------------------
#
# **Closing it has to stick.** Up to 0.4.0 a host picked in the sidebar set
# `showingInspector = true` a turn of the loop later, so somebody who shut
# the inspector got it back on the next click and could not walk the list
# with it closed. Taken out at the owner's word (2026-12-06); the preference
# still remembers it, which is a different thing.
#
# Three readings, and the third is the control: shut, then a host picked,
# then opened again. Without that last one both assertions below are
# negatives over whatever came back, and every way of failing to read this
# window hands back nothing at all — which passes a `grep -v` without having
# looked at anything.
read -r -d '' INSPECTORSTAYS <<'APPLESCRIPT'
on textsIn(el, depth)
	set out to {}
	if depth > 16 then return out
	tell application "System Events"
		try
			if role of el is "AXStaticText" then
				set v to value of el
				if v is not missing value then
					if (v as text) is not "" then set end of out to (v as text)
				end if
			end if
		end try
		try
			repeat with child in UI elements of el
				set out to out & my textsIn(child, depth + 1)
			end repeat
		end try
	end tell
	return out
end textsIn

on joinText(lst, sep)
	set out to ""
	repeat with i from 1 to (count of lst)
		if i > 1 then set out to out & sep
		set out to out & (item i of lst)
	end repeat
	return out
end joinText

tell application "System Events"
	tell process "Shellhand"
		set fronts to ""
		keystroke "i" using {option down, command down}
		delay 1
		if frontmost then
			set fronts to fronts & "Y"
		else
			set fronts to fronts & "n"
		end if
		set shut to my joinText(my textsIn(front window, 0), " | ")
		-- A host picked while it is closed. The keyboard is in the pane's
		-- own list, where the step before this left it.
		key code 125
		delay 1
		if frontmost then
			set fronts to fronts & "Y"
		else
			set fronts to fronts & "n"
		end if
		set picked to my joinText(my textsIn(front window, 0), " | ")
		-- Back, so the window is as the checks below expect it: the middle
		-- column keeps about 300pt of its own while the inspector is up, so
		-- the narrowest window is a different number without it.
		keystroke "i" using {option down, command down}
		delay 1
		if frontmost then
			set fronts to fronts & "Y"
		else
			set fronts to fronts & "n"
		end if
		set reopened to my joinText(my textsIn(front window, 0), " | ")
		return "SHUT " & shut & linefeed & "PICKED " & picked & linefeed & "AGAIN " & reopened & linefeed & "FRONT " & fronts
	end tell
end tell
APPLESCRIPT

# **This is the block that was found failing**, 2026-12-09: ⌥⌘I with the
# nearest `raise` 189 lines back, and Slack in front. All three readings came
# back byte for byte identical — the inspector never closed, the arrow never
# moved, and so the control read no "What will run" and the run failed as
# "⌥⌘I did not bring the inspector back" against a build whose four arms just
# above it had read that very inspector. A key press behind another app is
# worse than a stale read: ⌥⌘I is somebody else's shortcut over there.
raise
stays=$(osascript -e "$INSPECTORSTAYS" 2>&1)
shut_said=$(printf '%s' "$stays" | grep '^SHUT ' || :)
picked_said=$(printf '%s' "$stays" | grep '^PICKED ' || :)
again_said=$(printf '%s' "$stays" | grep '^AGAIN ' || :)
# **Was this copy in front for all three readings?** A `raise` before the
# block only covers its first key press: this one presses, waits, reads a
# whole tree, presses again, and anything that activates in those few seconds
# takes the rest of the keys with it. Twice on 2026-12-09 that read as the
# **app** being broken — the first ⌥⌘I landed and closed the inspector, the
# second went to Slack, and the control below failed as "⌥⌘I did not bring
# the inspector back" against a build that toggles it ten times out of ten
# when measured on an idle Mac. So the front is read beside each reading and
# said here, where it is the cause rather than the symptom.
front_said=$(printf '%s' "$stays" | grep '^FRONT ' || :)
case "$front_said" in
    "FRONT YYY") ;;
    *) fail "this copy was not in front for every reading of the inspector arm ($front_said,
       one flag per reading), so its key presses went to whatever was — nothing here was
       measured: $stays" ;;
esac
# The control next: with it open again the reader finds the inspector, so a
# miss below is the inspector being closed rather than the read having failed.
printf '%s' "$again_said" | grep -q "What will run" \
    || fail "⌥⌘I did not bring the inspector back, so nothing here was measured: $stays"
printf '%s' "$shut_said" | grep -q "What will run" \
    && fail "⌥⌘I did not close the inspector: $shut_said"
# And the premise for the line under it: the window is drawing the list, so
# the absence of the inspector is an absence and not a failed read.
printf '%s' "$picked_said" | grep -q "198.51.100" \
    || fail "with the inspector closed the window drew no host at all: $picked_said"
printf '%s' "$picked_said" | grep -q "What will run" \
    && fail "picking a host opened the inspector again: $picked_said"
echo "window-check: the inspector stays closed when a host is picked, and ⌥⌘I brings it back"

# File ▸ Identities… opens the manager, and is never greyed: an empty list is
# exactly when the first identity gets made.
read -r -d '' IDENTITIES_ITEM <<'APPLESCRIPT'
tell application "System Events" to tell process "Shellhand"
	repeat with i in (every menu item of menu 1 of menu bar item "File" of menu bar 1)
		try
			if (name of i as text) is "Identities…" then return (enabled of i as text)
		end try
	end repeat
	return "missing"
end tell
APPLESCRIPT
raise
identities_item=$(osascript -e "$IDENTITIES_ITEM" 2>/dev/null)
[ "$identities_item" = "true" ] \
    || fail "File ▸ Identities… is $identities_item, where it should be there and live"
echo "window-check: File ▸ Identities… is there and live"

# --- Identities is a window of its own ------------------------------------
#
# **A live menu item is satisfied by an item that opens nothing**, which is
# why this goes past the item above and drives the window: two windows with a
# sheet on neither, the footer's controls read off the window itself, and the
# host window still there when it closes.
#
# **Rewritten on 2026-12-09, with the window.** It used to drive an inline
# draft: `+` put a half-typed row into the list, `−` said Discard over it and
# Delete over a saved one, and a separate arm typed a name and closed the
# window inside a 500ms debounce to prove the flush. None of those states
# exist now — `+` opens a dialog, nothing reaches the store until it is
# answered — so the arms that pinned them went with the shape they were
# about, and what replaces them is the pair that matters: **Cancel writes
# nothing, Add writes.**
#
# **The buttons are hunted, not walked one level.** `ControlGroup` puts `+`
# and `−` inside a group of its own, so the flat search the old footer
# allowed finds nothing, clicks nothing, and says so only by the absence of
# whatever should have followed — which is exactly how the first run of this
# after the rewrite reported `sheets=0` with no dialog ever opened.
read -r -d '' IDENTITIES_WINDOW <<'APPLESCRIPT'
on hunt(el, wanted, d)
	if d > 10 then return missing value
	tell application "System Events"
		try
			if (value of attribute "AXHelp" of el as text) is wanted then return el
		end try
		try
			repeat with k in UI elements of el
				set got to my hunt(k, wanted, d + 1)
				if got is not missing value then return got
			end repeat
		end try
	end tell
	return missing value
end hunt

tell application "System Events" to tell process "Shellhand"
	click menu item "Identities…" of menu 1 of menu bar item "File" of menu bar 1
	delay 1.2
	set seen to ""
	repeat with w in windows
		set seen to seen & "[" & (name of w as text) & " sheets=" & (count of sheets of w) & "]"
	end repeat
	set w to first window whose title is "Identities"
	set more to my hunt(w, "New identity", 0)
	set fewer to my hunt(w, "Delete this identity", 0)
	if more is missing value then return "NO-PLUS " & seen
	if fewer is missing value then return "NO-MINUS " & seen
	set {pw, ph} to size of more
	set {mw, mh} to size of fewer
	return "FOOTER windows=" & (count of windows) & " plus=" & (pw as integer) & "x" & ¬
		(ph as integer) & " minus=" & (mw as integer) & "x" & (mh as integer) & " seen=" & seen
end tell
APPLESCRIPT

raise
ident_window=$(osascript -e "$IDENTITIES_WINDOW" 2>&1)
case "$ident_window" in
    NO-PLUS*) fail "the Identities window has no + to make one with: $ident_window" ;;
    NO-MINUS*) fail "the Identities window has no − saying it would delete: $ident_window" ;;
    FOOTER*) ;;
    *) fail "File ▸ Identities… did not open a window: $ident_window" ;;
esac
echo "window-check: Identities — $ident_window"
case "$ident_window" in
    *"windows=2"*) ;;
    *) fail "File ▸ Identities… should leave two windows, the host window and this: $ident_window" ;;
esac
# **A sheet on neither**, which is the whole of "a window, not a sheet": as a
# sheet it pinned the host window, and the count says it does not.
case "$ident_window" in
    *"sheets=0]"*"sheets=0]"*) ;;
    *) fail "a sheet is up on one of the two windows, so this is not the shape it should be:
       $ident_window" ;;
esac
# **The pair is read as a pair**, which is what it was not: `minus` is a bar
# 4pt tall where `plus` is 13 and a bordered button is as tall as its label,
# so the two measured 37.5×20.5 against 37.5×11.5 — an eleven-point target on
# the button that deletes things. Held to one 16pt box they come out the same.
# The sizes are not pinned to a literal, since `ControlGroup` is entitled to
# pad them differently; what is pinned is that they match and that neither is
# too small to hit.
plus_size=${ident_window#*plus=}; plus_size=${plus_size%% *}
minus_size=${ident_window#*minus=}; minus_size=${minus_size%% *}
[ "$plus_size" = "$minus_size" ] \
    || fail "the Identities footer's + and − are different sizes ($plus_size against
       $minus_size), which is the pair-in-name-only this was held to one box to end"
case "$plus_size" in
    [2-9][0-9]x[2-9][0-9]|[1-9][0-9][0-9]x*) ;;
    *) fail "the Identities footer's buttons measure $plus_size, under a usable target" ;;
esac

# --- + opens a dialog, and Cancel writes nothing --------------------------
#
# **The one thing `+` must do is open something.** A button standing live and
# doing nothing is the shape of defect this whole block exists for, and the
# dialog is now the only way an identity is made at all.
read -r -d '' IDENTITIES_DIALOG <<'APPLESCRIPT'
on buttonsIn(el, d)
	set out to {}
	if d > 12 then return out
	tell application "System Events"
		try
			if role of el is "AXButton" then set out to out & {el}
		end try
		try
			repeat with k in UI elements of el
				set out to out & my buttonsIn(k, d + 1)
			end repeat
		end try
	end tell
	return out
end buttonsIn

on pressable(el, wanted, d)
	if d > 12 then return missing value
	tell application "System Events"
		try
			if role of el is "AXButton" and (name of el as text) is wanted then return el
		end try
		try
			repeat with k in UI elements of el
				set got to my pressable(k, wanted, d + 1)
				if got is not missing value then return got
			end repeat
		end try
	end tell
	return missing value
end pressable

on hunt(el, wanted, d)
	if d > 10 then return missing value
	tell application "System Events"
		try
			if (value of attribute "AXHelp" of el as text) is wanted then return el
		end try
		try
			repeat with k in UI elements of el
				set got to my hunt(k, wanted, d + 1)
				if got is not missing value then return got
			end repeat
		end try
	end tell
	return missing value
end hunt

on saidIn(el, d)
	set out to ""
	if d > 12 then return out
	tell application "System Events"
		try
			if role of el is "AXStaticText" then set out to out & "|" & (value of el as text)
		end try
		try
			repeat with k in UI elements of el
				set out to out & my saidIn(k, d + 1)
			end repeat
		end try
	end tell
	return out
end saidIn

tell application "System Events" to tell process "Shellhand"
	set w to first window whose title is "Identities"
	set more to my hunt(w, "New identity", 0)
	if more is missing value then return "NO-PLUS"
	click more
	delay 1.2
	set upNow to (count of sheets of w)
	if upNow is 0 then return "NO-DIALOG"
	set said to my saidIn(sheet 1 of w, 0)
	-- **Told apart by what they do, not by what they are called.** These
	-- two carry no label System Events can read: name, description and
	-- title come back `missing value`, `button` and `missing value`, which
	-- is the same rule that makes a segmented picker's words unreadable.
	-- So the greyed one is Add — nothing has been typed, and an identity
	-- needs a name — and the live one is Cancel. That the pair is a pair,
	-- and that exactly one of them is greyed, are the readings this needs
	-- anyway.
	set bs to my buttonsIn(sheet 1 of w, 0)
	if (count of bs) is not 2 then return "NOT-TWO-BUTTONS " & (count of bs)
	set deadAt to 0
	repeat with i from 1 to 2
		if (enabled of (item i of bs)) is false then set deadAt to i
	end repeat
	if deadAt is 0 then return "NONE-GREYED"
	click (item (3 - deadAt) of bs)
	delay 1
	set gone to (count of sheets of w) as text
	return "DIALOG up=" & (upNow as text) & " afterCancel=" & gone & " said=" & said
end tell
APPLESCRIPT

raise
ident_dialog=$(osascript -e "$IDENTITIES_DIALOG" 2>&1)
case "$ident_dialog" in
    NO-PLUS*) fail "the Identities footer's + could not be found to click" ;;
    NO-DIALOG*) fail "+ opened no dialog, which is the one thing it is there to do" ;;
    NOT-TWO-BUTTONS*) fail "the dialog should have exactly Cancel and Add: $ident_dialog" ;;
    NONE-GREYED*) fail "neither of the dialog's buttons is greyed, so Add is live over an
       identity with no name: $ident_dialog" ;;
    DIALOG*) ;;
    *) fail "could not drive + and Cancel: $ident_dialog" ;;
esac
case "$ident_dialog" in
    *"up=1 afterCancel=0"*) ;;
    *) fail "+ should put one sheet up and Cancel should take it away: $ident_dialog" ;;
esac
# It says which of the two it is. The same dialog edits one, and a heading
# reading New over a row somebody picked would be the defect worth catching.
case "$ident_dialog" in
    *"New identity"*) ;;
    *) fail "the dialog + opened is not headed New identity: $ident_dialog" ;;
esac
echo "window-check: + opens a dialog headed New identity, and Cancel takes it away"

sleep 1
cancel_rows=$(sqlite3 "$db" 'select count(*) from identities' 2>&1)
[ "$cancel_rows" = "1" ] \
    || fail "the identities table answers \"$cancel_rows\" where it should answer 1 — a dialog
       that was cancelled wrote a record anyway"
echo "window-check: the cancelled dialog wrote nothing"

# --- and ⌘N opens it too -------------------------------------------------
#
# **The one key here that something else already holds.** `File ▸ New Host…`
# carries ⌘N, and a disabled menu item still takes its key — which is why the
# footer named ⌘↩ and ⌫ and refused to name ⌘N at all until 2026-12-09. What
# that reasoning missed is that the key is not on a menu item in this window
# but on the window's **own** `+`, and a window's own controls see a key
# before the menus: the rule the SFTP window's ⌘R and ⇧⌘N already rest on.
#
# Either it fires or the greyed menu item swallows it, and the two are a
# dialog against no dialog, so this is worth a press rather than an argument.
# The host window's sheet count is read beside it, since the other way to be
# wrong is File's item firing after all and opening a host editor over there.
read -r -d '' IDENTITIES_KEY <<'APPLESCRIPT'
on saidIn(el, d)
	set out to ""
	if d > 12 then return out
	tell application "System Events"
		try
			if role of el is "AXStaticText" then set out to out & "|" & (value of el as text)
		end try
		try
			repeat with k in UI elements of el
				set out to out & my saidIn(k, d + 1)
			end repeat
		end try
	end tell
	return out
end saidIn

on buttonsIn(el, d)
	set out to {}
	if d > 12 then return out
	tell application "System Events"
		try
			if role of el is "AXButton" then set out to out & {el}
		end try
		try
			repeat with k in UI elements of el
				set out to out & my buttonsIn(k, d + 1)
			end repeat
		end try
	end tell
	return out
end buttonsIn

on tableIn(el, d)
	if d > 12 then return missing value
	tell application "System Events"
		try
			if role of el is in {"AXTable", "AXOutline"} then return el
		end try
		try
			repeat with k in UI elements of el
				set got to my tableIn(k, d + 1)
				if got is not missing value then return got
			end repeat
		end try
	end tell
	return missing value
end tableIn

on hunt(el, wanted, d)
	if d > 12 then return missing value
	tell application "System Events"
		try
			-- **`AXHelp`, never `name`.** A SwiftUI button here has no
			-- readable `name` at all — dumped, every one of these reads
			-- `name=missing value` with its `.accessibilityLabel` in
			-- `description` and its `.help` in `AXHelp` — so a hunt on
			-- `name` finds nothing and the `try` round it says so in
			-- silence. The hunts that have always worked match this.
			if (value of attribute "AXHelp" of el as text) is wanted then return el
		end try
		try
			repeat with k in UI elements of el
				set got to my hunt(k, wanted, d + 1)
				if got is not missing value then return got
			end repeat
		end try
	end tell
	return missing value
end hunt

-- Whether anything opened anywhere but this window, said as the invariant
-- rather than as a number: what matters is that the count did not move, and
-- a run that hard-codes what it should be fails confusingly the day another
-- arm leaves a window open. The numbers are in the answer either way, so a
-- passing run can still be audited.
on moved(was, now)
	if was is now then return "same (" & (was as text) & ")"
	return "MOVED " & (was as text) & "->" & (now as text)
end moved

tell application "System Events" to tell process "Shellhand"
	set w to first window whose title is "Identities"
	-- The key goes to the key window, so say which window that is rather
	-- than inheriting whatever the last arm left in front.
	try
		perform action "AXRaise" of w
	end try
	delay 0.8
	-- **Sheets elsewhere, and windows besides this one.** The other way to
	-- be wrong is File ▸ New Host… firing after all, and since 2026-12-10
	-- that opens a **window** of its own rather than a sheet on the host
	-- window — which a count of sheets cannot see at all. So the number is
	-- both, and either way of being wrong moves it. Read as a count of
	-- sheets alone this arm would have gone on passing while ⌘N opened a
	-- host editor beside it.
	set elsewhere to (count of windows) - 1
	repeat with other in windows
		try
			if (title of other as text) is not "Identities" then
				set elsewhere to elsewhere + (count of sheets of other)
			end if
		end try
	end repeat
	keystroke "n" using {command down}
	delay 1.2
	set upNow to (count of sheets of w)
	if upNow is 0 then return "NO-DIALOG elsewhere=" & (elsewhere as text)
	set said to my saidIn(sheet 1 of w, 0)
	set afterNow to (count of windows) - 1
	repeat with other in windows
		try
			if (title of other as text) is not "Identities" then
				set afterNow to afterNow + (count of sheets of other)
			end if
		end try
	end repeat
	-- Away again, by the live one of the two: nothing is typed, so Add is
	-- the greyed one, as the arm above this reads it.
	set bs to my buttonsIn(sheet 1 of w, 0)
	if (count of bs) is not 2 then return "NOT-TWO-BUTTONS " & (count of bs)
	set deadAt to 0
	repeat with i from 1 to 2
		if (enabled of (item i of bs)) is false then set deadAt to i
	end repeat
	if deadAt is 0 then return "NONE-GREYED"
	click (item (3 - deadAt) of bs)
	delay 1
	set shut to (count of sheets of w) as text
	-- **And ⌘⌫, the other key that had never been pressed.** `.delete` being
	-- the key equivalent macOS calls backspace is the part worth driving;
	-- that a `ControlGroup`'s buttons take a shortcut at all is answered by
	-- the ⌘N above, both being buttons in that group. A row has to be picked
	-- first, since `−` is greyed without one — Edit… going live is how this
	-- says the pick landed rather than trusting the press.
	set t to my tableIn(w, 0)
	if t is missing value then return "NO-TABLE"
	set focused of t to true
	delay 0.5
	key code 125
	delay 0.7
	set picked to "?"
	try
		-- **The `−`'s own state, read by its accessibility label.** Neither
		-- its tooltip nor a plain button's title is readable here — `.help()`
		-- is not an accessibility name, and System Events gives a SwiftUI
		-- button no name unless `.accessibilityLabel` put one there, which
		-- is why the `+` above is findable and Edit… is not. So the premise
		-- is the button this key presses: greyed with nothing picked, live
		-- with a row.
		-- **The table's own selection, not a button's state.** Reading it
		-- off the `−` came back `no-minus`, and the cause written here at
		-- the time was wrong: it was not that a sheet had been up and
		-- dismissed, it was that the hunt this arm carried matched on
		-- `name`, which is `missing value` on every SwiftUI button in these
		-- windows. The hunt is fixed; this stays on the selection, which is
		-- the thing being asserted anyway and which the table answers for
		-- directly.
		try
			set picked to (count of (rows of t whose selected is true)) as text
		end try
	end try
	keystroke (ASCII character 8) using {command down}
	delay 1.2
	set asked to (count of sheets of w)
	set askedSays to ""
	if asked > 0 then
		set askedSays to my saidIn(sheet 1 of w, 0)
		key code 53
		delay 0.8
	end if
	return "KEY up=" & (upNow as text) & " afterCancel=" & shut ¬
		& " elsewhere=" & my moved(elsewhere, afterNow) ¬
		& " rowPicked=" & picked & " askedToDelete=" & (asked as text) ¬
		& " said=" & said & " asks=" & askedSays
end tell
APPLESCRIPT

raise
ident_key=$(osascript -e "$IDENTITIES_KEY" 2>&1)
case "$ident_key" in
    NO-DIALOG*) fail "⌘N opened nothing with the Identities window in front, so File ▸ New
       Host…'s greyed item swallowed it and the footer is naming a key that does
       nothing: $ident_key" ;;
    NOT-TWO-BUTTONS*) fail "the dialog ⌘N opened should have exactly Cancel and Add: $ident_key" ;;
    NONE-GREYED*) fail "neither of the dialog's buttons is greyed, so Add is live over an
       identity with no name: $ident_key" ;;
    KEY*) ;;
    *) fail "could not press ⌘N at the Identities window: $ident_key" ;;
esac
case "$ident_key" in
    *"up=1 afterCancel=0"*) ;;
    *) fail "⌘N should put one sheet up and leaving should take it away: $ident_key" ;;
esac
case "$ident_key" in
    *"New identity"*) ;;
    *) fail "⌘N opened a sheet that is not headed New identity: $ident_key" ;;
esac
# The other way to be wrong: File's item fires after all and a host editor
# opens on the host window, which would be a dialog either way.
case "$ident_key" in
    *"elsewhere=same"*) ;;
    *) fail "a sheet or a window came up besides Identities, so ⌘N reached File ▸ New
       Host… rather than this window's +: $ident_key" ;;
esac
# And it wrote nothing, as the cancelled dialog above did not.
sleep 1
key_rows=$(sqlite3 "$db" 'select count(*) from identities' 2>&1)
[ "$key_rows" = "1" ] \
    || fail "the identities table answers \"$key_rows\" where it should answer 1 — the dialog
       ⌘N opened wrote a record although it was cancelled"
case "$ident_key" in
    *"rowPicked=1"*) ;;
    *) fail "the table would not take a row from the keyboard, so ⌘⌫ was pressed with
       nothing picked and the reading under it holds over nothing: $ident_key" ;;
esac
case "$ident_key" in
    *"askedToDelete=1"*) ;;
    *) fail "⌘⌫ asked nothing with a row picked, so the key the footer names for Delete
       does nothing: $ident_key" ;;
esac
case "$ident_key" in
    *"Delete deploy?"*) ;;
    *) fail "⌘⌫ put up a sheet that is not the deletion question: $ident_key" ;;
esac
echo "window-check: ⌘N reaches this window's + rather than File's greyed New Host…, and ⌘⌫ asks — $ident_key"

# --- and Add writes -------------------------------------------------------
#
# **The other half, and the one that says the dialog is wired to anything.**
# Cancel writing nothing is satisfied by a dialog that can never write at
# all, so this types a name with real key events — never `set value`, which
# writes the field and leaves the binding holding the old string — and
# presses Add. The name is read back out of the **store**, not out of the
# window, which is the only place that can tell a write from a redraw.
read -r -d '' IDENTITIES_ADD <<'APPLESCRIPT'
on buttonsIn(el, d)
	set out to {}
	if d > 12 then return out
	tell application "System Events"
		try
			if role of el is "AXButton" then set out to out & {el}
		end try
		try
			repeat with k in UI elements of el
				set out to out & my buttonsIn(k, d + 1)
			end repeat
		end try
	end tell
	return out
end buttonsIn

on pressable(el, wanted, d)
	if d > 12 then return missing value
	tell application "System Events"
		try
			if role of el is "AXButton" and (name of el as text) is wanted then return el
		end try
		try
			repeat with k in UI elements of el
				set got to my pressable(k, wanted, d + 1)
				if got is not missing value then return got
			end repeat
		end try
	end tell
	return missing value
end pressable

on hunt(el, wanted, d)
	if d > 10 then return missing value
	tell application "System Events"
		try
			if (value of attribute "AXHelp" of el as text) is wanted then return el
		end try
		try
			repeat with k in UI elements of el
				set got to my hunt(k, wanted, d + 1)
				if got is not missing value then return got
			end repeat
		end try
	end tell
	return missing value
end hunt

on firstField(el, d)
	if d > 12 then return missing value
	tell application "System Events"
		try
			if role of el is "AXTextField" then return el
		end try
		try
			repeat with k in UI elements of el
				set got to my firstField(k, d + 1)
				if got is not missing value then return got
			end repeat
		end try
	end tell
	return missing value
end firstField

tell application "System Events" to tell process "Shellhand"
	set w to first window whose title is "Identities"
	set more to my hunt(w, "New identity", 0)
	if more is missing value then return "NO-PLUS"
	click more
	delay 1.2
	if (count of sheets of w) is 0 then return "NO-DIALOG"
	set bs to my buttonsIn(sheet 1 of w, 0)
	if (count of bs) is not 2 then return "NOT-TWO-BUTTONS " & (count of bs)
	set addAt to 0
	repeat with i from 1 to 2
		if (enabled of (item i of bs)) is false then set addAt to i
	end repeat
	if addAt is 0 then return "ADD-NOT-GREYED"
	set fld to my firstField(sheet 1 of w, 0)
	if fld is missing value then return "NO-NAME-FIELD"
	set focused of fld to true
	delay 0.4
	keystroke "typedIn"
	delay 0.6
	set took to ""
	try
		set took to value of fld as text
	end try
	if took is not "typedIn" then return "TYPED-NOTHING [" & took & "]"
	-- Which of the two is Add was settled before anything was typed: it is
	-- the one that was greyed, because an identity with no name cannot be
	-- written. Reading it again now says the name reached the model and not
	-- only the field.
	set bs to my buttonsIn(sheet 1 of w, 0)
	if (count of bs) is not 2 then return "NOT-TWO-BUTTONS " & (count of bs)
	if (enabled of (item addAt of bs)) is false then return "ADD-DEAD"
	click (item addAt of bs)
	delay 1.2
	set done to (count of sheets of w) as text
	return "ADD typed=[" & took & "] afterAdd=" & done
end tell
APPLESCRIPT

raise
ident_add=$(osascript -e "$IDENTITIES_ADD" 2>&1)
case "$ident_add" in
    NO-PLUS*) fail "the Identities footer's + could not be found to click" ;;
    NO-DIALOG*) fail "+ opened no dialog the second time: $ident_add" ;;
    NO-NAME-FIELD*) fail "the dialog has no field to type a name into: $ident_add" ;;
    TYPED-NOTHING*) fail "a name typed with real key events never reached the field, so what
       Add writes could not be read from here: $ident_add" ;;
    ADD-DEAD*) fail "Add was still greyed with a name typed, so the name reached the field
       and not the model: $ident_add" ;;
    ADD-NOT-GREYED*) fail "neither button was greyed before anything was typed, so which one
       is Add cannot be told apart: $ident_add" ;;
    NOT-TWO-BUTTONS*) fail "the dialog should have exactly Cancel and Add: $ident_add" ;;
    ADD*) ;;
    *) fail "could not drive + and Add: $ident_add" ;;
esac
case "$ident_add" in
    *"afterAdd=0"*) ;;
    *) fail "Add should take the dialog away: $ident_add" ;;
esac
sleep 1.5
add_rows=$(sqlite3 "$db" "select count(*) from identities where name = 'typedIn'" 2>&1)
[ "$add_rows" = "1" ] \
    || fail "the identities table answers \"$add_rows\" rows named typedIn where it should
       answer 1 — Add wrote nothing"
echo "window-check: Add wrote the identity typed into the dialog — $ident_add"

# --- and leaving an Edit dialog goes back to the list ----------------------
#
# **A field commits on its way out, and that used to put the dialog back.**
# Reported 2026-12-09: cancelling or closing Edit showed the form again,
# empty, instead of the list. The sheet is held up by `editing != nil`, and
# the dialog's fields write through a binding straight at it — so the commit
# a text field makes as it loses focus landed *after* `cancel()` had nilled
# it and put a blank record there, which that same `isPresented` reads as
# "still editing". The binding drops writes while nothing is being edited
# now, and this is the reading that says so.
#
# **Escape rather than a button**, because that is the path reported and
# because an Edit dialog over a valid record has *both* buttons live — the
# greyed-one trick the arms above it use cannot tell them apart here.
read -r -d '' IDENTITIES_LEAVE <<'APPLESCRIPT'
on hunt(el, wanted, d)
	if d > 12 then return missing value
	tell application "System Events"
		try
			if (value of attribute "AXHelp" of el as text) is wanted then return el
		end try
		try
			repeat with k in UI elements of el
				set got to my hunt(k, wanted, d + 1)
				if got is not missing value then return got
			end repeat
		end try
	end tell
	return missing value
end hunt

on saidIn(el, d)
	set out to ""
	if d > 12 then return out
	tell application "System Events"
		try
			if role of el is "AXStaticText" then set out to out & "|" & (value of el as text)
		end try
		try
			repeat with k in UI elements of el
				set out to out & my saidIn(k, d + 1)
			end repeat
		end try
	end tell
	return out
end saidIn

tell application "System Events" to tell process "Shellhand"
	set w to first window whose title is "Identities"
	try
		perform action "AXRaise" of w
	end try
	delay 0.6
	-- Add left its own row picked, so there is something to edit.
	set fixit to my hunt(w, "Edit this identity", 0)
	if fixit is missing value then return "NO-EDIT-BUTTON"
	if (enabled of fixit) is false then return "EDIT-GREYED"
	click fixit
	delay 1.4
	set upNow to (count of sheets of w)
	if upNow is 0 then return "NO-DIALOG"
	set said to my saidIn(sheet 1 of w, 0)
	key code 53
	delay 1.4
	set shut to (count of sheets of w)
	-- What the window shows once the dialog has gone: the table, with the
	-- row Add wrote in it. A sheet count of 0 over a window drawing nothing
	-- would pass on silence.
	set showing to my saidIn(w, 0)
	return "LEAVE up=" & (upNow as text) & " afterEscape=" & (shut as text) ¬
		& " said=" & said & " back=" & showing
end tell
APPLESCRIPT

raise
ident_leave=$(osascript -e "$IDENTITIES_LEAVE" 2>&1)
case "$ident_leave" in
    NO-EDIT-BUTTON*) fail "the Identities footer has no Edit… to click" ;;
    EDIT-GREYED*) fail "Edit… is greyed with the row Add just wrote picked, so nothing
       below it was asked: $ident_leave" ;;
    NO-DIALOG*) fail "Edit… opened no dialog: $ident_leave" ;;
    LEAVE*) ;;
    *) fail "could not drive Edit… and Escape: $ident_leave" ;;
esac
case "$ident_leave" in
    *"said=|Edit identity"*) ;;
    *) fail "Edit… opened a dialog that is not headed Edit identity: $ident_leave" ;;
esac
case "$ident_leave" in
    *"afterEscape=0"*) ;;
    *) fail "Escape left a dialog up over the Identities window — the form coming back
       empty instead of the list is exactly the defect this reads for: $ident_leave" ;;
esac
# The premise for that absence: the window is drawing its table again.
case "$ident_leave" in
    *"back="*"typedIn"*) ;;
    *) fail "with the dialog gone the window draws no row at all, so the line above holds
       over nothing: $ident_leave" ;;
esac
# And nothing was written by leaving: the seeded identity and the one Add
# wrote, no third with a blank name.
sleep 1
leave_rows=$(sqlite3 "$db" 'select count(*) from identities' 2>&1)
[ "$leave_rows" = "2" ] \
    || fail "the identities table answers \"$leave_rows\" where it should answer 2 — leaving
       an Edit dialog wrote something: $ident_leave"
echo "window-check: Escape leaves the Edit dialog and the table comes back — ${ident_leave%% said=*}"

# --- asking again gives one window, and closing leaves the host window ----
read -r -d '' IDENTITIES_AGAIN <<'APPLESCRIPT'
tell application "System Events" to tell process "Shellhand"
	set live to "?"
	try
		set live to enabled of menu item "Identities…" of menu 1 of menu bar item "File" of menu bar 1 as text
	end try
	if live is not "true" then return "ITEM-DEAD " & live
	click menu item "Identities…" of menu 1 of menu bar item "File" of menu bar 1
	delay 1.2
	set again to count of (every window whose title is "Identities")
	-- the host window's own title is read back below rather than asserted:
	-- with a host picked it is not the bare "Hosts" the Window menu lists
	-- it as, and a check that named it failed here against a correct build.
	set shut to "NO-CLOSE-BUTTON"
	set w to first window whose title is "Identities"
	repeat with i from 1 to (count of UI elements of w)
		set b to UI element i of w
		try
			if (description of b as text) is "close button" then
				click b
				delay 1.2
				set shut to (count of (every window whose title is "Identities")) as text
				exit repeat
			end if
		end try
	end repeat
	return "AGAIN identities=" & again & " afterClose=" & shut & " left=" & (count of windows) & " front=[" & (title of front window as text) & "]"
end tell
APPLESCRIPT

raise
ident_again=$(osascript -e "$IDENTITIES_AGAIN" 2>&1)
case "$ident_again" in
    ITEM-DEAD*) fail "File ▸ Identities… is greyed with its own window in front: $ident_again" ;;
    NO-CLOSE-BUTTON*) fail "the Identities window has no close button: $ident_again" ;;
    AGAIN*) ;;
    *) fail "could not ask for Identities a second time: $ident_again" ;;
esac
echo "window-check: Identities — $ident_again"
case "$ident_again" in
    *"identities=1 afterClose=0 left=1"*) ;;
    *) fail "asking again should give one window, and closing it should leave the host window
       alone: $ident_again" ;;
esac
echo "window-check: Identities opens once, and closing it leaves the host window in front"
# --- Snippets is a window of its own too ----------------------------------
#
# **Nothing automated had ever opened this one either.** The Snippets window
# was built the day after Identities became a window, out of the same shape
# and with the same traps — one at a time, `+` and `−` held to one 16pt box,
# `−` discarding a draft, a debounced write flushed through the controller on
# the way out — and every one of them was held by a note and a drive by hand.
# The block above exists because a live menu item is satisfied by an item
# that opens nothing; this one is here because that sentence was true of a
# second window a day later, while the word "snippet" appeared in this whole
# script exactly once, in a comment about a row in the group editor.
#
# **Its opening size is deliberately not asserted.**
# `setFrameAutosaveName("SnippetsWindow")` applies a saved frame straight
# away, and this run borrows the real preferences domain — so the 820x600 in
# the source is what it opens at with nothing saved, which is not the state
# any run but the first is in. An autosaved frame is no way to drive a
# window's size, the way the sidebar's own divider is not.
read -r -d '' SNIPPETS_ITEM <<'APPLESCRIPT'
tell application "System Events" to tell process "Shellhand"
	repeat with i in (every menu item of menu 1 of menu bar item "File" of menu bar 1)
		try
			if (name of i as text) is "Snippets…" then return (enabled of i as text)
		end try
	end repeat
	return "missing"
end tell
APPLESCRIPT
raise
snippets_item=$(osascript -e "$SNIPPETS_ITEM" 2>&1)
[ "$snippets_item" = "true" ] \
    || fail "File ▸ Snippets… is $snippets_item, where it should be there and live — an
       empty list is exactly when the first snippet gets made"
echo "window-check: File ▸ Snippets… is there and live"

# The window, its footer and the one-sheet-nowhere rule, read the way the
# Identities block reads them and for the same reasons: the two counts are
# each other's premise, so a failed read gives `windows=0` and fails the
# first of them rather than passing on the silence that "no sheet" would
# otherwise be; and `size` is destructured rather than indexed where it
# stands, which is the one shape System Events will resolve.
read -r -d '' SNIPPETS_WINDOW <<'APPLESCRIPT'
-- **Recursive, because a `ControlGroup` nests its buttons.** This walked
-- `UI elements of UI element 1` one level deep and matched on `AXHelp`,
-- which worked while `+` and `−` were two bordered buttons sitting in an
-- `HStack`; the footer became the Identities one on 2026-12-09 — the pair in
-- a group, inside a `VStack` with the key hints above them — and a flat
-- search then finds no button at all and reads as a window with no footer.
-- It is the trap the Identities block's own `hunt` was written for, so this
-- now borrows it: matched on the accessibility label, which is the only name
-- System Events reads off a SwiftUI button.
on hunt(el, wanted, d)
	if d > 12 then return missing value
	tell application "System Events"
		try
			-- **`AXHelp`, never `name`.** A SwiftUI button here has no
			-- readable `name` at all — dumped, every one of these reads
			-- `name=missing value` with its `.accessibilityLabel` in
			-- `description` and its `.help` in `AXHelp` — so a hunt on
			-- `name` finds nothing and the `try` round it says so in
			-- silence. The hunts that have always worked match this.
			if (value of attribute "AXHelp" of el as text) is wanted then return el
		end try
		try
			repeat with k in UI elements of el
				set got to my hunt(k, wanted, d + 1)
				if got is not missing value then return got
			end repeat
		end try
	end tell
	return missing value
end hunt

tell application "System Events" to tell process "Shellhand"
	click menu item "Snippets…" of menu 1 of menu bar item "File" of menu bar 1
	set howMany to 0
	repeat 12 times
		delay 0.25
		set howMany to count of (every window whose title is "Snippets")
		if howMany > 0 then exit repeat
	end repeat
	if howMany is 0 then return "NO-WINDOW"
	set w to first window whose title is "Snippets"
	-- **The window exists before its footer does.** The poll above stops as
	-- soon as there is a window with that title, which is a moment before
	-- SwiftUI has built what is in it: hunted straight away, the `+` came
	-- back `missing value` and this read as a window with no footer. So wait
	-- for the button rather than for the window.
	set more to missing value
	repeat 12 times
		set more to my hunt(w, "New snippet", 0)
		if more is not missing value then exit repeat
		delay 0.25
	end repeat
	set fewer to my hunt(w, "Delete this snippet", 0)
	if more is missing value then return "NO-FOOTER plus=[] minus=[]"
	if fewer is missing value then return "NO-FOOTER plus=[found] minus=[]"
	set {pw, ph} to size of more
	set {mw, mh} to size of fewer
	set plusBox to (pw as integer as text) & "x" & (ph as integer as text)
	set lessBox to (mw as integer as text) & "x" & (mh as integer as text)
	set sheeted to 0
	set seen to ""
	repeat with other in windows
		set n to count of sheets of other
		set sheeted to sheeted + n
		set seen to seen & "[" & (title of other as text) & " sheets=" & n & "]"
	end repeat
	return "FOOTER windows=" & (count of windows) & " snippets=" & howMany & " sheets=" & sheeted & " plus=" & plusBox & " minus=" & lessBox & " seen=" & seen
end tell
APPLESCRIPT
raise
snip_window=$(osascript -e "$SNIPPETS_WINDOW" 2>&1)
case "$snip_window" in
    FOOTER*) ;;
    NO-WINDOW) fail "File ▸ Snippets… is live and opened no window" ;;
    NO-FOOTER*) fail "the Snippets window has no + and − pair in its footer: $snip_window" ;;
    *) fail "the Snippets window could not be read at all: ${snip_window:-nothing}" ;;
esac
echo "window-check: Snippets — $snip_window"
case "$snip_window" in
    *"windows=2 snippets=1 "*) ;;
    *) fail "Snippets is not one window beside the host window: $snip_window" ;;
esac
case "$snip_window" in
    *" sheets=0 "*) ;;
    *) fail "Snippets put a sheet on the host window, where it is meant to be a window
       of its own: $snip_window" ;;
esac
snip_plus=${snip_window#*plus=}
snip_plus=${snip_plus%% *}
snip_minus=${snip_window#*minus=}
snip_minus=${snip_minus%% *}
[ "$snip_plus" = "$snip_minus" ] \
    || fail "the Snippets footer's + is $snip_plus and its − is $snip_minus — the glyphs are
       meant to be held to one 16pt box, which is what makes a 13pt plus and a 4pt
       minus come out one size"
# **Not pinned to a literal, as the Identities footer's are not**: this pair
# became one `ControlGroup` on 2026-12-09 to match that window, and a grouped
# pair draws 24×24 where two bordered buttons drew 40×24. What is pinned is
# that the two match — the 13pt plus against the 4pt minus is the defect the
# glyph box exists for — and that neither is too small to hit.
awk -v box="$snip_plus" 'BEGIN { split(box, d, "x"); exit !(d[1] >= 20 && d[2] >= 20) }' \
    || fail "the Snippets footer's buttons are $snip_plus, under a usable target"
echo "window-check: the Snippets footer's + and − are both $snip_plus"

# **The `+` opens a dialog, and that is the one thing it must do.** A button
# standing live and doing nothing is the shape of defect this block is
# modelled on, and since 2026-12-09 the dialog is the only way a snippet is
# made at all. What was here before made an inline **draft** and read the
# `−`'s two titles off it — "Discard this snippet" over a row never saved
# against "Delete this snippet" over one in the list — and the ⌫ hint for the
# same verb. All of that went with the draft: there is one verb now, and the
# footer's line is read where the Identities footer's is.
#
# Told apart **by behaviour**, as that window's two are: neither carries a
# label System Events can read, so the greyed one is Add — a snippet with no
# name cannot be written — and the live one beside it is Cancel.
read -r -d '' SNIPPETS_DIALOG <<'APPLESCRIPT'
on hunt(el, wanted, d)
	if d > 12 then return missing value
	tell application "System Events"
		try
			-- **`AXHelp`, never `name`.** A SwiftUI button here has no
			-- readable `name` at all — dumped, every one of these reads
			-- `name=missing value` with its `.accessibilityLabel` in
			-- `description` and its `.help` in `AXHelp` — so a hunt on
			-- `name` finds nothing and the `try` round it says so in
			-- silence. The hunts that have always worked match this.
			if (value of attribute "AXHelp" of el as text) is wanted then return el
		end try
		try
			repeat with k in UI elements of el
				set got to my hunt(k, wanted, d + 1)
				if got is not missing value then return got
			end repeat
		end try
	end tell
	return missing value
end hunt

on buttonsIn(el, d)
	set out to {}
	if d > 12 then return out
	tell application "System Events"
		try
			if role of el is "AXButton" then
				-- **A scroller's parts are buttons too.** The script box
				-- brings four of them — increment and decrement, arrow and
				-- page — and each carries a `subrole`, where this dialog's
				-- own Cancel and Add carry none. Without this the count came
				-- back 6 and the pair could not be told apart at all, which
				-- is a thing the identities' dialog never had to answer:
				-- it has no text view in it.
				set sub to missing value
				try
					set sub to subrole of el
				end try
				if sub is missing value then set out to out & {el}
			end if
		end try
		try
			repeat with k in UI elements of el
				set out to out & my buttonsIn(k, d + 1)
			end repeat
		end try
	end tell
	return out
end buttonsIn

on saidIn(el, d)
	set out to ""
	if d > 12 then return out
	tell application "System Events"
		try
			if role of el is "AXStaticText" then set out to out & "|" & (value of el as text)
		end try
		try
			repeat with k in UI elements of el
				set out to out & my saidIn(k, d + 1)
			end repeat
		end try
	end tell
	return out
end saidIn

on firstField(el, d)
	if d > 12 then return missing value
	tell application "System Events"
		try
			if role of el is "AXTextField" then return el
		end try
		try
			repeat with k in UI elements of el
				set got to my firstField(k, d + 1)
				if got is not missing value then return got
			end repeat
		end try
	end tell
	return missing value
end firstField

tell application "System Events" to tell process "Shellhand"
	set w to first window whose title is "Snippets"
	-- The footer's key line, read off the window **before** the dialog goes
	-- up: it is drawn out here, not in the sheet, which is where the first
	-- version of this looked for it and reported a footer drawing no keys
	-- over one that was drawing all three.
	set hinted to my saidIn(w, 0)
	set more to my hunt(w, "New snippet", 0)
	if more is missing value then return "NO-PLUS"
	click more
	delay 1.2
	set upNow to (count of sheets of w)
	if upNow is 0 then return "NO-DIALOG hint=" & hinted
	set said to my saidIn(sheet 1 of w, 0)
	set bs to my buttonsIn(sheet 1 of w, 0)
	if (count of bs) is not 2 then return "NOT-TWO-BUTTONS " & (count of bs)
	set deadAt to 0
	repeat with i from 1 to 2
		if (enabled of (item i of bs)) is false then set deadAt to i
	end repeat
	if deadAt is 0 then return "NONE-GREYED"
	click (item (3 - deadAt) of bs)
	delay 1
	return "DIALOG up=" & (upNow as text) & " afterCancel=" & ((count of sheets of w) as text) ¬
		& " said=" & said & " hint=" & hinted
end tell
APPLESCRIPT

raise
snip_dialog=$(osascript -e "$SNIPPETS_DIALOG" 2>&1)
case "$snip_dialog" in
    NO-PLUS*) fail "the Snippets footer's + could not be found to click" ;;
    NO-DIALOG*) fail "+ opened no dialog, which is the one thing it is there to do" ;;
    NOT-TWO-BUTTONS*) fail "the dialog should have exactly Cancel and Add: $snip_dialog" ;;
    NONE-GREYED*) fail "neither of the dialog's buttons is greyed, so Add is live over a
       snippet with no name: $snip_dialog" ;;
    DIALOG*) ;;
    *) fail "could not drive + and Cancel: $snip_dialog" ;;
esac
case "$snip_dialog" in
    *"up=1 afterCancel=0"*) ;;
    *) fail "+ should put one sheet up and Cancel should take it away: $snip_dialog" ;;
esac
# It says which of the two it is, as the identities' dialog does: a heading
# reading New over a row somebody picked would be the defect worth catching.
case "$snip_dialog" in
    *"New snippet"*) ;;
    *) fail "the dialog + opened is not headed New snippet: $snip_dialog" ;;
esac
# And the keys, read off the footer rather than a literal in this script: the
# line is `SnippetsModel.keyHints`, which a test holds equal to the
# identities' own, so a build where the two drifted fails there and a build
# whose footer stopped drawing it fails here.
case "$snip_dialog" in
    *"New: ⌘N"*) ;;
    *) fail "the Snippets footer draws no key hints: $snip_dialog" ;;
esac
echo "window-check: + opens a dialog headed New snippet, and Cancel takes it away"

sleep 1
snip_cancelled=$(sqlite3 "$db" 'select count(*) from snippets' 2>&1)
[ "$snip_cancelled" = "0" ] \
    || fail "the snippets table answers \"$snip_cancelled\" where it should answer 0 — either
       the v16 migration did not run, or a dialog that was cancelled wrote a record"
echo "window-check: the cancelled dialog wrote nothing"

# **And Add writes what was typed into it**, which is the only thing here
# saying the dialog writes at all. The name goes in with real key events and
# is read back off the field, since setting `AXValue` writes the
# `NSTextField`'s string and never fires the binding — the model would keep
# the old value and this would be reading back what it had just written.
read -r -d '' SNIPPETS_ADD <<'APPLESCRIPT'
on hunt(el, wanted, d)
	if d > 12 then return missing value
	tell application "System Events"
		try
			-- **`AXHelp`, never `name`.** A SwiftUI button here has no
			-- readable `name` at all — dumped, every one of these reads
			-- `name=missing value` with its `.accessibilityLabel` in
			-- `description` and its `.help` in `AXHelp` — so a hunt on
			-- `name` finds nothing and the `try` round it says so in
			-- silence. The hunts that have always worked match this.
			if (value of attribute "AXHelp" of el as text) is wanted then return el
		end try
		try
			repeat with k in UI elements of el
				set got to my hunt(k, wanted, d + 1)
				if got is not missing value then return got
			end repeat
		end try
	end tell
	return missing value
end hunt

on buttonsIn(el, d)
	set out to {}
	if d > 12 then return out
	tell application "System Events"
		try
			if role of el is "AXButton" then
				-- **A scroller's parts are buttons too.** The script box
				-- brings four of them — increment and decrement, arrow and
				-- page — and each carries a `subrole`, where this dialog's
				-- own Cancel and Add carry none. Without this the count came
				-- back 6 and the pair could not be told apart at all, which
				-- is a thing the identities' dialog never had to answer:
				-- it has no text view in it.
				set sub to missing value
				try
					set sub to subrole of el
				end try
				if sub is missing value then set out to out & {el}
			end if
		end try
		try
			repeat with k in UI elements of el
				set out to out & my buttonsIn(k, d + 1)
			end repeat
		end try
	end tell
	return out
end buttonsIn

on saidIn(el, d)
	set out to ""
	if d > 12 then return out
	tell application "System Events"
		try
			if role of el is "AXStaticText" then set out to out & "|" & (value of el as text)
		end try
		try
			repeat with k in UI elements of el
				set out to out & my saidIn(k, d + 1)
			end repeat
		end try
	end tell
	return out
end saidIn

on firstField(el, d)
	if d > 12 then return missing value
	tell application "System Events"
		try
			if role of el is "AXTextField" then return el
		end try
		try
			repeat with k in UI elements of el
				set got to my firstField(k, d + 1)
				if got is not missing value then return got
			end repeat
		end try
	end tell
	return missing value
end firstField

tell application "System Events" to tell process "Shellhand"
	set w to first window whose title is "Snippets"
	set more to my hunt(w, "New snippet", 0)
	if more is missing value then return "NO-PLUS"
	click more
	delay 1.2
	if (count of sheets of w) is 0 then return "NO-DIALOG"
	set bs to my buttonsIn(sheet 1 of w, 0)
	if (count of bs) is not 2 then return "NOT-TWO-BUTTONS " & (count of bs)
	-- Noted **before** anything is typed: with a name in the field neither
	-- button is greyed and the two become indistinguishable again.
	set addAt to 0
	repeat with i from 1 to 2
		if (enabled of (item i of bs)) is false then set addAt to i
	end repeat
	if addAt is 0 then return "ADD-NOT-GREYED"
	set fld to my firstField(sheet 1 of w, 0)
	if fld is missing value then return "NO-NAME-FIELD"
	set focused of fld to true
	delay 0.4
	keystroke "typedIn"
	delay 0.6
	set took to ""
	try
		set took to value of fld as text
	end try
	if took is not "typedIn" then return "TYPED-NOTHING [" & took & "]"
	set bs to my buttonsIn(sheet 1 of w, 0)
	if (count of bs) is not 2 then return "NOT-TWO-BUTTONS " & (count of bs)
	if (enabled of (item addAt of bs)) is false then return "ADD-DEAD"
	click (item addAt of bs)
	delay 1.2
	return "ADD typed=[" & took & "] afterAdd=" & ((count of sheets of w) as text)
end tell
APPLESCRIPT

raise
snip_add=$(osascript -e "$SNIPPETS_ADD" 2>&1)
case "$snip_add" in
    NO-PLUS*) fail "the Snippets footer's + could not be found to click" ;;
    NO-DIALOG*) fail "+ opened no dialog the second time: $snip_add" ;;
    NO-NAME-FIELD*) fail "the dialog has no field to type a name into: $snip_add" ;;
    TYPED-NOTHING*) fail "a name typed with real key events never reached the field, so what
       Add writes could not be read from here: $snip_add" ;;
    ADD-DEAD*) fail "Add was still greyed with a name typed, so the name reached the field
       and not the model: $snip_add" ;;
    ADD-NOT-GREYED*) fail "neither button was greyed before anything was typed, so which one
       is Add cannot be told apart: $snip_add" ;;
    NOT-TWO-BUTTONS*) fail "the dialog should have exactly Cancel and Add: $snip_add" ;;
    ADD*) ;;
    *) fail "could not drive + and Add: $snip_add" ;;
esac
case "$snip_add" in
    *"afterAdd=0"*) ;;
    *) fail "Add should take the dialog away: $snip_add" ;;
esac
sleep 1.5
snip_written=$(sqlite3 "$db" "select count(*) from snippets where name = 'typedIn'" 2>&1)
[ "$snip_written" = "1" ] \
    || fail "the snippets table answers \"$snip_written\" rows named typedIn where it should
       answer 1 — Add wrote nothing"
echo "window-check: Add wrote the snippet typed into the dialog — $snip_add"

# Asked again it comes forward rather than opening a second one, and the item
# stays live while it is the window in front — `SnippetsWindowController
# .front()` needs no store, where `AppActions` is nil whenever the host
# window is not key, this window included. That liveness is the premise for
# the click below landing at all: greyed, it would do nothing and one window
# would be the right answer for the wrong reason.
#
# Then it is closed, which is the only way to reach the flush at all: a
# window closes through its controller, and `windowWillClose` is where the
# model writes what is waiting — which is why the state being flushed lives
# in `SnippetsModel` and not in the view. Everything after this reads `front
# window` and would otherwise measure this one, the editors' block resizing
# it to 1220x1000 first of all.
read -r -d '' SNIPPETS_AGAIN <<'APPLESCRIPT'
tell application "System Events" to tell process "Shellhand"
	set live to "?"
	try
		set live to enabled of menu item "Snippets…" of menu 1 of menu bar item "File" of menu bar 1 as text
	end try
	if live is not "true" then return "ITEM-DEAD " & live
	click menu item "Snippets…" of menu 1 of menu bar item "File" of menu bar 1
	delay 1.2
	set again to count of (every window whose title is "Snippets")
	set shut to "NO-CLOSE-BUTTON"
	set w to first window whose title is "Snippets"
	repeat with i from 1 to (count of UI elements of w)
		set b to UI element i of w
		try
			if (description of b as text) is "close button" then
				click b
				delay 1.2
				set shut to (count of (every window whose title is "Snippets")) as text
				exit repeat
			end if
		end try
	end repeat
	return "AGAIN snippets=" & again & " afterClose=" & shut & " left=" & (count of windows) & " front=[" & (title of front window as text) & "]"
end tell
APPLESCRIPT
raise
snip_again=$(osascript -e "$SNIPPETS_AGAIN" 2>&1)
case "$snip_again" in
    AGAIN*) ;;
    ITEM-DEAD*) fail "File ▸ Snippets… greyed out while Snippets was the window in front, so
       nothing below it was asked: $snip_again" ;;
    *) fail "asking for Snippets a second time could not be read: ${snip_again:-nothing}" ;;
esac
echo "window-check: Snippets — $snip_again"
case "$snip_again" in
    *"snippets=1 "*) ;;
    *) fail "asking for Snippets twice gave more than one window: $snip_again" ;;
esac
case "$snip_again" in
    *"afterClose=0 left=1 "*) ;;
    *) fail "closing Snippets did not leave the host window alone: $snip_again" ;;
esac
case "$snip_again" in
    *"front=[Snippets]") fail "closing Snippets left it in front: $snip_again" ;;
esac
kill -0 "$window_pid" 2>/dev/null \
    || fail "the app died opening or closing Snippets: $snip_window / $snip_again"
echo "window-check: Snippets opens once, and closing it leaves the host window in front"

# **Closing the window writes nothing of its own**, and the close above has
# just had its chance to get that wrong. This used to be the arm for a draft
# nobody typed into being dropped rather than written — `Snippets.abandoned`,
# gone with the draft on 2026-12-09, along with `windowWillClose`'s flush.
# What is left to check is the other half of the same thing: the store holds
# exactly the row Add wrote, so a close that wrote a second one, or wrote
# over it, fails here.
#
# The read doubles as the one thing here that says the **v16 migration ran**,
# the way the identities table says v11 did: a store with no such table
# answers with an error rather than a number, so the count is required to be
# exactly `1` — never merely "not 0", which an error message satisfies.
sleep 1.5
snip_rows=$(sqlite3 "$db" 'select count(*) from snippets' 2>&1)
[ "$snip_rows" = "1" ] \
    || fail "the snippets table answers \"$snip_rows\" where it should answer 1 — the one Add
       wrote above, and nothing else: either the v16 migration did not run, or
       closing the window wrote something of its own"
echo "window-check: the store holds the one snippet Add wrote, and closing added nothing"

# --- neither editor's tab scrolls -----------------------------------------
#
# **The rule is that neither tab of either editor ever scrolls**, and until
# now it was held by measuring on screen by hand — which is how the Identity
# row shipped a first guess that left db-01's General with 87pt of empty form
# under its last row. The form's own scroll area answers it from outside: no
# `AXScrollBar` among its direct children means it fits.
#
# Direct children, never a recursive search: the ssh options editor on
# Advanced is itself a scroll area and reports an overflow that is not there.
#
# The window is made tall first, **for the group editor**. A sheet is capped
# at the room below the toolbar less a margin, so at the window's default
# height that editor is cut and the form gives way **by design** — which
# would read here as a form that scrolls.
#
# **The host editor is not a sheet since 2026-12-10**, so nothing this does
# to the host window can cap it: it is a window of its own, opening at the
# height the form was measured to need, and that is the whole point of the
# change. Its arm reads a window where this one reads a sheet, which is the
# one difference between the two invocations below.
osascript -e 'tell application "System Events" to tell process "Shellhand" to set size of front window to {1220, 1000}' >/dev/null 2>&1
sleep 0.8

read -r -d '' FIT <<'APPLESCRIPT'
-- Clicks the editor's segment whose words start with `wanted`, and says
-- what that segment reads — `missing value` where there is none, and
-- SEGMENT-NOT-TAKEN where the click did not land.
--
-- **A segment is matched on its `description`, never its `name`**, and that
-- is the whole of the NO-ADVANCED-TAB the walk after 0.3.0 left open, now
-- settled by reading one sheet both ways: the raw Accessibility API gives
-- these radio buttons the titles "General" and "Advanced", while System
-- Events — which is what this script drives through — hands back `name` as
-- `missing value` and puts the words in `description`. So a match on `name`
-- could never fire, the `try` round it swallowed the failure, and the click
-- was never made in any run. It is the rule about accessibility names
-- through System Events again, one step further: not merely that every
-- SwiftUI button reads alike, but that a segment has no name there at all.
--
-- `value` is 1 on the segment chosen and 0 on the others, so the click is
-- read back rather than hoped for — the miss this replaces was a no-op that
-- still printed a number under the word "Advanced", with General measured
-- twice.
-- **Found at whatever depth it sits**, as the scroll areas below are, and
-- for the same reason: a sheet put this two levels down, and what a window's
-- hosting view puts above it is AppKit's business. A radio group never holds
-- another, so there is nothing to stop the walk short of.
on radioIn(holder, depth)
	if depth > 8 then return missing value
	tell application "System Events"
		try
			if role of holder is "AXRadioGroup" then return holder
		end try
		try
			repeat with el in UI elements of holder
				set got to my radioIn(el, depth + 1)
				if got is not missing value then return got
			end repeat
		end try
	end tell
	return missing value
end radioIn

-- The host editor's panes are a **list** since 2026-12-10, not a segmented
-- control, so Advanced is reached by arrowing rather than clicking. Setting
-- `focused` is an AX write and lands whatever is in front; the arrow is a
-- key press and does not, so the move is **read back off the list** rather
-- than assumed from the press.
--
-- **It used to press and return the word "Advanced"** while the comment
-- here claimed the very check the code left out, so `ADVANCED-NOT-TAKEN`
-- could not fire for this editor at all and the only thing standing in for
-- the premise was the two readings differing -- which they cannot, for the
-- reason written where `SAME-PANE` used to be. Driven 2026-12-10, where
-- that arm failed and read as a defect in the app.
--
-- **Both reads are taken and either settles it**: which row is selected,
-- counted from 1, and the words under the selected row. The first assumes
-- nothing about how SwiftUI publishes a row's text and the second nothing
-- about `selected` resolving through a reference a recursive walk found,
-- and each has been wrong here before. Both are printed either way, so a
-- passing run can be audited and a failing one says which read answered.
on arrowToAdvanced(holder)
	set side to my findOutline(holder, 0)
	if side is missing value then return missing value
	set wasRow to my pickedRowIn(side)
	set wasSaid to my pickedWordsIn(side)
	tell application "System Events"
		try
			set focused of side to true
		end try
		delay 0.5
		key code 125
		delay 0.6
	end tell
	set gotRow to my pickedRowIn(side)
	set gotSaid to my pickedWordsIn(side)
	set moveSaid to "<rows " & wasRow & "->" & gotRow & " words " & wasSaid & "->" & gotSaid & ">"
	if gotRow > wasRow then return "Advanced " & moveSaid
	if gotSaid is not wasSaid and gotSaid is not "" then return gotSaid & " " & moveSaid
	return "SEGMENT-NOT-TAKEN " & moveSaid
end arrowToAdvanced

-- Which row of a list is selected, counted from 1, and 0 for none. The
-- `whose selected is true` form this script drives on the identities table
-- answers how **many**, and which is what says the arrow moved **down**.
-- Walked with `repeat with r in rows`, never `item n of rows`.
on pickedRowIn(side)
	set n to 0
	set i to 0
	tell application "System Events"
		try
			repeat with r in rows of side
				set i to i + 1
				try
					if selected of (contents of r) is true then set n to i
				end try
			end repeat
		end try
	end tell
	return n
end pickedRowIn

-- The words under the selected row, through the filter the identities arm
-- already drives, and "" where a row publishes none.
on pickedWordsIn(side)
	set out to ""
	tell application "System Events"
		try
			repeat with r in (rows of side whose selected is true)
				set got to my labelUnder(contents of r, 0)
				if got is not "" then
					set out to got
					exit repeat
				end if
			end repeat
		end try
	end tell
	return out
end pickedWordsIn

-- The first static text under an element. A SwiftUI row publishes no name
-- of its own -- the rule this script keeps about buttons holds for rows --
-- so the words are gathered from what is drawn in it.
on labelUnder(el, depth)
	set out to ""
	if depth > 6 then return out
	tell application "System Events"
		try
			if role of el is "AXStaticText" then
				set v to value of el
				if v is not missing value then set out to (v as text)
			end if
		end try
		if out is "" then
			try
				repeat with child in UI elements of el
					set got to my labelUnder(contents of child, depth + 1)
					if got is not "" then
						set out to got
						exit repeat
					end if
				end repeat
			end try
		end if
	end tell
	return out
end labelUnder

on clickSegment(holder, wanted)
	set tabs to my radioIn(holder, 0)
	if tabs is missing value then return missing value
	tell application "System Events"
		repeat with seg in UI elements of tabs
			try
				if (description of seg as text) starts with wanted then
					set got to description of seg as text
					click seg
					delay 0.7
					if (value of seg as integer) is not 1 then
						return "SEGMENT-NOT-TAKEN"
					end if
					return got
				end if
			end try
		end repeat
	end tell
	return missing value
end clickSegment

on sheetOf(w)
	tell application "System Events"
		try
			repeat with el in UI elements of w
				if role of el is "AXSheet" then return el
			end repeat
		end try
	end tell
	return missing value
end sheetOf

on findOutline(el, depth)
	if depth > 12 then return missing value
	tell application "System Events"
		try
			if role of el is "AXOutline" then return el
		end try
		try
			repeat with child in UI elements of el
				set got to my findOutline(child, depth + 1)
				if got is not missing value then return got
			end repeat
		end try
	end tell
	return missing value
end findOutline

-- The host editor's own window, since 2026-12-10.
--
-- **Found by elimination, never by its title** — the rule the host window
-- already keeps here. It is the front window, which the editor's controller
-- makes key and orders front; it is not the window whose title was read
-- before the menu was clicked; and it carries no `AXToolbar`, which the host
-- window does. Its title is read back and said in the answer all the same,
-- because a window named for the record it edits is itself worth seeing.
--
-- **Two chrome discriminators have died here in two days.** The outline
-- went first, when the panes became a list and gave this window an
-- `AXOutline` of its own; the toolbar replaced it, on the stated premise
-- that this window "is made with no toolbar at all". That stopped being
-- true on 2026-12-11, when the two columns became a `NavigationSplitView`
-- so that the window's title would stand over the form rather than over
-- the pane list: what moves the title is the tracking separator in the
-- toolbar SwiftUI gives a split view, so the editor carries one now.
-- Driven that day against a correct build, this read
-- `NO-EDITOR front=Hosts – web-1 · Production` — a check failure wearing an
-- app failure's words. The real window, read the same day:
-- `front=[New Host] toolbar=true outline=false size=740x650`.
--
-- **So the title is the whole of it, and that is sound because the premise
-- is positive and sits below**: the shell asserts this window is named for
-- the record it edits, so a window found by not being the host window
-- cannot quietly be some third one. Don't put a third chrome test here —
-- two have now been falsified by layout changes that were right.
on editorWindow(wasName)
	tell application "System Events"
		try
			set w to front window of process "Shellhand"
			if (name of w as text) is wasName then return missing value
			return w
		end try
	end tell
	return missing value
end editorWindow

-- Which of a sheet's scroll areas is the thing being asked about.
--
-- A sheet has the **form**, and the host editor has the command's **box**
-- beside it. Only the form is what "does it fit" means. The box scrolls
-- **on purpose**: it holds the command, which can be longer than the pane
-- is tall, so a jump chain's seventh line puts a live scroll bar in it with
-- nothing wrong anywhere. Read as the form's, that bar fails a correct
-- build — which is what this handler was one host's short command away from
-- doing when the command sat in a box along the foot.
--
-- **The form is the tallest, measured 2026-12-06** at two window heights,
-- the app driven from outside. The host editor's form is 560x553 at the
-- top of the sheet and its box 528x59 under it, the same on both tabs —
-- the sheet being drawn at its taller tab's height — and the group
-- editor has the form alone at 560x372 — **368 since 2026-12-07**, the
-- Startup snippet row having changed what the footer draws.
--
-- **Ranked by width since 2026-12-07, where it was height.** The command
-- moved out of the host editor's foot and into a pane beside the form, so
-- the two are now side by side and both are as tall as the sheet — height
-- cannot tell them apart at all. Width can, and far better than height
-- ever did: the form is `DialogSize.medium`'s 560 and the pane is what is
-- left of `DialogSize.large`, about 259, so the gap is not 2pt as the old
-- form-versus-box bound had become but
-- height holds however much of the command the box is showing, including
-- none: at a 700pt window the box came back 528x0 and the form still
-- towered over it.
--
-- That same run settled what this could not say before it: `size of b`
-- **does** resolve here, so the SCROLLS branch really fires. Capped to a
-- 632pt sheet, General's form reported a bar 19x481 and the check failed
-- as it should. The branch was not passing for free.
--
-- A size that will not resolve is said rather than read as nought, or
-- every area would tie at nought and the first would be taken for the
-- form.
--
-- **Depth stopped being a safe way to say "direct children" on
-- 2026-12-10**, when the host editor became a window of its own: a sheet put
-- the form two levels down, and what a window's hosting view puts between
-- itself and the form is AppKit's business rather than this script's. So the
-- walk goes as deep as it has to and stops at the **first** scroll area down
-- each branch, which is what "direct children" was really for — the ssh
-- options editor on Advanced is a scroll area living inside the form, and
-- counted as a pane it would make the form the narrower of the two. Out of a
-- sheet this reads the same two areas the old two-level walk did.
on areasIn(holder, depth)
	set found to {}
	if depth > 8 then return found
	tell application "System Events"
		try
			repeat with el in UI elements of holder
				set r to ""
				try
					set r to role of el as text
				end try
				if r is "AXScrollArea" then
					set found to found & {contents of el}
				else
					set found to found & my areasIn(el, depth + 1)
				end if
			end repeat
		end try
	end tell
	return found
end areasIn

on fitOf(holder)
	set formWide to -1
	set formHeight to -1
	set formScrolls to false
	set formShort to 0
	set panes to ""
	tell application "System Events"
		repeat with el in my areasIn(holder, 0)
			try
				set {areaWide, areaHigh} to size of el
			on error
				return "NO-SIZE"
			end try
			set thisWide to areaWide as integer
			set thisHigh to areaHigh as integer
			set thisScrolls to false
			set thisShort to 0
			repeat with b in UI elements of el
				try
					if role of b is "AXScrollBar" then
						set {barWide, barHigh} to size of b
						if barHigh > barWide then
							set thisScrolls to true
							-- **How short, in one pass.** The thumb is to
							-- the bar as what is in sight is to the whole,
							-- so the content is the area over that fraction
							-- and the shortfall is the rest. Reported
							-- because a check that only says "too short"
							-- costs a second run of this whole script to
							-- find out by how much, and this script takes
							-- the screen.
							repeat with t in UI elements of b
								try
									if role of t is "AXValueIndicator" then
										set {thumbWide, thumbHigh} to size of t
										if thumbHigh > 0 and barHigh > 0 then
											set thisShort to ((areaHigh * barHigh) / thumbHigh) - areaHigh
										end if
									end if
								end try
							end repeat
						end if
					end if
				end try
			end repeat
			if thisWide > formWide then
				-- Wider, so whatever was the form is a pane.
				if formWide is not -1 then
					set panes to panes & " pane " & formHeight
				end if
				set formWide to thisWide
				set formHeight to thisHigh
				set formScrolls to thisScrolls
				set formShort to thisShort
			else
				set panes to panes & " pane " & thisHigh
			end if
		end repeat
	end tell
	if formWide is -1 then return ""
	set said to " form " & formHeight
	if formScrolls then
		set said to said & " SCROLLS short by " & ((formShort + 0.5) div 1)
	else
		set said to said & " fits"
	end if
	return said & panes
end fitOf

tell application "System Events"
	tell process "Shellhand"
		-- Read before the click, both of them: the host window's own title,
		-- which is how the editor's window is told from it below, and the
		-- window count, which is said in the answer either way so that a
		-- passing run can be audited.
		set wasWindows to count of windows
		set wasName to name of front window as text
		click menu item "EDITOR_ITEM" of menu 1 of menu bar item "Host" of menu bar 1
		delay 1.6
		set holder to my HOLDER
		if holder is missing value then return "NO-EDITOR front=" & wasName
		set holderName to ""
		try
			set holderName to name of holder as text
		end try
		set {sw, sh} to size of holder
		set generalFit to my fitOf(holder)
		if generalFit is "" then return "NO-READING-GENERAL"
		if generalFit is "NO-SIZE" then return "NO-SIZE-GENERAL"
		-- The segment is matched on its **start**, never its whole name.
		-- It is drawn "Advanced •" where a group carries a palette, an
		-- agent setting or an ssh option, and "Advanced !" where an option
		-- is wrong, so an exact match found nothing in exactly the states
		-- worth measuring — and a miss here is a no-op, after which this
		-- went on to print a number under the word "Advanced" with General
		-- measured twice. It says which segment it clicked now, and gives
		-- up loudly where there is none or where a tab reads nothing at
		-- all. The walk after 0.3.0 asked whether this click has ever
		-- fired; these three markers are what answer it.
		set tabName to my SWITCH
		if tabName is missing value then return "NO-ADVANCED-TAB"
		-- **`starts with`, not `is`**: the switch hands back the reading
		-- beside the marker, and an exact match let a pane that never moved
		-- fall through to the catch-all, which says "could not read whether
		-- the host editor fits" of an arm that read it perfectly well. Driven
		-- 2026-12-10, with the arrow's key press taken out on purpose.
		if tabName starts with "SEGMENT-NOT-TAKEN" then return "ADVANCED-NOT-TAKEN " & tabName
		delay 0.9
		set holder to my HOLDER
		if holder is missing value then return "NO-EDITOR-AFTER-TAB"
		set advancedFit to my fitOf(holder)
		if advancedFit is "" then return "NO-READING-ADVANCED"
		if advancedFit is "NO-SIZE" then return "NO-SIZE-ADVANCED"
		set said to "holder " & (sw as integer) & "x" & (sh as integer)
		if holderName is not "" then set said to said & " <" & holderName & ">"
		set said to said & " — General" & generalFit
		set said to said & ", " & tabName & advancedFit
		-- **The premise is the pane read back, not two readings differing.**
		-- Measuring one pane twice is the mistake this arm made for a year
		-- behind a segment click that never fired, and what rules it out is
		-- `SEGMENT-NOT-TAKEN` above: both switches now read their answer off
		-- the app, a segment's `value` and a list row's selection.
		--
		-- **Two forms of exactly the same height is not that mistake and
		-- cannot be.** Each editor is drawn at one height for both panes --
		-- the window at `HostEditorView.opening`, the sheet at its taller
		-- tab's -- so the form's scroll area keeps its frame whichever pane
		-- is shown, and the heights are equal on every correct build. Failing
		-- on them read as the app's defect on 2026-12-10, the first run that
		-- ever reached here: General and Advanced both 536 in a 569 pane,
		-- with the window 741x650. It is said rather than asserted now.
		if generalFit is advancedFit then set said to said & " [panes read alike]"
		key code 53
		delay 0.9
		-- Whether the Escape above actually dismissed it. An editor left
		-- open is not this check's business, but it is the next check's,
		-- and a reading that says so beats one that does not. It has not
		-- fired yet; it is here so that "no group" below can be told from
		-- "this editor would not close".
		if my HOLDER is not missing value then set said to said & " EDITOR-LEFT-OPEN"
		set said to said & " [windows " & wasWindows & "->" & (count of windows) & "]"
		return said
	end tell
end tell
APPLESCRIPT

# A host is still the one the pane selected above.
raise
# **Where to look is the one difference between the two arms.** This editor
# is a window of its own since 2026-12-10, so it is found as the front window
# that is not the host window by title — the chrome tests that used to stand
# beside that one have both been falsified, see `editorWindow`; the group
# editor below is still a sheet, and is found as one.
host_body=${FIT//EDITOR_ITEM/Edit Host…}
host_body=${host_body//HOLDER/editorWindow(wasName)}
host_fit=$(osascript -e "${host_body//SWITCH/arrowToAdvanced(holder)}" 2>&1)
case "$host_fit" in
    NO-EDITOR-AFTER-TAB*) fail "the host editor's window went away when its Advanced tab was clicked: $host_fit" ;;
    NO-EDITOR*) fail "the host editor's window did not open, or could not be told from the host window: $host_fit" ;;
    NO-ADVANCED-TAB*) fail "the host editor's pane list could not be found, so Advanced has not
       been measured: $host_fit" ;;
    ADVANCED-NOT-TAKEN*) fail "the host editor's Advanced pane would not take the selection, so
       what follows would measure General twice: $host_fit" ;;
    NO-READING*) fail "one of the host editor's tabs gave no scroll area to read: $host_fit" ;;
    NO-SIZE*) fail "a scroll area in the host editor would not give its size, so which one is the form cannot be told: $host_fit" ;;
    *SCROLLS*) fail "the host editor's form scrolls — it is too short for what it holds: $host_fit" ;;
    # A form read on **each** pane, and a second scroll area beside it.
    # Matching "fits" twice anywhere would pass on one pane read twice,
    # which is the mistake the Advanced segment made here for a year — so
    # **the pane's own name has to stand between the two readings**, which
    # is the verified answer `arrowToAdvanced` hands back. **The second area
    # is the pane list now**, where it was the command's pane until
    # 2026-12-10: a `List` is an outline inside a scroll area, so it reads
    # as one, narrower than the form and therefore ranked as a pane. Naming
    # it on both readings still does the job it always did — a form that
    # lost what sits beside it would fit more easily, not less, so the thing
    # beside it going missing has to fail rather than pass twice over.
    *form*fits*pane*Advanced*form*fits*pane*) ;;
    *) fail "could not read whether the host editor fits: $host_fit" ;;
esac
# **And the window is named for the record it edits**, which is also the
# premise of the elimination above: a window found by not being the host
# window could be any window the app has, so the name says which one
# answered. One of the three the store was seeded with, never "New Host",
# since this arm opens Edit Host… on a host the pane had selected.
case "$host_fit" in
    *"<web-1>"*|*"<edge-1>"*|*"<unfiled-1>"*) ;;
    *) fail "the host editor's window is not named for the host it edits, so it is not
       certain which window was measured: $host_fit" ;;
esac
echo "window-check: the host editor's form fits on both tabs of its own window, the command's pane beside it — $host_fit"

# And a group, arrowed to in the sidebar: `select` on a row sets AXSelected
# and SwiftUI never hears it, so the keyboard is the only way to a selection
# the menus can see.
read -r -d '' PICK_GROUP <<'APPLESCRIPT'
on findOutline(el, depth)
	if depth > 12 then return missing value
	tell application "System Events"
		try
			if role of el is "AXOutline" then return el
		end try
		try
			repeat with child in UI elements of el
				set got to my findOutline(child, depth + 1)
				if got is not missing value then return got
			end repeat
		end try
	end tell
	return missing value
end findOutline

tell application "System Events"
	tell process "Shellhand"
		set side to my findOutline(front window, 0)
		if side is missing value then return "NO-SIDEBAR"
		-- **A sheet left open would answer "no group" word for word.** It
		-- is modal, so focusing the outline does nothing and every arrow
		-- goes to the sheet, while `Edit Group…` reads disabled throughout
		-- — which is what a sidebar with no groups in it looks like from
		-- here.
		--
		-- Added 2026-12-07, after this step failed twice and then passed
		-- with nothing functional changed in between. **It was not a
		-- sheet**: this line and `SHEET-LEFT-OPEN` in `FIT` both stayed
		-- quiet on the run that passed, which is what rules the theory out
		-- rather than leaving it believed. **Nor was it the app being out
		-- of front**, which is what this used to say next: measured
		-- 2026-12-08, `Edit Host…` read live at the very moment
		-- `Edit Group…` read greyed, so there was a key window and
		-- `AppActions` was not nil — and `raise` asserts frontmost-ness
		-- itself, so it would have failed with its own words rather than
		-- with this one's. The cause is below, where the menu is read.
		try
			if (count of sheets of front window) > 0 then return "SHEET-IN-THE-WAY"
		end try
		set focused of side to true
		delay 0.5
		-- **Up first, then down.** The sidebar's selection is wherever the
		-- walk above left it, which is its last row — and Down from there
		-- goes nowhere, so a one-way sweep reported "no group" against a
		-- sidebar that had two of them.
		--
		-- **The menu is read either side of each press, and a yes has to
		-- survive a second look.** Measured 2026-12-08: the Host menu's
		-- enablement lags the sidebar's selection by nought to two presses,
		-- erratically — standing on the group EU it answered as the host
		-- below it, and standing on that host it answered as EU. This walk
		-- stands on a group at four of its twenty stops, so a run whose
		-- reads are stale at all four answers "no group" about a sidebar
		-- holding two: it did exactly that three runs running, and the
		-- previous commit's copy of this script did it in the same sitting,
		-- which is what cleared that day's 310 new lines of suspicion. The
		-- second read is the cure and the title read between them is both
		-- the premise below and the settle that second read needs — the
		-- shape `NARROWEST` has always had, which is why that walk, pressing
		-- and reading the same menu sixteen times, has never flaked. A yes
		-- is confirmed because a stale one cuts the other way: it would
		-- stop the walk on a host, and the group editor would then not open
		-- at all, which reads as a broken editor rather than a bad read.
		set trail to ""
		set firstTitle to ""
		set itMoved to false
		repeat with theKey in {126, 125}
			repeat 10 times
				if enabled of menu item "Edit Group…" of menu 1 of menu bar item "Host" of menu bar 1 then
					delay 0.5
					if enabled of menu item "Edit Group…" of menu 1 of menu bar item "Host" of menu bar 1 then
						set stopTitle to ""
						try
							set stopTitle to (name of front window) as text
						end try
						return "a group | stopped on " & stopTitle & " | walked" & trail
					end if
				end if
				key code (theKey as integer)
				delay 0.6
				set nowTitle to ""
				try
					set nowTitle to (name of front window) as text
				end try
				set trail to trail & " / " & nowTitle
				if firstTitle is "" then
					set firstTitle to nowTitle
				else if nowTitle is not firstTitle then
					set itMoved to true
				end if
				if enabled of menu item "Edit Group…" of menu 1 of menu bar item "Host" of menu bar 1 then
					delay 0.5
					if enabled of menu item "Edit Group…" of menu 1 of menu bar item "Host" of menu bar 1 then
						set stopTitle to ""
						try
							set stopTitle to (name of front window) as text
						end try
						return "a group | stopped on " & stopTitle & " | walked" & trail
					end if
				end if
			end repeat
		end repeat
		-- **Which of the two failures this is.** "No group" said both, and
		-- they want different fixes: a selection that never moved is the keys
		-- not reaching SwiftUI, where one that walked the whole tree with the
		-- menu greyed at every stop is this app's own gating. The trail is
		-- printed either way, since an assertion whose evidence appears only
		-- on failure cannot be audited from a passing run.
		if itMoved then return "the selection moved and the menu never named a group |" & trail
		return "the selection never moved |" & trail
	end tell
end tell
APPLESCRIPT
# **Raised, which it was not until 2026-12-07.** This reads the Host menu
# twenty times and presses a key between the reads, and behind another app
# both go wrong together: `AppActions` is nil with no key window, so every
# `Edit Group…` reads as disabled, while the keys go to whatever *is* in
# front and the selection never moves — so it answers "the selection never
# moved", which is word for word what a sidebar with no groups in it would
# answer. It did, against a build whose sidebar drew Production and EU
# twenty lines above. (It said "no group" for both then, which is half of
# why that answer was split in two.)
# The audit that found it found one more, before `NARROWEST`; nothing else
# here reads a menu without raising first.
raise
picked=$(osascript -e "$PICK_GROUP" 2>&1)
case "$picked" in
    "a group"*) echo "window-check: arrowed to a group for the group editor — ${picked#a group | }" ;;
    "the selection never moved"*) fail "arrowing the sidebar moved nothing, so the keys never
       reached SwiftUI — the outline can take focus without the app hearing a thing: $picked" ;;
    "the selection moved and the menu never named a group"*) fail "the sidebar's selection walked
       the tree and Host ▸ Edit Group… stayed greyed at every stop, which is this app's own menu
       gating rather than a stale read: $picked" ;;
    *) fail "could not arrow to a group for the group editor: $picked" ;;
esac

raise
group_body=${FIT//EDITOR_ITEM/Edit Group…}
group_body=${group_body//HOLDER/sheetOf(front window)}
group_fit=$(osascript -e "${group_body//SWITCH/clickSegment(holder, \"Advanced\")}" 2>&1)
case "$group_fit" in
    NO-EDITOR-AFTER-TAB*) fail "the group editor's sheet went away when its Advanced tab was clicked: $group_fit" ;;
    NO-EDITOR*) fail "the group editor did not open: $group_fit" ;;
    NO-ADVANCED-TAB*) fail "the group editor has no segment reading \"Advanced\" — so this tab has never been measured: $group_fit" ;;
    ADVANCED-NOT-TAKEN*) fail "the group editor's Advanced segment was clicked and did not take,
       so what follows would measure General twice: $group_fit" ;;
    NO-READING*) fail "one of the group editor's tabs gave no scroll area to read: $group_fit" ;;
    NO-SIZE*) fail "a scroll area in the group editor would not give its size, so which one is the form cannot be told: $group_fit" ;;
    *SCROLLS*) fail "the group editor's form scrolls — it is too short for what it holds: $group_fit" ;;
    # Both tabs again, with the clicked segment's own name between the two
    # readings as the host arm has it: this one's premise was already
    # `clickSegment` reading `value of seg` back, and saying the name makes
    # a reading that lost it fail rather than pass twice over. It drew no
    # command along its foot, so no box.
    *form*fits*Advanced*form*fits*) ;;
    *) fail "could not read whether the group editor fits: $group_fit" ;;
esac
echo "window-check: the group editor's form fits on both tabs — $group_fit"

# --- the group editor's sheet over a window too short for it -------------
#
# **The arm above measures this sheet uncapped on purpose**, over a window
# set to 1220x1000 so `SheetHeight` never bites, and that is the only size
# it has ever been driven at. What that leaves undriven is the whole reason
# `SheetHeight` exists: a sheet taller than the room below the toolbar
# "hangs off the window's bottom edge, and on a window low on the screen its
# buttons go with it". The group editor wants 629 and the window's own
# default leaves 668, so **about 24 points of shrink is all it takes** to
# reach the capped state — `min(wanted, max(least, room - margin))` starts
# biting once the room drops under 645 — and nobody who drags the host
# window a little shorter has ever been checked on.
#
# **What is asserted is not that it fits**, which past the cap it must not:
# shrinking and scrolling is what that code is for. It is that the sheet
# **shrank** — the premise that the capped state was reached at all, without
# which the rest passes on a window that refused to resize — and that its
# foot stays **inside** the window's, which is the invariant. Whether the
# form scrolls is reported rather than asserted, since at this size it
# should.
#
# **The uncapped height is handed in rather than written down**: it is what
# the arm above has just measured, so a group editor that grows keeps this
# arm honest instead of leaving a stale literal behind.
uncapped=${group_fit#*holder }
uncapped=${uncapped%% *}
uncapped=${uncapped#*x}
case "$uncapped" in
    ''[0-9]*) ;;
    *) fail "could not read the group editor's uncapped height out of the arm above, so the
       capped reading below would have nothing to be measured against: [$uncapped]" ;;
esac

read -r -d '' CAPPED <<'APPLESCRIPT'
on hasVerticalBar(el, depth)
	if depth > 6 then return false
	tell application "System Events"
		try
			repeat with k in UI elements of el
				try
					if role of k is "AXScrollBar" then
						set {barWide, barHigh} to size of k
						if barHigh > barWide then return true
					end if
				end try
				if my hasVerticalBar(k, depth + 1) then return true
			end repeat
		end try
	end tell
	return false
end hasVerticalBar

on sheetIn(w)
	tell application "System Events"
		try
			repeat with el in UI elements of w
				if role of el is "AXSheet" then return el
			end repeat
		end try
	end tell
	return missing value
end sheetIn

tell application "System Events"
	tell process "Shellhand"
		set w to front window
		set {wasWide, wasHigh} to size of w
		set size of w to {wasWide, 620}
		delay 1.0
		set {gotWide, gotHigh} to size of front window
		click menu item "Edit Group…" of menu 1 of menu bar item "Host" of menu bar 1
		delay 1.6
		set hostWin to front window
		set sheetEl to my sheetIn(hostWin)
		if sheetEl is missing value then
			set size of hostWin to {wasWide, wasHigh}
			return "NO-SHEET window " & (gotHigh as integer)
		end if
		set {sheetX, sheetY} to position of sheetEl
		set {sheetWide, sheetHigh} to size of sheetEl
		set {winX, winY} to position of hostWin
		set {winWide, winHigh} to size of hostWin
		set overhang to ((sheetY + sheetHigh) - (winY + winHigh)) as integer
		set didScroll to my hasVerticalBar(sheetEl, 0)
		key code 53
		delay 0.9
		set leftOpen to (my sheetIn(front window) is not missing value)
		set size of (front window) to {wasWide, wasHigh}
		delay 0.6
		set said to "window " & (gotHigh as integer) & " sheet " & (sheetHigh as integer) & ¬
			" overhang " & overhang & " scrolls " & didScroll & " uncapped UNCAPPED"
		if leftOpen then return "SHEET-LEFT-OPEN " & said
		if (sheetHigh as integer) ≥ UNCAPPED then return "NOT-CAPPED " & said
		if overhang > 0 then return "HANGS " & said
		return "capped " & said
	end tell
end tell
APPLESCRIPT

raise
capped=$(osascript -e "${CAPPED//UNCAPPED/$uncapped}" 2>&1)
case "$capped" in
    NO-SHEET*) fail "the group editor did not open over the shortened window, so nothing about
       the capped sheet has been measured: $capped" ;;
    SHEET-LEFT-OPEN*) fail "Escape did not dismiss the group editor over the shortened window,
       and the checks after this one open their own sheets: $capped" ;;
    NOT-CAPPED*) fail "the group editor's sheet did not shrink over a window too short for it,
       so either the window refused to resize or SheetHeight is not capping it — and the
       overhang reading beside it would be about a state this never reached: $capped" ;;
    HANGS*) fail "the group editor's sheet hangs below the foot of the window it is over, which
       is what SheetHeight exists to prevent — on a window low on the screen its buttons go
       with it: $capped" ;;
    capped*) ;;
    *) fail "could not read the group editor's sheet over a shortened window: $capped" ;;
esac
echo "window-check: the group editor's sheet shrinks to fit a short window rather than hanging off it — $capped"

# --- the jump host dialog says what an EMPTY jump host means --------------
#
# **This is the one defect the dialog shipped with**, and it is here rather
# than in the suite because the suite cannot reach it: `JumpHostListTests`
# holds `rowValue` and `firstRow` to agreeing, and what no test touches is
# whether the group editor hands the dialog what the record actually
# inherits. Wire `fromAbove.proxyJump` to nothing and every unit test still
# passes while the dialog goes back to telling a group that inherits a jump
# host that it connects to nothing.
#
# **Two groups, because the claim is a difference.** EU names no jump host of
# its own and so inherits Production's, where the first row must name it; and
# Production, which has one of its own and nothing above it, where "None" is
# the right answer and the word "Inherit" must not appear. Either half alone
# passes on a hard-coded string.
#
# It also reads the count off the header and the geometry of the Other… band,
# which is below the list rather than a row inside it — as a row it scrolled
# away behind a long host list, taking the only way to reach a machine that is
# not yours with it.
#
# **What it does not cover**: Choose writing the picked value. Cancel leaving
# the record alone is the half worth having and it cannot be asserted on its
# own — "it wrote nothing" is satisfied by a dialog that never writes at all —
# so neither is here, and `JumpHostSheet.picked` is held by the suite instead.
read -r -d '' JUMPDIALOG <<'APPLESCRIPT'
on findOutline(el, d)
	if d > 12 then return missing value
	tell application "System Events"
		try
			if role of el is "AXOutline" then return el
		end try
		try
			repeat with k in UI elements of el
				set got to my findOutline(k, d + 1)
				if got is not missing value then return got
			end repeat
		end try
	end tell
	return missing value
end findOutline

on kindIn(el, d, wantedRole, acc)
	if d > 12 then return acc
	tell application "System Events"
		try
			if role of el is wantedRole then set end of acc to el
		end try
		try
			repeat with k in UI elements of el
				set acc to my kindIn(k, d + 1, wantedRole, acc)
			end repeat
		end try
	end tell
	return acc
end kindIn

on textsIn(el, d)
	set out to {}
	if d > 8 then return out
	tell application "System Events"
		try
			if role of el is "AXStaticText" then
				set v to value of el
				if v is not missing value then
					if (v as text) is not "" then set end of out to (v as text)
				end if
			end if
		end try
		try
			repeat with k in UI elements of el
				set out to out & my textsIn(k, d + 1)
			end repeat
		end try
	end tell
	return out
end textsIn

on joinedUp(listing)
	set out to ""
	repeat with x in listing
		set out to out & (x as text) & " | "
	end repeat
	return out
end joinedUp

-- Exact and case-sensitive. AppleScript's `contains` is neither, so a host
-- tagged "eu" would match the group EU and this would open another editor
-- and read it as this one.
on holds(listing, wanted)
	considering case
		repeat with x in listing
			if (x as text) is wanted then return true
		end repeat
	end considering
	return false
end holds

on hunt(el, wanted, d)
	if d > 12 then return missing value
	tell application "System Events"
		try
			if (value of attribute "AXHelp" of el as text) is wanted then return el
		end try
		try
			repeat with k in UI elements of el
				set got to my hunt(k, wanted, d + 1)
				if got is not missing value then return got
			end repeat
		end try
	end tell
	return missing value
end hunt

on groupLive()
	tell application "System Events" to tell process "Shellhand"
		try
			return enabled of menu item "Edit Group…" of menu 1 of menu bar item "Host" of menu bar 1
		end try
	end tell
	return false
end groupLive

tell application "System Events"
	tell process "Shellhand"
		repeat 3 times
			key code 53
			delay 0.3
		end repeat
	end tell
end tell
delay 0.4

set stopped to {}
tell application "System Events"
	tell process "Shellhand"
		set side to my findOutline(window 1, 0)
		if side is missing value then return "NO-SIDEBAR"
		set focused of side to true
		delay 0.4
		repeat 7 times
			key code 124
			delay 0.12
			key code 125
			delay 0.12
		end repeat
		repeat 30 times
			key code 126
			delay 0.04
		end repeat
		set landed to false
		repeat 40 times
			set stopped to {}
			repeat with r in UI elements of (my findOutline(window 1, 0))
				try
					if (selected of r) then set stopped to stopped & my textsIn(r, 0)
				end try
			end repeat
			if my holds(stopped, "WANTEDGROUP") then
				set landed to true
				exit repeat
			end if
			key code 125
			delay 0.12
		end repeat
		if not landed then return "NO-GROUP stopped<" & my joinedUp(stopped) & ">"
	end tell
end tell

-- Read either side of a settle, the shape PICK_GROUP keeps: the Host menu's
-- enablement lags the sidebar's selection by nought to two presses.
set live1 to my groupLive()
delay 0.5
set live2 to my groupLive()
if not (live1 and live2) then return "EDIT-GREY live=" & (live1 as text) & "," & (live2 as text)

tell application "System Events"
	tell process "Shellhand"
		click menu item "Edit Group…" of menu 1 of menu bar item "Host" of menu bar 1
		delay 1.2
		if (count of sheets of window 1) is 0 then return "NO-GROUP-EDITOR"
		set edi to sheet 1 of window 1

		-- By AXHelp: a SwiftUI button in these windows publishes no
		-- accessibility name at all, so help text is the only thing a hunt
		-- can match — the correction of 2026-12-09, written down there.
		set jump to my hunt(edi, "Pick one of your hosts, or a machine only ssh knows", 0)
		if jump is missing value then return "NO-JUMP-BUTTON"
		click jump
		delay 1.2
		-- **`up` is a kept word**, found here on 2026-12-10: `set up to …`
		-- dies at compile with "Can't set up to count of every «class
		-- sheE» … Access not allowed", which names neither the variable nor
		-- what the line was for. One more for the list this script keeps.
		set howMany to (count of sheets of edi)
		if howMany is 0 then return "NO-DIALOG"
		if howMany is not 1 then return "TWO-DIALOGS n=" & (howMany as text)
		set dlg to sheet 1 of edi
		set said to my joinedUp(my textsIn(dlg, 0))

		-- The list is the tallest scroll area in the dialog, and Other… is
		-- the lowest text field: the search sits above the list, so the
		-- lower of the two is the band this is about.
		set areas to my kindIn(dlg, 0, "AXScrollArea", {})
		if (count of areas) is 0 then return "NO-LIST " & said
		set listLow to -1
		repeat with a in areas
			set {ax, ay} to position of a
			set {aw, ah} to size of a
			if ah > 40 then
				if (ay + ah) > listLow then set listLow to ay + ah
			end if
		end repeat
		if listLow is -1 then return "NO-LIST-SIZE " & said
		set fields to my kindIn(dlg, 0, "AXTextField", {})
		if (count of fields) is 0 then return "NO-FIELDS " & said
		set fieldTop to -1
		repeat with f in fields
			set {fx, fy} to position of f
			if fy > fieldTop then set fieldTop to fy
		end repeat

		-- Escape is what `.cancelAction` buys. The editor must still be
		-- there: a dialog that took its parent with it would otherwise read
		-- as a clean dismissal.
		key code 53
		delay 0.8
		set leftOver to (count of sheets of edi)
		set editorStill to (count of sheets of window 1)
		key code 53
		delay 0.6

		return "JUMP said<" & said & "> listLow=" & (listLow as integer) & ¬
			" fieldTop=" & (fieldTop as integer) & ¬
			" afterEscape=" & (leftOver as text) & " editor=" & (editorStill as text)
	end tell
end tell
APPLESCRIPT

jumpRead() {
    case "$1" in
        NO-SIDEBAR*) fail "the jump host arm found no sidebar to arrow through: $1" ;;
        NO-GROUP*) fail "the jump host arm never reached the group $2 in the sidebar,
       so nothing below it was read: $1" ;;
        EDIT-GREY*) fail "with $2 selected, Host ▸ Edit Group… read disabled twice over: $1" ;;
        NO-GROUP-EDITOR*) fail "the group editor did not open on $2: $1" ;;
        NO-JUMP-BUTTON*) fail "the group editor has no control publishing the jump host's help
       text, so the dialog cannot be opened from here at all: $1" ;;
        NO-DIALOG*) fail "the jump host button was pressed on $2 and no dialog came up: $1" ;;
        TWO-DIALOGS*) fail "pressing the jump host button on $2 put up more than one dialog: $1" ;;
        NO-LIST*) fail "the jump host dialog on $2 drew no list to read: $1" ;;
        NO-FIELDS*) fail "the jump host dialog on $2 drew no text field, so neither its search
       nor the Other… band is there: $1" ;;
        JUMP*) ;;
        *) fail "could not read the jump host dialog on $2: $1" ;;
    esac
}

raise
jump_eu=$(osascript -e "${JUMPDIALOG//WANTEDGROUP/EU}" 2>&1)
jumpRead "$jump_eu" EU

# The defect itself. EU names no jump host, so this row is the only thing on
# screen saying what that means — and it said "None", which is false.
case "$jump_eu" in
    *"Inherit — deploy@bastion.example.com"*) ;;
    *) fail "EU inherits Production's jump host and its dialog does not name it. This is
       the row that said \"None\" over an editor drawing the inherited host in grey —
       one value, two sentences, and this one the false one: $jump_eu" ;;
esac
case "$jump_eu" in
    *"from Production"*) ;;
    *) fail "the jump host dialog on EU names what it inherits without saying where it
       came from: $jump_eu" ;;
esac
# The count, and every host offered. **The header's own words are drawn and
# not published**: "Your hosts" appears nowhere in the accessibility tree
# while its count does, which a first version of this arm asserted and failed
# on against a correct build — the same family as a segmented picker's
# segments, whose words are in `description` and not in `name`. So this reads
# the number, and the three names beside it, which is the stronger claim
# anyway: a count is only worth having if the rows it counts are there.
case "$jump_eu" in
    *"| 3 |"*) ;;
    *) fail "the jump host dialog's header does not count the three hosts seeded. Its own
       words are not in the tree, so the number standing alone is the reading: $jump_eu" ;;
esac
for host in edge-1 unfiled-1 web-1; do
    case "$jump_eu" in
        *"| $host |"*) ;;
        *) fail "the jump host dialog does not offer $host, so the list it counts is not
       the list it draws: $jump_eu" ;;
    esac
done
# And a row says where the machine is filed, which is the whole reason this
# stopped being a pop-up.
case "$jump_eu" in
    *"· Production"*) ;;
    *) fail "no row in the jump host dialog says which group its host is filed in: $jump_eu" ;;
esac
case "$jump_eu" in
    *"afterEscape=0 editor=1"*) ;;
    *) fail "Escape did not take the jump host dialog away and leave the group editor
       behind it: $jump_eu" ;;
esac

# Other… below the list, not a row in it. Read as numbers rather than trusted
# to the tree's shape: a field inside the list would sit above its foot.
low=${jump_eu##*listLow=}; low=${low%% *}
top=${jump_eu##*fieldTop=}; top=${top%% *}
case "$low$top" in
    *[!0-9]*|"") fail "the jump host dialog's geometry would not read as numbers: $jump_eu" ;;
esac
[ "$top" -ge "$((low - 2))" ] || fail "the Other… field sits inside the list rather than below it
       (its top $top is above the list's foot $low), so a long host list scrolls away
       the only way to reach a machine that is not one of yours: $jump_eu"

# **The control.** Production has a jump host of its own and nothing above it,
# so None is right here — without this, a dialog with "Inherit — …" hard-coded
# passes the half above.
raise
jump_prod=$(osascript -e "${JUMPDIALOG//WANTEDGROUP/Production}" 2>&1)
jumpRead "$jump_prod" Production
case "$jump_prod" in
    *"None"*) ;;
    *) fail "Production inherits nothing, and its jump host dialog does not say None: $jump_prod" ;;
esac
case "$jump_prod" in
    *"Inherit"*) fail "Production inherits nothing and its jump host dialog claims it does,
       so the row above is a fixed string rather than a reading: $jump_prod" ;;
esac
echo "window-check: the jump host dialog says what an empty jump host means — EU inherits
             and is told so, Production does not and reads None; count, filing and the
             Other… band below the list all read back"


# --- Settings' panes are reached, and it opens at its documented height ---
#
# **This was the Sync pane until 2026-12-06**, when syncing between Macs was
# taken out. Deleting the check with the pane would have taken every bit of
# Settings coverage with it — that this app's own window opens at all, that
# its sidebar can be arrowed, and that a pane's words come back — so it is
# pointed at the last pane in the list instead, which is SFTP, and the walk
# down the sidebar is what it always was: from the first pane to the last.
#
# The sidebar is arrowed, never clicked: `select` and `click at` reach nothing
# in this app's lists. The window's title is the pane's own
# (`.navigationTitle`), so it is also the proof that the arrow reached the
# app rather than only the list — the same trick the Host menu plays above.
#
# The detail pane is told from the sidebar by width: the sidebar is pinned at
# 190, so anything wider is the pane. Collecting every scroll area and
# refusing any that scrolls would fail on a short sidebar instead.
read -r -d '' SETTINGSPANE <<'APPLESCRIPT'
on findList(el, depth)
	if depth > 10 then return missing value
	tell application "System Events"
		try
			if role of el is "AXOutline" then return el
		end try
		try
			if role of el is "AXTable" then return el
		end try
		try
			repeat with child in UI elements of el
				set got to my findList(child, depth + 1)
				if got is not missing value then return got
			end repeat
		end try
	end tell
	return missing value
end findList

-- Only `value` is read, never `position` or `size`.
--
-- **Neither resolves through a recursive walk here**, measured over four
-- runs: a reference gathered across levels of `repeat with child in UI
-- elements of el` becomes a specifier whose `size` is itself a list, and the
-- read dies with "Can't make item 1 of size of item 1 of every UI element of
-- ... into type specifier" — or, inside a `try`, silently answers nothing.
-- The editors' fit check above gets away with `size of b` because `b` is one
-- level down from the sheet, not many. `value of el` is fine at any depth.
on wordsIn(el, depth)
	set out to ""
	if depth > 12 then return out
	tell application "System Events"
		try
			if role of el is "AXStaticText" then set out to out & " | " & (value of el as text)
		end try
		try
			repeat with child in UI elements of el
				set out to out & my wordsIn(child, depth + 1)
			end repeat
		end try
	end tell
	return out
end wordsIn

tell application "System Events"
	tell process "Shellhand"
		-- **What the front window is after ⌘, is the premise of everything
		-- below, and it was never asked.** The host window has an outline of
		-- its own — the sidebar — so with ⌘, gone astray `findList` finds
		-- *that*, `NO-SETTINGS-SIDEBAR` cannot fire, and the walk arrows the
		-- host sidebar and reads the host window: a run on 2026-12-08 reported
		-- "never reached the last pane" and printed All Hosts, Production and
		-- Production's inspector grid as its evidence. Only one of those two
		-- failures is this app's, which is the distinction the arrow walk
		-- above was given on the same day. The counts are in the answer either
		-- way, since an assertion whose evidence is printed only when it fails
		-- cannot be audited from a passing run.
		set hostTitle to name of front window as text
		set wasCount to count of windows
		keystroke "," using command down
		delay 1.8
		set nowCount to count of windows
		set w to front window
		set gotTitle to name of w as text
		set seen to "windows " & (wasCount as text) & "->" & (nowCount as text) ¬
			& " host=[" & hostTitle & "] front=[" & gotTitle & "]"
		if gotTitle is hostTitle then
			if nowCount is less than or equal to wasCount then return "NO-SETTINGS-WINDOW " & seen
			return "SETTINGS-NOT-IN-FRONT " & seen
		end if
		set {sw, sh} to size of w
		set side to my findList(w, 0)
		if side is missing value then return "NO-SETTINGS-SIDEBAR " & seen
		set focused of side to true
		delay 0.5
		-- General, Terminal, SFTP: two steps down from the first. It was
		-- three while Sync was the fourth.
		repeat 2 times
			key code 125
			delay 0.5
		end repeat
		delay 0.8
		-- Read the window again: its title is the pane's, so the reference
		-- held from before no longer resolves. Not `titled`: System Events
		-- resolves that as a property of the process and the run dies with
		-- "Can't set titled of process", which `osacompile` passes — one more
		-- word this app's helpers cannot have, beside `bottom`, `middle`,
		-- `items`, `times`, `buttons`, `row`, `th` and `my`.
		set w to front window
		set paneTitle to name of w as text
		set out to paneTitle & " at " & ((sh as integer) as text) & "pt · " & seen & my wordsIn(w, 0)
		keystroke "w" using command down
		delay 0.8
		return out
	end tell
end tell
APPLESCRIPT

# **Raise the copy first, which this read alone did not** — found 2026-12-08
# by auditing every `osascript` here for a `raise` since the last one, the
# sweep that found two on 2026-12-07 and missed this. Every other read that
# drives the app has one on the line above it; this one's nearest was 110
# lines back, before the group editor. Behind another app ⌘, is worse than a
# stale read: the keystroke goes to whatever *is* in front — in Chrome it
# opens Chrome's own settings — so the run types into somebody else's app and
# then blames the pane walk.
raise
settings_pane=$(osascript -e "$SETTINGSPANE" 2>&1)
case "$settings_pane" in
    NO-SETTINGS-WINDOW*) fail "⌘, opened no window at all, so Settings never came up
       and the host window was still in front: ${settings_pane#NO-SETTINGS-WINDOW }" ;;
    SETTINGS-NOT-IN-FRONT*) fail "Settings opened behind the host window, so arrowing
       from here would drive the host sidebar: ${settings_pane#SETTINGS-NOT-IN-FRONT }" ;;
    NO-SETTINGS-SIDEBAR*) fail "Settings has no sidebar list to arrow through: $settings_pane" ;;
    SFTP*) ;;
    *) fail "arrowing the Settings sidebar never reached the last pane: $settings_pane" ;;
esac
# The window retitles to the pane's own name, so the line above is also the
# proof that the arrow reached the app rather than only the list — the trick
# the Host menu plays further up.
#
# **Whether the pane fits is not asked here, and cannot be.** Settings' forms
# are exposed as no `AXScrollArea` at all — walked to depth 14, there is none
# in the window, where the editors' forms are found two levels down inside a
# sheet — and geometry does not resolve through a recursive walk either (see
# the helper above). So the editors' rule, read off the form's own scroll
# area, has no counterpart for a Settings pane: its height is read by looking
# at the window. Settings opening at its documented height is asserted below,
# which is the part that can be.
case "$settings_pane" in
    *"at 932pt"*) ;;
    *) fail "Settings did not open at 932pt, its tallest pane's height: ${settings_pane%% |*}" ;;
esac
# The pane's own words, so this is the pane and not an empty one that happens
# to be titled. **Not read by button name**: System Events reads every SwiftUI
# button alike and hands back `missing value`, so a pane is recognised by a
# static text, which it does read — and a check that asked for nothing in
# particular would pass on the empty string every failed read hands back.
case "$settings_pane" in
    *"The rest wait their turn"*) ;;
    *) fail "the SFTP pane does not say what queueing transfers does: $settings_pane" ;;
esac
echo "window-check: Settings opens at 932pt and its sidebar arrows to the SFTP pane — ${settings_pane%% |*}"

# At its narrowest the window survives picking a group. The middle column's
# minimum moved with what it showed — a group raised it 34pt — so a window
# already at its narrowest had to widen inside a layout pass, and AppKit ends
# that by throwing: 0.1.7 crashed on the first group arrowed to, every time.
# `Panes.paneMinimum` holds the column still. Asking for a window smaller than
# it can be leaves AppKit holding it at its narrowest; then the sidebar is
# arrowed up to its top and down to its end, every group and host picked.
#
# **It counts the presses where a group is selected and the presses where
# one is not, and both have to happen.** This asked only that the window's
# title mention Production somewhere in the trail — and the step before it,
# `PICK_GROUP`, arrows until Edit Group… is enabled, so a group is already
# selected when this begins. The title said Production before the first key
# was pressed. Had the arrows done nothing at all — the keyboard lost, the
# outline not taking focus — the trail would have said it anyway, and
# `kill -0` would then have proved only that the app survived doing nothing,
# where the crash this guards happens on **picking** a group while already
# narrow. Found 2026-12-06, reading the script's own order rather than a
# measurement, after the window-tabs check above.
#
# So each press reads Edit Group… back out of the Host menu, as
# `PICK_GROUP` does, and the counts have to show it both enabled and
# disabled: standing still gives one value sixteen times, whichever it is.
# The menu is the app's own answer, so it is also the proof the arrows
# reached SwiftUI and not just the outline — what the title trail was
# there for, and that is kept.
read -r -d '' NARROWEST <<'APPLESCRIPT'
on findOutline(el, depth)
	if depth > 12 then return missing value
	tell application "System Events"
		try
			if role of el is "AXOutline" then return el
		end try
		try
			repeat with child in UI elements of el
				set got to my findOutline(child, depth + 1)
				if got is not missing value then return got
			end repeat
		end try
	end tell
	return missing value
end findOutline

tell application "System Events"
	tell process "Shellhand"
		set w to front window
		set size of w to {600, 600}
		delay 1
		set {ww, wh} to size of w
		set side to my findOutline(w, 0)
		if side is missing value then return "NO-SIDEBAR"
		set focused of side to true
		delay 0.4
		set seen to ""
		set offGroup to 0
		set onGroup to 0
		repeat with theKey in {126, 125}
			repeat 8 times
				key code (theKey as integer)
				delay 0.6
				set seen to seen & " / " & (name of front window as text)
				set groupLive to false
				try
					set groupLive to enabled of menu item "Edit Group…" of menu 1 of menu bar item "Host" of menu bar 1
				on error
					return "NO-HOST-MENU"
				end try
				if groupLive then
					set onGroup to onGroup + 1
				else
					set offGroup to offGroup + 1
				end if
			end repeat
		end repeat
		return ((ww as integer) as text) & " offGroup=" & offGroup & " onGroup=" & onGroup & " |" & seen
	end tell
end tell
APPLESCRIPT

# Raised, for the reason given at PICK_GROUP: this reads the Host menu after
# every one of its sixteen presses, and behind another app they would all
# read disabled — which is `offGroup=16 onGroup=0`, and the "never reached a
# group" the case below fails on.
raise
narrowest=$(osascript -e "$NARROWEST" 2>&1)
kill -0 "$window_pid" 2>/dev/null \
    || fail "the window crashed at its narrowest, arrowing through the sidebar: $narrowest"
case "$narrowest" in
    NO-SIDEBAR*) fail "at its narrowest the window has no sidebar list to arrow through" ;;
    NO-HOST-MENU*) fail "at its narrowest the Host menu could not be read, so whether a group
       was ever picked here is unknown" ;;
esac
case "$narrowest" in
    *onGroup=0*) fail "at its narrowest the arrows never reached a group: $narrowest" ;;
esac
case "$narrowest" in
    *offGroup=0*) fail "at its narrowest a group was selected at every press, which is the
       state the step before this one leaves behind — so nothing here shows a
       group being picked while narrow: $narrowest" ;;
esac
case "$narrowest" in
    *Production*) ;;
    *) fail "at its narrowest the window never retitled to a group, so the arrows may
       have moved the outline without SwiftUI hearing them: $narrowest" ;;
esac
echo "window-check: at its narrowest, ${narrowest%% *}pt, the window survives a group picked and left — ${narrowest%% |*}"

echo "window-check: PASSED — a window loaded a store of its own and drew it"

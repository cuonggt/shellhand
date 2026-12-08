#!/bin/bash
# Does a window load a store and draw it? The one thing no unit test can say.
#
# The suite reaches everything below the window — the store, the rules the
# sidebar flattens, the panes — but nothing checks that a real window, given a
# real store, comes up and shows it. This drives the window the way a person
# on the keyboard does, through System Events, against a scratch store it
# seeds itself. It touches nothing of the user's: not their host list, not
# their preferences, not their keychain.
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
sqlite3 "$db" <<'SQL' || exit 1
INSERT INTO identities (id, name, user, keyPath)
  VALUES ('i-deploy', 'deploy', 'deploy', '~/.ssh/id_ed25519');
INSERT INTO host_groups (id, name, parentId, identityId)
  VALUES ('g-prod', 'Production', '', 'i-deploy');
INSERT INTO host_groups (id, name, parentId) VALUES ('g-eu', 'EU', 'g-prod');
INSERT INTO hosts (id, name, addr, groupId) VALUES ('h-web', 'web-1', '198.51.100.1', 'g-prod');
INSERT INTO hosts (id, name, addr, groupId) VALUES ('h-edge', 'edge-1', '198.51.100.2', 'g-eu');
INSERT INTO hosts (id, name, addr, groupId, identityId)
  VALUES ('h-loose', 'unfiled-1', '198.51.100.3', '', 'i-deploy');
SQL
echo "window-check: seeded an identity, 2 groups and 3 hosts into a store of its own"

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
		keystroke "i" using {option down, command down}
		delay 1
		set shut to my joinText(my textsIn(front window, 0), " | ")
		-- A host picked while it is closed. The keyboard is in the pane's
		-- own list, where the step before this left it.
		key code 125
		delay 1
		set picked to my joinText(my textsIn(front window, 0), " | ")
		-- Back, so the window is as the checks below expect it: the middle
		-- column keeps about 300pt of its own while the inspector is up, so
		-- the narrowest window is a different number without it.
		keystroke "i" using {option down, command down}
		delay 1
		set reopened to my joinText(my textsIn(front window, 0), " | ")
		return "SHUT " & shut & linefeed & "PICKED " & picked & linefeed & "AGAIN " & reopened
	end tell
end tell
APPLESCRIPT

stays=$(osascript -e "$INSPECTORSTAYS" 2>&1)
shut_said=$(printf '%s' "$stays" | grep '^SHUT ' || :)
picked_said=$(printf '%s' "$stays" | grep '^PICKED ' || :)
again_said=$(printf '%s' "$stays" | grep '^AGAIN ' || :)
# The control first: with it open again the reader finds the inspector, so a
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
# **It became a window on 2026-12-06, and nothing automated had ever opened
# it.** The check above asks only that the menu item is there and live, which
# an item that opens nothing at all satisfies — so the window, its footer and
# the one-at-a-time rule were held by one drive by hand and a note. This
# opens it.
#
# **Two windows and no sheet** is the "window, not a sheet" rule, and the two
# counts are each other's premise: as a sheet this process would have one
# window with one sheet on it, so a failed read gives `windows=0` and fails
# the first of them rather than passing on the silence that "no sheet" would
# otherwise be. The sheets are counted over every window and each window's
# own tally is printed, so the number is read off something named. Asking the
# host window for its sheets **by title** is what this did first, and it
# failed against a build that was perfectly correct: with a host picked that
# window is not the bare "Hosts" the Window menu lists it as.
#
# **Both footer buttons at one size** is the defect that footer had. `minus`
# is a bar four points tall where `plus` is thirteen, and a bordered button
# is as tall as its label, so read off the window they came back 37.5x20.5
# and 37.5x11.5 — three heights in one footer with Done's 24 beside them, and
# an 11.5pt target on the button that deletes things. Each glyph is held to a
# 16pt box now, which makes both 40x24. The floor is that rather than an
# equality with it, so a macOS that pads a bordered button differently does
# not fail this while one that shrinks the target does; and the numbers are
# printed on a pass, since an assertion whose evidence appears only when it
# fails cannot be audited from a passing run.
#
# **`size` is destructured, never indexed where it stands.** `item 1 of (size
# of b)` builds a specifier System Events will not resolve — "Can't make item
# 1 of size of «class butT» 1 of … into type text" — which is the recursive-
# walk trap one step along: let `size` evaluate first, as `set {bw, bh} to
# size of b` does, and two levels down is fine. A handler is the other half
# of that trap: `size of el` for an element passed into one, under a `tell
# application` of its own, is ERR for every element including the window.
# **`beside` and `named` are kept words** here too, beside `titled`, `bottom`
# and `middle` — both die at compile time, which is the cheap half.
read -r -d '' IDENTITIES_WINDOW <<'APPLESCRIPT'
tell application "System Events" to tell process "Shellhand"
	click menu item "Identities…" of menu 1 of menu bar item "File" of menu bar 1
	set howMany to 0
	repeat 12 times
		delay 0.25
		set howMany to count of (every window whose title is "Identities")
		if howMany > 0 then exit repeat
	end repeat
	if howMany is 0 then return "NO-WINDOW"
	set g to UI element 1 of (first window whose title is "Identities")
	set plusBox to ""
	set lessBox to ""
	set lessSays to ""
	repeat with i from 1 to (count of UI elements of g)
		set b to UI element i of g
		if (role of b as text) is "AXButton" then
			set says to ""
			try
				set says to value of attribute "AXHelp" of b as text
			end try
			if says is "New identity" or says ends with "this identity" then
				set {bw, bh} to size of b
				if says is "New identity" then
					set plusBox to (bw as text) & "x" & (bh as text)
				else
					set lessBox to (bw as text) & "x" & (bh as text)
					set lessSays to says
				end if
			end if
		end if
	end repeat
	if plusBox is "" or lessBox is "" then return "NO-FOOTER plus=[" & plusBox & "] minus=[" & lessBox & "]"
	set sheeted to 0
	set seen to ""
	repeat with other in windows
		set n to count of sheets of other
		set sheeted to sheeted + n
		set seen to seen & "[" & (title of other as text) & " sheets=" & n & "]"
	end repeat
	return "FOOTER windows=" & (count of windows) & " identities=" & howMany & " sheets=" & sheeted & " plus=" & plusBox & " minus=" & lessBox & " minusSays=[" & lessSays & "] seen=" & seen
end tell
APPLESCRIPT
raise
ident_window=$(osascript -e "$IDENTITIES_WINDOW" 2>&1)
case "$ident_window" in
    FOOTER*) ;;
    NO-WINDOW) fail "File ▸ Identities… is live and opened no window" ;;
    NO-FOOTER*) fail "the Identities window has no + and − pair in its footer: $ident_window" ;;
    *) fail "the Identities window could not be read at all: ${ident_window:-nothing}" ;;
esac
echo "window-check: Identities — $ident_window"
case "$ident_window" in
    *"windows=2 identities=1 "*) ;;
    *) fail "Identities is not one window beside the host window: $ident_window" ;;
esac
case "$ident_window" in
    *" sheets=0 "*) ;;
    *) fail "Identities put a sheet on the host window, where it is meant to be a window
       of its own: $ident_window" ;;
esac
plus_box=${ident_window#*plus=}
plus_box=${plus_box%% *}
minus_box=${ident_window#*minus=}
minus_box=${minus_box%% *}
[ "$plus_box" = "$minus_box" ] \
    || fail "the Identities footer's + is $plus_box and its − is $minus_box — a bordered
       button is as tall as its label, and the glyphs are meant to be held to
       one box so that both come out the same"
awk -v box="$plus_box" 'BEGIN { split(box, d, "x"); exit !(d[1] >= 40 && d[2] >= 24) }' \
    || fail "the Identities footer's buttons are $plus_box, under the 40x24 a 16pt glyph
       box gives them — which is the size of the Done they were measured against"
echo "window-check: the Identities footer's + and − are both $plus_box"

# **What `−` says is read, where it was only printed.** The footer read
# above has carried `minusSays` since this window was first driven and
# nothing has ever asked anything of it — which is the shape the Advanced
# segment and the editors' scroll areas each had, a number printed under a
# word nobody checked. The verb is the whole of that button: "Delete this
# identity" over a row in the list, "Discard this identity" over one never
# saved, and a build that said Delete over a draft would have printed it
# and passed. Pulled out with `/usr/bin/sed` by path, and required
# non-empty before it is compared, since an extraction that quietly found
# nothing leaves two empty strings agreeing with each other.
ident_says=$(printf '%s' "$ident_window" | /usr/bin/sed -n 's/.*minusSays=\[\([^]]*\)\].*/\1/p')
[ -n "$ident_says" ] \
    || fail "what the Identities − says could not be pulled out of: $ident_window"
ident_verb=${ident_says%% *}
[ "$ident_verb" = "Delete" ] \
    || fail "− says \"$ident_says\" with no draft in this window, where the list holds the
       one seeded identity and deleting it is what that button would do"

# **The `+` is clicked, which this block never did.**
# `IdentitiesModel.lessVerb` holds the button and the ⌫ hint beside it to
# one string precisely so that the two cannot come to disagree — and the
# other half of what it decides, what both say over a row never saved,
# needs a draft to exist. That was left to a drive by hand for want of a
# way to make one, and written down as such; the Snippets block below,
# built a day later out of this very footer's lessons, clicks its own `+`
# with System Events. So the way was there all along and this had simply
# not borrowed it. The click is also the only thing in either block saying
# `+` makes anything at all: a button standing live and doing nothing is
# the shape of defect both of them exist for.
#
# **The verb is taken off the button, never written out twice.** The read
# above has Delete; this one must say Discard, the hint must start with
# whatever the button itself said, and the two verbs must differ. So a
# build whose draft said Delete fails on the verb, one whose hint drifted
# fails on the disagreement, and one where the click landed on nothing
# fails because the verb it finds is still the other one.
#
# **There is deliberately no third assertion that the two verbs differ.**
# It was written and taken out: with "Delete before" and "Discard after"
# both pinned above it, "they differ" is true by arithmetic and could
# never fire whatever the app did — a check that cannot fail, which is
# the thing this suite sweeps for. The pair of literals is the reading;
# restating it would only look like more evidence.
read -r -d '' IDENTITIES_DRAFT <<'APPLESCRIPT'
tell application "System Events" to tell process "Shellhand"
	set g to UI element 1 of (first window whose title is "Identities")
	set made to "NO-PLUS"
	repeat with i from 1 to (count of UI elements of g)
		set b to UI element i of g
		if (role of b as text) is "AXButton" then
			set says to ""
			try
				set says to value of attribute "AXHelp" of b as text
			end try
			if says is "New identity" then
				click b
				set made to "clicked"
				exit repeat
			end if
		end if
	end repeat
	if made is "NO-PLUS" then return "NO-PLUS"
	delay 1
	set lessSays to "none"
	set lessLive to "?"
	set hinted to "NO-HINT"
	repeat with i from 1 to (count of UI elements of g)
		set b to UI element i of g
		set what to (role of b as text)
		if what is "AXButton" then
			set says to ""
			try
				set says to value of attribute "AXHelp" of b as text
			end try
			if says ends with "this identity" then
				set lessSays to says
				set lessLive to (enabled of b as text)
			end if
		else if what is "AXStaticText" then
			set v to value of b
			if v is not missing value then
				if (v as text) contains "⌫" then set hinted to (v as text)
			end if
		else
			-- One level down and no further, for the reason the Snippets
			-- block gives: the hint is a `Text` in the same `HStack` as
			-- the buttons, which SwiftUI flattens into `g` the way it
			-- flattens them, but a group it chose to keep would hide it.
			-- A recursive search is no answer -- `entire contents` does
			-- not resolve `role of` at all, and finds nothing in silence.
			try
				repeat with inner in UI elements of b
					if (role of inner as text) is "AXStaticText" then
						set v to value of inner
						if v is not missing value then
							if (v as text) contains "⌫" then set hinted to (v as text)
						end if
					end if
				end repeat
			end try
		end if
	end repeat
	return "DRAFT minusSays=[" & lessSays & "] minusLive=" & lessLive & " hint=[" & hinted & "]"
end tell
APPLESCRIPT
raise
ident_draft=$(osascript -e "$IDENTITIES_DRAFT" 2>&1)
case "$ident_draft" in
    DRAFT*) ;;
    NO-PLUS) fail "the Identities footer's + could not be found to click, where the read
       above had just measured it" ;;
    *) fail "the Identities draft could not be read at all: ${ident_draft:-nothing}" ;;
esac
echo "window-check: Identities — $ident_draft"
case "$ident_draft" in
    *"minusLive=true"*) ;;
    *) fail "the + made no draft, or left − greyed with something to discard: $ident_draft" ;;
esac
case "$ident_draft" in
    *"hint=[NO-HINT]"*) fail "the Identities footer names no ⌫ key beside a draft, where it
       is the one key in this window no menu carries: $ident_draft" ;;
esac
draft_says=$(printf '%s' "$ident_draft" | /usr/bin/sed -n 's/.*minusSays=\[\([^]]*\)\].*/\1/p')
draft_hint=$(printf '%s' "$ident_draft" | /usr/bin/sed -n 's/.*hint=\[\([^]]*\)\].*/\1/p')
[ -n "$draft_says" ] && [ -n "$draft_hint" ] \
    || fail "the − and its key hint could not be pulled out of: $ident_draft"
draft_verb=${draft_says%% *}
[ "$draft_verb" = "Discard" ] \
    || fail "− says \"$draft_says\" where the + should have left a draft in the list, and a
       draft is discarded rather than deleted — so either the click landed on
       nothing or the button says one thing of a draft and of a saved identity
       alike"
case "$draft_hint" in
    "$draft_verb"*) ;;
    *) fail "the footer's − says \"$draft_says\" and its key hint says \"$draft_hint\" — one
       verb feeds both, so these cannot disagree unless something has come apart" ;;
esac
echo "window-check: + makes a draft, − said $ident_verb before it and says $draft_verb of it, and the hint agrees — $draft_hint"

# Asked again it comes forward rather than opening a second one, and the menu
# item stays live while it is the window in front — `front()` needs no store,
# where `AppActions` is nil whenever the host window is not key, this window
# included. That liveness is the premise for the click below landing at all:
# greyed, it would do nothing and one window would be the right answer for
# the wrong reason.
#
# Then it is closed, because everything after this reads `front window` and
# would otherwise measure this one — the editors' block resizes it to
# 1220x1000 first of all.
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
# Raised again, as every menu read here is: this one reads File with
# **Identities** key, which is the state the assertion is about, and `raise`
# fronts the process without changing which of its windows that is.
raise
ident_again=$(osascript -e "$IDENTITIES_AGAIN" 2>&1)
case "$ident_again" in
    AGAIN*) ;;
    ITEM-DEAD*) fail "File ▸ Identities… greyed out while Identities was the window in front,
       so nothing below was asked: $ident_again" ;;
    *) fail "asking for Identities a second time could not be read: ${ident_again:-nothing}" ;;
esac
echo "window-check: Identities — $ident_again"
case "$ident_again" in
    *"identities=1 "*) ;;
    *) fail "asking for Identities twice gave more than one window: $ident_again" ;;
esac
case "$ident_again" in
    *"afterClose=0 left=1 "*) ;;
    *) fail "closing Identities did not leave the host window alone: $ident_again" ;;
esac
case "$ident_again" in
    *"front=[Identities]") fail "closing Identities left it in front: $ident_again" ;;
esac
kill -0 "$window_pid" 2>/dev/null \
    || fail "the app died opening or closing Identities: $ident_window / $ident_again"
echo "window-check: Identities opens once, and closing it leaves the host window in front"

# **And the draft went nowhere.** `IdentitiesModel.flush()` runs on the way
# out and returns early on a record `Validation.problem` refuses — an
# identity with no name is refused for exactly that reason — so one nobody
# typed into is dropped rather than written. Nothing had ever said so. The
# count is the seeded identity's own 1, required exactly and never merely
# "not 2", which an error message from a store without the table satisfies.
sleep 1.5
ident_rows=$(sqlite3 "$db" 'select count(*) from identities' 2>&1)
[ "$ident_rows" = "1" ] \
    || fail "the identities table answers \"$ident_rows\" where it should answer 1 — the
       draft the + made was written to the store with nothing ever typed into it"
echo "window-check: the abandoned identity draft was not written"

# --- closing inside the debounce writes what was typed --------------------
#
# **The one arm of either manager window that stayed a drive by hand**, and
# the 500ms debounce is why: `flush()` cancels `pendingSave` and writes now,
# where the pending task is `[weak self]` behind a `guard let self`, so a
# window that closes and releases its model drops whatever was waiting.
# Focus, type and close have to happen in one process, or the timer writes
# the record by itself and this arm passes over nothing.
#
# **It is also the premise the arm above was missing.** "The abandoned draft
# was not written" is a count of 1, which a `+` that made no draft at all
# satisfies, and so does a flush that never runs. This types into the same
# draft, closes the same way, and requires the name to be in the store — so
# the 1 above means dropped, rather than nothing having happened.
#
# **The gap is measured from the last character and printed either way**,
# because the whole claim rests on it being inside the 500ms: over that and
# the timer could have written the record, so it fails rather than passing
# for the wrong reason. It reads about 100ms here. Walking the list for the
# typed name in place of reading the field cost 256ms of that budget,
# measured, and says nothing the store does not — a name that reaches the
# store reached the model.
read -r -d '' IDENTITIES_FLUSH <<'APPLESCRIPT'
use framework "Foundation"
use scripting additions

-- `current date` is whole seconds and `NSDate's date()` will not parse here,
-- AppleScript reading `date` as its own keyword. Uptime takes the coercion.
on upMs()
	return (current application's NSProcessInfo's processInfo()'s systemUptime) as real
end upMs

tell application "System Events" to tell process "Shellhand"
	set live to "?"
	try
		set live to enabled of menu item "Identities…" of menu 1 of menu bar item "File" of menu bar 1 as text
	end try
	if live is not "true" then return "ITEM-DEAD " & live
	click menu item "Identities…" of menu 1 of menu bar item "File" of menu bar 1
	delay 1.2
	set w to first window whose title is "Identities"
	set g to UI element 1 of w
	set made to "NO-PLUS"
	repeat with i from 1 to (count of UI elements of g)
		set b to UI element i of g
		try
			if (value of attribute "AXHelp" of b as text) is "New identity" then
				click b
				set made to "clicked"
				exit repeat
			end if
		end try
	end repeat
	if made is "NO-PLUS" then return "NO-PLUS"
	delay 1
	-- The form is the last group in the split group: the list is the first and
	-- the splitter sits between them, so this survives an index shift.
	set sp to UI element 1 of g
	set far to missing value
	repeat with i from 1 to (count of UI elements of sp)
		set cand to UI element i of sp
		try
			if (role of cand as text) is "AXGroup" then set far to cand
		end try
	end repeat
	if far is missing value then return "NO-FORM-SIDE"
	set formG to UI element 1 of (UI element 1 of far)
	set fld to missing value
	set hit to false
	repeat with i from 1 to (count of UI elements of formG)
		set kid to UI element i of formG
		set r to ""
		try
			set r to role of kid as text
		end try
		if r is "AXStaticText" then
			try
				if (value of kid as text) is "Name" then set hit to true
			end try
		else if r is "AXTextField" then
			if hit then
				set fld to kid
				exit repeat
			end if
		end if
	end repeat
	if fld is missing value then return "NO-NAME-FIELD"
	-- Typed, never `set value`, which writes the NSTextField and leaves the
	-- binding holding the old one.
	set focused of fld to true
	delay 0.4
	keystroke "halfTyped"
	set t0 to my upMs()
	set took to ""
	try
		set took to value of fld as text
	end try
	if took is not "halfTyped" then return "TYPED-NOTHING [" & took & "]"
	-- Its own close button, the only path to `windowWillClose`.
	set shut to "NO-CLOSE-BUTTON"
	repeat with i from 1 to (count of UI elements of w)
		set b to UI element i of w
		try
			if (description of b as text) is "close button" then
				click b
				set shut to "clicked"
				exit repeat
			end if
		end try
	end repeat
	if shut is not "clicked" then return "NO-CLOSE-BUTTON"
	set t1 to my upMs()
	return "FLUSH typed=[" & took & "] gapMs=" & (((t1 - t0) * 1000) as integer)
end tell
APPLESCRIPT

raise
ident_flush=$(osascript -e "$IDENTITIES_FLUSH" 2>&1)
case "$ident_flush" in
    ITEM-DEAD*) fail "File ▸ Identities… would not reopen for the flush: $ident_flush" ;;
    NO-PLUS*) fail "the Identities footer has no + to make a draft with" ;;
    NO-FORM-SIDE*) fail "the Identities window has no form beside its list, so the Name field cannot be found" ;;
    NO-NAME-FIELD*) fail "the Identities form has no field after its Name label" ;;
    TYPED-NOTHING*) fail "the name typed with real key events never reached the field, so what a close
       writes could not be read here: $ident_flush" ;;
    NO-CLOSE-BUTTON*) fail "the Identities window has no close button, which is the only path to
       windowWillClose and so the only path to the flush" ;;
    FLUSH*) ;;
    *) fail "could not drive the flush on close: $ident_flush" ;;
esac
flush_gap=${ident_flush##*gapMs=}
[ "$flush_gap" -lt 500 ] 2>/dev/null \
    || fail "the close landed ${flush_gap}ms after the last character, outside the 500ms debounce
       — so the timer could have written the record and this arm proves nothing"
sleep 1.5
flush_rows=$(sqlite3 "$db" "select count(*) from identities where name = 'halfTyped'" 2>&1)
[ "$flush_rows" = "1" ] \
    || fail "the identities table answers \"$flush_rows\" rows named halfTyped where it should
       answer 1 — a name typed and the window closed ${flush_gap}ms later was lost"
echo "window-check: closing inside the debounce wrote the half-typed name — $ident_flush"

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
tell application "System Events" to tell process "Shellhand"
	click menu item "Snippets…" of menu 1 of menu bar item "File" of menu bar 1
	set howMany to 0
	repeat 12 times
		delay 0.25
		set howMany to count of (every window whose title is "Snippets")
		if howMany > 0 then exit repeat
	end repeat
	if howMany is 0 then return "NO-WINDOW"
	set g to UI element 1 of (first window whose title is "Snippets")
	set plusBox to ""
	set lessBox to ""
	repeat with i from 1 to (count of UI elements of g)
		set b to UI element i of g
		if (role of b as text) is "AXButton" then
			set says to ""
			try
				set says to value of attribute "AXHelp" of b as text
			end try
			if says is "New snippet" then
				set {bw, bh} to size of b
				set plusBox to (bw as text) & "x" & (bh as text)
			else if says ends with "this snippet" then
				set {bw, bh} to size of b
				set lessBox to (bw as text) & "x" & (bh as text)
			end if
		end if
	end repeat
	if plusBox is "" or lessBox is "" then return "NO-FOOTER plus=[" & plusBox & "] minus=[" & lessBox & "]"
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
awk -v box="$snip_plus" 'BEGIN { split(box, d, "x"); exit !(d[1] >= 40 && d[2] >= 24) }' \
    || fail "the Snippets footer's buttons are $snip_plus, under the 40x24 a 16pt glyph box
       gives them — which is the size of the Done they were measured against"
echo "window-check: the Snippets footer's + and − are both $snip_plus"

# **The `+` makes a row, and that changes the `−`'s word.** This is the one
# thing the Identities block does not do, and the reason it does not is that
# the two titles `lessVerb` keeps together — "Discard this snippet" over a
# row never saved, "Delete this snippet" over one in the list — need a draft
# to exist, which was left to the drive by hand for want of a way to make
# one. Clicking a button is a thing System Events can do; the close button
# below is clicked this way already. So `+` proves it makes something rather
# than standing live and doing nothing, which is the whole failure this
# block is modelled on, and `−` is read again for its other verb.
#
# **The ⌫ hint is read for the same verb.** The button and the hint beside it
# are one string in the source precisely so that they cannot come to
# disagree, and nothing on screen had ever said that they do not. The verb is
# taken off the button and the hint is required to start with it, so a build
# that said Delete over a draft fails the first assertion and one whose hint
# drifted fails the second — neither of them reading a literal back to
# itself.
read -r -d '' SNIPPETS_DRAFT <<'APPLESCRIPT'
tell application "System Events" to tell process "Shellhand"
	set g to UI element 1 of (first window whose title is "Snippets")
	set made to "NO-PLUS"
	repeat with i from 1 to (count of UI elements of g)
		set b to UI element i of g
		if (role of b as text) is "AXButton" then
			set says to ""
			try
				set says to value of attribute "AXHelp" of b as text
			end try
			if says is "New snippet" then
				click b
				set made to "clicked"
				exit repeat
			end if
		end if
	end repeat
	if made is "NO-PLUS" then return "NO-PLUS"
	delay 1
	set lessSays to "none"
	set lessLive to "?"
	set hinted to "NO-HINT"
	repeat with i from 1 to (count of UI elements of g)
		set b to UI element i of g
		set what to (role of b as text)
		if what is "AXButton" then
			set says to ""
			try
				set says to value of attribute "AXHelp" of b as text
			end try
			if says ends with "this snippet" then
				set lessSays to says
				set lessLive to (enabled of b as text)
			end if
		else if what is "AXStaticText" then
			set v to value of b
			if v is not missing value then
				if (v as text) contains "⌫" then set hinted to (v as text)
			end if
		else
			-- The hint is a `Text` in the same `HStack` as the two buttons,
			-- which SwiftUI flattens into `g` the way it flattens them --
			-- but a group it chose to keep would hide it, and a read that
			-- failed against a correct build is worse than a walk costing
			-- one level. One level down is where it can be and no further,
			-- so this stays a loop over `UI elements` rather than becoming
			-- the recursive search that does not resolve `role of` at all.
			try
				repeat with inner in UI elements of b
					if (role of inner as text) is "AXStaticText" then
						set v to value of inner
						if v is not missing value then
							if (v as text) contains "⌫" then set hinted to (v as text)
						end if
					end if
				end repeat
			end try
		end if
	end repeat
	return "DRAFT minusSays=[" & lessSays & "] minusLive=" & lessLive & " hint=[" & hinted & "]"
end tell
APPLESCRIPT
raise
snip_draft=$(osascript -e "$SNIPPETS_DRAFT" 2>&1)
case "$snip_draft" in
    DRAFT*) ;;
    NO-PLUS) fail "the Snippets footer's + could not be found to click, where the read above
       had just measured it" ;;
    *) fail "the Snippets draft could not be read at all: ${snip_draft:-nothing}" ;;
esac
echo "window-check: Snippets — $snip_draft"
case "$snip_draft" in
    *"minusLive=true"*) ;;
    *) fail "the + made no draft, or left − greyed with something to discard: $snip_draft" ;;
esac
case "$snip_draft" in
    *"hint=[NO-HINT]"*) fail "the Snippets footer names no ⌫ key beside a draft: $snip_draft" ;;
esac
# Pulled out with `/usr/bin/sed` by path, and never with a `${x#*…[}` of
# bash's own: an unmatched `[` in a parameter-expansion pattern is a bracket
# expression nobody closed, which dies outright in zsh and is literal only by
# bash's good grace. Both are required to come back non-empty before they are
# compared, since an extraction that quietly found nothing would leave two
# empty strings agreeing with each other.
snip_says=$(printf '%s' "$snip_draft" | /usr/bin/sed -n 's/.*minusSays=\[\([^]]*\)\].*/\1/p')
snip_hint=$(printf '%s' "$snip_draft" | /usr/bin/sed -n 's/.*hint=\[\([^]]*\)\].*/\1/p')
[ -n "$snip_says" ] && [ -n "$snip_hint" ] \
    || fail "the − and its key hint could not be pulled out of: $snip_draft"
snip_verb=${snip_says%% *}
[ "$snip_verb" = "Discard" ] \
    || fail "− says \"$snip_says\" over a draft, where discarding one is not deleting it and
       the button is meant to say which of the two it would do"
case "$snip_hint" in
    "$snip_verb"*) ;;
    *) fail "the footer's − says \"$snip_says\" and its key hint says \"$snip_hint\" — one verb
       feeds both, so these cannot disagree unless something has come apart" ;;
esac
echo "window-check: + makes a draft, − says $snip_verb of it, and the hint agrees — $snip_hint"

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

# **A draft nobody typed into is dropped rather than written**, and the close
# above has just had its chance to get that wrong: the `+` made one, nothing
# was typed into it, and `windowWillClose` flushed on the way out. A written
# one leaves "New snippet" in somebody's list for ever, which is the whole of
# why `Snippets.abandoned` is a rule and not a comment.
#
# The read doubles as the one thing here that says the **v16 migration ran**,
# the way the identities table says v11 did: a store with no such table
# answers with an error rather than a number, so the count is required to be
# exactly `0` — never merely "not 1", which an error message satisfies.
sleep 1.5
snip_rows=$(sqlite3 "$db" 'select count(*) from snippets' 2>&1)
[ "$snip_rows" = "0" ] \
    || fail "the snippets table answers \"$snip_rows\" where it should answer 0 — either the
       v16 migration did not run, or the draft the + made was written to the store
       with nothing ever typed into it"
echo "window-check: the store has a snippets table, and the abandoned draft was not written"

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
# The window is made tall first. A sheet is capped at the room below the
# toolbar less a margin, so at the window's default height both editors are
# cut and the command's box gives way **by design** — which would read here
# as a form that scrolls.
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
on clickSegment(sheetEl, wanted)
	tell application "System Events"
		repeat with top in UI elements of sheetEl
			try
				repeat with el in UI elements of top
					if role of el is "AXRadioGroup" then
						repeat with seg in UI elements of el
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
					end if
				end repeat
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
on fitOf(sheetEl)
	set formWide to -1
	set formHeight to -1
	set formScrolls to false
	set formShort to 0
	set panes to ""
	tell application "System Events"
		repeat with top in UI elements of sheetEl
			try
				repeat with el in UI elements of top
					if role of el is "AXScrollArea" then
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
										-- **How short, in one pass.** The
										-- thumb is to the bar as what is in
										-- sight is to the whole, so the
										-- content is the area over that
										-- fraction and the shortfall is the
										-- rest. Reported because a check
										-- that only says "too short" costs a
										-- second run of this whole script to
										-- find out by how much, and this
										-- script takes the screen.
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
					end if
				end repeat
			end try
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
		click menu item "EDITOR_ITEM" of menu 1 of menu bar item "Host" of menu bar 1
		delay 1.6
		set sheetEl to my sheetOf(front window)
		if sheetEl is missing value then return "NO-SHEET"
		set {sw, sh} to size of sheetEl
		set generalFit to my fitOf(sheetEl)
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
		set tabName to my clickSegment(sheetEl, "Advanced")
		if tabName is missing value then return "NO-ADVANCED-TAB"
		if tabName is "SEGMENT-NOT-TAKEN" then return "ADVANCED-NOT-TAKEN"
		delay 0.9
		set sheetEl to my sheetOf(front window)
		if sheetEl is missing value then return "NO-SHEET-AFTER-TAB"
		set advancedFit to my fitOf(sheetEl)
		if advancedFit is "" then return "NO-READING-ADVANCED"
		if advancedFit is "NO-SIZE" then return "NO-SIZE-ADVANCED"
		set said to "" & (sh as integer) & "pt — General" & generalFit
		set said to said & ", " & tabName & advancedFit
		key code 53
		delay 0.9
		-- Whether the Escape above actually dismissed it. A sheet left
		-- open is not this check's business, but it is the next check's,
		-- and a reading that says so beats one that does not. It has not
		-- fired yet; it is here so that "no group" below can be told from
		-- "this editor would not close".
		try
			if (count of sheets of front window) > 0 then set said to said & " SHEET-LEFT-OPEN"
		end try
		return said
	end tell
end tell
APPLESCRIPT

# A host is still the one the pane selected above.
raise
host_fit=$(osascript -e "${FIT//EDITOR_ITEM/Edit Host…}" 2>&1)
case "$host_fit" in
    NO-SHEET*) fail "the host editor did not open: $host_fit" ;;
    NO-ADVANCED-TAB*) fail "the host editor has no segment reading \"Advanced\" — so this tab has never been measured: $host_fit" ;;
    ADVANCED-NOT-TAKEN*) fail "the host editor's Advanced segment was clicked and did not take, so what follows would measure General twice" ;;
    NO-READING*) fail "one of the host editor's tabs gave no scroll area to read: $host_fit" ;;
    NO-SIZE*) fail "a scroll area in the host editor would not give its size, so which one is the form cannot be told: $host_fit" ;;
    *SCROLLS*) fail "the host editor's form scrolls — it is too short for what it holds: $host_fit" ;;
    # A form read on **each** tab, and the command's pane beside it.
    # Matching "fits" twice anywhere would pass on one tab read twice,
    # which is the mistake the Advanced segment made here for a year. And
    # the pane is named on both because a form that lost it would fit more
    # easily, not less: with the pane gone the form would be the sheet's
    # whole width and fit whatever it held, so a pane gone missing has to
    # fail rather than pass twice over.
    *form*fits*pane*form*fits*pane*) ;;
    *) fail "could not read whether the host editor fits: $host_fit" ;;
esac
echo "window-check: the host editor's form fits on both tabs, the command's pane beside it — $host_fit"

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
group_fit=$(osascript -e "${FIT//EDITOR_ITEM/Edit Group…}" 2>&1)
case "$group_fit" in
    NO-SHEET*) fail "the group editor did not open: $group_fit" ;;
    NO-ADVANCED-TAB*) fail "the group editor has no segment reading \"Advanced\" — so this tab has never been measured: $group_fit" ;;
    ADVANCED-NOT-TAKEN*) fail "the group editor's Advanced segment was clicked and did not take, so what follows would measure General twice" ;;
    NO-READING*) fail "one of the group editor's tabs gave no scroll area to read: $group_fit" ;;
    NO-SIZE*) fail "a scroll area in the group editor would not give its size, so which one is the form cannot be told: $group_fit" ;;
    *SCROLLS*) fail "the group editor's form scrolls — it is too short for what it holds: $group_fit" ;;
    # Both tabs again. It drew no command along its foot, so no box.
    *form*fits*form*fits*) ;;
    *) fail "could not read whether the group editor fits: $group_fit" ;;
esac
echo "window-check: the group editor's form fits on both tabs — $group_fit"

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
    *"at 757pt"*) ;;
    *) fail "Settings did not open at 757pt, its tallest pane's height: ${settings_pane%% |*}" ;;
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
echo "window-check: Settings opens at 757pt and its sidebar arrows to the SFTP pane — ${settings_pane%% |*}"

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

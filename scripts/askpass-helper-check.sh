#!/bin/bash
# Does the app actually work as ssh's askpass helper?
#
# The suite holds which prompt is a question and what a connection carries;
# what it cannot hold is the app **being** the helper — a SwiftUI `@main`
# answering on stdout and exiting out of `init()` before any window exists.
# That is the riskiest unproven part of the SFTP password path, and it is
# cheap to check by hand.
#
# **It exits non-zero when a check fails, and until 2026-12-06 it did not.**
# Every assertion here was an `if`/`else` that printed a tick or a cross and
# the script ran on, so its last line decided the status and that line was a
# `pgrep` with an `|| echo` after it: a cross on the stored-password answer —
# the one thing this exists to prove — exited 0 and read as a pass to
# anything that ran it, while `CLAUDE.md` said this script *proves* the
# helper works. Found sweeping for checks that cannot fail, after
# `window-check.sh`'s window-tabs check turned out to pass on silence.
# → docs/notes/driving.md#passing-on-silence
#
# The item goes under a service of this run's own with `-A`, so the keychain
# does not stop to ask whether this binary may read what `security` wrote.
# Removed again at the end, whatever happens.
set -uo pipefail
app=${SHELLHAND_APP:-$(cd "$(dirname "$0")/.." && pwd)/build/Build/Products/Debug/Shellhand.app}
binary="$app/Contents/MacOS/Shellhand"
[ -x "$binary" ] || { echo "no build at $app — build the Debug scheme first"; exit 1; }
svc="Shellhand helper check $$"
id="identity-$$"
pw="correct-horse-battery-staple"
errfile="${TMPDIR:-/tmp}/shellhand-askpass-check-$$.err"

cleanup() {
    security delete-generic-password -s "$svc" -a "$id" >/dev/null 2>&1
    rm -f "$errfile"
}
trap cleanup EXIT

checks=0
failures=0
good() { checks=$((checks + 1)); printf '   %s ✓\n' "$1"; }
bad()  { checks=$((checks + 1)); failures=$((failures + 1)); printf '   %s ✗\n' "$1"; }

security add-generic-password -s "$svc" -a "$id" -w "$pw" -A -U >/dev/null 2>&1 \
    || { echo "could not put a password in the keychain"; exit 1; }
echo "put a password under a service of this run's own"

# The machine on the way, as the app hands it over: who logs in, the name, the
# address and where its password is kept, tab-separated. Ids, never a password.
stops=$(printf 'cuonggt\t10.0.9.2\t10.0.9.2\t%s' "$id")
nothing=$(printf 'cuonggt\t10.0.9.2\t10.0.9.2\tnobody-%s' "$$")

# Each of the three is kept apart, because which stream an answer came out of
# is the point: ssh reads the helper's **stdout** and takes whatever it finds
# there, so a complaint written to stdout would be handed over as a password.
asked=""
askStatus=0
askSaid=""
ask() { # ask <stops> <prompt>
    asked=$(SHELLHAND_ASKPASS_STOPS="$1" SHELLHAND_KEYCHAIN_SERVICE="$svc" \
        /usr/bin/perl -e 'alarm 20; exec @ARGV' "$binary" "$2" 2>"$errfile")
    askStatus=$?
    askSaid=$(<"$errfile")
    : > "$errfile"
    printf '   exit %s\n' "$askStatus" >&2
    [ -n "$askSaid" ] && printf '   stderr: %s\n' "$askSaid" >&2
    return 0
}

echo "— a password prompt —"
ask "$stops" "cuonggt@10.0.9.2's password: "
if [ "$asked" = "$pw" ]; then good "answered with the stored password"
else bad "said '$asked', where the stored password was wanted"; fi
if [ "$askStatus" -eq 0 ]; then good "and exited 0, which is what ssh takes an answer from"
else bad "but exited $askStatus, so ssh would have thrown the answer away"; fi

echo "— ssh's question about a new host key —"
ask "$stops" "Are you sure you want to continue connecting (yes/no/[fingerprint])? "
if [ "$asked" = "no" ]; then good "answered no — nobody can read a fingerprint in a window with no terminal"
else bad "said '$asked', where no was wanted"; fi
# **Not the password**, which is the trap the cut-era code recorded: answered
# with it, ssh asked again several hundred times a second and the connection
# never ended. Worth its own line, since "no" above could only fail by
# accident and this could fail by regression.
if [ "$asked" != "$pw" ]; then good "and did not hand the password to a question"
else bad "handed the stored password over as the answer to a question"; fi

echo "— an account with nothing stored —"
ask "$nothing" "cuonggt@10.0.9.2's password: "
# `Askpass.complain` writes to stderr and exits 1, so all three are pinned:
# nothing on stdout, a non-zero status, and a word about why. The first is
# the one that matters — stdout holding anything at all would be offered to
# ssh as the password for a machine this Mac has nothing for.
if [ -z "$asked" ]; then good "put nothing on stdout"
else bad "put '$asked' on stdout, which ssh would have taken as a password"; fi
if [ "$askStatus" -ne 0 ]; then good "and exited non-zero"
else bad "and exited 0, which tells ssh an empty password"; fi
case "$askSaid" in
    *"shellhand askpass"*) good "and said on stderr why it could not answer" ;;
    *) bad "said nothing on stderr about why: '$askSaid'" ;;
esac

echo "— and no window was opened —"
sleep 1
# **Matched on the binary this run drove**, not on a path with `Debug` in it:
# `SHELLHAND_APP` overrides the path three lines from the top of this script,
# so a hardcoded pattern looked for a process that was never started and
# reported success. Absence read as a pass, the same shape as the rest of
# this file's 2026-12-06 sweep.
left=$(pgrep -lf "$binary" 2>/dev/null)
if [ -z "$left" ]; then good "nothing left running"
else bad "a copy is still running: $left"; fi

# **The arm that proves this script can fail.** Set it and the run must end
# non-zero with one more failure than it found: without it, nothing here has
# ever been seen to report one, which is the whole reason this file was
# rewritten.
if [ -n "${SHELLHAND_HELPER_CHECK_MUST_FAIL:-}" ]; then
    bad "deliberate failure, SHELLHAND_HELPER_CHECK_MUST_FAIL is set"
fi

if [ "$failures" -gt 0 ]; then
    printf 'askpass-helper-check: FAILED — %s of %s checks\n' "$failures" "$checks"
    exit 1
fi
printf 'askpass-helper-check: passed — all %s checks\n' "$checks"

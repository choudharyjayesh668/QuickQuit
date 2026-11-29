#!/bin/bash
# End-to-end test for "Also close Finder windows". Compiles the real Sources/FinderWindows.swift
# and runs it against the real Finder. It never presses Control+Shift+Q, so no app is asked to quit.
# It closes every Finder window, then reopens the folders that were open.
# Not part of `bun run test`; run it with `bun run test:finder`. Your terminal needs permission
# to control Finder (System Settings → Privacy & Security → Automation).
set -euo pipefail
cd "$(dirname "$0")/.."

BUILD_DIR="${QUICKQUIT_BUILD_DIR:-build}/finder-e2e"
DOMAIN=QuickQuitFinderE2E # an unbundled binary keeps its preferences under its own file name
PROBE="$(mktemp -d)"      # a folder this test opens, so there is always a window to close
open_before=""

limit() { perl -e 'alarm 30; exec @ARGV' "$@"; } # no step may hang the run
count() { limit osascript -e 'tell application "Finder" to count windows'; }
fail() { echo "FAIL  $1"; exit 1; }
restore() {
    while IFS= read -r url; do
        if [ -n "$url" ]; then open "$url"; fi
    done <<<"$open_before"
    defaults delete "$DOMAIN" 2>/dev/null || true
    rmdir "$PROBE" 2>/dev/null || true
}
trap restore EXIT

if [ "$(count)" != 0 ]; then
    # One event that returns file URLs separated by ", ". Stop before closing anything if it fails.
    urls="$(limit osascript -e 'tell application "Finder" to get URL of target of every Finder window')" \
        || fail "could not record the open Finder windows, so none were closed"
    open_before="${urls//, file:/$'\n'file:}"
fi

mkdir -p "$BUILD_DIR"
echo 'FinderWindows.closeIfEnabled()' > "$BUILD_DIR/main.swift"
# shellcheck disable=SC2086  # SWIFTFLAGS is intentionally split into words
swiftc -swift-version 6 ${SWIFTFLAGS:-} Sources/FinderWindows.swift "$BUILD_DIR/main.swift" \
    -o "$BUILD_DIR/$DOMAIN"

open "$PROBE"
for _ in $(seq 50); do
    before="$(count)"
    if [ "$before" -ge 1 ]; then break; fi
    sleep 0.2
done
[ "$before" -ge 1 ] || fail "the test folder never opened in Finder"
echo "ok    $before Finder window(s) open at the start"

defaults delete "$DOMAIN" 2>/dev/null || true
limit "$BUILD_DIR/$DOMAIN" || fail "setting off: the program did not exit cleanly"
[ "$(count)" = "$before" ] || fail "setting off (the default): windows went from $before to $(count)"
echo "ok    setting off (the default): all $before window(s) stay open"

defaults write "$DOMAIN" CloseFinderWindows -bool true
limit "$BUILD_DIR/$DOMAIN" || fail "setting on: the program did not exit cleanly"
[ "$(count)" = 0 ] || fail "setting on: $(count) window(s) still open"
echo "ok    setting on: every Finder window is closed"
pgrep -x Finder >/dev/null || fail "Finder is no longer running"
echo "ok    Finder itself is still running"

limit "$BUILD_DIR/$DOMAIN" || fail "setting on, no windows open: the program did not exit cleanly"
echo "ok    setting on with no windows open: nothing to do, exits cleanly"

echo
echo "All Finder window tests passed"

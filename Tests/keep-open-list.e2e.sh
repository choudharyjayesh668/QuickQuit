#!/bin/bash
# End-to-end test for the Keep apps open list (issue #20). Builds the real QuickQuit.app, runs a
# copy under a test bundle ID (so an installed QuickQuit keeps running), opens its Settings window
# and reads the list through the accessibility API. It never presses Control+Shift+Q.
# Checks that the list shows an app inside a vendor subfolder, and a menu bar (LSUIElement) app
# that is not running, that an app installed while the window is open appears when the window
# comes back to the front without closing it, and that a minimized window is restored (not
# duplicated) when the app is reopened from the Dock.
# Not part of `bun run test`; run it with `bun run test:keep-open`. Your terminal needs
# Accessibility permission (System Settings → Privacy & Security → Accessibility).
# Writes a log and a screenshot to build/keep-open-e2e/.
set -euo pipefail
cd "$(dirname "$0")/.."

OUT="${QUICKQUIT_BUILD_DIR:-build}/keep-open-e2e"
ID=local.quickquit.QuickQuitE2E
APP="$OUT/QuickQuit E2E.app"
VENDOR="$HOME/Applications/QuickQuit E2E Vendor" # a subfolder, like /Applications/Adobe After Effects 2025/
LATE="$HOME/Applications/QuickQuit E2E Late.app"
made_home_apps=false

limit() { perl -e 'alarm 30; exec @ARGV' "$@"; } # no step may hang the run
log() { echo "$1" | tee -a "$OUT/report.txt"; }
fail() { log "FAIL  $1"; exit 1; }
cleanup() {
    pkill -f "$APP/Contents/MacOS/QuickQuit" 2>/dev/null || true
    for _ in $(seq 50); do # wait for it to exit, or it writes its preferences back
        if ! pgrep -f "$APP/Contents/MacOS/QuickQuit" >/dev/null; then break; fi
        sleep 0.2
    done
    rm -rf "$VENDOR" "$LATE"
    if $made_home_apps; then rmdir "$HOME/Applications" 2>/dev/null || true; fi
    defaults delete "$ID" 2>/dev/null || true
    rm -f "$HOME/Library/Preferences/$ID.plist"
}
trap cleanup EXIT

# A fake app is just a bundle with an Info.plist; QuickQuit never launches it.
fake_app() { # path, bundle id, LSUIElement
    mkdir -p "$1/Contents"
    cat > "$1/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>CFBundleIdentifier</key><string>$2</string>
    <key>CFBundleName</key><string>$(basename "$1" .app)</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>LSUIElement</key><$3/>
</dict></plist>
PLIST
}

# The bundle IDs in the list, one per line: each checkbox's tooltip is its app's bundle ID.
listed() {
    limit osascript -e "tell application \"System Events\" to tell (first process whose bundle identifier is \"$ID\")
        set ids to help of every checkbox of scroll area 1 of group 1 of window \"QuickQuit\"
        set AppleScript's text item delimiters to linefeed
        return ids as text
    end tell"
}
wait_listed() { # bundle id: true once it appears, within 10 seconds
    for _ in $(seq 50); do
        if listed 2>/dev/null | grep -qx "$1"; then return 0; fi
        sleep 0.2
    done
    return 1
}

mkdir -p "$OUT"
: > "$OUT/report.txt"
log "QuickQuit keep-open list E2E, $(date '+%Y-%m-%d %H:%M:%S'), commit $(git rev-parse --short HEAD 2>/dev/null || echo none)"

QUICKQUIT_BUILD_DIR="$OUT" ./build.sh >/dev/null
rm -rf "$APP"
mv "$OUT/QuickQuit.app" "$APP"
plutil -replace CFBundleIdentifier -string "$ID" "$APP/Contents/Info.plist"
codesign --force --sign - "$APP" 2>/dev/null
defaults write "$ID" ShortcutErrorAlertShown -bool true # the installed copy holds the shortcut: no alert

[ -d "$HOME/Applications" ] || made_home_apps=true
rm -rf "$VENDOR" "$LATE"
fake_app "$VENDOR/QuickQuit E2E Nested.app" local.quickquit.e2e.nested true

open -n "$APP"
for _ in $(seq 50); do
    if pgrep -f "$APP/Contents/MacOS/QuickQuit" >/dev/null; then break; fi
    sleep 0.2
done
pgrep -f "$APP/Contents/MacOS/QuickQuit" >/dev/null || fail "the test copy of QuickQuit did not start"
sleep 1
open "$APP" # a second open is a Dock-icon click: it shows Settings
wait_listed com.apple.Safari || wait_listed com.apple.TextEdit || fail "the Settings window never listed any app"
log "ok    Settings window open, $(listed | wc -l | tr -d ' ') apps listed"

wait_listed local.quickquit.e2e.nested || fail "an app in a subfolder of ~/Applications is missing"
log "ok    an app inside a vendor subfolder is listed"
log "ok    a menu bar (LSUIElement) app that is not running is listed"

fake_app "$LATE" local.quickquit.e2e.late false
listed | grep -qx local.quickquit.e2e.late && fail "the late app was listed before the window came back to the front"
limit osascript -e 'tell application "Finder" to activate'
sleep 1
limit osascript -e "tell application id \"$ID\" to activate" # brings the same window back; it is not reopened
wait_listed local.quickquit.e2e.late || fail "an app installed while the window was open never appeared"
log "ok    an app installed while the window is open appears when the window comes back to the front"

# A Dock reopen with the window minimized must restore that window, not create a new one.
window_count() {
    limit osascript -e "tell application \"System Events\" to tell (first process whose bundle identifier is \"$ID\") to count every window"
}
is_minimized() {
    limit osascript -e "tell application \"System Events\" to tell (first process whose bundle identifier is \"$ID\") to get miniaturized of window \"QuickQuit\""
}
window_id() {
    limit osascript -e "tell application \"System Events\" to tell (first process whose bundle identifier is \"$ID\") to get id of window \"QuickQuit\""
}
read_state() { # prints "count id minimized", failing on a query error or an unexpected reply
    local count id mini
    count="$(window_count)" || fail "could not query the number of QuickQuit windows"
    [[ "$count" =~ ^[0-9]+$ ]] || fail "unexpected QuickQuit window count: $count"
    id="$(window_id)" || fail "could not query the Settings window ID"
    [[ "$id" =~ ^[0-9]+$ ]] || fail "unexpected Settings window ID: $id"
    mini="$(is_minimized)" || fail "could not query the minimized state of the Settings window"
    [ "$mini" = true ] || [ "$mini" = false ] || fail "unexpected minimized state: $mini"
    printf '%s %s %s\n' "$count" "$id" "$mini"
}
state="$(read_state)" || fail "could not read the window state before the Dock reopen"
read -r count id mini <<<"$state"
[ "$count" = 1 ] || fail "expected one QuickQuit window before the Dock reopen, found $count"
[ "$mini" = false ] || fail "the Settings window was not visible before the Dock reopen"
limit osascript -e "tell application \"System Events\" to tell (first process whose bundle identifier is \"$ID\")
    set miniaturized of window \"QuickQuit\" to true
end tell" || fail "could not minimize the Settings window"
state="$(read_state)" || fail "could not read the window state after minimizing"
read -r count id mini <<<"$state"
[ "$mini" = true ] || fail "the Settings window did not minimize"
open "$APP" # Dock-icon click while minimized
for _ in $(seq 50); do
    state="$(read_state 2>/dev/null)" || continue
    read -r count now_id mini <<<"$state"
    [ "$count" = 1 ] && [ "$now_id" = "$id" ] && [ "$mini" = false ] && break
    sleep 0.2
done
state="$(read_state)" || fail "could not read the window state after the Dock reopen"
read -r count now_id mini <<<"$state"
[ "$count" = 1 ] || fail "Dock reopen while minimized left $count windows, expected 1"
[ "$now_id" = "$id" ] || fail "Dock reopen while minimized created a replacement window ($id -> $now_id)"
[ "$mini" = false ] || fail "Dock reopen while minimized did not restore the window"
log "ok    Dock reopen restores the minimized window instead of creating a new one"

# Proof for the report: the window's own pixels. Needs Screen Recording permission; skipped without it.
bounds="$(limit osascript -e "tell application \"System Events\" to tell (first process whose bundle identifier is \"$ID\")
    set {x, y} to position of window \"QuickQuit\"
    set {w, h} to size of window \"QuickQuit\"
    return (x as text) & \",\" & y & \",\" & w & \",\" & h
end tell")"
if screencapture -x -R "$bounds" "$OUT/settings-window.png" 2>/dev/null; then
    log "      screenshot: $OUT/settings-window.png"
fi

log ""
log "All keep-open list tests passed"

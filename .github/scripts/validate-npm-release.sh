#!/bin/bash
# Validate a release checkout and hand off the exact npm archive that was tested.
set -euo pipefail
cd "$(dirname "$0")/../.."

if [[ $# -lt 1 || $# -gt 2 || "$1" != /* || ( $# -eq 2 && "$2" != --skip-desktop ) ]]; then
    echo "Usage: $0 /absolute/path/quickquit.tgz [--skip-desktop]" >&2
    exit 2
fi
destination="$1"
desktop=true
if [[ ${2:-} == --skip-desktop ]]; then
    desktop=false
elif [[ ${GITHUB_ACTIONS:-} != true || ${RUNNER_ENVIRONMENT:-} != github-hosted ]]; then
    echo "The desktop checks require a disposable GitHub-hosted Mac." >&2
    exit 2
fi

work_dir="$(mktemp -d "${TMPDIR:-/tmp}/quickquit-release.XXXXXX")"
work_dir="$(cd "$work_dir" && pwd -P)"
desktop_install=false
cleanup() {
    if "$desktop_install"; then
        ./scripts/uninstall.sh || true
    fi
    rm -rf "$work_dir"
}
trap cleanup EXIT

export QUICKQUIT_BUILD_DIR="$work_dir/build"
export SWIFTFLAGS=-warnings-as-errors
export BUN_INSTALL_CACHE_DIR="$work_dir/bun-cache"
export npm_config_cache="$work_dir/npm-cache"
bun install --frozen-lockfile
bun run test
node --test Tests/cli.test.js
bun run build

app="$QUICKQUIT_BUILD_DIR/QuickQuit.app"
plist="$app/Contents/Info.plist"
version="$(plutil -extract version raw -o - package.json)"
plutil -lint "$plist"
codesign --verify --deep --strict "$app"
test "$(plutil -extract CFBundleShortVersionString raw -o - "$plist")" = "$version"
test "$(plutil -extract CFBundleVersion raw -o - "$plist")" = "$version"
plutil -extract NSAppleEventsUsageDescription raw -o - "$plist"
vtool -show-build "$app/Contents/MacOS/QuickQuit" > "$work_dir/build-version.txt"
grep -Eq 'minos 13\.0$' "$work_dir/build-version.txt"

bun run test:package
bun run test:package npm
bun pm pack --dry-run
npm pack --dry-run
npm pack --pack-destination "$work_dir"
archive="$work_dir/quickquit-$version.tgz"
tar -tzf "$archive" > "$work_dir/contents"
tar -xOzf "$archive" package/package.json > "$work_dir/packed-manifest.json"
test "$(plutil -extract name raw -o - "$work_dir/packed-manifest.json")" = quickquit
test "$(plutil -extract version raw -o - "$work_dir/packed-manifest.json")" = "$version"
for file in bin/quickquit lib/quickquit.js scripts/install.sh scripts/uninstall.sh Sources/main.swift \
    Tools/create-icns.swift QuickQuit.png build.sh package.json README.md LICENSE; do
    grep -Fxq "package/$file" "$work_dir/contents"
done
if grep -E '(^|/)(build|ModuleCache)(/|$)|\.(pcm|swiftmodule)$' "$work_dir/contents"; then
    echo "Found generated build files in the release archive." >&2
    exit 1
fi

check_removed() {
    if pgrep -x QuickQuit || launchctl print "$service" >/dev/null 2>&1 ||
        [[ -e "/Applications/QuickQuit.app" || -e "$HOME/Applications/QuickQuit.app" || -e "$agent" ]] ||
        defaults read "$label" >/dev/null 2>&1; then
        echo "QuickQuit is still installed or has preferences on this runner." >&2
        return 1
    fi
}

check_installed() {
    "$cli" status
    test "$("$cli" --version)" = "$version"
    test "$(pgrep -x QuickQuit | wc -l | tr -d ' ')" = 1
    test -f "$agent"
    launchctl print "$service" >/dev/null
    local installed=/Applications/QuickQuit.app
    if [[ ! -e "$installed" ]]; then
        installed="$HOME/Applications/QuickQuit.app"
    else
        test ! -e "$HOME/Applications/QuickQuit.app"
    fi
    test "$(plutil -extract CFBundleShortVersionString raw -o - "$installed/Contents/Info.plist")" = "$version"
}

check_uninstaller() {
    "$cli" uninstall
    check_removed
    if "$cli" status; then
        echo "The CLI reports QuickQuit is installed after uninstallation." >&2
        return 1
    fi
    "$cli" uninstall
    check_removed
    desktop_install=false
}

if "$desktop"; then
    bun run test:finder

    label=local.quickquit.QuickQuit
    service="gui/$(id -u)/$label"
    agent="$HOME/Library/LaunchAgents/$label.plist"
    check_removed

    # Test the automatic npm hook and the explicit Bun installer against the same tarball.
    desktop_install=true
    cli="$work_dir/npm-global/bin/quickquit"
    mkdir -p "$work_dir/npm-global/lib/node_modules"
    for _ in 1 2; do
        npm install -g "$archive" --prefix "$work_dir/npm-global" --cache "$work_dir/npm-cache" \
            --offline --foreground-scripts --allow-scripts="file:$archive" --strict-allow-scripts --no-audit --no-fund
        check_installed
    done
    check_uninstaller

    desktop_install=true
    cli="$work_dir/bun-global/bin/quickquit"
    for _ in 1 2; do
        BUN_INSTALL_GLOBAL_DIR="$work_dir/bun-global" BUN_INSTALL_BIN="$work_dir/bun-global/bin" \
            BUN_INSTALL_CACHE_DIR="$work_dir/bun-cache" bun add -g "$archive" --ignore-scripts
        "$cli" install
        check_installed
    done
    check_uninstaller
fi

mkdir -p "$(dirname "$destination")"
mv "$archive" "$destination"

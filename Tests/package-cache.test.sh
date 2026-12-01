#!/bin/bash
# Verify clean and previously built checkouts can be packaged and built after install.
set -euo pipefail
cd "$(dirname "$0")/.."

MANAGER="${1:-bun}"
case "$MANAGER" in
    bun|npm) ;;
    *) echo "Usage: $0 [bun|npm]" >&2; exit 2 ;;
esac

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/quickquit-package-test.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT
SOURCE="$WORK_DIR/source"
mkdir "$SOURCE"
cp -R bin lib scripts Sources Tools QuickQuit.png build.sh package.json README.md LICENSE .gitignore "$SOURCE/"

cd "$SOURCE"
for state in clean built; do
    if [ "$state" = built ]; then
        # Reproduce the cache left in the checkout by older versions of build.sh.
        swift -module-cache-path build/ModuleCache -e 'import Foundation'
        test -n "$(find build/ModuleCache -name '*.pcm' -print -quit)"
    fi

    prefix="$WORK_DIR/$state"
    mkdir -p "$prefix/bin" "$prefix/tmp"
    if [ "$MANAGER" = bun ]; then
        archive="$(bun pm pack --quiet --destination "$prefix")"
        BUN_INSTALL_GLOBAL_DIR="$prefix/global" BUN_INSTALL_BIN="$prefix/bin" \
            BUN_INSTALL_CACHE_DIR="$WORK_DIR/bun-cache" bun add -g . --ignore-scripts
        installed="$prefix/global/node_modules/quickquit"
    else
        archive="$prefix/$(npm pack --silent --pack-destination "$prefix" --cache "$WORK_DIR/npm-cache")"
        npm install -g "$archive" --prefix "$prefix" --cache "$WORK_DIR/npm-cache" \
            --ignore-scripts --offline --no-audit --no-fund
        installed="$prefix/lib/node_modules/quickquit"
    fi

    tar -tzf "$archive" > "$prefix/contents"
    if grep -E '(^|/)(build|ModuleCache)(/|$)|\.(pcm|swiftmodule)$' "$prefix/contents"; then
        echo "$MANAGER packed generated build files from the $state checkout" >&2
        exit 1
    fi

    test "$("$prefix/bin/quickquit" --version)" = "$(plutil -extract version raw -o - package.json)"
    TMPDIR="$prefix/tmp" QUICKQUIT_BUILD_DIR="$prefix/output" "$installed/build.sh"
    codesign --verify --deep --strict "$prefix/output/QuickQuit.app"
    test -z "$(find "$prefix/tmp" -name 'quickquit-build.*' -print -quit)"
    echo "ok    $MANAGER package from $state checkout"
done

test -z "$(find "$WORK_DIR/clean" -name ModuleCache -print -quit)"

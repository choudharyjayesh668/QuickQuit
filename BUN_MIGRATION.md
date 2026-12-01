# QuickQuit Bun migration and local review record

This is the review record for the uncommitted QuickQuit changes proposed for v1.3.0. The working version in `package.json` is **1.2.0**. The comparison baseline is the commit peeled from the annotated tag `v1.2.0`, `5b8692870831759ff32fae51d54c0fe4f8ad89d6` (Release v1.2.0). HEAD also points to that commit. The review covers the complete working-tree diff plus the untracked files. The review and test scope is local. Release work requires the owner's explicit approval after independent review.

## 1. Migration overview

QuickQuit is a native macOS app. Swift 6 and Apple Command Line Tools compile the app and generate its icon. Bash scripts build the bundle, ad-hoc sign it, install it in `/Applications` or `~/Applications`, register its LaunchAgent, and uninstall it. The app implements the shortcut, Finder automation, Keep Open list, settings, and update UI in Swift. The desktop app and LaunchAgent launch the native binary directly. They require neither JavaScript runtime.

At v1.2.0, the package exposed an executable Node.js `bin/quickquit.js` and a Node-based npm `postinstall`. Development already used Bun for the CLI tests and for orchestrating the Swift tests. Some examples still used npm, and CI covered the full package lifecycle through npm. This migration extends Bun to the CLI, package preparation, documented workflows and end-to-end CI while preserving the existing npm install contract. There are zero third-party JavaScript dependencies.

The current package exposes a Bash entry point at `bin/quickquit`. It resolves the installed link with `realpath`, probes Bun for `--no-env-file`, and invokes the shared CommonJS CLI with caller-project configuration and automatic dotenv loading suppressed. If Bun is missing or lacks that flag, it falls back to Node on PATH. Bun 1.4.5 is pinned for tooling and is the documented Bun minimum. CLI selection checks flag availability, so it is a capability check. Node 18 or later remains the declared compatibility floor.

Bun supports development, tests, packaging, and global CLI installation without Node. The supported Bun flow uses `bun add -g … --ignore-scripts` followed by `quickquit install`. npm still runs the Node hook when a global installation permits scripts. The hook calls the same installer used by the CLI and the double-click wrapper. Its global/macOS/root/skip and failure handling stays in `lib/quickquit.js`. A Node-only environment can run the shared CLI. The `node:*` modules and `node:test` are built-in interfaces implemented by both runtimes, with no npm dependencies to add. Node 18 remains in CI for compatibility. Bun's package lock is absent for this empty dependency graph. The build itself continues to use Swift, Bash, `sips`, `plutil`, and `codesign`.

## 2. Complete file inventory against v1.2.0

The delta comprises 13 modified files and three additions including this record, with zero deleted files. Compare working files from the original checkout using the commands below. `git diff v1.2.0...HEAD` has no committed delta and `git archive HEAD` exports the old snapshot.

```sh
git rev-parse 'v1.2.0^{}' HEAD
git log --oneline v1.2.0..HEAD
git diff --name-status v1.2.0 --
git diff --summary v1.2.0 --
git diff v1.2.0 --
git ls-files --others --exclude-standard
git diff --no-index -- /dev/null bin/quickquit
git diff --no-index -- /dev/null Tests/package-cache.test.sh
git diff --no-index -- /dev/null BUN_MIGRATION.md
```

The last three commands return status 1 for differences. The inventory includes mode changes and paths with no staged Git entry.

### `package.json` — modified

- **Before.** The npm bin mapped to `bin/quickquit.js` and `postinstall` always invoked Node. Bun already ran the unit suites and the prepublish test hook. The Darwin constraint, Node `>=18` engine, version 1.2.0 and package file allowlist were present.
- **Now.** Adds `packageManager: bun@1.4.5` and `test:package`, maps the bin to `bin/quickquit`, and skips the hook for a Bun user agent with empty or `false` global metadata. Other hook invocations explicitly call Node. The allowlist remains `bin/`, `lib/`, `scripts/`, `Sources/`, `Tools/`, `QuickQuit.png` and `build.sh`. Package tooling also includes the manifest, README and license.
- **Reason and implications.** One manifest drives the Bun pin and both runtimes reuse the same entry logic. npm maintains automatic setup, while the documented Bun install suppresses lifecycle scripts. A trusted Bun invocation that supplies `npm_config_global=true` would reach the Node branch. Test alternative manager metadata separately if support for that route is desired. The Node engine is package metadata for the npm fallback, including when Bun runs the CLI. The built-in `prepublishOnly` hook still runs the unit suites. Packaging tests run as a separate command and in CI. Publication itself remains outside the local verification.

### `bin/quickquit` — added, mode `100755`

- **Before.** The package manager linked directly to the Node shebang file.
- **Now.** The Bash launcher uses `realpath`, finds the sibling JavaScript file, checks `bun --help` for the required option, and executes `bun --no-env-file --config=/dev/null` or `node` with the original arguments. It reports a missing supported runtime and returns 127 if neither route works.
- **Reason and implications.** Both package managers link into the same launcher and users can run a Bun-only install. `exec` preserves exit status. The help probe adds one process to each invocation. Review macOS 13 `realpath` behavior and executable mode after ZIP extraction. PATH ordering still determines which binary is trusted and the probe does not enforce a version number. A Bun binary that advertises the option but subsequently fails does not trigger a second attempt under Node.

### `bin/quickquit.js` — modified, mode `100755 → 100644`

- **Before.** The JavaScript entry was executable with `#!/usr/bin/env node`.
- **Now.** It retains the same CommonJS call to `main` and maps its result to `process.exitCode`. The shell launcher owns interpreter selection.
- **Reason and implications.** Public `quickquit` invocations continue to receive the same arguments and exit codes. Direct calls to the old script need an explicit interpreter or the new launcher. Runtime work remains one shared implementation.

### `lib/quickquit.js` — modified

- **Before.** Successful app uninstallation printed only `npm uninstall -g quickquit` to remove the command.
- **Now.** It shows both `bun remove -g quickquit` and `npm uninstall -g quickquit`. Install, uninstall, status, lifecycle guards, and temporary bundle cleanup still use the existing routines.
- **Reason and implications.** Users can remove the correct package-manager entry after removing the app. The output text changed, so consumers should rely on exit codes. Install/uninstall behavior, data cleanup, and runtime performance have no behavioral changes here.

### `scripts/postinstall.js` — modified

- **Before.** Used `node:path` to resolve the package root, then required the shared module from an absolute path.
- **Now.** Uses a CommonJS module-relative require (`../lib/quickquit.js`) and clarifies the global npm setup comment.
- **Reason and implications.** The Node loader resolves `require` relative to the script, independent of the caller directory. The existing hook exit code and shared installer behavior stay in place. The package must retain the corresponding relative directory layout. No meaningful performance change.

### `build.sh` — modified

- **Before.** Icon PNG intermediates went to `build/QuickQuit.iconset` and the Swift icon tool used persistent `build/ModuleCache`, even with a custom `QUICKQUIT_BUILD_DIR`. The app compiler used its default cache.
- **Now.** Each build uses `mktemp -d` under `TMPDIR` or `/tmp` and an exit trap. The icon intermediates and a fresh `ModuleCache` live in this workspace. Both the Swift icon tool and `swiftc` receive that cache path. The signed app still lands under `QUICKQUIT_BUILD_DIR` or `build/` and targets macOS 13.0.
- **Reason and implications.** Precompiled modules record absolute paths. An isolated cache prevents sharing stale modules with a moved package or another build. The source checkout needs no new cache or icon intermediates. A cold cache can cost compile time and temporary disk space. The change does not provide transactional app replacement or serialize two runs targeting the same app output directory. A forced process termination can leave temporary files. Review on older Swift 6 toolchains and Intel.

### `Tests/cli.test.js` — modified

- **Before.** 18 CLI tests used fake native dependencies and asserted the old manifest hook string and bin path behavior.
- **Now.** Keeps the fake lifecycle checks, tests both removal hints, checks executable launcher mode and both entry files in the allowlist, and adds a 19th test that invokes the actual launcher through a symlink. On Bun, the fixture supplies a caller-project preload that would exit 92 and a failing Node stub. On Node, it supplies a stub Bun with no isolation option and a real Node binary.
- **Reason and implications.** Both real launcher branches run by executing the suite under each runtime. The fixture isolates HOME and PATH, uses a harmless version query and cleans up its temp directory. It adds subprocess startup cost. A real old Bun binary and standalone `.env` behavior were not independently tested by this test. Live app install and uninstall use mocks here.

### `Tests/package-cache.test.sh` — added, mode `100755`

- **Before.** The CI lifecycle installed distribution archives, with no dedicated test for a moved legacy Swift cache.
- **Now.** Makes a temporary source fixture, tests clean and previously built states, and creates the latter state with real `swift -module-cache-path build/ModuleCache -e 'import Foundation'` plus a `.pcm` check. Bun creates an archive and installs the folder via `bun add -g . --ignore-scripts`. npm packs and installs its own tarball into a scratch prefix with scripts and network access disabled. Each archive is inspected for generated files. The installed CLI version is checked and the real shipped build script compiles the app. It verifies strict signing and temp-workspace cleanup.
- **Reason and implications.** Reproduces the original Bun path mismatch with real precompiled modules and checks the npm distribution route. Both cases fit into an isolated package fixture with no desktop side effects. The staging input list overlaps the manifest allowlist and needs updating if package inputs move. The test depends on a Swift toolchain that emits at least one `.pcm`. The scripted npm regression covers tarballs and the separate smoke check covered npm's direct-folder route. Package tests use the ambient runtime PATH and disable the native lifecycle hook.

### `.github/workflows/ci.yml` — modified

- **Before.** Bun was already used in the lint and macOS build jobs with separate inline pins. npm checked the pack list and had the exclusive global-install matrix. Node 18 tested CLI compatibility.
- **Now.** `setup-bun@v2` reads the manifest pin. Lint includes the new executables, uses `bun pm pack --dry-run`, and retains Node 18 after Bun checks. The macOS build uses `bun run build` and reports Bun alongside the OS and Swift versions. The package job crosses `macos-15`, `macos-15-intel` and `macos-26` with Bun and npm. It runs the new cache regression, uses each manager's archive, gives Bun an explicit install step, and retains npm lifecycle installation. It branches for reinstall and package removal. Existing Finder, signature, version, deployment target, LaunchAgent, repeat-uninstall and shortcut assertions remain in the workflow.
- **Reason and implications.** The extra matrix dimension and two package builds per cell increase runner time. The Bun initial desktop install constrains PATH using the Bun directory plus system paths, but the directory could contain Node. The npm cell inherits runner PATH, so the CLI can select Bun there if Bun is preinstalled even though the npm hook calls Node. CI also relies on actual GUI permissions, runner availability and the runner npm's script approval policy. The edited workflow has local syntax evidence. Its hosted runs are pending.

### `.github/ISSUE_TEMPLATE/bug_report.yml` — modified

- **Before.** The status hint and version logging were npm-specific, with no Bun install option.
- **Now.** Adds a Bun installation choice, applies `quickquit status` to both routes, and asks for the applicable runtime and package-manager versions in addition to Swift.
- **Reason and implications.** Helps reproduce PATH and package-manager failures from reports. It introduces no runtime cost. Telling users to include both installed runtimes can help where npm users also have Bun on PATH. YAML was parsed locally.

### `README.md` — modified

- **Before.** The package-install narrative centered on npm. Examples used `npm test`, npm packing, and a direct build script. The tree identified a single JavaScript executable.
- **Now.** Splits Bun and npm prerequisites, keeps npm at option 3, adds Bun option 4 with explicit native setup, and points to local packing until a release includes the launcher. Extends install paths, update/uninstall tables, command examples, status instructions, tree, troubleshooting, and lifecycle/security notes. Build, test, and local tarball commands use Bun. Documents that package removal leaves the native app installed.
- **Reason and implications.** Describes both delivery routes with the same Swift installer. The existing npm anchor is preserved. Runtime performance is unaffected. Review the simplified statement that the launcher uses Bun “when it is available” against the actual capability check. Registry examples depend on the intended version being released. Before release, use only local folder or tarball commands for this snapshot.

### `CONTRIBUTING.md` — modified

- **Before.** Setup already used Bun for development. Testing focused on npm installation and pointed to the Finder script. Release instructions used npm packing and publication.
- **Now.** Documents the dependency-free setup and optional Node requirement, checks the new scripts with ShellCheck, and describes the CommonJS contract. Documents the package regression commands, both CI package paths, and a desktop procedure for clean staged installs, shortcuts, Finder, settings and LaunchAgent, reinstall, safe removal checks and npm compatibility. Release instructions use Bun and correct the package file list.
- **Reason and implications.** Gives reviewers comparable runtime paths and a disposable desktop procedure. Commands that replace an installed copy or delete preferences need the stated clean environment. The workflow skips documentation-only pull requests under `paths-ignore`, despite the older “every pull request” wording. Review the publication procedure only after authorization. It is outside this handoff.

### `CHANGELOG.md` — modified

- **Before.** Empty Unreleased section ahead of v1.2.0.
- **Now.** Records Bun installation without Node and the fresh Swift-cache fix as Unreleased.
- **Reason and implications.** The package version and v1.2.0 release section stay intact. Carry these notes into the candidate release following approval. No runtime impact.

### `SECURITY.md` — modified

- **Before.** Described npm's automatic global installation side effects and opt-out.
- **Now.** Explains that the documented Bun path invokes the same setup explicitly, with npm opt-out options preserved.
- **Reason and implications.** Clarifies when each route builds and installs Swift code. Permission-sensitive Finder and manual update behavior remain documented. npm script policy may vary by version and configuration. This is documentation only.

### `SUPPORT.md` — modified

- **Before.** Asked npm users for status, Node and npm versions.
- **Now.** Adds Bun as an installation method and requests status plus the applicable manager/runtime versions.
- **Reason and implications.** Helps distinguish runtime selection and installation cases. Confirm the chosen executable with `command -v quickquit` when both managers have installed it. No runtime impact.

### `BUN_MIGRATION.md` — added

- **Before.** Review evidence was distributed across the conversation and repository docs.
- **Now.** This file captures the complete uncommitted delta, observed results, risk review, repeatable test procedure and ZIP manifest.
- **Reason and implications.** A ZIP recipient can inspect and test the candidate without Git metadata or release access. The package allowlist keeps this review record out of distribution tarballs. Test results are scoped to the platforms, runtimes and cases listed here.

The final diff contains no changes to `Sources/`, `Tools/create-icns.swift`, the app icon, `scripts/install.sh`, `scripts/uninstall.sh`, the two `.command` wrappers, `test.sh`, `Tests/main.swift`, `Tests/finder-windows.e2e.sh`, or `.gitignore`. During implementation, comment-only edits to the Bash installers and a proposed removal of the npm log ignore were reverted. npm retains the `Option 3` README anchor. No lockfiles or dependencies were added.

## 3. Regressions discovered and resolved

| Issue | Cause and resolution | Evidence |
| --- | --- | --- |
| Older Bun first on PATH | An intermediate launcher and hook selected any Bun on PATH. Some releases could not provide the intended dotenv isolation, so an otherwise valid Node/npm setup could take the wrong runtime. The launcher now tests for `--no-env-file` and falls back to Node and the npm hook names Node explicitly. | The 19th CLI test exercises the Node route with a stub old Bun. The earlier temporary-package npm hook test also exercised npm with that stub on PATH. |
| Caller-project configuration affected the global command | A normal Bun invocation can load a local `bunfig.toml`, including `preload`, and automatically load `.env`. The launcher passes `--config=/dev/null` and `--no-env-file` together. | The linked CLI returns `1.2.0` in a directory with a preload that would terminate the process. The test exercises the real Bun route. A separate dotenv fixture remains open. |
| Swift absolute cache path | Bun 1.4.5 copied `build/ModuleCache` during `bun add -g .` even with `.gitignore` or an added `.npmignore` in the probe. The precompiled `SwiftShims` path embedded the original directory. Swift rejected the relocated cache. Both compile stages now use a fresh disposable workspace. | The original copied cache and a minimized relocated Foundation cache both failed. The automated regression failed on the warm Bun case with `was compiled with module cache path … but the path is currently …` and `missing required module 'SwiftShims'`. It passed after the fix for both managers. Direct Bun and npm folder smoke builds also passed with the actual original cache present. |
| npm-only removal help | Successful uninstallation offered only the npm package-removal step. The output now identifies both supported package managers. | CLI tests assert both hints. Native cleanup remains in the common Bash uninstaller. |
| Ignored paths and final file modes | An intermediate diff removed the npm log ignore and left lint focused on the former JavaScript executable. The log ignore was restored. The manifest, ShellCheck, CI and metadata test now target the executable launcher, plus the executable cache test where relevant. | File-mode, shell syntax, pack-list and ZIP checks. The JS entry is intentionally mode 0644. |

The cache fix does not remove existing legacy files. A local Bun directory install may still copy them. The build ignores those files and Bun and npm tarballs exclude them. npm 10's direct-folder installation was observed as a symlink to the original source, so the tarball path is a separate relocation test.

## 4. Historical testing during the migration

Results below come from the conversation's tool outputs and the owner's report. Times are recorded only when available. Test-runner durations are distinct from complete shell wall times. Temporary directories are represented by variables so the commands can be repeated on another machine.

| Check and command | Expected result | Agent result before this documentation pass |
| --- | --- | --- |
| `bun run test`, including `bun run test:swift` and `bun test Tests/cli.test.js` | Swift policy and CLI suites pass | Initially 20 Swift checks and 18 CLI tests passed. Recorded Bun runs took 11–30 ms for 18 tests. Final migration stage passed 20 Swift checks and 19 CLI tests, with an observed Bun suite time of 57 ms. A clean PATH run omitted Node and npm. |
| `node --test Tests/cli.test.js` | CommonJS CLI runs on Node with the same behavior | Node 22.22.3 passed 18/18 before the launcher test and 19/19 after it. Examples of reported runner durations were 39.37 ms for 18 and 369.77 ms for 19. Node 18 was unavailable. A direct Node download probe failed DNS resolution. |
| `SWIFTFLAGS=-warnings-as-errors QUICKQUIT_BUILD_DIR="$qq_tmp/output" bun run build` | Build succeeds and writes the app to the requested output | Native optimized Swift build passed, including a repeat with Node and npm absent from PATH. Verified `plutil -lint "$qq_app/Contents/Info.plist"`, `codesign --verify --deep --strict "$qq_app"`, the short version, Apple Events usage text and `vtool -show-build "$qq_app/Contents/MacOS/QuickQuit"` with `minos 13.0`. Standalone build wall times were not consistently recorded. |
| `bun pm pack --dry-run`, `bun pm pack --quiet --destination "$qq_tmp"` and `npm pack --silent --pack-destination "$qq_tmp" --cache "$qq_tmp/npm-cache"`, then `tar -tzf "$qq_tar"` | Compatible tarballs with the launcher, sources and installer and zero generated caches | Sorted content lists matched at 18 entries. The first archive smoke command incorrectly prefixed the directory to Bun's already absolute output and exited early. It passed after using the emitted path directly. |
| `bun install --lockfile-only` and `bun install` in dependency-free scratch package roots | Works without Node and leaves no empty lockfile | Bun reported `No packages! Deleted empty lockfile`. A separate lifecycle fixture printed Bun's user-agent and empty global flag and exposed the internal Node shim. That observation informed the actual postinstall guard. |
| `bun add -g "$qq_tar" --ignore-scripts`, `quickquit --version`, `quickquit --help`, `quickquit bogus`, `bun remove -g quickquit` in an isolated Bun environment | CLI prints 1.2.0 and usage, rejects unknown commands with exit 2, and package removal removes the link | Passed. Bun reports a blocked postinstall under its policy, which is expected for the documented flow. Earlier Bun install/remove package-manager timings included 8 ms and 2 ms. |
| `QUICKQUIT_SKIP_POSTINSTALL=1 npm install -g "$qq_tar" --foreground-scripts --offline --no-audit --no-fund`, `quickquit --version`, `quickquit --help`, `npm uninstall -g quickquit --offline` with scratch prefix and isolated Node | npm invokes the hook, app setup is skipped, CLI works and package removal removes the link | Passed. An earlier npm package-removal timing was 90 ms. This is a CLI/package lifecycle check, so it does not remove a real app or preferences. |
| Same Bun and npm tarball routes with a temporary native installer/uninstaller stub, plus `quickquit install` and `quickquit uninstall` | Bun explicit setup and npm automatic setup call the common installer with a writable unique output path. Both remove paths delegate and temp output is cleaned up | Passed with markers and temp directory assertions. npm automatic setup also passed with a fake older Bun on PATH. No actual LaunchAgent or preference was changed in these fixture checks. |
| `bun add -g . --ignore-scripts` from a fixture containing the legacy cache, then `QUICKQUIT_BUILD_DIR="$qq_tmp/output" "$qq_installed/build.sh"` | A relocated package should build | Failed before the fix with 86 copied precompiled files in the original probe and the Swift path mismatch. The same scenario passed after the fix. Adding exclusion rules to the scratch `.npmignore` did not stop the Bun folder copy. Both archives still excluded the cache. |
| `swift -module-cache-path "$qq_tmp/original" -e 'import Foundation'`, move cache to `"$qq_tmp/relocated"`, rerun with that path, then with a fresh path | Relocated cache fails and fresh cache succeeds | Observed the same `SwiftShims` portability error and confirmed the fresh path succeeds. |
| `SWIFTFLAGS=-warnings-as-errors bun run test:package` and `SWIFTFLAGS=-warnings-as-errors bun run test:package npm` | Clean and legacy-built fixtures both install at the package layer, build a signed app, clean scratch and produce cache-free tarballs | 2/2 fixture cases per manager passed. The Bun warm case was run red before the fix. Another smoke check used `npm install -g . --ignore-scripts --offline --no-audit --no-fund` as well as the Bun folder route with the original legacy cache and invoked each installed `build.sh`. Both passed signature verification. |
| `bash -n`, executable checks, ShellCheck, Ruby YAML parsing and `git diff --check` | Scripts parse, expected executables are marked executable, YAML parses and whitespace checks pass | Passed. One initial ad hoc validation expected five desktop command blocks instead of seven. Another used Ruby `filter_map` on the built-in Ruby, and `zsh -n` returned 1 for standalone negation despite valid syntax. The corrected validator used a compatible Ruby iteration and parsed shell snippets inside a function. |
| Read-only Finder probe `osascript -e 'tell application "Finder" to count windows'` | Finder is reachable from the execution environment | The earlier sandbox returned `Can’t get application "Finder" (-1728)` and process-list probes also lacked access. The live Finder test and full native lifecycle were left to an interactive session. |

### Owner's manual MacBook verification

The owner reports success for Control+Shift+Q, Keep Open settings, Finder window closing, automatic application relaunch, settings persistence and automatic startup after login. Exact commands, timings, package-manager route, OS version, number of repetitions, and a complete native uninstall result were not supplied for this manual pass. These are owner-reported desktop results. The local review did not independently repeat them.

## 5. Independent review guide for Claude Code

### Requirements and setup

- Use macOS 13 or newer on Apple silicon or Intel, with a local graphical login for Finder and LaunchAgent tests. The test app is ad-hoc signed. Apple Command Line Tools must provide Swift 6 or newer. Full Xcode is optional.
- Use Bash at `/bin/bash`, the system `realpath` command and Bun 1.4.5 or newer. Use Node.js 18 or newer with its compatible npm for the npm route. Run the Node 18 suite separately if that runtime is available. The package declares no independent npm minimum. ShellCheck is needed for lint. Git is needed only for an optional baseline comparison.
- Run from the extracted folder containing the manifest and this record. Keep these commands in one Terminal session. Claude Code is a review tool and runs separately from QuickQuit. Use an already configured installation. An extracted source ZIP needs no package dependencies or working Git tree.

```sh
cd "/path/to/extracted/QuickQuit"
test -f package.json && test -f BUN_MIGRATION.md
sw_vers
uname -m
xcode-select -p
swift --version
command -v realpath
bun --version
node --version
npm --version
shellcheck --version
test -x bin/quickquit && test -x Tests/package-cache.test.sh
test -x build.sh && test -x test.sh
test -x "Install QuickQuit.command" && test -x "Uninstall QuickQuit.command"
claude --version
claude
```

Run `xcode-select --install` if Apple Command Line Tools are missing. If the archive extractor stripped execute permissions, try the original ZIP with `unzip` and check the modes again. For a local test copy extracted by a tool that cannot preserve modes, set execute permission on `bin/quickquit`, `build.sh`, `test.sh`, both `Tests/*.sh`, `scripts/install.sh`, `scripts/uninstall.sh` and the two `.command` files. The JS entry should remain non-executable. A missing Node binary limits npm verification. It is optional for Bun-only use.

Suggested prompt to give Claude Code after launching it from the extracted folder:

> Read BUN_MIGRATION.md, the manifest, both CLI entries, lib/quickquit.js, the Bash build and installer scripts, and .github/workflows/ci.yml. Independently verify the Bun and npm paths and report findings with file and line references, commands, tool versions, counts, timings and unverified scenarios. Use the supplied baseline patch if available. Keep all work local. Ask me before any desktop test that replaces or removes an app or affects preferences, and report any proposed fixes for review.

### Automated checks with no desktop install

```sh
review_dir="$(mktemp -d /tmp/quickquit-independent.XXXXXX)"
test -d "$review_dir"
export SWIFTFLAGS=-warnings-as-errors
export QUICKQUIT_BUILD_DIR="$review_dir/output"

bun run test
bun run build
node --test Tests/cli.test.js
bun run test:package
bun run test:package npm

(
    set -e
    for script in build.sh test.sh Tests/finder-windows.e2e.sh Tests/package-cache.test.sh \
        scripts/install.sh scripts/uninstall.sh bin/quickquit "Install QuickQuit.command" "Uninstall QuickQuit.command"; do
        bash -n "$script"
        test -x "$script"
    done
)
shellcheck build.sh test.sh Tests/finder-windows.e2e.sh Tests/package-cache.test.sh \
    scripts/install.sh scripts/uninstall.sh bin/quickquit "Install QuickQuit.command" "Uninstall QuickQuit.command"

app="$QUICKQUIT_BUILD_DIR/QuickQuit.app"
plutil -lint "$app/Contents/Info.plist"
codesign --verify --deep --strict "$app"
test "$(plutil -extract version raw -o - package.json)" = \
    "$(plutil -extract CFBundleShortVersionString raw -o - "$app/Contents/Info.plist")"
plutil -extract NSAppleEventsUsageDescription raw -o - "$app/Contents/Info.plist"
vtool -show-build "$app/Contents/MacOS/QuickQuit" | grep -E 'minos 13\.0$'
```

Expect 20 Swift checks, 19 CLI tests per runtime, two cache fixture cases per package manager, clean shell lint, an intact signature, version 1.2.0, the Finder Apple Events explanation, and `minos 13.0`. In the package regression, the Bun warm case is the real local-folder scenario and the npm warm case is a packed and relocated copy. The source fixture compiles real legacy cache files and the test checks that the new temporary workspace is removed after each build. A Swift path mismatch with `SwiftShims` is the historical regression. If it reappears, inspect the installed `build.sh` and ensure the icon script and compiler get the fresh `-module-cache-path`. Keep the legacy fixture and logs if needed for independent diagnosis.

Verify both packaging formats directly from the extracted worktree:

```sh
mkdir -p "$review_dir/bun-pack" "$review_dir/npm-pack"
bun pm pack --dry-run
bun_tar="$(bun pm pack --quiet --destination "$review_dir/bun-pack")"
npm_tar="$review_dir/npm-pack/$(npm pack --silent --pack-destination "$review_dir/npm-pack" --cache "$review_dir/npm-cache")"
tar -tzf "$bun_tar" | LC_ALL=C sort > "$review_dir/bun.files"
tar -tzf "$npm_tar" | LC_ALL=C sort > "$review_dir/npm.files"
diff -u "$review_dir/bun.files" "$review_dir/npm.files"
wc -l "$review_dir/bun.files"
! grep -E '(^|/)(build|ModuleCache)(/|$)|\.(pcm|swiftmodule)$' "$review_dir/bun.files"
tar -tvzf "$bun_tar" | grep -E '/bin/quickquit(\.js)?$'
```

Expect 18 paths per tarball, identical lists, mode 0755 for `bin/quickquit` and mode 0644 for `bin/quickquit.js`. Bun's quiet pack command with a destination emits a path that can be used directly. npm pack emits the archive filename. These archives are for installation and do not include the reviewer docs or test suite.

### Isolated CLI install through Bun and npm

These steps verify the package manager, runtime isolation and command link using local archives. The real settings and desktop install are unaffected by this step.

```sh
mkdir -p "$review_dir/bun-bin" "$review_dir/node-bin"
ln -s "$(command -v bun)" "$review_dir/bun-bin/bun"
ln -s "$(command -v node)" "$review_dir/node-bin/node"
review_npm="$(command -v npm)"
review_sys=/usr/bin:/bin:/usr/sbin:/sbin
review_label=local.quickquit.QuickQuit

review_bun() {
    PATH="$review_dir/bun-bin:$review_sys" BUN_INSTALL_BIN="$review_dir/bun-bin" \
        BUN_INSTALL_GLOBAL_DIR="$review_dir/bun-global" \
        BUN_INSTALL_CACHE_DIR="$review_dir/bun-cache" "$@"
}
review_node() {
    PATH="$review_dir/node-bin:$review_dir/npm-prefix/bin:$review_sys" "$@"
}

test -z "$(review_bun sh -c 'command -v node || true')"
test -z "$(review_node sh -c 'command -v bun || true')"
review_bun bun add -g "$bun_tar" --ignore-scripts
review_bun quickquit --version
review_bun quickquit --help
review_node "$review_npm" install -g "$npm_tar" --prefix "$review_dir/npm-prefix" \
    --cache "$review_dir/npm-cache" --offline --ignore-scripts --no-audit --no-fund
review_node quickquit --version
review_node quickquit --help
```

Both version checks should print `1.2.0`. A Bun notification about blocked postinstall is expected. To check CLI package removal only, use `review_bun bun remove -g quickquit` or `review_node "$review_npm" uninstall -g quickquit --prefix "$review_dir/npm-prefix" --cache "$review_dir/npm-cache" --offline`. A subsequent lookup under the same isolated PATH should find no `quickquit`. Leave the CLI installed if continuing into the desktop checks.

### Live native install, reinstall, settings and uninstall

**Use a disposable macOS VM or an explicitly approved, clean desktop environment.** Even with a scratch Bun or npm prefix, `quickquit install`, `Install QuickQuit.command` and an approved npm postinstall can replace a QuickQuit app in either Applications directory, stop the running process, and replace the LaunchAgent. `quickquit uninstall` and `Uninstall QuickQuit.command` delete the app, LaunchAgent and preferences, including Keep Open. A separate user on the same Mac can still share `/Applications`. If reviewing on a normal machine that already has QuickQuit, use only the isolated checks unless the owner explicitly authorizes replacement. For an authorized reinstall, preserve the user's settings. The following backup command reads the preference domain and writes a separate file if the domain exists:

```sh
if defaults read "$review_label" >/dev/null 2>&1; then
    defaults export "$review_label" "$review_dir/preferences-before.plist"
fi
```

Before any disposable-environment lifecycle trial, confirm the following guard succeeds. A failure means an existing installation or preferences require a different test environment.

```sh
review_service="gui/$(id -u)/$review_label"
review_agent="$HOME/Library/LaunchAgents/$review_label.plist"
test ! -e /Applications/QuickQuit.app &&
    test ! -e "$HOME/Applications/QuickQuit.app" &&
    test ! -e "$review_agent" &&
    ! pgrep -x QuickQuit >/dev/null &&
    ! launchctl print "$review_service" >/dev/null 2>&1 &&
    ! defaults read "$review_label" >/dev/null 2>&1
```

Run `review_bun quickquit install` on the isolated Bun package. The live Bun path explicitly starts desktop setup. In a separate clean trial after the Bun app and package are removed, exercise npm automatic setup by removing any scripts-skipped npm package and installing its tarball without `--ignore-scripts`. Approve QuickQuit's script per install if that npm version requires or recommends it:

```sh
review_node "$review_npm" uninstall -g quickquit --prefix "$review_dir/npm-prefix" --cache "$review_dir/npm-cache" --offline
review_node "$review_npm" install -g "$npm_tar" --prefix "$review_dir/npm-prefix" \
    --cache "$review_dir/npm-cache" --offline --no-audit --no-fund --foreground-scripts --allow-scripts=quickquit
review_node quickquit status
```

Use `--allow-scripts=quickquit` on versions that recognize it. For older npm that allows this local hook by default, omit that option. The automatic-setup trial should print the hook and run the native installer. If npm skips scripts, reporting a manual `review_node quickquit install` as an automatic setup pass would overstate the result.

In each trial, use `review_cli=review_bun` or `review_cli=review_node` and check:

```sh
"$review_cli" quickquit status
launchctl print "$review_service" | grep -E 'state =|pid ='
plutil -extract RunAtLoad raw -o - "$review_agent"
plutil -extract KeepAlive raw -o - "$review_agent"
test "$(pgrep -x QuickQuit | wc -l | tr -d ' ')" = 1
test "$(find "$HOME/Library/LaunchAgents" -iname '*quickquit*' | wc -l | tr -d ' ')" = 1
test ! -e /Applications/QuickQuit.app || test ! -e "$HOME/Applications/QuickQuit.app"
```

Expect loaded, running, both flags `true`, one PID and one app copy. If `launchctl bootstrap` fails, check that this is a logged-in graphical session, that macOS permits the background item, and whether a copied app already exists. If you do an authorized cleanup, confirm process, agent and app state independently of the installer's message.

1. Save work and close apps and Finder windows. Run `open -a Calculator`, `open -a TextEdit` and `open -b "$review_label"`. In QuickQuit settings, keep Calculator and Terminal open, allow TextEdit to quit, and turn **Also close Finder windows** off. Create and open a test folder using `mkdir -p "$review_dir/finder-probe"` and `open "$review_dir/finder-probe"`.
2. Press **Control+Shift+Q**. Calculator and Terminal should remain. TextEdit should quit and the test Finder window should remain. Confirm via `pgrep -x Calculator`, `! pgrep -x TextEdit`, and `osascript -e 'tell application "Finder" to count windows'`. If an app has unsaved work, it should retain normal quit-prompt behavior.
3. Enable **Also close Finder windows** and press the shortcut again. Allow QuickQuit to control Finder if prompted. The window count should be 0 and `pgrep -x Finder` should still print a PID. Terminal's own AppleScript request has separate Automation permission. On a clean desktop, `bun run test:finder` also tests the Swift Finder path with the setting off, on, and on with no open windows. This test closes all Finder windows and attempts to reopen the original folders. Tabs and window arrangements can be affected. Run it with only test windows open.
4. Record `review_pid="$(pgrep -x QuickQuit)"` and `review_keep="$(defaults read "$review_label" KeepOpenBundleIDs)"`. Activate QuickQuit with `open -b "$review_label"` and use **Command+Q**. After allowing up to 25 seconds for relaunch, `pgrep -x QuickQuit` should return a different PID and `"$review_cli" quickquit status` should succeed. Compare `test "$(defaults read "$review_label" KeepOpenBundleIDs)" = "$review_keep"`. Sign out and back in to test startup and run `launchctl print "gui/$(id -u)/local.quickquit.QuickQuit"` and `pgrep -x QuickQuit` before opening the app manually. Use the same scratch directory and redefine shell variables/functions if resuming in a fresh Terminal.
5. Reinstall via `review_bun quickquit install` or repeat the same npm install command used in the automatic trial. Verify status, one app copy, one LaunchAgent and one process. Compare Keep Open and Finder settings with their values before reinstall. For the source wrapper path, `./Install\ QuickQuit.command` is a separate desktop install using the same Bash logic. It also replaces existing copies.

On a disposable cleanup trial, run the real native uninstaller twice and verify the effects before package removal:

```sh
"$review_cli" quickquit uninstall
"$review_cli" quickquit uninstall
! "$review_cli" quickquit status
! launchctl print "$review_service" >/dev/null 2>&1
! pgrep -x QuickQuit >/dev/null
test ! -e /Applications/QuickQuit.app
test ! -e "$HOME/Applications/QuickQuit.app"
test ! -e "$review_agent"
! defaults read "$review_label" >/dev/null 2>&1
```

The native app and saved settings should be gone, and `status` should report absence with exit 1. Then remove the matching package with the isolated manager commands above and check the CLI link is gone. `./Uninstall\ QuickQuit.command` has the same native cleanup side effects.

### Review questions and troubleshooting

- **Runtimes and security.** Read `bin/quickquit` and inspect the actual PATH and symlink target in both manager environments. Test a pre-capability Bun plus Node and a separate caller `.env` fixture if available. Verify argv and exit codes, particularly absent-runtime exit 127 and unknown-command exit 2. Test npm local, global, root, skip and failure behavior in fixtures. A Node-only test needs a PATH assertion because an npm-installed CLI can legitimately prefer compatible Bun. Review package lifecycle approval and Bun trust edge cases.
- **Build and reproducibility.** Confirm temporary cache isolation, cleanup on failure and practical build times. Compare clean/legacy pack lists and try paths with spaces. Check installed app signature and version and select the right executable for the architecture. Review cancellation and concurrent writes to the same output before assuming atomic behavior.
- **macOS behavior.** Verify the LaunchAgent's real destination, one process after reinstall, no residual state after approved uninstallation, Keep Open persistence, Finder permission off/on, orderly quit and shortcut conflicts. Keep app Automation distinct from Terminal Automation. The Finder regression should leave Finder running. Use the application installed from this snapshot and keep the remote updater outside the local review.
- **Backward compatibility.** Try macOS 13 or 14 and Intel if available, Node 18, the newest npm policy you intend to support, application-folder permission fallbacks, existing installations and the Finder-launched `.command` flow. Compare the ad-hoc signature and minimum deployment target. Check update metadata on Git checkout versus ZIP builds. A ZIP has no Git commit metadata unless supplied through the build's existing mechanism.
- **Collect evidence.** Save exact commands, OS/CPU, tool versions, exit status, counts and elapsed times. Include the affected files and repro steps for findings. Keep the unit, fixture, desktop and hosted results distinct.

## 6. Remaining issues and release readiness

### Standards review

The parallel standards review found no material Bash or CommonJS style violation in the changed scripts. The regression script manually copies package inputs as well as validating the manifest-based tarball, so a future packaging layout change needs both lists checked. The contribution guide inherits a mismatch with the workflow's docs-only PR exclusion.

The shared installer still interpolates the application path into LaunchAgent XML. A destination containing XML special characters could make the plist invalid. It also copies the app before `launchctl bootstrap`, so launch failure can leave a copied but unloaded app. These behaviors predate the migration. They are review items and no source change was made in this documentation pass.

### Spec review

The parallel spec review flagged four coverage limits. The lifecycle guard only recognizes particular Bun metadata. CI's ambient PATH can weaken manager-specific runtime isolation. The package regression disables lifecycle hooks and builds directly. The launcher regression uses a stub old Bun and a real preload fixture, without separately running a historical Bun binary or a dotenv-specific fixture. Those conditions should remain visible in any release report.

### Release pending

- Independently verify the exact Node 18 floor, Intel and the declared macOS 13 deployment floor. The final runs below cover macOS 27.2.1 arm64 only. Keep Node built-ins, npm postinstall and the declared Node compatibility path until review supports any change.
- Complete the real native reinstall and uninstall on both manager paths in a disposable desktop. Verify background activation, preference removal, duplicate prevention and npm approval policy. The owner's six functional observations are positive and do not cover every lifecycle case.
- Run hosted GitHub Actions only after authority to do so. The workflow matrix still needs evidence for macOS 15 arm64, macOS 15 Intel, macOS 26, the Ubuntu Node 18 job, and the live Finder/shortcut/install assertions.
- Confirm the package manifest, release notes, package file list and version after the owner authorizes v1.3.0. Review the publication hook and registry policy at that point. The recorded candidate version is 1.2.0.
- Fresh per-build caches trade reuse for portability. A previous source-tree cache can still increase a Bun folder install's size. Distribution tarballs exclude it. Review a malicious or accidental preload via caller config at the CLI boundary without relying on a full app install.

## 7. Final local verification for this record

The final runs used macOS 27.2.1 (26B131) on arm64, Apple Swift 6.4.2, Bun 1.4.5, Node 26.13.0 with npm 11.20.0, Node 22.22.3 for the separate compatibility run, and ShellCheck 0.11.0. Build, package and app output used temporary directories. The actual installed QuickQuit and its preferences were outside the test scope.

| Command and final check | Observed result | Recorded time |
| --- | --- | --- |
| `time bun run test` with `SWIFTFLAGS=-warnings-as-errors` and temporary `QUICKQUIT_BUILD_DIR` | 20 Swift checks and 19 Bun CLI tests passed | 1.061 s total, Bun runner 70 ms |
| `time bun run build` with the same variables, then the metadata and signature commands in section 5 | Signed bundle built, Info.plist lint succeeded, version matched 1.2.0, Finder usage text was present, minimum macOS was 13.0 | 25.593 s build |
| `time node --test Tests/cli.test.js` on Node 26.13.0 | 19 passed, 0 failed or skipped | 0.833 s total, runner 739.88 ms |
| `time /path/to/node-22.22.3 --test Tests/cli.test.js` using the locally installed Node 22 binary | 19 passed, 0 failed or skipped | 0.155 s total, runner 129.78 ms |
| `export SWIFTFLAGS=-warnings-as-errors` followed by `/usr/bin/time -p bun run test:package` | Bun folder package and signed build passed from both clean and legacy-cache checkouts. Bun tarballs excluded the caches. Temporary build workspaces were cleaned up. | 70.04 s total |
| `/usr/bin/time -p bun run test:package npm` with the same flags | npm tarball installs and signed builds passed for both checkout states, including cache exclusion and cleanup | 70.92 s total |
| `time bun pm pack --dry-run` and the two real pack commands plus `tar -tzf`, `diff -u` and `tar -tvzf` from section 5 | Both archives contained the same 18 paths, no generated caches, and correct entry modes | 0.019 s for dry-run, 0.432 s for whole tool call |
| `bun add -g "$qq_tar" --ignore-scripts`, `quickquit --version`, `quickquit --help`, `quickquit unknown`, `bun remove -g quickquit` with Node absent from scratch PATH | Version and usage matched, unknown command exited 2, package removal removed link | Bun install 8 ms, removal 2 ms |
| `npm install -g "$qq_tar" --prefix "$qq_prefix" --cache "$qq_cache" --offline --no-audit --no-fund --foreground-scripts`, `quickquit --version` and `npm uninstall -g quickquit --prefix "$qq_prefix" --cache "$qq_cache" --offline` with Bun absent from scratch PATH | npm 11.20.0 ran the real JavaScript hook with a scratch copy of the native installer replaced by a marker script. The probe confirmed the unique build directory was present, and CLI version and package removal passed. npm printed its allowScripts warning and the hook marker was present. | npm removal 77 ms, entire tool call about 0.91 s |
| `bash -n`, executable checks, `time shellcheck` with section 5's full list, Ruby YAML parsing and `git diff v1.2.0 --check` | All passed. The YAML check also parsed each workflow shell block with Bash. | ShellCheck 0.135 s |
| `zip -q … -@`, `unzip -tq`, `unzip -Z1`, extraction, mode checks and `QUICKQUIT_BUILD_DIR="$zip_stage/test-output" bun run test` from the extracted copy | Verified a 44-file source ZIP against the explicit manifest, preserved both new executable modes and passed 39 unit checks from the extraction. `bun pm pack --dry-run` from the extraction still reported 18 paths. | Extracted unit run 1.927 s total, Bun runner 409 ms |

The package timing commands initially used an inline assignment before zsh's reserved `time` word and failed to parse. Exporting the build flags and using `/usr/bin/time -p` fixed the harness. An initial scratch lifecycle smoke command returned 127 during a wrapper check before the package exercise. The rerun omitted the wrapper and performed the complete isolated CLI/hook checks. Neither harness error was a QuickQuit test failure. The earlier Bun warm fixture failure was a QuickQuit failure before the cache fix.

The final agent verification excludes live Finder and LaunchAgent changes on this Mac. The owner-reported desktop results appear in section 4. Checks for Node 18 in the local installation and the usual Homebrew locations found no installed binary. Hosted CI was outside this local record.

## 8. Transfer ZIP checklist

The source ZIP should include current working copies of tracked files, the two new executable scripts and this record. In particular keep `Sources/`, `Tools/`, `Tests/`, `bin/`, `lib/`, `scripts/`, both `.command` files, `QuickQuit.png`, manifest, build scripts, license, docs, `.github/`, `.editorconfig`, `.gitattributes`, and `.gitignore`. A distribution tarball is a smaller install input with a different file set.

Exclude:

- Git metadata and local history (`.git`, hooks, reflogs, worktree files), and personal agent/tool configuration such as `.claude`, `.codex`, `.agents` and any local instructions containing private context.
- Generated `build/`, `.build/`, `DerivedData/`, `.swiftpm/`, `QuickQuit.app`, `QuickQuit.iconset`, test binaries, `ModuleCache/`, `*.pcm`, generated Swift module files, package `*.tgz` and earlier ZIPs. The working checkout contains an ignored `build/` directory.
- `node_modules/`, Bun global/cache folders, npm cache and debug logs, manager-generated scratch files, editor settings (`.idea/`, `.vscode/`), `.DS_Store`, `__MACOSX`, workspace-user data, swap and backup files.
- Credentials, `.npmrc` or `bunfig.toml` with registry credentials, any `.env` or `.env.*`, keychains, SSH/AWS credentials, private keys, signing identities and provisioning files (`*.p12`, `*.cer`, `*.mobileprovision`, `*.provisionprofile`). Exclude exported preferences, LaunchAgents, personal logs and absolute-path snapshots.

From the original repository, use an explicit file list to build a local transfer ZIP. Review that list before creating the archive. Run the path comparison while still in the original repository:

```sh
zip_stage="$(mktemp -d /tmp/quickquit-transfer.XXXXXX)"
{ git ls-files --cached; printf '%s\n' bin/quickquit Tests/package-cache.test.sh BUN_MIGRATION.md; } |
    LC_ALL=C sort -u > "$zip_stage/files"
less "$zip_stage/files"
zip -q "$zip_stage/QuickQuit-review.zip" -@ < "$zip_stage/files"
unzip -tq "$zip_stage/QuickQuit-review.zip"
unzip -Z1 "$zip_stage/QuickQuit-review.zip" | LC_ALL=C sort > "$zip_stage/zipped"
diff -u "$zip_stage/files" "$zip_stage/zipped"
unzip -q "$zip_stage/QuickQuit-review.zip" -d "$zip_stage/extracted"
test -x "$zip_stage/extracted/bin/quickquit"
test -x "$zip_stage/extracted/Tests/package-cache.test.sh"
```

A ZIP recipient will not have the tagged baseline. If they need to inspect exact hunks, provide a separate reviewed local patch made from `git diff --binary v1.2.0 --` plus `git diff --binary --no-index -- /dev/null` for each of the two new executables. These commands read the worktree and the local tag. The patch can accompany the ZIP without a Git history.

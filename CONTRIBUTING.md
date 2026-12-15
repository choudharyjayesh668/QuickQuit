# Contributing to QuickQuit

Thank you for your interest in QuickQuit. Contributions of every size are welcome: bug reports, ideas, documentation fixes, tests, and code. You do not need to be an experienced macOS developer to help.

By taking part you agree to follow the [Code of Conduct](CODE_OF_CONDUCT.md).

## Contents

- [Ways to contribute](#ways-to-contribute)
- [Reporting bugs](#reporting-bugs)
- [Requesting features](#requesting-features)
- [Development environment](#development-environment)
- [Contribution workflow](#contribution-workflow)
- [Branch naming](#branch-naming)
- [Commit messages](#commit-messages)
- [Coding standards](#coding-standards)
- [Testing requirements](#testing-requirements)
- [Submitting a pull request](#submitting-a-pull-request)
- [Code review and approval](#code-review-and-approval)
- [AI usage policy](#ai-usage-policy)
- [Versioning and releases](#versioning-and-releases)
- [License](#license)

## Ways to contribute

- Report a bug or suggest a feature.
- Improve the documentation.
- Add or improve tests.
- Fix an open [issue](https://github.com/choudharyjayesh668/QuickQuit/issues). Issues labelled `good first issue` are a good place to start.

For a large change or a change in behavior, please open an issue first so the approach can be agreed before you spend time on it. Small fixes can go straight to a pull request.

## Reporting bugs

1. Search the [existing issues](https://github.com/choudharyjayesh668/QuickQuit/issues) to see whether it is already reported.
2. Open a [bug report](https://github.com/choudharyjayesh668/QuickQuit/issues/new?template=bug_report.yml) and fill in the form.
3. Leave out passwords, personal documents, and other private data.

Security problems must not be reported in public issues. Follow [SECURITY.md](SECURITY.md) instead.

## Requesting features

Open a [feature request](https://github.com/choudharyjayesh668/QuickQuit/issues/new?template=feature_request.yml). Describe the problem you want solved, not only the solution you have in mind. QuickQuit is deliberately small, so requests that keep it small and safe are the most likely to be accepted.

## Development environment

You need:

- macOS 13 or newer
- Apple Command Line Tools with a Swift 6 compiler (`xcode-select --install`). Full Xcode is not required.
- Git
- [Bun](https://bun.sh/) 1.4.5 or newer, to run the development build and test scripts
- [Node.js](https://nodejs.org/) 18 or newer, only when checking npm and Node.js compatibility

There are no third-party dependencies. Build and test commands can run directly after cloning, and Bun does not generate a lockfile for the empty dependency graph.

Check your tools:

```sh
swift --version
xcode-select -p
```

Build and test:

```sh
bun run build  # creates build/QuickQuit.app
bun run test   # runs the Swift unit tests and the command-line unit tests
```

`bun run test` runs both suites, which you can also run on their own:

```sh
bun run test:swift   # Swift unit tests for the quit policy
bun run test:cli     # command-line and npm postinstall unit tests, using Bun
node --test Tests/cli.test.js # verify compatibility with the supported Node.js runtime
```

Neither suite installs, launches, or removes anything on your Mac. Running `bun install` inside the repository does not set up the app either: there are no external dependencies, and the npm `postinstall` step only acts on a global install (`npm install -g`).

To try your build without installing it:

```sh
open build/QuickQuit.app
```

Only one copy of QuickQuit runs at a time. If you have an installed copy, a second copy exits immediately, so remove the installed one first with `./Uninstall\ QuickQuit.command`.

> **Warning:** Control+Shift+Q asks every open Dock app to quit, including your editor and Terminal. Save your work before testing the shortcut by hand.

## Contribution workflow

1. **Fork** the repository: click **Fork** at the top right of the [repository page](https://github.com/choudharyjayesh668/QuickQuit).

2. **Clone** your fork and add the original repository as `upstream`:

   ```sh
   git clone https://github.com/YOUR-USERNAME/QuickQuit.git
   cd QuickQuit
   git remote add upstream https://github.com/choudharyjayesh668/QuickQuit.git
   ```

3. **Create a branch** from an up-to-date `main`:

   ```sh
   git fetch upstream
   git switch -c fix/short-description upstream/main
   ```

4. **Make your change.** Keep it focused on one thing.

5. **Build and test:**

   ```sh
   bun run build
   bun run test
   ```

6. **Update the documentation** if behavior, installation, or usage changed, and add a line to the `Unreleased` section of [CHANGELOG.md](CHANGELOG.md) for anything users will notice.

7. **Commit** with a clear message (see [Commit messages](#commit-messages)):

   ```sh
   git add <files>
   git commit -m "fix: describe the change"
   ```

8. **Push** the branch to your fork:

   ```sh
   git push origin fix/short-description
   ```

9. **Open a pull request** against `main` and fill in the template.

10. **Respond to review.** Push further commits to the same branch; the pull request updates automatically.

## Branch naming

Use a short prefix and a few words in lowercase, separated by hyphens:

| Prefix | Use for | Example |
| --- | --- | --- |
| `feat/` | New features | `feat/custom-exclusion-list` |
| `fix/` | Bug fixes | `fix/installer-reinstall-race` |
| `docs/` | Documentation only | `docs/clarify-uninstall` |
| `test/` | Tests only | `test/quit-policy-cases` |
| `chore/` | Maintenance, CI, tooling | `chore/update-ci-runner` |

## Commit messages

Follow the [Conventional Commits](https://www.conventionalcommits.org/) style:

```text
<type>: <short summary in the imperative mood>

<optional body explaining what changed and why>
```

Common types are `feat`, `fix`, `docs`, `test`, `refactor`, and `chore`. For example:

```text
fix: wait for launchd to unload the agent before reinstalling
```

Keep the summary under about 72 characters. Reference related issues in the body, for example `Fixes #12`.

Release automation reads the commits that land on `main`. When squash-merging, use a Conventional Commit as the squash title, such as `fix(settings): restore the minimized window`. Mark breaking changes with `!` before the colon or a `BREAKING CHANGE:` footer. Keep Git's `This reverts commit <SHA>` line in a revert, or use `Reverts: <SHA>` in the squash commit body so the workflow can identify the original change.

## Coding standards

Project principles:

- Keep QuickQuit small and native to macOS.
- Ask apps to quit normally. Never force-quit them.
- Keep Finder and essential system processes excluded.
- Preserve the LaunchAgent's start-at-login and relaunch behavior, and avoid repeated alerts or restart loops.
- Do not add dependencies unless they solve a clear need that has been discussed in an issue.
- Do not add network access, analytics, or new permission requirements without prior discussion.

Swift:

- The code is built in Swift 6 language mode and must compile without warnings. CI builds with `-warnings-as-errors`.
- Indent with 4 spaces and follow the style of the surrounding code.
- Keep logic that can be tested without side effects (such as the rules in `Sources/QuitPolicy.swift`) separate from AppKit and launchd code.
- Use only APIs available on macOS 13. The build's deployment target enforces this.

Shell scripts:

- Use `bash` with `set -euo pipefail` where a failure should stop the script.
- Quote variables and paths. File names in this project contain spaces.
- Scripts must pass [ShellCheck](https://www.shellcheck.net/). CI runs it; to run it locally, install it (for example with `brew install shellcheck`) and run:

  ```sh
  shellcheck build.sh test.sh Tests/finder-windows.e2e.sh Tests/keep-open-list.e2e.sh Tests/package-cache.test.sh \
    scripts/install.sh scripts/uninstall.sh bin/quickquit "Install QuickQuit.command" "Uninstall QuickQuit.command"
  ```

- Installation logic lives only in `scripts/install.sh` and `scripts/uninstall.sh`. The `.command` files and the `quickquit` command are thin wrappers around them; do not duplicate the logic there.
- The install and uninstall scripts must stay safe to run repeatedly and must never need `sudo`.

JavaScript (the `quickquit` command):

- Dependency-free CommonJS runs on Bun and stays compatible with Node.js 18 for npm users.
- Indent with 4 spaces.
- Code that touches the system goes through the `deps` object in `lib/quickquit.js`, so that it can be replaced in tests.
- The `postinstall` step must do nothing unless the install is global, on macOS, and not running as root.

The [.editorconfig](.editorconfig) file sets indentation and line endings for editors that support it. The project has no automatic code formatter.

## Testing requirements

- `bun run build` and `bun run test` must both succeed before you open a pull request.
- Add or update unit tests in `Tests/main.swift` when you change which apps are asked to quit.
- Add or update unit tests in `Tests/cli.test.js` when you change the `quickquit` command or the `postinstall` step.
- Run `bun run test:package` and `bun run test:package npm` for build or packaging changes. These check signed builds and tarball contents from clean and previously built checkouts in temporary directories.
- Run `bun run test:keep-open` when you change how the Keep apps open list finds apps. It builds QuickQuit, runs a copy under a test bundle ID next to an installed one, and reads its Settings window. It adds fake apps to `~/Applications`, removes them afterwards, and never presses the shortcut. Your terminal needs Accessibility permission (**System Settings → Privacy & Security → Accessibility**).
- Use the [macOS desktop checks](#macos-desktop-checks) for changes to the installers, LaunchAgent, Finder integration, or keyboard shortcut. Describe the checks you ran in the pull request.

CI runs on every pull request, on macOS 15 (Apple silicon and Intel) and macOS 26. It:

- uses Bun for development tests and builds, and checks Node.js 18 compatibility for the published CLI;
- runs all unit tests, builds the app with warnings treated as errors, and verifies the app bundle;
- runs the Finder window test against the runner's Finder;
- installs the package globally with both Bun and npm, checks that QuickQuit is running, reinstalls it to check for duplicates, and checks that `quickquit uninstall` removes the app and its LaunchAgent.

### macOS desktop checks

Run these blocks from the repository in **Terminal.app** while logged in at the desktop. Save your work and close other apps and Finder windows before testing. Use a Mac or VM with no existing QuickQuit installation or preferences because the uninstaller removes both.

**Prepare a local tarball and separate package directories**

```sh
qq_label=local.quickquit.QuickQuit
qq_service="gui/$(id -u)/$qq_label"
qq_agent="$HOME/Library/LaunchAgents/$qq_label.plist"
qq_system_path=/usr/bin:/bin:/usr/sbin:/sbin
qq_clean() {
    test ! -e /Applications/QuickQuit.app &&
        test ! -e "$HOME/Applications/QuickQuit.app" &&
        test ! -e "$qq_agent" &&
        ! launchctl print "$qq_service" >/dev/null 2>&1 &&
        ! pgrep -x QuickQuit >/dev/null &&
        ! defaults read "$qq_label" >/dev/null 2>&1
}
qq_clean && qq_tmp="$(mktemp -d "${TMPDIR:-/tmp}/quickquit-desktop.XXXXXX")" &&
    mkdir -p "$qq_tmp/bun-bin" "$qq_tmp/bun-global" &&
    ln -s "$(command -v bun)" "$qq_tmp/bun-bin/bun" &&
    qq_tar="$(bun pm pack --quiet --destination "$qq_tmp")" &&
    printf 'Test package: %s\n' "$qq_tar"
```

Continue only after the test package path prints. Keep using the same Terminal session. Each check should succeed before you continue.

**Test Finder directly and install with Bun**

```sh
QUICKQUIT_BUILD_DIR="$qq_tmp/build" bun run test:finder

qq_bun() {
    PATH="$qq_tmp/bun-bin:$qq_system_path" BUN_INSTALL_BIN="$qq_tmp/bun-bin" \
        BUN_INSTALL_GLOBAL_DIR="$qq_tmp/bun-global" "$@"
}
qq_running() {
    "$@" status &&
        test "$(pgrep -x QuickQuit | wc -l | tr -d ' ')" = 1 &&
        { test ! -e /Applications/QuickQuit.app || test ! -e "$HOME/Applications/QuickQuit.app"; } &&
        launchctl print "$qq_service" >/dev/null &&
        test "$(plutil -extract RunAtLoad raw -o - "$qq_agent")" = true &&
        test "$(plutil -extract KeepAlive raw -o - "$qq_agent")" = true
}
qq_bun bun add -g "$qq_tar" --ignore-scripts
qq_bun quickquit --version
qq_bun quickquit install
qq_running qq_bun quickquit
```

Allow Terminal to control Finder if macOS prompts. The Finder test expects windows to stay open with the setting off and close with it on while Finder stays running.

**Test the shortcut and Keep Open**

```sh
open -a Calculator
open -a TextEdit
open -b "$qq_label"
```

In QuickQuit’s settings, select **Calculator** and **Terminal** under **Keep apps open**. Leave **Also close Finder windows** off. Confirm Calculator and TextEdit are both running, then press **Control+Shift+Q**. Calculator and Terminal should stay open, and TextEdit should quit.

```sh
defaults read "$qq_label" KeepOpenBundleIDs
pgrep -x Calculator
! pgrep -x TextEdit
```

Enable **Also close Finder windows** in QuickQuit, open a test window with `open -a Finder "$qq_tmp"`, and press **Control+Shift+Q** again. Allow QuickQuit to control Finder if prompted. This time the window should close and Finder should stay running.

```sh
test "$(osascript -e 'tell application "Finder" to count windows')" = 0
pgrep -x Finder
```

**Test reinstall, relaunch, and removal**

```sh
qq_bun bun add -g "$qq_tar" --ignore-scripts
qq_bun quickquit install
qq_running qq_bun quickquit
qq_pid="$(pgrep -x QuickQuit)"
kill -TERM "$qq_pid"
for qq_attempt in $(seq 1 25); do
    qq_new_pid="$(pgrep -x QuickQuit || true)"
    if [ -n "$qq_new_pid" ] && [ "$qq_new_pid" != "$qq_pid" ]; then break; fi
    sleep 1
done
test -n "$qq_new_pid" && test "$qq_new_pid" != "$qq_pid"
qq_running qq_bun quickquit
defaults read "$qq_label" KeepOpenBundleIDs | grep -F com.apple.calculator

qq_bun quickquit uninstall
qq_bun quickquit uninstall
! qq_bun quickquit status
qq_clean
qq_bun bun remove -g quickquit
test ! -e "$qq_tmp/bun-bin/quickquit" && test ! -L "$qq_tmp/bun-bin/quickquit"
```

For a separate login test, sign out and back in while QuickQuit is installed. Run `launchctl print "gui/$(id -u)/local.quickquit.QuickQuit"` and `pgrep -x QuickQuit`. Both should succeed before you open QuickQuit manually.

**Repeat with npm and Node.js**

Use the same tarball after the Bun check and cleanup. This exercises npm’s automatic setup and the CLI’s Node.js fallback.

```sh
qq_npm_exe="$(command -v npm)"
mkdir -p "$qq_tmp/node-bin"
ln -s "$(command -v node)" "$qq_tmp/node-bin/node"
qq_npm() (
    cd "$qq_tmp" || exit 1
    PATH="$qq_tmp/node-bin:$qq_tmp/npm/bin:$qq_system_path" \
        npm_config_prefix="$qq_tmp/npm" npm_config_cache="$qq_tmp/npm-cache" "$@"
)
qq_npm "$qq_npm_exe" install -g "$qq_tar" --foreground-scripts
qq_running qq_npm quickquit
qq_npm "$qq_npm_exe" install -g "$qq_tar" --foreground-scripts
qq_running qq_npm quickquit
qq_npm quickquit uninstall
! qq_npm quickquit status
qq_clean
qq_npm "$qq_npm_exe" uninstall -g quickquit
test ! -e "$qq_tmp/npm/bin/quickquit" && test ! -L "$qq_tmp/npm/bin/quickquit"
```

If npm prompts for lifecycle approval, follow its instructions to allow `quickquit` and rerun the install. For the original source installation, run `./Install\ QuickQuit.command`, verify with `qq_running ./bin/quickquit`, then run `./Uninstall\ QuickQuit.command` and `qq_clean`.

## Submitting a pull request

- Fill in every section of the [pull request template](.github/PULL_REQUEST_TEMPLATE.md).
- Link the related issue with `Fixes #123` or `Refs #123`.
- Keep the pull request focused. Unrelated changes belong in separate pull requests.
- State the macOS and Swift versions you tested with.
- Do not commit the `build/` folder, app bundles, signing identities, certificates, personal data, or secrets.
- Complete the AI usage disclosure.

## Code review and approval

- The maintainer, [@choudharyjayesh668](https://github.com/choudharyjayesh668), reviews every pull request.
- A pull request needs the maintainer's approval and passing CI checks before it is merged. Only the maintainer merges.
- Review looks at correctness, safety (no force-quitting, system apps excluded), simplicity, tests, and documentation.
- You may be asked for changes. That is a normal part of review, not a rejection.
- This is a volunteer-maintained project, so reviews can take some time. If a pull request has had no response after two weeks, a polite comment on it is welcome.

## AI usage policy

You may use AI tools (for example ChatGPT, Claude, GitHub Copilot, or Cursor) to help with a contribution. Using AI does not disqualify a contribution, and contributions are judged on their quality, not on how they were produced.

Every pull request must include an AI usage disclosure. The pull request template has a section for it. State:

1. **Whether AI tools were used.** "No AI tools were used" is a complete answer.
2. **Which tools**, if any.
3. **Which parts** of the contribution were AI-assisted: code, tests, documentation, commit messages, or the pull request text.
4. **That you reviewed, tested, and verified** the AI-assisted parts yourself.

You remain fully responsible for everything you submit, whether or not AI helped produce it. That includes:

- **Correctness:** you understand the change and can explain it during review.
- **Security:** the change introduces no vulnerabilities, secrets, or unsafe behavior.
- **Licensing:** you have the right to submit the content under the MIT License, and it does not copy code that is incompatible with that license.
- **Compliance:** the change follows this guide and the Code of Conduct.

Pull requests with untested or unreviewed AI output, or with an inaccurate disclosure, may be closed. Disclosure is not needed for trivial editor assistance such as spell checking or single-line autocomplete.

The same policy applies to issues: if an AI tool wrote a bug report or feature request for you, check that it is accurate before posting it.

The project's own AI usage is disclosed in the [README](README.md#ai-usage-disclosure) and in [CREDITS.md](CREDITS.md).

## Versioning and releases

The [npm release workflow](.github/workflows/npm-release.yml) runs hourly on this repository's `main` branch. It waits for at least 24 hours after the latest non-release change on `main`, using both Git commit time and GitHub's recorded branch arrival time. A push resets the clock, including documentation-only and backdated commits. If GitHub has yet to report the push, the workflow waits for a later run. Scheduled runs may also start later when GitHub Actions is busy.

The workflow reads Conventional Commits since the highest stable `vMAJOR.MINOR.PATCH` tag reachable from `main`. A breaking change bumps the major version, `feat` bumps the minor version, and `fix` bumps the patch version. The highest applicable bump wins. Other commit types, including `docs`, `chore`, `test`, `ci`, and `style`, contribute only when they declare a breaking change. Git reverts and `Reverts: <SHA>` footers cancel unreleased changes, and reverting a revert restores the original change. Use a referenced revert so the workflow can recognize it when other changes are also present.

Add user-facing changes to the `Unreleased` section of [CHANGELOG.md](CHANGELOG.md). The workflow moves those entries into a dated version section and uses them in the GitHub release. It uses qualifying commit summaries when the section is empty. The workflow also updates [package.json](package.json), which supplies the version for the npm package, CLI, and native app.

The release candidate passes the Bun and Swift checks, signed macOS build, package checks, and real install, reinstall and uninstall tests on a disposable GitHub-hosted Mac. After checking that `main` still points to the tested source, the workflow pushes `chore(release): vX.Y.Z`, publishes the exact tested tarball to npm, pushes the matching tag, and creates the GitHub release. The existing DMG workflow then builds the ad-hoc signed download.

### Set up npm Trusted Publishing

1. In the GitHub repository, open **Settings → Environments** and create `npm-release`. Under **Deployment branches and tags**, choose **Selected branches and tags** and allow only the `main` branch. This binds npm authorization to the production environment.
2. As a maintainer of the existing `quickquit` package, open **npmjs.com → Packages → quickquit → Settings → Trusted publishing** and add a **GitHub Actions** publisher.
3. Enter `choudharyjayesh668` as the organization or user, `QuickQuit` as the repository, `npm-release.yml` as the workflow filename, and `npm-release` as the environment. Enable **Allow npm publish** and leave **Allow npm dist-tag** disabled. Save the publisher. [npm Trusted Publishing documentation](https://docs.npmjs.com/trusted-publishers/)
4. Keep 2FA enabled. The GitHub-hosted publish job uses npm's short-lived OIDC authentication and generates provenance for this public package. The repository needs no npm secret. The first successful publish must occur within two days of saving the publisher, so configure it when the first release is expected within that window.

### Run, pause, or recover a release

- To start a fresh run, open **Actions → npm release → Run workflow**, select `main`, and run it. Manual runs use the same 24-hour gate. After a failure, use a fresh run from `main` so it can see any release commit or tag written by the earlier attempt.
- To pause new scheduled and manual attempts, set the repository Actions variable `NPM_RELEASES_PAUSED` to `true` in **Settings → Secrets and variables → Actions → Variables**. Remove it or set it to `false` to resume. Cancel an in-progress run separately if needed.
- If checks fail or `main` advances during validation, the next run recalculates the candidate. If branch protection rejects the release commit, publishing stops. Direct automation requires repository rules to permit the workflow's `GITHUB_TOKEN` to push the release commit to `main` and create the release tag. Keep the existing rules in place and resolve the release process with maintainers if the rules prohibit those writes.
- If the version commit was pushed but npm publishing failed, fix the Trusted Publisher or registry issue and run again. The existing release commit identifies the same version and the SHA-512 integrity of the validated archive. The workflow rebuilds and verifies that exact package before retrying the publish. Later commits restart the clock and are eligible for the following version. If npm already has the matching archive, the workflow resumes at the Git tag and GitHub release.
- A conflicting tag or npm archive stops the workflow for maintainer review. If a qualifying change was reverted after the version commit and the package is still unpublished, first verify that npm and GitHub have no release for that version, then revert the release metadata commit through your normal review process and retry. A published npm version stays immutable.
- If npm and the GitHub release succeeded but a DMG asset is missing, an eligible run with no new npm release due retries the latest managed release's DMG. You can also rerun the failed job or dispatch **Release DMG** with the published version. For local verification use `node --test Tests/npm-release.test.js` and `bash .github/scripts/validate-npm-release.sh /absolute/path/quickquit.tgz --skip-desktop`.

## License

By contributing, you agree that your contribution is provided under the project's [MIT License](LICENSE). You keep the copyright in your contribution.

<p align="center">
  <img src="./assets/readme/hero.svg" width="100%" alt="QuickQuit: press Control+Shift+Q to ask open Dock apps to quit. Apps with unsaved changes ask to save first, and Finder and menu bar apps stay open by default.">
</p>

<p align="center">
  <a href="https://github.com/choudharyjayesh668/QuickQuit/actions/workflows/ci.yml"><img src="https://github.com/choudharyjayesh668/QuickQuit/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="License: MIT"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-black?logo=apple" alt="macOS 13 or newer">
</p>

<p align="center">
  <a href="#quick-start">Quick start</a> ·
  <a href="#how-it-works">How it works</a> ·
  <a href="#installation">Installation</a> ·
  <a href="#troubleshooting">Troubleshooting</a> ·
  <a href="#security-and-privacy">Security</a>
</p>

QuickQuit is a tiny native macOS utility. Press **Control+Shift+Q** and it asks every open app in your Dock to quit, the same way choosing **Quit** in each app would. Apps with unsaved work still show their usual save prompts. QuickQuit never force-quits anything.

> [!NOTE]
> **Early release:** QuickQuit is distributed as source code that is built on your own Mac, whichever way you install it. The app is ad-hoc signed, not Developer ID signed or notarized. Read [Installation](#installation) and [Security and privacy](#security-and-privacy) before installing.

## Quick start

On a Mac with macOS 13 or newer and the Apple Command Line Tools (Swift 6) installed, see [Prerequisites](#prerequisites):

```sh
git clone https://github.com/choudharyjayesh668/QuickQuit.git
cd QuickQuit
./Install\ QuickQuit.command
```

QuickQuit appears in the Dock when it is ready. Save your work, then press **Control+Shift+Q**.

## How it works

At the end of a work session you may have a dozen apps open. macOS has no built-in shortcut to close them all, so you quit each one by hand. QuickQuit gives you one shortcut that asks all of them to quit at once, without risking unsaved work.

| When you press Control+Shift+Q | What happens |
| --- | --- |
| Normal Dock apps (Safari, Mail, Notes, …) | Receive a normal quit request and quit |
| Apps with unsaved changes | Show their usual save prompt. You can save, discard, or cancel |
| Finder, the Dock, SystemUIServer, loginwindow, QuickQuit | Never asked to quit |
| Finder windows | Left open, unless you turn on [Also close Finder windows](#close-finder-windows) |
| Finder and Desktop Quick Look previews | Dismissed when [Accessibility access](#dismiss-quick-look-previews) is granted and macOS exposes the preview's close control |
| Menu bar utilities | Left open by default. Eligible apps receive a normal quit request if you turn on [Also quit background apps](#quit-background-apps) |
| Background-only services and embedded helpers | Excluded from the background option |
| Apps on your [Keep Open list](#keep-apps-open) | Left alone |

### Features

- Registers **Control+Shift+Q** as a global keyboard shortcut.
- Starts at login and reopens itself if it exits, using a macOS LaunchAgent.
- If another app already uses the shortcut, shows one alert, keeps running, and retries every 30 seconds.
- No analytics, and no network requests unless you click [Check for Updates…](#updating). Needs no Accessibility or Input Monitoring permission.
- A Keep Open list of apps that the shortcut never quits, set from the Dock menu or the settings window.
- Optionally [asks eligible menu bar apps to quit](#quit-background-apps).
- Optionally [closes Finder's windows](#close-finder-windows) too. Finder itself keeps running.
- Installs without `sudo`.

## Supported platforms

| Platform | Status |
| --- | --- |
| macOS 13 (Ventura) or newer, Apple silicon | Supported |
| macOS 13 (Ventura) or newer, Intel | Supported |
| Windows, Linux | Not supported. The installers stop with a message and change nothing |

QuickQuit is compiled with a macOS 13.0 deployment target. [GitHub Actions](.github/workflows/ci.yml) builds, tests, and installs it on macOS 15 (Apple silicon and Intel) and macOS 26 (Apple silicon). The automated checks press the shortcut only once, on a throwaway CI runner, to check that apps on the Keep Open list stay open. macOS 13 and 14 are not covered by CI.

## Prerequisites

- A Mac running macOS 13 or newer, where you are logged in at the desktop (not over SSH).
- Apple Command Line Tools with a Swift 6 compiler. Full Xcode is not required.
- For installing with Bun, development, and tests, use [Bun](https://bun.sh/) 1.4.5 or newer.
- For installing with npm, use [Node.js](https://nodejs.org/) 18 or newer, which includes npm.

Open **Terminal** (press Command+Space, type `Terminal`, press Return) and check your tools:

```sh
swift --version
xcode-select -p
```

If either command fails, install the Command Line Tools and follow the prompt that appears:

```sh
xcode-select --install
```

If `swift --version` shows a version older than 6, update the Command Line Tools in **System Settings → General → Software Update**.

## Installation

Each installation method builds the app on your Mac and sets it up the same way.

### Option 1: Terminal

```sh
git clone https://github.com/choudharyjayesh668/QuickQuit.git
cd QuickQuit
./Install\ QuickQuit.command
```

### Option 2: Download and double-click

1. On the [repository page](https://github.com/choudharyjayesh668/QuickQuit), click **Code → Download ZIP**.
2. Unzip the download.
3. Double-click **Install QuickQuit.command**.
4. If macOS blocks the file because it cannot verify the developer, first make sure you downloaded it from this repository. Then:
   - **macOS 15 or newer:** open **System Settings → Privacy & Security**, scroll down to **Security**, and click **Open Anyway**.
   - **macOS 13 or 14:** Control-click the file, choose **Open**, then click **Open** again.

### Option 3: npm

```sh
npm install -g quickquit
```

That one command installs the `quickquit` command and then, on macOS, builds, installs, and starts the app automatically. QuickQuit appears in the Dock when it is done. To confirm:

```sh
quickquit status
```

If QuickQuit did not start, npm skipped the setup step. Run it yourself:

```sh
quickquit install
```

npm skips the setup step when install scripts are turned off (`--ignore-scripts`), when a newer npm has not been told to allow them, or when you ran npm with `sudo`. Newer npm versions print a warning that `quickquit` has an install script; you can approve it up front with `npm install -g quickquit --allow-scripts=quickquit`.

Do not use `sudo` for QuickQuit's setup. If your npm needs `sudo` for global installs, run `sudo npm install -g quickquit` and then `quickquit install` as your normal user.

### Option 4: Bun

Bun support requires a release that includes the Bun launcher. To use the code in this checkout, see the [local package example](#examples).

```sh
bun add -g quickquit --ignore-scripts
quickquit install
quickquit status
```

Bun installs the command from the npm registry. The separate `quickquit install` command builds, installs, and starts the app. This option works with Bun alone for the command-line runtime.

### What installation does

Every option runs the same script, [`scripts/install.sh`](scripts/install.sh). In order, it:

1. Stops if the system is not macOS, if it is run as root, or if the Command Line Tools are missing. Nothing is changed in those cases.
2. Builds `QuickQuit.app` from the Swift source. The `quickquit` command puts the app bundle in a temporary folder that is deleted afterwards.
3. Chooses where to install: `/Applications` if you can write to it, otherwise `~/Applications`. It never asks for a password.
4. Stops any running copy of QuickQuit and unloads its LaunchAgent.
5. Deletes the previous `QuickQuit.app` from both Applications folders and copies the new one into place, so there is only ever one copy.
6. Writes the LaunchAgent `~/Library/LaunchAgents/local.quickquit.QuickQuit.plist`, replacing any earlier one.
7. Loads the LaunchAgent, which starts QuickQuit now, starts it at every login, and reopens it if it exits.

Because of steps 4 to 6, running any installer again is safe. You never end up with two apps, two LaunchAgents, or two running copies.

macOS may show a one-time **Background Items Added** notification. That is the LaunchAgent.

For a global package install, `bun pm bin -g` prints Bun's command directory and `npm root -g` prints npm's package directory.

## Updating

| Installed with | To update |
| --- | --- |
| Bun | `bun add -g quickquit@latest --ignore-scripts`, then `quickquit install` |
| npm | `npm install -g quickquit@latest` |
| Terminal | `git pull`, then `./Install\ QuickQuit.command` |
| ZIP download | Download the ZIP again and double-click **Install QuickQuit.command** |

**From QuickQuit itself:** open its settings (click its Dock icon) and click **Check for Updates…**. QuickQuit compares the commit it was built from with the newest commit on this repository's `main` branch. If `main` has changed, **Install** downloads that commit, builds it on your Mac with the same installer, and restarts QuickQuit, in about a minute. Your Keep Open list and settings stay. If the build fails, QuickQuit keeps running the version you had and offers to show the log. QuickQuit never checks by itself.

This installs whatever is on `main`, which can be newer than the latest npm release. A copy installed with Bun or npm, or from a ZIP download, doesn't know which commit it was built from, so the first check always offers an update.

Updating runs the installation steps above again: the old app is stopped and replaced by the new build, and the LaunchAgent is rewritten. With npm, run `quickquit install` afterwards if npm skipped the setup step.

## Uninstalling

| Installed with | To remove |
| --- | --- |
| Bun | `quickquit uninstall`, then `bun remove -g quickquit` |
| npm | `quickquit uninstall`, then `npm uninstall -g quickquit` |
| Terminal or ZIP download | Double-click **Uninstall QuickQuit.command**, or run `./Uninstall\ QuickQuit.command` |

The uninstallers run [`scripts/uninstall.sh`](scripts/uninstall.sh), which:

1. Unloads the LaunchAgent, so QuickQuit no longer starts at login or reopens.
2. Deletes `~/Library/LaunchAgents/local.quickquit.QuickQuit.plist`.
3. Quits QuickQuit.
4. Deletes `QuickQuit.app` from `/Applications` and `~/Applications`.
5. Deletes QuickQuit's saved preferences, including the Keep Open list.

**With Bun or npm, run `quickquit uninstall` first.** Removing the package on its own leaves the app installed and running. If you already removed the package, either reinstall it and run `quickquit uninstall`, or use **Uninstall QuickQuit.command** from this repository.

## Setup

QuickQuit can quit eligible apps without additional permissions. In Settings, you can [keep apps open](#keep-apps-open), [ask eligible background apps to quit](#quit-background-apps), or [close Finder's windows](#close-finder-windows). Finder window closing uses Automation, and [Quick Look dismissal](#dismiss-quick-look-previews) uses Accessibility. Look for QuickQuit's icon in the Dock after installation.

If you added QuickQuit under **System Settings → General → Login Items** yourself, remove that entry. The LaunchAgent already handles startup.

## Usage

1. Save your work.
2. Press **Control+Shift+Q**.
3. Each open Dock app receives a normal quit request. Apps with unsaved changes ask what to do, exactly as if you had quit them yourself.

Things to know:

- QuickQuit appears in the Dock while it is running. Its only window is the settings window.
- The shortcut only works while QuickQuit is running.
- An app can refuse or cancel a quit request. QuickQuit does not override that.

### Keep apps open

Apps on the Keep Open list are never asked to quit. Changes take effect on the next press; nothing needs restarting.

- **Dock menu** offers a checkmark for each eligible running Dock app. Right-click QuickQuit's Dock icon to open the menu.
- **Settings window** lists installed Dock apps and eligible running apps, including menu bar apps. Open Settings from QuickQuit's Dock icon or press **Command+,** while QuickQuit is active. To add a menu bar app to Keep Open, launch it, reopen Settings to refresh the list, then search for it and check its box. The same window has [Check for Updates…](#updating).
- **Terminal:** the list is stored as bundle identifiers, so it can be scripted:

  ```sh
  defaults write local.quickquit.QuickQuit KeepOpenBundleIDs -array com.spotify.client com.apple.Terminal
  defaults read local.quickquit.QuickQuit KeepOpenBundleIDs
  ```

### Quit background apps

Turn on **Also quit background apps** in Settings to include eligible menu bar apps when you press **Control+Shift+Q**. The setting is off by default. The shortcut may close important menu bar utilities, password managers, sync tools, and input-related apps.

QuickQuit checks the running app's accessory policy and verifies its main executable and standalone bundle in `/Applications` or `~/Applications`, including vendor folders. It excludes Apple background apps, embedded login items, and recognizable helpers and services.

#### Background Keep Open

When background quitting is enabled, search **Background Keep Open** and check each app you want to protect. The list includes eligible running accessory apps and validated installed bundles that declare accessory launch behavior. Apps that only switch to accessory mode at runtime first appear when QuickQuit observes them running in that mode.

Selections apply on the next shortcut press and survive restarts. Disabling background quitting hides the list and preserves the selections. A protected app stays open if it switches to regular Dock mode, even while background quitting is off. The general Keep Open list continues to protect its selected apps.

Use `defaults write` to replace the list with the given bundle identifiers. An empty `-array` clears it.

```sh
defaults write local.quickquit.QuickQuit BackgroundKeepOpenBundleIDs -array com.example.utility com.example.timer
defaults read local.quickquit.QuickQuit BackgroundKeepOpenBundleIDs
```

### Dismiss Quick Look previews

**Control+Shift+Q** can dismiss Finder and Desktop Quick Look previews independently of **Also close Finder windows**. Finder keeps running, and ordinary Finder windows stay open when that setting is off.

To enable dismissal, add or enable QuickQuit under **System Settings → Privacy & Security → Accessibility**. QuickQuit checks permission silently. If access is unavailable or macOS exposes no recognizable Quick Look close control, including in some fullscreen configurations, the shortcut continues and leaves the preview open.

### Close Finder windows

QuickQuit never quits Finder, so by default Finder's windows stay open. To close them when you press Control+Shift+Q, open the settings window and check **Also close Finder windows**. Finder keeps running; only its windows close. The setting takes effect on the next press.

- **Permission:** the first time the shortcut closes Finder's windows, macOS asks whether QuickQuit may control Finder. Click **Allow**. If you click **Don't Allow**, the windows stay open; change your answer under **System Settings → Privacy & Security → Automation → QuickQuit**.
- **After an update:** QuickQuit is rebuilt on your Mac each time it is installed, so macOS may ask again.
- **Terminal:**

  ```sh
  defaults write local.quickquit.QuickQuit CloseFinderWindows -bool true
  ```

## Keyboard shortcuts

| Shortcut | Where it works | What it does |
| --- | --- | --- |
| **Control+Shift+Q** | Everywhere | Asks eligible Dock apps to quit and includes eligible background apps when enabled |
| **Command+,** | While QuickQuit is the active app | Opens the settings window to choose apps to keep open |
| **Command+Q** | While QuickQuit is the active app | Quits QuickQuit. The LaunchAgent reopens it within about 10 seconds |

Control+Shift+Q follows the physical position of the Q key on a US keyboard. On other keyboard layouts that key may carry a different label. The shortcut cannot be changed without editing the source.

## Commands

Installing with Bun or npm adds the `quickquit` command. The launcher uses Bun when it is available and otherwise uses Node.js.

| Command | What it does |
| --- | --- |
| `quickquit install` | Builds, installs, and starts QuickQuit. Safe to run again; also repairs a broken installation |
| `quickquit uninstall` | Stops QuickQuit and removes the app and its LaunchAgent |
| `quickquit status` | Shows where the app is installed, its version, and whether it is loaded and running. Exits with code 0 only if everything is in place |
| `quickquit --version` | Prints the version of the npm package |
| `quickquit --help` | Shows the list of commands |

The command only manages the installation. It does not quit apps; only the keyboard shortcut does that.

## Examples

**End of the day.** Safari, Mail, Notes, and a TextEdit document with unsaved changes are open. Press Control+Shift+Q: Safari, Mail, and Notes quit, TextEdit asks whether to save, and Finder stays open.

**Check that QuickQuit is installed and running** (Bun or npm installation):

```sh
quickquit status
```

```text
App:          /Applications/QuickQuit.app (version 1.1.0)
LaunchAgent:  loaded (starts at login, reopens after it exits)
Running:      yes
```

**Check with macOS commands**

```sh
pgrep -lf QuickQuit
defaults read /Applications/QuickQuit.app/Contents/Info CFBundleShortVersionString
```

**Install a local build of the package with Bun**

```sh
git clone https://github.com/choudharyjayesh668/QuickQuit.git
cd QuickQuit
bun pm pack
bun add -g ./quickquit-*.tgz --ignore-scripts
quickquit install
```

**Install the command without setting up the app:**

```sh
bun add -g quickquit --ignore-scripts
# Or with npm:
QUICKQUIT_SKIP_POSTINSTALL=1 npm install -g quickquit
```

**Build and try it without installing:**

```sh
bun run build
open build/QuickQuit.app
```

Only one copy runs at a time. If an installed copy is already running, the second copy exits immediately.

**Run the tests:**

```sh
bun run test
```

## Project structure

<details>
<summary>Show the file tree</summary>

```text
QuickQuit/
├── Sources/
│   ├── main.swift               App: global shortcut, Dock menu, single-instance handling, alerts
│   ├── QuitPolicy.swift         Rules for which apps are asked to quit
│   ├── BackgroundApps.swift     Background app preference and bundle eligibility
│   ├── KeepOpen.swift           The Keep Open list and the apps you can choose from
│   ├── FinderWindows.swift      Optional closing of Finder's windows (off by default)
│   ├── SettingsWindow.swift     Settings window for the Keep Open list and the two opt-in settings
│   └── UpdateCheck.swift        Check for Updates…: compares with GitHub's main and installs it
├── scripts/
│   ├── install.sh               Builds, installs, and sets up the LaunchAgent
│   ├── uninstall.sh             Removes the app and the LaunchAgent
│   └── postinstall.js           Runs install.sh after a global npm install
├── bin/
│   ├── quickquit                Launches the command with Bun or Node.js
│   └── quickquit.js             JavaScript entry point for the command
├── lib/
│   └── quickquit.js             Logic behind the command and the npm postinstall step
├── Tools/
│   └── create-icns.swift        Packs the icon images into QuickQuit.icns
├── Tests/
│   ├── main.swift               Unit tests for the quit policy
│   ├── cli.test.js              Unit tests for the command and the postinstall step
│   ├── finder-windows.e2e.sh    End-to-end test for closing Finder's windows
│   └── keep-open-list.e2e.sh    End-to-end test for the Keep apps open list
├── assets/readme/               Images used in this README
├── QuickQuit.png                App icon source
├── build.sh                     Builds QuickQuit.app
├── test.sh                      Compiles and runs the Swift unit tests
├── Install QuickQuit.command    Double-click wrapper around scripts/install.sh
├── Uninstall QuickQuit.command  Double-click wrapper around scripts/uninstall.sh
├── package.json                 npm package definition and the version number
├── .github/                     Issue and pull request templates, CI workflow, Dependabot
├── CHANGELOG.md                 Notable changes
├── CONTRIBUTING.md              How to contribute, AI usage policy
├── CODE_OF_CONDUCT.md           Community standards
├── SECURITY.md                  How to report vulnerabilities
├── SUPPORT.md                   Where to get help
├── CREDITS.md                   Acknowledgements
├── CITATION.cff                 Citation metadata
└── LICENSE                      MIT License
```

The `build/` folder is generated by the build and is not part of the repository. The npm package contains `Sources/`, `scripts/`, `bin/`, `lib/`, `Tools/`, `QuickQuit.png`, `build.sh`, `package.json`, this README, and the license.

</details>

## Troubleshooting

**`npm install -g quickquit` fails with "Unsupported platform" (EBADPLATFORM).**
QuickQuit only works on macOS. npm refuses to install it on Windows and Linux.

**`npm install -g quickquit` finished, but QuickQuit is not in the Dock.**
npm may have skipped the setup step. Run `quickquit install`. See [Option 3](#option-3-npm) for why this happens.

**npm warns that `quickquit` has install scripts "not yet covered by allowScripts".**
That is npm asking you to approve the setup step, which is described under [What installation does](#what-installation-does). Approve it with `npm install -g quickquit --allow-scripts=quickquit`, or ignore the warning and run `quickquit install` if the app did not start.

**"QuickQuit must not be set up as root or with sudo."**
Run `quickquit install` again without `sudo`. QuickQuit runs inside your own login session and never needs administrator rights.

**"Apple Command Line Tools (the Swift compiler) were not found."**
Install them with `xcode-select --install`, then run the installer again (`npm install -g quickquit`, `quickquit install`, or **Install QuickQuit.command**).

**"The build failed. QuickQuit needs a Swift 6 compiler."**
Update the Command Line Tools in **System Settings → General → Software Update**.

**"macOS could not load its LaunchAgent."**
The installer was run without a desktop session, for example over SSH. Log in at the Mac's screen and run the installer again.

**"Install QuickQuit.command" cannot be opened because the developer cannot be verified.**
See step 4 of [Option 2](#option-2-download-and-double-click), or use [Option 1](#option-1-terminal), which avoids this prompt.

**Nothing happens when I press Control+Shift+Q.**
Run `quickquit status` or `pgrep -lf QuickQuit`. If QuickQuit is not running, run the installer again. If it is running, another app may own the shortcut. QuickQuit shows an alert about this only once and then retries every 30 seconds; quit the other app or change its shortcut and QuickQuit takes over.

**QuickQuit does not start at login.**
Open **System Settings → General → Login Items** and make sure QuickQuit is allowed under **Allow in the Background**. Then run the installer again.

**QuickQuit comes back after I quit it.**
That is intended: the LaunchAgent reopens it. To stop it for good, [uninstall it](#uninstalling).

**I ran `npm uninstall -g quickquit` and QuickQuit is still running.**
npm cannot remove the app. See [Uninstalling](#uninstalling).

**An app did not quit.**
It may be waiting for you to answer a save prompt. Menu bar apps stay open by default and must meet the [background app eligibility rules](#quit-background-apps) to receive a quit request.

Still stuck? See [SUPPORT.md](SUPPORT.md).

## Security and privacy

- QuickQuit has no analytics code. It makes no network requests until you click **Check for Updates…** in Settings. Then it asks `api.github.com` for the newest commit on this repository's `main` branch. Nothing about you or your Mac is sent beyond what any web request carries, such as your IP address.
- If you then click **Install**, QuickQuit downloads that commit's source code from `codeload.github.com` over HTTPS, and runs its `scripts/install.sh`, which builds and installs it as your user. That runs whatever code is on `main`, the same as installing from a fresh clone, so only use it if you trust this repository.
- QuickQuit reads the list of running apps locally and sends them normal quit requests. The settings window also reads the names and icons of the apps in your Applications folders; the Keep Open list stays in QuickQuit's local preferences.
- It does not request Accessibility or Input Monitoring access, and nothing it does needs `sudo`.
- If you turn on **Also close Finder windows** in Settings (off by default), QuickQuit sends Finder one Apple Event, "close every window", each time you press the shortcut. macOS asks for your permission (Automation) the first time. QuickQuit sends Finder nothing else and controls no other app this way.
- With Accessibility access, QuickQuit inspects Finder's accessibility windows and presses the close button of an identified Quick Look panel.
- Every installer compiles the app on your Mac. The result is ad-hoc signed and not notarized, so only install it from source you trust.
- A global npm install runs the app setup through `postinstall`. Set `QUICKQUIT_SKIP_POSTINSTALL=1` or use `--ignore-scripts` to turn it off. The documented Bun install runs setup when you call `quickquit install`. See [What installation does](#what-installation-does).
- To report a vulnerability, follow [SECURITY.md](SECURITY.md). Please do not open a public issue for security problems.

## Contributing

Bug reports, feature requests, and pull requests are welcome.

- Read [CONTRIBUTING.md](CONTRIBUTING.md) for setup, workflow, and coding standards.
- Follow the [Code of Conduct](CODE_OF_CONDUCT.md).
- [Report a bug](https://github.com/choudharyjayesh668/QuickQuit/issues/new?template=bug_report.yml) or [request a feature](https://github.com/choudharyjayesh668/QuickQuit/issues/new?template=feature_request.yml).

Every change must keep the core safety behavior: ask apps to quit normally, never force-quit, and keep essential system apps excluded.

## AI usage disclosure

QuickQuit is developed with AI assistance, and the project is open about it:

- GPT (OpenAI) and Claude (Anthropic) assisted with implementation and documentation, as recorded in [CREDITS.md](CREDITS.md).
- The open-source preparation of this repository (documentation, issue and pull request templates, unit tests, and CI workflow) and the npm packaging were done with Claude Code (Anthropic).

AI tools are assistants, not owners or maintainers. The maintainer decides what is merged and is responsible for the project.

Contributors may use AI tools too, and must say so in their pull request. See the [AI usage policy](CONTRIBUTING.md#ai-usage-policy).

## Credits

GPT (OpenAI) and Claude (Fable 5.2, Anthropic) assisted with development. See [CREDITS.md](CREDITS.md).

## License

QuickQuit is released under the [MIT License](LICENSE).

## Maintainer

QuickQuit is owned by **Jayesh Choudhary** ([@choudharyjayesh668](https://github.com/choudharyjayesh668)). Maintainers are: **Jayesh Choudhary** and **Md Afanul Haque** ([@md786-dotcom](https://github.com/md786-dotcom))

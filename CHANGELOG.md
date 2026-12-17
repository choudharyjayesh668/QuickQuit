# Changelog

All notable changes to QuickQuit are recorded in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and the project follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.5.1] - 2026-12-17

### Fixed

- Fixed a crash when Settings lost focus or was minimized while Background Keep Open was enabled.

## [1.5.0] - 2026-12-16

### Added

- Dedicated Background Keep Open list for protecting eligible menu bar applications.

### Changed

- Point the npm package homepage to the official QuickQuit website.

### Fixed

- Quick Look previews remaining open after triggering QuickQuit when Accessibility access and a supported preview close control are available.
- Clicking QuickQuit's Dock icon while the Settings window is minimized now restores that window instead of creating a new one, so repeated reopening no longer leaves duplicate minimized windows in the Dock. Reopening also refreshes the Keep Open checkboxes and protected-app count after changes made from the Dock menu ([#21](https://github.com/choudharyjayesh668/QuickQuit/issues/21)).
- The Keep apps open list now shows apps installed in subfolders, such as Adobe's and Cisco's apps in `/Applications/<Vendor>/`, and menu bar apps that can show a Dock icon, such as Wispr Flow, before they are first launched. The list also refreshes when the Settings window comes back to the front, so an app installed or launched while it is open appears without closing the window ([#20](https://github.com/choudharyjayesh668/QuickQuit/issues/20)).

## [1.4.0] - 2026-12-05

### Added

- **Also quit background apps** lets Control+Shift+Q send normal quit requests to eligible menu bar apps. The setting defaults to off and respects Keep Open. (#16)

### Changed

- Simplified native update dialogs and removed user-facing Git commit and branch details. Update checks still compare commits internally. (#17)

## [1.3.0] - 2026-12-02

### Added

- Bun can install and run the `quickquit` command without Node.js.

### Fixed

- Global installs from an already-built checkout use a fresh Swift module cache, so copied caches no longer break local builds.

### Changed

- Development, testing, and publishing use Bun. npm installation remains supported with Node.js 18 or newer.

## [1.2.0] - 2026-11-30

### Added

- Optional **Also close Finder windows** setting, off by default. When it is on, Control+Shift+Q also closes Finder's windows; Finder itself keeps running. macOS asks once for permission to let QuickQuit control Finder. It can also be turned on with `defaults write local.quickquit.QuickQuit CloseFinderWindows -bool true`.
- **Check for Updates…** button in Settings. It compares the commit QuickQuit was built from with GitHub's `main` branch and, if `main` has changed, offers to download, build, and install it, then restarts QuickQuit.

### Removed

- The automatic daily update check and its **Check for updates automatically** setting. Use **Check for Updates…** instead.

## [1.1.0] - 2026-11-29

### Added

- Keep Open list: apps that Control+Shift+Q never asks to quit.
- Searchable settings window and Dock menu integration.
- Optional automatic update checking, disabled by default.
- LaunchAgent that starts QuickQuit at login and relaunches it after it exits.
- Installer and uninstaller scripts.
- npm package with `install`, `uninstall`, `status`, `--version`, and `--help` commands.
- Unit tests for app logic, CLI commands, and postinstall behavior.
- GitHub Actions workflow for shell linting, tests, and macOS builds.
- Contributor documentation, security policy, support guide, and issue/PR templates.

### Changed

- Explicit macOS 13.0 deployment target.
- Improved installation and uninstallation handling.
- Better error messages for unsupported systems, missing tools, and failed builds.
- Improved LaunchAgent handling during reinstallations.
- Build and test scripts support `QUICKQUIT_BUILD_DIR`.
- Package version is managed through `package.json`.

[Unreleased]: https://github.com/choudharyjayesh668/QuickQuit/compare/v1.5.1...HEAD
[1.5.1]: https://github.com/choudharyjayesh668/QuickQuit/compare/v1.5.0...v1.5.1
[1.5.0]: https://github.com/choudharyjayesh668/QuickQuit/compare/v1.4.0...v1.5.0
[1.4.0]: https://github.com/choudharyjayesh668/QuickQuit/compare/v1.3.0...v1.4.0
[1.3.0]: https://github.com/choudharyjayesh668/QuickQuit/compare/v1.2.0...v1.3.0
[1.2.0]: https://github.com/choudharyjayesh668/QuickQuit/compare/v1.1.0...v1.2.0
[1.1.0]: https://github.com/choudharyjayesh668/QuickQuit/releases/tag/v1.1.0

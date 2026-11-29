// Optional: Control+Shift+Q also closes Finder's windows. Finder itself is never quit
// (see QuitPolicy.swift). Off until the user turns it on in Settings, because macOS then
// asks once for permission to control Finder. It can be scripted:
//   defaults write local.quickquit.QuickQuit CloseFinderWindows -bool true
import AppKit

@MainActor
enum FinderWindows {
    static let enabledKey = "CloseFinderWindows"

    static var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    /// Closes every Finder window if the user turned this on. Never launches Finder, and
    /// does nothing if the user declined the permission prompt.
    static func closeIfEnabled() {
        guard isEnabled else { return }
        // shortcut: waits on the main thread for Finder's reply (up to 2 minutes if Finder hangs),
        // send the event without waiting if that ever bites.
        NSAppleScript(source: """
            if application "Finder" is running then tell application "Finder" to close every window
            """)?.executeAndReturnError(nil)
    }
}

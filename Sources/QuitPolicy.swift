// QuitPolicy — decides which running apps QuickQuit asks to quit.
// Tests supply fake request targets, so the rules and request loop run without quitting real apps.
import AppKit

/// Apps that are never asked to quit (besides QuickQuit itself).
let excludedBundleIDs: Set<String> = [
    "com.apple.finder",     // quitting Finder disrupts the desktop/session
    "com.apple.loginwindow",
    "com.apple.dock",
    "com.apple.systemuiserver",
]

/// Returns true if the described running app should be asked to quit.
/// The `own…` arguments describe the running QuickQuit process itself.
func shouldAskToQuit(
    activationPolicy: NSApplication.ActivationPolicy,
    processIdentifier: pid_t,
    bundleIdentifier: String?,
    ownProcessIdentifier: pid_t,
    ownBundleIdentifier: String?,
    keptOpenBundleIDs: Set<String>,
    backgroundProtectedIDs: Set<String> = [],
    alsoQuitBackgroundApps: Bool = false,
    isEligibleBackgroundApp: @autoclosure () -> Bool = false
) -> Bool {
    guard processIdentifier != ownProcessIdentifier,
          bundleIdentifier != ownBundleIdentifier, // any other QuickQuit copy
          !excludedBundleIDs.contains(bundleIdentifier?.lowercased() ?? ""),
          !(bundleIdentifier.map { backgroundProtectedIDs.contains($0.lowercased()) } ?? false),
          !(bundleIdentifier.map(keptOpenBundleIDs.contains) ?? false)
    else { return false }

    if activationPolicy == .regular { return true }
    guard alsoQuitBackgroundApps, activationPolicy == .accessory, processIdentifier > 0,
          let id = bundleIdentifier?.lowercased(), !id.isEmpty,
          id != ownBundleIdentifier?.lowercased(), !id.hasPrefix("com.apple."),
          !keptOpenBundleIDs.contains(where: { $0.lowercased() == id })
    else { return false }
    return isEligibleBackgroundApp()
}

@MainActor
protocol QuitRequestTarget: Hashable {
    var activationPolicy: NSApplication.ActivationPolicy { get }
    var processIdentifier: pid_t { get }
    var bundleIdentifier: String? { get }
    var isTerminated: Bool { get }
    var isEligibleBackgroundApp: Bool { get }
    func terminate() -> Bool
}

@MainActor
func requestQuits<App: QuitRequestTarget>(_ apps: [App], ownProcessIdentifier: pid_t, ownBundleIdentifier: String?,
                                         keptOpenBundleIDs: Set<String>, backgroundProtectedIDs: Set<String> = [],
                                         alsoQuitBackgroundApps: Bool) {
    var requested: Set<App> = []
    for app in apps {
        let pid = app.processIdentifier
        guard shouldAskToQuit(activationPolicy: app.activationPolicy, processIdentifier: pid,
                              bundleIdentifier: app.bundleIdentifier, ownProcessIdentifier: ownProcessIdentifier,
                              ownBundleIdentifier: ownBundleIdentifier, keptOpenBundleIDs: keptOpenBundleIDs,
                              backgroundProtectedIDs: backgroundProtectedIDs,
                              alsoQuitBackgroundApps: alsoQuitBackgroundApps,
                              isEligibleBackgroundApp: app.isEligibleBackgroundApp),
              !app.isTerminated, requested.insert(app).inserted
        else { continue }

        // Delivery is best-effort. The app handles the request on its own terms.
        _ = app.terminate()
    }
}

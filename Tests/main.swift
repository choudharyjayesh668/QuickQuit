// Unit tests for the quit policy. Run with ./test.sh.
// Plain Swift with no test framework, so it works with Apple Command Line Tools
// alone (XCTest needs full Xcode). These tests never quit any real app.
import AppKit

let ownPID: pid_t = 100
let ownBundleID = "local.quickquit.QuickQuit"
var failures = 0

@MainActor
func expect(_ actual: Bool, _ expected: Bool, _ name: String, line: UInt = #line) {
    if actual == expected {
        print("ok    \(name)")
    } else {
        failures += 1
        print("FAIL  \(name) (Tests/main.swift:\(line)): expected \(expected), got \(actual)")
    }
}

/// Describes another running app as seen by an installed QuickQuit.
func asks(_ policy: NSApplication.ActivationPolicy, pid: pid_t = 200, bundleID: String?,
          kept: Set<String> = []) -> Bool {
    shouldAskToQuit(activationPolicy: policy,
                    processIdentifier: pid,
                    bundleIdentifier: bundleID,
                    ownProcessIdentifier: ownPID,
                    ownBundleIdentifier: ownBundleID,
                    keptOpenBundleIDs: kept)
}

expect(asks(.regular, bundleID: "com.apple.Safari"), true,
       "regular Dock app is asked to quit")
expect(asks(.regular, bundleID: nil), true,
       "regular app without a bundle identifier is asked to quit")
expect(asks(.accessory, bundleID: "com.example.menubar"), false,
       "menu bar (accessory) app is left alone")
expect(asks(.prohibited, bundleID: "com.example.helper"), false,
       "background-only app is left alone")
expect(asks(.regular, pid: ownPID, bundleID: ownBundleID), false,
       "QuickQuit never asks itself to quit")
expect(asks(.regular, pid: ownPID, bundleID: "com.example.other"), false,
       "own process is skipped even if the bundle identifier differs")
expect(asks(.regular, pid: 300, bundleID: ownBundleID), false,
       "another running copy of QuickQuit is left alone")

for bundleID in ["com.apple.finder", "com.apple.loginwindow", "com.apple.dock",
                 "com.apple.systemuiserver"] {
    expect(excludedBundleIDs.contains(bundleID), true, "\(bundleID) is on the exclusion list")
    expect(asks(.regular, bundleID: bundleID), false, "\(bundleID) is never asked to quit")
}

// The user's Keep Open list.
expect(asks(.regular, bundleID: "com.spotify.client", kept: ["com.spotify.client"]), false,
       "app on the Keep Open list is left alone")
expect(asks(.regular, bundleID: "com.apple.Safari", kept: ["com.spotify.client"]), true,
       "app not on the Keep Open list is still asked to quit")
expect(asks(.regular, bundleID: "com.apple.Safari", kept: []), true,
       "empty Keep Open list changes nothing")
expect(asks(.regular, bundleID: nil, kept: [""]), true,
       "app without a bundle identifier never matches the Keep Open list")

// When QuickQuit runs as a bare executable it has no bundle identifier. Apps
// that also have none are then indistinguishable from another copy and skipped.
expect(shouldAskToQuit(activationPolicy: .regular, processIdentifier: 200,
                       bundleIdentifier: nil, ownProcessIdentifier: ownPID,
                       ownBundleIdentifier: nil, keptOpenBundleIDs: []), false,
       "unbundled QuickQuit skips apps that have no bundle identifier")
expect(shouldAskToQuit(activationPolicy: .regular, processIdentifier: 200,
                       bundleIdentifier: "com.apple.Safari", ownProcessIdentifier: ownPID,
                       ownBundleIdentifier: nil, keptOpenBundleIDs: []), true,
       "unbundled QuickQuit still asks regular bundled apps to quit")

@MainActor
func testBackgroundPreference() {
    let suite = "QuickQuitTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }

    expect(BackgroundApps.isEnabled(in: defaults), false, "fresh preferences default to Dock-only")
    defaults.set(true, forKey: "CloseFinderWindows")
    expect(defaults.object(forKey: BackgroundApps.enabledKey) == nil, true,
           "older preferences have no background setting")
    expect(BackgroundApps.isEnabled(in: UserDefaults(suiteName: suite)!), false,
           "older preferences default to Dock-only")
    BackgroundApps.setEnabled(true, in: defaults)
    expect(BackgroundApps.isEnabled(in: UserDefaults(suiteName: suite)!), true,
           "the enabled setting survives reinitialization")
    BackgroundApps.setEnabled(false, in: defaults)
    expect(BackgroundApps.isEnabled(in: UserDefaults(suiteName: suite)!), false,
           "the disabled setting survives reinitialization")
    expect(defaults.bool(forKey: "CloseFinderWindows"), true,
           "the background setting preserves existing preferences")

    defaults.set(["com.example.original"], forKey: KeepOpen.key)
    expect(BackgroundApps.protection(in: defaults).isEmpty, true, "no background protections by default")
    BackgroundApps.setProtected("", true, in: defaults)
    expect(BackgroundApps.protection(in: defaults).isEmpty, true, "missing protection ID is ignored")
    BackgroundApps.setProtected("com.example.Widget", true, in: defaults)
    BackgroundApps.setProtected("com.example.widget", true, in: defaults)
    expect(BackgroundApps.protection(in: UserDefaults(suiteName: suite)!) == ["com.example.widget"],
           true, "deduplicated background protection persists")
    BackgroundApps.setEnabled(true, in: defaults)
    BackgroundApps.setEnabled(false, in: defaults)
    BackgroundApps.setEnabled(true, in: defaults)
    expect(BackgroundApps.protection(in: defaults) == ["com.example.widget"], true, "re-enabling restores protection")
    BackgroundApps.setProtected("com.example.Widget", false, in: defaults)
    expect(BackgroundApps.protection(in: defaults).isEmpty, true, "case-insensitive protection removal")
    expect(defaults.stringArray(forKey: KeepOpen.key) == ["com.example.original"], true, "general preference is preserved")
}

@MainActor
final class FakeQuitTarget: QuitRequestTarget {
    let activationPolicy: NSApplication.ActivationPolicy
    let processIdentifier: pid_t
    let bundleIdentifier: String?
    let isTerminated: Bool
    let isEligibleBackgroundApp: Bool
    private let canDeliverQuit: Bool
    private(set) var quitRequests = 0

    init(_ policy: NSApplication.ActivationPolicy, pid: pid_t, id: String?,
         eligible: Bool = false, exited: Bool = false, canDeliverQuit: Bool = true) {
        activationPolicy = policy
        processIdentifier = pid
        bundleIdentifier = id
        isTerminated = exited
        isEligibleBackgroundApp = eligible
        self.canDeliverQuit = canDeliverQuit
    }

    nonisolated static func == (lhs: FakeQuitTarget, rhs: FakeQuitTarget) -> Bool {
        lhs === rhs || (lhs.processIdentifier > 0 && lhs.processIdentifier == rhs.processIdentifier)
    }

    nonisolated func hash(into hasher: inout Hasher) {
        if processIdentifier > 0 {
            hasher.combine(processIdentifier)
        } else {
            hasher.combine(ObjectIdentifier(self))
        }
    }

    func terminate() -> Bool {
        quitRequests += 1
        return canDeliverQuit
    }
}

@MainActor
func testQuitRequests(alsoQuitBackgroundApps: Bool) {
    let regular = FakeQuitTarget(.regular, pid: 200, id: nil)
    let regularMixedCase = FakeQuitTarget(.regular, pid: 215, id: "com.example.mixed")
    let firstWithoutPID = FakeQuitTarget(.regular, pid: -1, id: "com.example.first")
    let secondWithoutPID = FakeQuitTarget(.regular, pid: -1, id: "com.example.second")
    let accessory = FakeQuitTarget(.accessory, pid: 201, id: "com.example.timer", eligible: true)
    let duplicate = FakeQuitTarget(.accessory, pid: 201, id: "com.example.timer", eligible: true)
    let undelivered = FakeQuitTarget(.regular, pid: 202, id: "com.example.editor", canDeliverQuit: false)
    let anotherInstance = FakeQuitTarget(.regular, pid: 203, id: "com.example.editor")
    let keptID = "com.example.kept"
    let skipped = [
        FakeQuitTarget(.accessory, pid: 216, id: "com.example.Background", eligible: true),
        FakeQuitTarget(.regular, pid: 217, id: "com.example.Background"),
        FakeQuitTarget(.regular, pid: 204, id: keptID),
        FakeQuitTarget(.accessory, pid: 205, id: keptID, eligible: true),
        FakeQuitTarget(.accessory, pid: 206, id: "com.example.helper"),
        FakeQuitTarget(.prohibited, pid: 207, id: "com.example.daemon", eligible: true),
        FakeQuitTarget(.accessory, pid: 208, id: nil, eligible: true),
        FakeQuitTarget(.accessory, pid: 209, id: "", eligible: true),
        FakeQuitTarget(.accessory, pid: 0, id: "com.example.timer", eligible: true),
        FakeQuitTarget(.regular, pid: 210, id: "com.example.exited", exited: true),
        FakeQuitTarget(.accessory, pid: ownPID, id: "com.example.other", eligible: true),
        FakeQuitTarget(.accessory, pid: 211, id: ownBundleID, eligible: true),
        FakeQuitTarget(.accessory, pid: 212, id: "com.apple.finder", eligible: true),
        FakeQuitTarget(.accessory, pid: 213, id: "com.apple.systemuiserver", eligible: true),
        FakeQuitTarget(.accessory, pid: 214, id: "com.example.mixed", eligible: true),
    ]
    let mode = alsoQuitBackgroundApps ? "ON" : "OFF"
    requestQuits(skipped + [regular, regularMixedCase, firstWithoutPID, firstWithoutPID, secondWithoutPID,
                           accessory, duplicate, undelivered, undelivered, anotherInstance],
                 ownProcessIdentifier: ownPID, ownBundleIdentifier: ownBundleID,
                 keptOpenBundleIDs: [keptID, "com.example.Mixed"], backgroundProtectedIDs: ["com.example.background"],
                 alsoQuitBackgroundApps: alsoQuitBackgroundApps)

    expect(regular.quitRequests == 1, true, "\(mode): preserves the Dock request for an app without an ID")
    expect(regularMixedCase.quitRequests == 1, true, "\(mode): preserves exact Keep Open matching for Dock apps")
    expect(firstWithoutPID.quitRequests == 1 && secondWithoutPID.quitRequests == 1, true,
           "\(mode): distinct Dock apps without PIDs each receive one request")
    expect(accessory.quitRequests == 1, alsoQuitBackgroundApps, "\(mode): opt-in controls accessory requests")
    expect(duplicate.quitRequests == 0, true, "\(mode): only one request per app identity across snapshot entries")
    expect(undelivered.quitRequests == 1, true, "\(mode): does not retry an unsuccessful quit request")
    expect(anotherInstance.quitRequests == 1, true,
           "\(mode): continues after an unsuccessful request and treats distinct instances separately")
    for app in skipped {
        expect(app.quitRequests == 0, true, "\(mode): skips \(app.bundleIdentifier ?? "missing ID") (PID \(app.processIdentifier))")
    }
}

@MainActor
func testBackgroundMetadata() async throws {
    let fm = FileManager.default
    let temp = fm.temporaryDirectory.appendingPathComponent("QuickQuitTests-\(UUID().uuidString)")
    let applications = temp.appendingPathComponent("Applications")
    defer { try? fm.removeItem(at: temp) }

    func makeApp(_ path: String, id: String, backgroundOnly: Any = false, uiElement: Any = true) throws -> (URL, URL) {
        let app = temp.appendingPathComponent(path)
        let contents = app.appendingPathComponent("Contents")
        let programs = contents.appendingPathComponent("MacOS")
        let executable = programs.appendingPathComponent("Runner")
        try fm.createDirectory(at: programs, withIntermediateDirectories: true)
        let info: [String: Any] = [
            "CFBundleIdentifier": id,
            "CFBundleExecutable": "Runner",
            "CFBundlePackageType": "APPL",
            "LSUIElement": uiElement,
            "LSBackgroundOnly": backgroundOnly,
        ]
        let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try plist.write(to: contents.appendingPathComponent("Info.plist"))
        try Data("#!/bin/sh\n".utf8).write(to: executable)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        return (app, executable)
    }

    func eligible(_ id: String?, _ app: URL?, _ executable: URL?) -> Bool {
        BackgroundApps.isEligible(bundleIdentifier: id, bundleURL: app, executableURL: executable,
                                  applicationDirectories: [applications])
    }

    let id = "com.example.timer"
    let (app, executable) = try makeApp("Applications/Timer.app", id: id)
    expect(eligible(id, app, executable), true, "standalone menu bar application has verifiable metadata")
    expect(eligible(nil, app, executable), false, "missing running bundle ID is rejected")
    expect(eligible("", app, executable), false, "empty running bundle ID is rejected")
    expect(eligible(id, nil, executable), false, "missing running bundle URL is rejected")
    expect(eligible(id, app, nil), false, "missing running executable URL is rejected")
    expect(eligible("com.example.other", app, executable), false, "running and on-disk bundle IDs must agree")
    expect(eligible(id, app, executable.deletingLastPathComponent().appendingPathComponent("Other")), false,
           "running executable must be the declared executable")

    let original = BackgroundApps.installedCandidates(in: [applications])
    expect(original.map(\.id) == [id], true, "installed menu bar app appears without launching")
    let (vendor, program) = try makeApp("Applications/Vendor 2.0/Widget.app", id: "com.example.widget")
    _ = try makeApp("Applications/Unmarked.app", id: "com.example.unmarked", uiElement: false)
    _ = try makeApp("Applications/UnknownUI.app", id: "com.example.unknownui", uiElement: ["YES"])
    _ = try makeApp("Applications/Missing.app", id: "")
    expect(eligible("com.example.widget", vendor, program), true, "vendor subfolders are eligible")
    let refreshed = BackgroundApps.installedCandidates(in: [applications])
    expect(Set(refreshed.map(\.id)) == [id, "com.example.widget"], true,
           "rescan finds later installs and rejects missing or unsupported metadata")
    let duplicate = BackgroundApps.Candidate(id: "com.example.Widget", url: app)
    let catalog = BackgroundApps.catalog(installed: refreshed, running: [duplicate],
                                         protected: ["com.example.widget", "com.example.removed"])
    expect(catalog.count == 3, true, "catalog deduplicates identifiers and includes saved uninstalled entries")
    expect(catalog.first == BackgroundApps.Candidate(id: "com.example.widget", url: app),
           true, "running copy wins duplicate metadata")

    let excludedFixtures: [(path: String, id: String, backgroundOnly: Any, reason: String)] = [
        ("Applications/Timer.app/Contents/Library/LoginItems/Widget.app", "com.example.widget", false, "embedded login item"),
        ("Applications/Helpers/Widget.app", "com.example.widget", false, "helper directory"),
        ("Applications/Timer Helper.app", "com.example.timer", false, "helper name"),
        ("Applications/ServiceTool.app", "com.example.tool.service", false, "service identity"),
        ("Applications/Storage.app", "com.example.storage.daemon", false, "daemon identity"),
        ("Applications/Sync.app", "com.example.sync.agent", false, "agent bundle ID"),
        ("Applications/System.app", "com.apple.ControlCenter", false, "Apple process"),
        ("Applications/Worker.app", "com.example.worker", true, "background-only registration"),
        ("Applications/Pacer.app", "com.example.pacer", "YES", "string background-only registration"),
        ("Applications/Unknown.app", "com.example.unknown", ["unexpected"], "invalid background-only registration"),
        ("ApplicationsOther/Widget.app", "com.example.widget", false, "look-alike Applications directory"),
    ]
    for (path, fixtureID, backgroundOnly, reason) in excludedFixtures {
        let (otherApp, otherExecutable) = try makeApp(path, id: fixtureID, backgroundOnly: backgroundOnly)
        expect(eligible(fixtureID, otherApp, otherExecutable), false, "rejects \(reason)")
    }

    let (outside, _) = try makeApp("External/Gauge.app", id: "com.example.gauge")
    let alias = applications.appendingPathComponent("Gauge.app")
    try fm.createSymbolicLink(at: alias, withDestinationURL: outside)
    let aliasExecutable = alias.appendingPathComponent("Contents/MacOS/Runner")
    expect(eligible("com.example.gauge", alias, aliasExecutable), false,
           "rejects an application symlink that resolves outside the Applications directory")

    let loginItems = applications.appendingPathComponent("Timer.app/Contents/Library/LoginItems")
    let redirectedRoot = temp.appendingPathComponent("LinkedApplications")
    try fm.createSymbolicLink(at: redirectedRoot, withDestinationURL: loginItems)
    let widget = redirectedRoot.appendingPathComponent("Widget.app")
    expect(BackgroundApps.isEligible(bundleIdentifier: "com.example.widget", bundleURL: widget,
                                     executableURL: widget.appendingPathComponent("Contents/MacOS/Runner"),
                                     applicationDirectories: [redirectedRoot]), false,
           "rejects an Applications directory that resolves inside an application's login items")

    var observed: Set<String> = []
    var publications = 0
    let discovery = BackgroundDiscovery(directories: [applications]) { installed, _ in
        publications += 1
        observed = Set(installed.map(\.id))
    }
    defer { discovery.stop() }
    func waitForDiscovery(_ id: String, present: Bool) async -> Bool {
        let end = Date().addingTimeInterval(12)
        while observed.contains(id) != present && Date() < end {
            try? await Task.sleep(for: .milliseconds(50))
        }
        return observed.contains(id) == present
    }
    for _ in 0..<100 {
        discovery.start()
        discovery.start()
        discovery.stop()
        discovery.stop()
    }
    expect(publications == 100, true, "starting twice publishes once per session")
    let stopped = publications
    try? await Task.sleep(for: .milliseconds(150))
    expect(publications == stopped, true, "stopped discovery ignores queued callbacks")
    discovery.start()
    expect(observed.isEmpty, true, "a stopped scan cannot populate the next session")
    expect(await waitForDiscovery(id, present: true), true, "live discovery publishes installed candidates")
    let newID = "com.example.latearrival"
    let (late, _) = try makeApp("Applications/New Vendor/Late Arrival.app", id: newID)
    expect(await waitForDiscovery(newID, present: true), true, "filesystem changes trigger live discovery without a focus change")
    try fm.removeItem(at: late)
    expect(await waitForDiscovery(newID, present: false), true, "live discovery removes uninstalled candidates")
}

@MainActor
func testBackgroundSettings() {
    let suite = "QuickQuitTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    _ = NSApplication.shared
    let controller = SettingsWindowController(defaults: defaults)
    guard let root = controller.window?.contentView as? NSStackView,
          let section = root.arrangedSubviews.compactMap({ $0 as? NSStackView }).first,
          let count = section.arrangedSubviews.last as? NSTextField,
          let toggle = root.arrangedSubviews.compactMap({ $0 as? NSButton })
            .first(where: { $0.title == "Also quit background apps" })
    else {
        expect(false, true, "background Settings controls are present in the native window")
        return
    }
    expect(section.isHidden, true, "native background section is hidden by default")
    expect(count.stringValue == "0 background apps protected", true, "native protected count starts at zero")
    BackgroundApps.setProtected("com.example.widget", true, in: defaults)
    toggle.performClick(nil)
    expect(section.isHidden, false, "enabling reveals the native background section")
    expect(count.stringValue == "1 background app protected", true, "native count reflects saved selections")
    toggle.performClick(nil)
    expect(section.isHidden && BackgroundApps.protection(in: defaults) == ["com.example.widget"],
           true, "hiding the native section preserves selections")
}

testBackgroundPreference()
testQuitRequests(alsoQuitBackgroundApps: false)
testQuitRequests(alsoQuitBackgroundApps: true)
runQuickLookTests { expect($0, $1, $2) }
testBackgroundSettings()
do {
    try await testBackgroundMetadata()
} catch {
    expect(false, true, "constructs isolated metadata fixtures (\(error.localizedDescription))")
}

if failures > 0 {
    print("\n\(failures) test(s) failed")
    exit(1)
}
print("\nAll tests passed")

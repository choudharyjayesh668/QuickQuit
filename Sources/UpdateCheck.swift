// Optional update check, off until the user turns it on in Settings.
// When on, QuickQuit reads package.json from GitHub's main branch at launch and once a day,
// and compares its version number with this build. It is QuickQuit's only network request.
import AppKit

/// True if `candidate` is a higher x.y.z version than `current` ("1.0.10" beats "1.0.9").
func isNewerVersion(_ candidate: String, than current: String) -> Bool {
    candidate.compare(current, options: .numeric) == .orderedDescending
}

@MainActor
enum UpdateCheck {
    static let enabledKey = "CheckForUpdates"
    static let skippedKey = "SkippedUpdateVersion"
    static let source = URL(string: "https://raw.githubusercontent.com/choudharyjayesh668/QuickQuit/main/package.json")!
    static let guide = URL(string: "https://github.com/choudharyjayesh668/QuickQuit#updating")!

    static var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    /// The version on GitHub, or nil when offline or anything else goes wrong.
    nonisolated static func latestVersion() async -> String? {
        guard let (data, response) = try? await URLSession.shared.data(from: source),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return json["version"] as? String
    }

    /// Checks if the user turned the check on, and offers a newer version they haven't skipped.
    static func checkIfEnabled() {
        guard isEnabled else { return }
        Task {
            guard let latest = await latestVersion() else { return }
            let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
            guard isNewerVersion(latest, than: current),
                  latest != UserDefaults.standard.string(forKey: skippedKey)
            else { return }
            offer(latest, current: current)
        }
    }

    private static func offer(_ latest: String, current: String) {
        let alert = NSAlert()
        alert.messageText = "QuickQuit \(latest) is available"
        alert.informativeText = "You have \(current). Update opens the instructions for the way you installed QuickQuit."
        alert.addButton(withTitle: "Update")
        alert.addButton(withTitle: "Later")
        alert.addButton(withTitle: "Skip This Version")
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn: NSWorkspace.shared.open(guide)
        case .alertThirdButtonReturn: UserDefaults.standard.set(latest, forKey: skippedKey)
        default: break // Later: offered again at the next check
        }
    }
}

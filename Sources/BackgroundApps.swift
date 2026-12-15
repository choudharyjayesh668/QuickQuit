// Persist the background app setting and verify standalone app bundle metadata.
import AppKit

enum BackgroundApps {
    static let enabledKey = "AlsoQuitBackgroundApps"
    static let protectionKey = "BackgroundKeepOpenBundleIDs"
    static let applicationDirectories = [
        URL(fileURLWithPath: "/Applications"),
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),
    ]
    private static let serviceMarkers = [
        "helper", "agent", "daemon", "service", "updater", "loginitem", "login item",
        "inputmethod", "input method", "renderer", "xpc",
    ]

    static func protection(in defaults: UserDefaults = .standard) -> Set<String> {
        Set((defaults.stringArray(forKey: protectionKey) ?? [])
            .filter(isValidID).map { $0.lowercased() })
    }

    static func setProtected(_ id: String, _ protected: Bool, in defaults: UserDefaults = .standard) {
        guard isValidID(id) else { return }
        var ids = protection(in: defaults)
        if protected { ids.insert(id.lowercased()) } else { ids.remove(id.lowercased()) }
        defaults.set(ids.sorted(), forKey: protectionKey)
    }

    private static func isValidID(_ id: String) -> Bool {
        !id.isEmpty && id.utf8.allSatisfy {
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0)
                || $0 == 45 || $0 == 46
        }
    }

    static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: enabledKey)
    }

    static func setEnabled(_ enabled: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: enabledKey)
    }

    static func isEligible(
        bundleIdentifier: String?, bundleURL: URL?, executableURL: URL?,
        applicationDirectories: [URL] = applicationDirectories
    ) -> Bool {
        guard let id = bundleIdentifier, isValidID(id), !id.lowercased().hasPrefix("com.apple."),
              let bundleURL, bundleURL.isFileURL, let executableURL, executableURL.isFileURL
        else { return false }

        // Require an independently installed bundle and its declared main executable.
        // Resolving symlinks keeps nested login items and linked services outside the allowlist.
        let app = bundleURL.resolvingSymlinksInPath()
        let executable = executableURL.resolvingSymlinksInPath()
        guard app.pathExtension.lowercased() == "app",
              applicationDirectories.contains(where: {
                  let directory = $0.deletingLastPathComponent().resolvingSymlinksInPath()
                      .appendingPathComponent($0.lastPathComponent)
                  let prefix = directory.pathComponents
                  let parent = app.deletingLastPathComponent()
                  let path = parent.pathComponents
                  guard path.starts(with: prefix) else { return false }
                  var ancestor = directory
                  return path.dropFirst(prefix.count).allSatisfy {
                      ancestor.appendPathComponent($0)
                      let component = $0.lowercased()
                      return !component.hasPrefix(".") && !component.hasSuffix(".app")
                          && !serviceMarkers.contains(where: component.contains)
                          && (try? ancestor.resourceValues(forKeys: [.isPackageKey]).isPackage) == false
                  }
              }),
              let bundle = Bundle(url: app), bundle.bundleIdentifier == id,
              bundle.infoDictionary?["CFBundlePackageType"] as? String == "APPL",
              bundle.executableURL?.resolvingSymlinksInPath().path == executable.path,
              executable.deletingLastPathComponent().path == app.appendingPathComponent("Contents/MacOS").path,
              (try? executable.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              FileManager.default.isExecutableFile(atPath: executable.path)
        else { return false }

        if let flag = bundle.infoDictionary?["LSBackgroundOnly"],
           !["0", "false", "no"].contains(String(describing: flag).lowercased()) {
            return false
        }

        // Some vendors install separate service bundles alongside the app.
        let identity = [id, app.deletingPathExtension().lastPathComponent, executable.lastPathComponent]
            .joined(separator: " ").lowercased()
        return !serviceMarkers.contains(where: identity.contains)
    }

    /// A bundle can declare accessory launch behavior. Its live policy is checked
    /// separately before sending a quit request.
    static func installedCandidates(in directories: [URL] = applicationDirectories) -> [Candidate] {
        applicationBundleURLs(in: directories).compactMap { url in
            guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier,
                  let flag = bundle.infoDictionary?["LSUIElement"],
                  ["1", "true", "yes"].contains(String(describing: flag).lowercased()),
                  isEligible(bundleIdentifier: id, bundleURL: url, executableURL: bundle.executableURL,
                             applicationDirectories: directories)
            else { return nil }
            return Candidate(id: id, url: url)
        }
    }

    struct Candidate: Equatable, Sendable {
        let id: String
        let url: URL?
    }

    @MainActor
    static func runningCandidates(_ apps: [NSRunningApplication]) -> [Candidate] {
        apps.compactMap { app in
            guard app.activationPolicy == .accessory, !app.isTerminated, app.processIdentifier > 0,
                  let id = app.bundleIdentifier, app.isEligibleBackgroundApp else { return nil }
            return Candidate(id: id, url: app.bundleURL)
        }
    }

    static func catalog(installed: [Candidate], running: [Candidate], protected: Set<String>,
                        ownID: String? = Bundle.main.bundleIdentifier) -> [Candidate] {
        var seen: Set<String> = [ownID?.lowercased() ?? "local.quickquit.quickquit"]
        var candidates: [Candidate] = []
        // Prefer a live copy when multiple installations share an identifier.
        for entry in running + installed + protected.sorted().map({ Candidate(id: $0, url: nil) }) {
            let id = entry.id.lowercased()
            guard isValidID(id), seen.insert(id).inserted else { continue }
            candidates.append(Candidate(id: id, url: entry.url))
        }
        return candidates
    }
}

extension NSRunningApplication: QuitRequestTarget {
    var isEligibleBackgroundApp: Bool {
        BackgroundApps.isEligible(bundleIdentifier: bundleIdentifier, bundleURL: bundleURL, executableURL: executableURL)
    }
}

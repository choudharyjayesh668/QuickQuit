// Persist the background app setting and verify standalone app bundle metadata.
import AppKit

enum BackgroundApps {
    static let enabledKey = "AlsoQuitBackgroundApps"

    static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: enabledKey)
    }

    static func setEnabled(_ enabled: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: enabledKey)
    }

    static func isEligible(
        bundleIdentifier: String?, bundleURL: URL?, executableURL: URL?,
        applicationDirectories: [URL] = [URL(fileURLWithPath: "/Applications"),
                                        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")]
    ) -> Bool {
        guard let id = bundleIdentifier, !id.isEmpty, !id.lowercased().hasPrefix("com.apple."),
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
                  return app.deletingLastPathComponent().path == directory.path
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
        let serviceMarkers = ["helper", "agent", "daemon", "service", "updater", "loginitem", "login item",
                              "inputmethod", "input method", "renderer", "xpc"]
        let identity = [id, app.deletingPathExtension().lastPathComponent, executable.lastPathComponent]
            .joined(separator: " ").lowercased()
        return !serviceMarkers.contains(where: identity.contains)
    }
}

extension NSRunningApplication: QuitRequestTarget {
    var isEligibleBackgroundApp: Bool {
        BackgroundApps.isEligible(bundleIdentifier: bundleIdentifier, bundleURL: bundleURL, executableURL: executableURL)
    }
}

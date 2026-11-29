// The user's Keep Open list: apps Control+Shift+Q never asks to quit.
// Stored as bundle identifiers in QuickQuit's preferences, so it can be scripted:
//   defaults write local.quickquit.QuickQuit KeepOpenBundleIDs -array com.apple.calculator
import AppKit
import UniformTypeIdentifiers

enum KeepOpen {
    static let key = "KeepOpenBundleIDs"

    static func load() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
    }

    static func set(_ id: String, kept: Bool) {
        var ids = load()
        if kept { ids.insert(id) } else { ids.remove(id) }
        UserDefaults.standard.set(ids.sorted(), forKey: key)
    }

    /// Apps the user can choose from: installed apps, running Dock apps, and anything already kept.
    static func catalog() -> [AppEntry] {
        let fm = FileManager.default
        let dirs = ["/Applications", "/Applications/Utilities", "/System/Applications",
                    "/System/Applications/Utilities", NSHomeDirectory() + "/Applications"]
        var urls = dirs.flatMap { dir in
            ((try? fm.contentsOfDirectory(atPath: dir)) ?? [])
                .filter { $0.hasSuffix(".app") }
                .map { URL(fileURLWithPath: dir).appendingPathComponent($0) }
        }
        let running = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap(\.bundleURL)
        urls += running
        let runningPaths = Set(running.map(\.path))

        var byID: [String: AppEntry] = [:]
        for url in urls {
            guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier, byID[id] == nil,
                  id != Bundle.main.bundleIdentifier, !excludedBundleIDs.contains(id),
                  // Menu bar and background-only apps are never asked to quit anyway, unless they
                  // are running as Dock apps (Electron apps like Wispr Flow set LSUIElement, then show a Dock icon).
                  runningPaths.contains(url.path)
                    || (!flag(bundle, "LSUIElement") && !flag(bundle, "LSBackgroundOnly"))
            else { continue }
            let name = fm.displayName(atPath: url.path)
            byID[id] = AppEntry(id: id,
                                name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name,
                                icon: NSWorkspace.shared.icon(forFile: url.path))
        }
        for id in load() where byID[id] == nil { // kept, but no longer installed: still uncheckable
            byID[id] = AppEntry(id: id, name: id, icon: NSWorkspace.shared.icon(for: .applicationBundle))
        }
        return byID.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Info.plist booleans appear as real booleans or as strings like "1".
    private static func flag(_ bundle: Bundle, _ key: String) -> Bool {
        let value = bundle.object(forInfoDictionaryKey: key)
        return value as? Bool ?? ["1", "YES", "true"].contains(value as? String ?? "")
    }
}

struct AppEntry: Identifiable {
    let id: String // bundle identifier
    let name: String
    let icon: NSImage
}

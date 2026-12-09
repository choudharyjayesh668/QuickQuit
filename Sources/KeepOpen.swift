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

    /// Lists installed Dock apps, eligible running apps, and anything already kept.
    @MainActor
    static func catalog() -> [AppEntry] {
        let fm = FileManager.default
        let kept = load()
        let dirs = ["/Applications", "/System/Applications", NSHomeDirectory() + "/Applications"]
        // Subfolders too: Adobe, Cisco and others install into /Applications/<Vendor>/….app.
        var urls = dirs.flatMap { dir -> [URL] in
            guard let items = fm.enumerator(at: URL(fileURLWithPath: dir), includingPropertiesForKeys: nil,
                                            options: [.skipsPackageDescendants, .skipsHiddenFiles])
            else { return [] }
            return items.compactMap { $0 as? URL }.filter { $0.pathExtension == "app" }
        }
        let running = NSWorkspace.shared.runningApplications
        let dockURLs = running.filter { $0.activationPolicy == .regular }.compactMap(\.bundleURL)
        let backgroundURLs = running.filter {
            $0.activationPolicy == .accessory && !$0.isTerminated && $0.processIdentifier > 0 && $0.isEligibleBackgroundApp
        }.compactMap(\.bundleURL)
        let runningURLs = dockURLs + backgroundURLs
        urls += runningURLs
        let runningPaths = Set(runningURLs.map(\.path))

        var byID: [String: AppEntry] = [:]
        for url in urls {
            guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier, byID[id] == nil,
                  id != Bundle.main.bundleIdentifier, !excludedBundleIDs.contains(id),
                  // Menu bar (LSUIElement) apps stay listed even when not running: Electron apps like
                  // Wispr Flow set it, then show a Dock icon, and "Also quit background apps" quits the rest.
                  runningPaths.contains(url.path) || !flag(bundle, "LSBackgroundOnly")
            else { continue }
            let name = fm.displayName(atPath: url.path)
            byID[id] = AppEntry(id: id,
                                name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name,
                                icon: NSWorkspace.shared.icon(forFile: url.path))
        }
        for id in kept where byID[id] == nil { // kept, but no longer installed: still uncheckable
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

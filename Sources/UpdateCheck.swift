// Manual update: Settings → Check for Updates… compares the commit this copy was built from
// with the newest commit on GitHub's main branch. If main has changed, Install downloads that
// commit, builds it on this Mac with its own scripts/install.sh, and restarts QuickQuit.
// These are QuickQuit's only network requests, and they happen only when the user asks.
import AppKit

@MainActor
enum UpdateCheck {
    nonisolated static let repo = "choudharyjayesh668/QuickQuit"
    /// Watches the running installer; non-nil while an update is being installed.
    private static var installer: DispatchSourceProcess?

    /// The commit build.sh recorded, or "" when it was built outside a git checkout.
    static var builtCommit: String {
        Bundle.main.object(forInfoDictionaryKey: "QuickQuitCommit") as? String ?? ""
    }

    /// The newest commit on main, or nil when offline or anything else goes wrong.
    nonisolated static func latestCommit() async -> String? {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repo)/commits/main")!)
        request.setValue("application/vnd.github.sha", forHTTPHeaderField: "Accept") // just the hash
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let sha = String(data: data, encoding: .utf8),
              sha.count == 40, sha.allSatisfy(\.isHexDigit) // it goes into a URL and a shell argument
        else { return nil }
        return sha
    }

    static func checkNow() {
        guard installer == nil else {
            return tell("An update is already being installed", "QuickQuit restarts by itself when it is done.")
        }
        Task {
            guard let latest = await latestCommit() else {
                return tell("Couldn’t check for updates", "QuickQuit couldn’t reach GitHub. Check your internet connection and try again.")
            }
            guard latest != builtCommit else {
                return tell("QuickQuit is up to date", "This copy was built from the newest commit on main (\(latest.prefix(7))).")
            }
            let built = builtCommit.isEmpty ? "an unknown commit" : String(builtCommit.prefix(7))
            let alert = NSAlert()
            alert.messageText = "An update is available"
            alert.informativeText = "Main is at \(latest.prefix(7)); this copy was built from \(built). "
                + "Install downloads main, builds it on this Mac, and restarts QuickQuit. It takes about a minute."
            alert.addButton(withTitle: "Install")
            alert.addButton(withTitle: "Cancel")
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn { install(latest) }
        }
    }

    /// Runs the downloaded commit's own installer. On success the installer restarts QuickQuit;
    /// on failure this copy is still running, so it says so.
    private static func install(_ commit: String) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("QuickQuit-update")
        let log = dir.appendingPathComponent("update.log")
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir.appendingPathComponent("source"),
                                                 withIntermediateDirectories: true)
        let script = """
            exec >"$3/update.log" 2>&1
            set -euxo pipefail
            curl -fsSL "https://codeload.github.com/$1/tar.gz/$2" | tar -xz -C "$3/source" --strip-components 1
            QUICKQUIT_COMMIT="$2" /bin/bash "$3/source/scripts/install.sh"
            """
        let args = ["/bin/bash", "-c", script, "quickquit-update", repo, commit, dir.path]
        var argv: [UnsafeMutablePointer<CChar>?] = args.map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }
        var attr: posix_spawnattr_t?
        posix_spawnattr_init(&attr)
        defer { posix_spawnattr_destroy(&attr) }
        // Own session: unloading the LaunchAgent stops QuickQuit's whole process group, and the
        // installer must outlive the copy it replaces.
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSID))
        var pid: pid_t = 0
        guard posix_spawn(&pid, "/bin/bash", nil, &attr, &argv, environ) == 0 else {
            return tell("The update couldn’t be started", "macOS refused to run the installer.")
        }
        let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
        source.setEventHandler {
            MainActor.assumeIsolated {
                var status: Int32 = 0
                waitpid(pid, &status, 0)
                installer?.cancel()
                installer = nil
                guard status != 0 else { return } // succeeded; the new copy is starting
                let alert = NSAlert()
                alert.messageText = "The update couldn’t be installed"
                alert.informativeText = "QuickQuit is still the version you had. The log shows what went wrong."
                alert.addButton(withTitle: "Show Log")
                alert.addButton(withTitle: "OK")
                NSApp.activate(ignoringOtherApps: true)
                if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(log) }
            }
        }
        installer = source
        source.resume()
    }

    private static func tell(_ title: String, _ detail: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}

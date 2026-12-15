// Watch application changes only while the background list is visible in key Settings.
import AppKit
import CoreServices

@MainActor
final class BackgroundDiscovery {
    private let directories: [URL]
    private let update: ([BackgroundApps.Candidate], [BackgroundApps.Candidate]) -> Void
    private var workspaceObservation: NSKeyValueObservation?
    private var policyObservations: [NSRunningApplication: NSKeyValueObservation] = [:]
    private var directoryWatch: DirectoryWatch?
    private var fallbackTimer: Timer?
    private var scanning = false
    private var rescanRequested = false
    private var installed: [BackgroundApps.Candidate] = []

    init(directories: [URL] = BackgroundApps.applicationDirectories,
         update: @escaping ([BackgroundApps.Candidate], [BackgroundApps.Candidate]) -> Void) {
        self.directories = directories
        self.update = update
    }

    func start() {
        guard workspaceObservation == nil else { return }
        workspaceObservation = NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.refreshRunning() }
        }
        watchDirectories()
        refreshRunning()
        scanInstalled()
    }

    func stop() {
        workspaceObservation = nil
        policyObservations.removeAll()
        directoryWatch = nil
        fallbackTimer?.invalidate()
        fallbackTimer = nil
        rescanRequested = false
    }

    private func refreshRunning() {
        guard workspaceObservation != nil else { return }
        let apps = NSWorkspace.shared.runningApplications
        let running = Set(apps)
        policyObservations = policyObservations.filter { running.contains($0.key) }
        for app in apps where policyObservations[app] == nil {
            policyObservations[app] = app.observe(\.activationPolicy) { [weak self] _, _ in
                Task { @MainActor [weak self] in self?.refreshRunning() }
            }
        }
        update(installed, BackgroundApps.runningCandidates(apps))
    }

    private func scanInstalled() {
        guard !scanning else {
            rescanRequested = true
            return
        }
        scanning = true
        Task { [weak self, directories] in
            let entries = await Task.detached(priority: .utility) {
                BackgroundApps.installedCandidates(in: directories)
            }.value
            guard let self else { return }
            scanning = false
            installed = entries
            guard workspaceObservation != nil else { return }
            refreshRunning()
            if rescanRequested {
                rescanRequested = false
                scanInstalled()
            }
        }
    }

    private func watchDirectories() {
        let roots = directories.map { $0.resolvingSymlinksInPath() }
        let paths = roots.map { root in
            FileManager.default.fileExists(atPath: root.path) ? root.path : root.deletingLastPathComponent().path
        }
        guard directoryWatch?.paths != paths else { return }
        directoryWatch = DirectoryWatch(paths: paths) { [weak self] changes, rescan in
            let changedPaths = changes.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path }
            Task { @MainActor [weak self] in
                guard let self, self.workspaceObservation != nil else { return }
                // Switch roots when an Applications folder is created or removed.
                self.watchDirectories()
                if rescan || roots.contains(where: { root in
                    changedPaths.contains { $0 == root.path || $0.hasPrefix(root.path + "/") }
                }) || self.directoryWatch?.paths != paths {
                    self.scanInstalled()
                }
            }
        }
        if directoryWatch != nil {
            fallbackTimer?.invalidate()
            fallbackTimer = nil
        } else if fallbackTimer == nil {
            // Some restricted sessions cannot subscribe to FSEvents.
            fallbackTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] timer in
                guard let self else {
                    timer.invalidate()
                    return
                }
                MainActor.assumeIsolated {
                    self.watchDirectories()
                    self.scanInstalled()
                }
            }
            fallbackTimer?.tolerance = 1
        }
    }
}

private final class DirectoryWatch {
    let paths: [String]
    private let stream: FSEventStreamRef
    // The stream is invalidated before releasing its callback context.
    private let handler: Handler

    private final class Handler {
        let notify: @Sendable ([String], Bool) -> Void

        init(_ notify: @escaping @Sendable ([String], Bool) -> Void) {
            self.notify = notify
        }
    }

    init?(paths: [String], notify: @escaping @Sendable ([String], Bool) -> Void) {
        let handler = Handler(notify)
        var context = FSEventStreamContext()
        context.info = Unmanaged.passUnretained(handler).toOpaque()
        let callback: FSEventStreamCallback = { _, info, count, paths, flags, _ in
            guard let info else { return }
            let paths = Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as NSArray
            let rescanFlags = FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs
                | kFSEventStreamEventFlagRootChanged)
            let rescan = UnsafeBufferPointer(start: flags, count: count).contains { $0 & rescanFlags != 0 }
            Unmanaged<Handler>.fromOpaque(info).takeUnretainedValue().notify(paths as? [String] ?? [], rescan)
        }
        let flags = kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagWatchRoot
        guard let stream = FSEventStreamCreate(nil, callback, &context, paths as CFArray,
                                                FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
                                                1, FSEventStreamCreateFlags(flags))
        else { return nil }
        FSEventStreamSetDispatchQueue(stream, .main)
        guard FSEventStreamStart(stream) else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            return nil
        }
        self.paths = paths
        self.stream = stream
        self.handler = handler
    }

    deinit {
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }
}

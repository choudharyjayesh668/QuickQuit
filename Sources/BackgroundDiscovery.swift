// Watch application changes only while the background list is visible in key Settings.
import AppKit
import CoreServices

@MainActor
final class BackgroundDiscovery {
    private let directories: [URL]
    private let update: ([BackgroundApps.Candidate], [BackgroundApps.Candidate]) -> Void
    private var session: UUID?
    private var workspaceObservation: NSKeyValueObservation?
    private var policyObservations: [NSRunningApplication: PolicyObservation] = [:]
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
        guard session == nil else { return }
        let id = UUID()
        session = id
        workspaceObservation = NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.refreshRunning(in: id) }
        }
        watchDirectories(in: id)
        refreshRunning(in: id)
        scanInstalled(in: id)
    }

    func stop() {
        guard session != nil else { return }
        session = nil
        workspaceObservation?.invalidate()
        workspaceObservation = nil
        for observation in policyObservations.values { observation.invalidate() }
        policyObservations.removeAll()
        directoryWatch = nil
        fallbackTimer?.invalidate()
        fallbackTimer = nil
        rescanRequested = false
    }

    private func refreshRunning(in id: UUID) {
        guard session == id else { return }
        let apps = NSWorkspace.shared.runningApplications
        let running = Set(apps)
        for app in policyObservations.keys where !running.contains(app) {
            policyObservations.removeValue(forKey: app)?.invalidate()
        }
        for app in apps where policyObservations[app] == nil {
            let token = app.observe(\.activationPolicy) { [weak self] _, _ in
                Task { @MainActor [weak self] in self?.refreshRunning(in: id) }
            }
            policyObservations[app] = PolicyObservation(app, token)
        }
        update(installed, BackgroundApps.runningCandidates(apps))
    }

    private func scanInstalled(in id: UUID) {
        guard session == id else { return }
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
            // Only one disk scan runs at a time, even across rapid focus changes.
            guard session == id else {
                if let current = session, rescanRequested {
                    rescanRequested = false
                    scanInstalled(in: current)
                }
                return
            }
            installed = entries
            refreshRunning(in: id)
            if session == id, rescanRequested {
                rescanRequested = false
                scanInstalled(in: id)
            }
        }
    }

    private func watchDirectories(in id: UUID) {
        let roots = directories.map { $0.resolvingSymlinksInPath() }
        let paths = roots.map { root in
            FileManager.default.fileExists(atPath: root.path) ? root.path : root.deletingLastPathComponent().path
        }
        guard directoryWatch?.paths != paths else { return }
        directoryWatch = DirectoryWatch(paths: paths) { [weak self] changes, rescan in
            let changedPaths = changes.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path }
            Task { @MainActor [weak self] in
                guard let self, self.session == id else { return }
                // Switch roots when an Applications folder is created or removed.
                self.watchDirectories(in: id)
                if rescan || roots.contains(where: { root in
                    changedPaths.contains { $0 == root.path || $0.hasPrefix(root.path + "/") }
                }) || self.directoryWatch?.paths != paths {
                    self.scanInstalled(in: id)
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
                    guard self.session == id else { return }
                    self.watchDirectories(in: id)
                    self.scanInstalled(in: id)
                }
            }
            fallbackTimer?.tolerance = 1
        }
    }
}

// Dictionary keys can be destroyed before values. Keep the observed object
// alive independently until KVO has detached, including during owner teardown.
private final class PolicyObservation {
    private let app: NSRunningApplication
    private var token: NSKeyValueObservation?

    init(_ app: NSRunningApplication, _ token: NSKeyValueObservation) {
        self.app = app
        self.token = token
    }

    func invalidate() {
        withExtendedLifetime(app) { token?.invalidate() }
        token = nil
    }

    deinit { invalidate() }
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

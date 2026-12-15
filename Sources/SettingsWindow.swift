// Settings window: search installed apps and check the ones Control+Shift+Q should keep open.
// Plain AppKit: SwiftUI's @State needs Xcode's macro plugins, and QuickQuit builds with the
// Command Line Tools alone.
import AppKit

@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private let defaults: UserDefaults
    private let search = NSSearchField()
    private let rows = FlippedStackView()
    private let empty = NSTextField(labelWithString: "")
    private let count = NSTextField(labelWithString: "")

    private let backgroundSection = NSStackView()
    private let backgroundSearch = NSSearchField()
    private let backgroundRows = FlippedStackView()
    private let backgroundEmpty = NSTextField(labelWithString: "")
    private let backgroundCount = NSTextField(labelWithString: "")
    private let backgroundToggle = NSButton()
    private let backgroundScroll = NSScrollView()
    private var backgroundEntries: [BackgroundApps.Candidate] = []
    private lazy var discovery = BackgroundDiscovery { [weak self] installed, running in
        self?.refreshBackground(installed: installed, running: running)
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 560),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = "QuickQuit"
        window.contentMinSize = NSSize(width: 360, height: 400)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self

        let panel = Self.makePanel(rows: rows, empty: empty, scroll: NSScrollView())

        let title = NSTextField(labelWithString: "Keep apps open")
        title.font = .systemFont(ofSize: 20, weight: .semibold)
        let subtitle = NSTextField(labelWithString: "Control+Shift+Q won’t quit the apps you check.")
        subtitle.textColor = .secondaryLabelColor
        search.placeholderString = "Search apps"
        search.sendsSearchStringImmediately = true
        search.target = self
        search.action = #selector(filter)
        count.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        count.textColor = .secondaryLabelColor
        let finder = NSButton(checkboxWithTitle: "Also close Finder windows",
                              target: self, action: #selector(toggleFinder(_:)))
        finder.state = FinderWindows.isEnabled ? .on : .off
        finder.toolTip = "Finder keeps running; only its windows close. The first time, macOS asks you to let QuickQuit control Finder."
        let background = backgroundToggle
        background.setButtonType(.switch)
        background.title = "Also quit background apps"
        background.target = self
        background.action = #selector(toggleBackgroundApps(_:))
        let backgroundWarning = NSTextField(wrappingLabelWithString:
            "This may close important menu bar utilities, password managers, sync tools, and input-related apps.")
        backgroundWarning.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        backgroundWarning.textColor = .secondaryLabelColor
        let updates = NSButton(title: "Check for Updates…", target: self, action: #selector(checkForUpdates))
        updates.toolTip = "Compares this copy with the newest version on GitHub, and offers to install it."

        setupBackgroundSection()
        let root = NSStackView(views: [title, subtitle, search, panel, count, finder,
                                       background, backgroundWarning, backgroundSection, updates])
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 12
        root.setCustomSpacing(4, after: title)
        root.setCustomSpacing(16, after: subtitle)
        root.setCustomSpacing(20, after: count)
        root.setCustomSpacing(4, after: background)
        root.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 20, right: 24)
        for view in [search, panel, backgroundWarning, backgroundSection] {
            view.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -48).isActive = true
        }
        panel.setContentHuggingPriority(.defaultLow, for: .vertical) // the list takes the spare height
        window.contentView = root
        panel.heightAnchor.constraint(greaterThanOrEqualToConstant: 64).isActive = true
        window.initialFirstResponder = search
        syncBackgroundVisibility()
        updateCount()
    }

    private static func makePanel(rows: FlippedStackView, empty: NSTextField, scroll: NSScrollView) -> NSBox {
        rows.orientation = .vertical
        rows.alignment = .leading
        rows.spacing = 6
        rows.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)

        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.documentView = rows
        rows.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            rows.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            rows.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            rows.trailingAnchor.constraint(equalTo: scroll.contentView.trailingAnchor),
        ])

        empty.textColor = .secondaryLabelColor
        empty.isHidden = true

        // One quiet rounded panel holds the list; NSBox keeps its colors right in dark mode.
        let panel = NSBox()
        panel.boxType = .custom
        panel.cornerRadius = 10
        panel.borderColor = .separatorColor
        panel.fillColor = .controlBackgroundColor
        panel.contentViewMargins = .zero
        for view in [scroll, empty] {
            view.translatesAutoresizingMaskIntoConstraints = false
            panel.contentView?.addSubview(view)
        }
        let content = panel.contentView!
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: content.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            empty.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            empty.centerYAnchor.constraint(equalTo: content.centerYAnchor),
        ])

        return panel
    }

    private func setupBackgroundSection() {
        let title = NSTextField(labelWithString: "Background Keep Open")
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        let explanation = NSTextField(wrappingLabelWithString: "Checked apps stay open, even if they show a Dock icon.")
        explanation.textColor = .secondaryLabelColor
        explanation.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        backgroundSearch.placeholderString = "Search background apps"
        backgroundSearch.setAccessibilityLabel("Search background apps")
        backgroundSearch.sendsSearchStringImmediately = true
        backgroundSearch.target = self
        backgroundSearch.action = #selector(filterBackground)
        backgroundCount.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        backgroundCount.textColor = .secondaryLabelColor
        let panel = Self.makePanel(rows: backgroundRows, empty: backgroundEmpty, scroll: backgroundScroll)
        panel.setAccessibilityLabel("Background Keep Open")
        panel.heightAnchor.constraint(equalToConstant: 112).isActive = true

        backgroundSection.orientation = .vertical
        backgroundSection.alignment = .leading
        backgroundSection.spacing = 7
        for view in [title, explanation, backgroundSearch, panel, backgroundCount] {
            backgroundSection.addArrangedSubview(view)
        }
        for view in [explanation, backgroundSearch, panel] {
            view.widthAnchor.constraint(equalTo: backgroundSection.widthAnchor).isActive = true
        }
    }

    private func syncBackgroundVisibility() {
        let enabled = BackgroundApps.isEnabled(in: defaults)
        backgroundToggle.state = enabled ? .on : .off
        backgroundSection.isHidden = !enabled
        if let window {
            let height: CGFloat = enabled ? 530 : 400
            window.contentMinSize = NSSize(width: 360, height: height)
            if let size = window.contentView?.bounds.size, size.height < height {
                window.setContentSize(NSSize(width: size.width, height: height))
            }
        }
        updateBackgroundCount()
        if enabled, window?.isKeyWindow == true {
            filterBackground()
            discovery.start()
        } else {
            discovery.stop()
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        discovery.stop()
    }

    private func refreshBackground(installed: [BackgroundApps.Candidate], running: [BackgroundApps.Candidate]) {
        let kept = BackgroundApps.protection(in: defaults)
        let entries = BackgroundApps.catalog(installed: installed, running: running, protected: kept)
        if entries != backgroundEntries {
            let origin = backgroundScroll.contentView.bounds.origin
            backgroundEntries = entries
            let apps = entries.map { entry in
                let url = entry.url
                let name = url.map { FileManager.default.displayName(atPath: $0.path) } ?? entry.id
                return AppEntry(id: entry.id, name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name,
                                icon: url.map { NSWorkspace.shared.icon(forFile: $0.path) }
                                    ?? NSWorkspace.shared.icon(for: .applicationBundle))
            }.sorted {
                let comparison = $0.name.localizedStandardCompare($1.name)
                return comparison == .orderedSame ? $0.id < $1.id : comparison == .orderedAscending
            }
            backgroundRows.arrangedSubviews.forEach { $0.removeFromSuperview() }
            for app in apps {
                backgroundRows.addArrangedSubview(makeCheckbox(app, kept: kept, action: #selector(toggleBackgroundProtection(_:))))
            }
            filterBackground()
            backgroundScroll.layoutSubtreeIfNeeded()
            let clip = backgroundScroll.contentView
            let bounds = clip.constrainBoundsRect(NSRect(origin: origin, size: clip.bounds.size))
            clip.scroll(to: bounds.origin)
            backgroundScroll.reflectScrolledClipView(clip)
        } else {
            for case let box as NSButton in backgroundRows.arrangedSubviews {
                box.state = kept.contains(box.identifier?.rawValue ?? "") ? .on : .off
            }
        }
        updateBackgroundCount()
    }

    @objc private func toggleBackgroundProtection(_ box: NSButton) {
        guard let id = box.identifier?.rawValue else { return }
        BackgroundApps.setProtected(id, box.state == .on, in: defaults)
        if box.state == .off, backgroundEntries.contains(where: { $0.id == id && $0.url == nil }) {
            backgroundEntries.removeAll { $0.id == id }
            box.removeFromSuperview()
            filterBackground()
        }
        updateBackgroundCount()
    }

    @objc private func filterBackground() {
        let query = backgroundSearch.stringValue
        let match = Self.filterRows(backgroundRows, query: query)
        backgroundEmpty.stringValue = query.isEmpty ? "No eligible background apps" : "No matching background apps"
        backgroundEmpty.isHidden = match
    }

    private func updateBackgroundCount() {
        let n = BackgroundApps.protection(in: defaults).count
        backgroundCount.stringValue = n == 1 ? "1 background app protected" : "\(n) background apps protected"
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Reloads the list each time the window comes to the front, so an app installed or
    /// launched while it was open shows up without closing the window.
    func windowDidBecomeKey(_ notification: Notification) {
        syncBackgroundVisibility()
        let apps = KeepOpen.catalog()
        let shown = rows.arrangedSubviews.compactMap { $0.identifier?.rawValue }
        let kept = KeepOpen.load()
        if apps.map(\.id) == shown {
            // Unchanged list: keep rows and scroll position, but re-read preferences changed
            // through the Dock menu while the window was closed.
            for case let box as NSButton in rows.arrangedSubviews {
                box.state = kept.contains(box.identifier?.rawValue ?? "") ? .on : .off
            }
            updateCount()
            return
        }
        rows.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for app in apps {
            rows.addArrangedSubview(makeCheckbox(app, kept: kept, action: #selector(toggle(_:))))
        }
        filter() // keep the current search applied to the new rows
        updateCount()
    }

    private func makeCheckbox(_ app: AppEntry, kept: Set<String>, action: Selector) -> NSButton {
        let box = NSButton(checkboxWithTitle: app.name, target: self, action: action)
        box.identifier = NSUserInterfaceItemIdentifier(app.id)
        box.state = kept.contains(app.id) ? .on : .off
        // The icon goes in the title: a checkbox's own image *is* the checkmark box.
        let icon = NSTextAttachment()
        icon.image = app.icon
        icon.bounds = NSRect(x: 0, y: -5, width: 20, height: 20)
        let title = NSMutableAttributedString(attachment: icon)
        title.append(NSAttributedString(string: "  " + app.name))
        title.addAttribute(.font, value: NSFont.systemFont(ofSize: NSFont.systemFontSize),
                           range: NSRange(location: 0, length: title.length))
        box.attributedTitle = title
        box.toolTip = app.id
        return box
    }

    @objc private func toggle(_ box: NSButton) {
        KeepOpen.set(box.identifier!.rawValue, kept: box.state == .on)
        updateCount()
    }

    @objc private func toggleFinder(_ box: NSButton) {
        FinderWindows.isEnabled = box.state == .on
    }

    @objc private func toggleBackgroundApps(_ box: NSButton) {
        BackgroundApps.setEnabled(box.state == .on, in: defaults)
        syncBackgroundVisibility()
    }

    @objc private func checkForUpdates() {
        UpdateCheck.checkNow()
    }

    /// Hides rows that don't match; never re-sorts, so a row doesn't jump when you check it.
    @objc private func filter() {
        let query = search.stringValue
        let match = Self.filterRows(rows, query: query)
        empty.stringValue = "No apps match “\(query)”"
        empty.isHidden = match
    }

    private static func filterRows(_ rows: FlippedStackView, query: String) -> Bool {
        var anyShown = false
        for case let box as NSButton in rows.arrangedSubviews {
            let match = query.isEmpty || box.title.localizedCaseInsensitiveContains(query)
                || box.identifier!.rawValue.localizedCaseInsensitiveContains(query)
            box.isHidden = !match
            anyShown = anyShown || match
        }
        return anyShown
    }

    private func updateCount() {
        let n = KeepOpen.load().count
        count.stringValue = n == 0 ? "No apps kept open" : n == 1 ? "1 app kept open" : "\(n) apps kept open"
    }
}

/// Lays the list out from the top inside the scroll view.
final class FlippedStackView: NSStackView {
    override var isFlipped: Bool { true }
}

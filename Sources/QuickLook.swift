import AppKit
import ApplicationServices

protocol QuickLookAccessibility {
    associatedtype Element

    var isTrusted: Bool { get }
    func windows() -> [Element]
    func subrole(of element: Element, withRole role: String) -> String?
    func closeButton(of window: Element) -> Element?
    func press(_ button: Element) -> Bool
}

enum QuickLook {
    private static let finderBundleID = "com.apple.finder"
    private static let finderPath = "/System/Library/CoreServices/Finder.app"
    private static let queue = DispatchQueue(label: "local.quickquit.QuickLook", qos: .userInitiated)
    @MainActor private static var isDismissing = false

    @MainActor static func dismiss() {
        // Coalesce shortcut repeats while Finder is servicing the current request.
        guard !isDismissing else { return }
        isDismissing = true
        queue.async {
            dismissFinderPreview()
            DispatchQueue.main.async { isDismissing = false }
        }
    }

    /// Synchronous AX work for the worker queue and the standalone integration probe.
    @discardableResult
    static func dismissFinderPreview() -> Bool {
        guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier: finderBundleID)
                .first(where: { !$0.isTerminated && $0.bundleURL?.standardizedFileURL.path == finderPath })
        else { return false }
        return dismiss(using: FinderAccessibility(processIdentifier: finder.processIdentifier))
    }

    @discardableResult
    static func dismiss<Access: QuickLookAccessibility>(using access: Access) -> Bool {
        // QLPreviewPanel reports this AX subrole on macOS. A window title can also
        // be a folder name, so never use the title to identify a preview.
        guard access.isTrusted,
              let preview = access.windows().first(where: {
                  access.subrole(of: $0, withRole: kAXWindowRole) == "Quick Look"
              }),
              let close = access.closeButton(of: preview),
              access.subrole(of: close, withRole: kAXButtonRole) == kAXCloseButtonSubrole
        else { return false }
        return access.press(close)
    }
}

private struct FinderAccessibility: QuickLookAccessibility {
    let processIdentifier: pid_t
    private let deadline = DispatchTime.now() + .milliseconds(600)
    var isTrusted: Bool { AXIsProcessTrusted() }

    func windows() -> [AXUIElement] {
        let finder = AXUIElementCreateApplication(processIdentifier)
        return attribute(kAXWindowsAttribute, of: finder) as? [AXUIElement] ?? []
    }

    func subrole(of element: AXUIElement, withRole role: String) -> String? {
        guard prepareMessage(to: element) else { return nil }
        let names = [kAXRoleAttribute, kAXSubroleAttribute] as CFArray
        var values: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, names, [], &values) == .success,
              let roles = values as? [String], roles.count == 2, roles[0] == role
        else { return nil }
        return roles[1]
    }

    func closeButton(of window: AXUIElement) -> AXUIElement? {
        guard let value = attribute(kAXCloseButtonAttribute, of: window),
              CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    func press(_ button: AXUIElement) -> Bool {
        prepareMessage(to: button) && AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
    }

    private func attribute(_ name: String, of element: AXUIElement) -> CFTypeRef? {
        guard prepareMessage(to: element) else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success
        else { return nil }
        return value
    }

    private func prepareMessage(to element: AXUIElement) -> Bool {
        var elementPID: pid_t = 0
        let now = DispatchTime.now()
        guard now < deadline,
              AXUIElementGetPid(element, &elementPID) == .success,
              elementPID == processIdentifier
        else { return false }
        let remaining = Float(deadline.uptimeNanoseconds - now.uptimeNanoseconds) / 1_000_000_000
        return AXUIElementSetMessagingTimeout(element, remaining) == .success
    }
}

import AppKit
import ApplicationServices

@main
@MainActor
struct KeepOpenWindowE2E {
    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 3 else { fail("Expected the test app bundle ID and path.") }
        let bundleID = args[1]
        let appPath = args[2]
        guard AXIsProcessTrusted() else {
            fail("Allow Accessibility for the launching terminal, then rerun the test.")
        }
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        guard apps.count == 1, let app = apps.first else {
            fail("Expected one running copy of the isolated QuickQuit app, found \(apps.count).")
        }
        let application = AXUIElementCreateApplication(app.processIdentifier)
        func windows() -> [AXUIElement]? {
            attribute(kAXWindowsAttribute, of: application) as? [AXUIElement]
        }
        guard let before = windows() else {
            fail("Could not read QuickQuit's windows before the Dock reopen.")
        }
        guard before.count == 1, let original = before.first,
              attribute(kAXTitleAttribute, of: original) as? String == "QuickQuit" else {
            fail("Expected one QuickQuit Settings window before the Dock reopen, found \(before.count) windows.")
        }
        guard attribute(kAXMinimizedAttribute, of: original) as? Bool == false else {
            fail("The Settings window was not visible before the Dock reopen.")
        }
        let result = AXUIElementSetAttributeValue(original, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
        guard result == .success,
              wait({ attribute(kAXMinimizedAttribute, of: original) as? Bool == true }) else {
            fail("The original Settings window did not minimize (AX write returned \(result.rawValue)).")
        }

        let reopen = Process()
        reopen.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        reopen.arguments = [appPath] // Sends the same reopen event as a Dock icon click.
        try reopen.run()
        reopen.waitUntilExit()
        guard reopen.terminationStatus == 0 else {
            fail("Could not reopen the isolated QuickQuit app.")
        }

        // Keep the original AX reference alive. A title or accessibility identifier
        // is shared by replacement windows and cannot establish instance identity.
        let restored = wait {
            guard let current = windows(), current.count == 1 else { return false }
            return CFEqual(current[0], original)
                && attribute(kAXMinimizedAttribute, of: original) as? Bool == false
        }
        guard let after = windows() else {
            fail("Could not read QuickQuit's windows after the Dock reopen.")
        }
        guard after.count == 1 else {
            fail("Dock reopen left \(after.count) windows, expected 1.")
        }
        guard CFEqual(after[0], original) else {
            fail("Dock reopen created a replacement Settings window.")
        }
        guard restored, attribute(kAXMinimizedAttribute, of: original) as? Bool == false else {
            fail("Dock reopen did not restore the original Settings window.")
        }
    }

    private static func attribute(_ name: String, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else {
            return nil
        }
        return value
    }

    private static func wait(_ condition: () -> Bool) -> Bool {
        for _ in 0..<50 {
            if condition() { return true }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return condition()
    }

    private static func fail(_ message: String) -> Never {
        print("FAIL  \(message)")
        exit(1)
    }
}

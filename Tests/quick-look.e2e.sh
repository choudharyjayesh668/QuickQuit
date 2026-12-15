#!/bin/bash
# Manual native smoke test. The test presses only the Quick Look AX close button.
# Give your terminal Accessibility access, then run this separately for each
# Finder or Desktop fixture (image, PDF, video, folder, full screen).
set -euo pipefail
cd "$(dirname "$0")/.."

BUILD_DIR="${QUICKQUIT_BUILD_DIR:-build}/quick-look-e2e"
mkdir -p "$BUILD_DIR"
cat > "$BUILD_DIR/main.swift" <<'SWIFT'
import AppKit
import ApplicationServices

func fail(_ message: String) -> Never {
    print("FAIL  \(message)")
    exit(1)
}

func elementAttribute(_ name: String, of element: AXUIElement) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementSetMessagingTimeout(element, 0.5) == .success,
          AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success
    else { return nil }
    return value
}

guard AXIsProcessTrusted() else {
    fail("Allow Accessibility for the launching terminal, then rerun the test.")
}
guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first
else { fail("Finder is not running.") }

let finderAX = AXUIElementCreateApplication(finder.processIdentifier)
@MainActor func currentWindows() -> [AXUIElement] {
    guard let windows = elementAttribute(kAXWindowsAttribute, of: finderAX) as? [AXUIElement]
    else { fail("Could not read Finder's windows.") }
    return windows
}

print("Keep an ordinary Finder window open, then press Return here.")
print("You have 8 seconds to open a temporary file or folder in Quick Look.")
guard readLine() != nil else { fail("Interactive input is required.") }
Thread.sleep(forTimeInterval: 8)

let before = currentWindows()
let ordinaryWindows = before.filter {
    elementAttribute(kAXSubroleAttribute, of: $0) as? String == kAXStandardWindowSubrole
}
guard !ordinaryWindows.isEmpty else { fail("Open an ordinary Finder window before testing.") }
guard QuickLook.dismissFinderPreview() else {
    fail("No supported Quick Look close action succeeded.")
}
print("ok    targeted Quick Look close action succeeded")

var after = currentWindows()
for _ in 0..<20 {
    if !after.contains(where: { elementAttribute(kAXSubroleAttribute, of: $0) as? String == "Quick Look" }) {
        break
    }
    Thread.sleep(forTimeInterval: 0.1)
    after = currentWindows()
}
guard !after.contains(where: { elementAttribute(kAXSubroleAttribute, of: $0) as? String == "Quick Look" })
else { fail("Quick Look is still exposed by Finder after the close action.") }
print("ok    Finder AX no longer exposes the Quick Look panel")
guard !finder.isTerminated else { fail("Finder exited during the test.") }
print("ok    Finder's original process is still running")
guard ordinaryWindows.allSatisfy({ window in after.contains(where: { CFEqual(window, $0) }) })
else { fail("An ordinary Finder window disappeared.") }
print("ok    ordinary Finder windows stayed open")
guard !QuickLook.dismissFinderPreview() else { fail("Second invocation found another preview.") }
print("ok    repeated invocation without a preview was a no-op")
SWIFT

# shellcheck disable=SC2086  # SWIFTFLAGS is intentionally split into words
swiftc -swift-version 6 -module-cache-path "$BUILD_DIR/module-cache" ${SWIFTFLAGS:-} \
    Sources/QuickLook.swift "$BUILD_DIR/main.swift" -o "$BUILD_DIR/QuickQuitQuickLookE2E"
"$BUILD_DIR/QuickQuitQuickLookE2E"

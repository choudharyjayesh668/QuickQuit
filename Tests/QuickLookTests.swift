import ApplicationServices

private final class PreviewAccessibility: QuickLookAccessibility {
    struct Element {
        let name: String
        let role: String
        let subrole: String
    }

    let finderWindow = Element(name: "Quick Look", role: kAXWindowRole, subrole: kAXStandardWindowSubrole)
    var preview: Element?
    var button: Element? = Element(name: "Preview Close", role: kAXButtonRole, subrole: kAXCloseButtonSubrole)
    var isTrusted = true
    var pressSucceeds = true
    var windowReads = 0
    var pressed: [String] = []

    func windows() -> [Element] {
        windowReads += 1
        return [finderWindow] + (preview.map { [$0] } ?? [])
    }

    func subrole(of element: Element, withRole role: String) -> String? {
        element.role == role ? element.subrole : nil
    }

    func closeButton(of window: Element) -> Element? {
        window.name == finderWindow.name
            ? Element(name: "Finder Close", role: kAXButtonRole, subrole: kAXCloseButtonSubrole)
            : button
    }

    func press(_ button: Element) -> Bool {
        pressed.append(button.name)
        if pressSucceeds { preview = nil }
        return pressSucceeds
    }
}

func runQuickLookTests(check: (Bool, Bool, String) -> Void) {
    // Model the same identified panel for each source/format; native testing
    // must verify that each source actually exposes this AX representation.
    for scenario in ["image", "PDF", "video", "folder", "Desktop", "fullscreen"] {
        let ax = PreviewAccessibility()
        ax.preview = .init(name: scenario, role: kAXWindowRole, subrole: "Quick Look")
        check(QuickLook.dismiss(using: ax), true, "Quick Look panel (\(scenario) fixture) is dismissed")
        check(ax.pressed == ["Preview Close"], true, "only the preview close button is pressed (\(scenario) fixture)")
    }

    let ax = PreviewAccessibility()
    check(QuickLook.dismiss(using: ax), false, "no Quick Look panel is a no-op")
    check(ax.pressed.isEmpty, true, "ordinary Finder folder named Quick Look stays open")

    ax.preview = .init(name: "Unrelated", role: kAXGroupRole, subrole: "Quick Look")
    check(QuickLook.dismiss(using: ax), false, "a non-window element is ignored")
    ax.preview = .init(name: "Preview", role: kAXWindowRole, subrole: "Quick Look")

    ax.isTrusted = false
    let readsBefore = ax.windowReads
    check(QuickLook.dismiss(using: ax), false, "missing Accessibility permission is a no-op")
    check(ax.windowReads == readsBefore, true, "permission denial bypasses Finder AX inspection")

    ax.isTrusted = true
    ax.button = nil
    check(QuickLook.dismiss(using: ax), false, "a preview without a close control is left alone")
    ax.button = .init(name: "Unrelated", role: kAXButtonRole, subrole: kAXZoomButtonSubrole)
    check(QuickLook.dismiss(using: ax), false, "an unrecognized button is left alone")
    check(ax.pressed.isEmpty, true, "unsupported controls never fall back to another action")

    ax.button = .init(name: "Preview Close", role: kAXButtonRole, subrole: kAXCloseButtonSubrole)
    ax.pressSucceeds = false
    check(QuickLook.dismiss(using: ax), false, "failed close action is contained")
    check(ax.pressed == ["Preview Close"], true, "failure does not trigger a second action")

    ax.pressSucceeds = true
    check(QuickLook.dismiss(using: ax), true, "a later invocation can dismiss the preview")
    check(QuickLook.dismiss(using: ax), false, "repeated invocation after dismissal is harmless")
    check(ax.pressed == ["Preview Close", "Preview Close"], true, "repeat does not close an ordinary Finder window")
}

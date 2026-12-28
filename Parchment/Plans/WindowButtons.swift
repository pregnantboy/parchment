import AppKit
import SwiftUI

/// Moves the close, minimize and zoom buttons onto the line the rest of the bar sits on. A window
/// without a native toolbar keeps them tight in its corner.
struct WindowButtons: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { WindowButtonsView() }
    func updateNSView(_ view: NSView, context: Context) {}
}

private final class WindowButtonsView: NSView {
    private var isPlacing = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        guard let window, let bar = window.standardWindowButton(.closeButton)?.superview?.superview else { return }
        // AppKit puts them back whenever it lays out the frame around the window.
        bar.postsFrameChangedNotifications = true
        observe(NSView.frameDidChangeNotification, bar)
        for name in [NSWindow.didResizeNotification, NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification, NSWindow.didExitFullScreenNotification] {
            observe(name, window)
        }
        place()
    }

    override func layout() {
        super.layout()
        place()
    }

    private func observe(_ name: Notification.Name, _ object: Any) {
        NotificationCenter.default.addObserver(self, selector: #selector(place), name: name, object: object)
    }

    @objc private func place() {
        guard !isPlacing, let window, !window.styleMask.contains(.fullScreen) else { return }
        let buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap(window.standardWindowButton)
        guard buttons.count == 3, let bar = buttons[0].superview?.superview, let frame = bar.superview?.bounds else { return }
        isPlacing = true
        defer { isPlacing = false }
        // The Settings window doesn't take these from its scene's style, and may put its own back.
        if !window.styleMask.contains(.fullSizeContentView) { window.styleMask.insert(.fullSizeContentView) }
        if !window.titlebarAppearsTransparent { window.titlebarAppearsTransparent = true }
        if window.titleVisibility != .hidden { window.titleVisibility = .hidden }
        let height = PlanLayout.barHeight
        bar.frame = NSRect(x: 0, y: frame.height - height, width: frame.width, height: height)
        let step = buttons[1].frame.minX - buttons[0].frame.minX
        for (index, button) in buttons.enumerated() {
            button.setFrameOrigin(NSPoint(
                x: PlanLayout.windowButtonsLeading + Double(index) * step,
                y: ((height - button.frame.height) / 2).rounded()
            ))
        }
    }
}

import AppKit
import ObjectiveC
import SwiftUI

extension View {
    /// Thin overlay scrollbar that shows while scrolling and while the pointer is over the
    /// scroll view, even when System Settings is set to always show scroll bars (which makes
    /// SwiftUI use the wide legacy style).
    ///
    /// Apply it to a view *inside* the scrolling content (for a `List`, a section header or row):
    /// on the `List` itself SwiftUI never creates the probe view.
    func overlayScrollers() -> some View {
        background(OverlayScrollerConfigurator())
    }
}

private struct OverlayScrollerConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { ScrollerProbe() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    /// Finds the enclosing NSScrollView once it's in a window and switches its style.
    private final class ScrollerProbe: NSView {
        private var observer: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            apply()
            // The user can flip the system setting while the app runs; AppKit then resets the style.
            observer = observer ?? NotificationCenter.default.addObserver(
                forName: NSScroller.preferredScrollerStyleDidChangeNotification,
                object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.apply() }
            }
        }

        deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
        }

        private func apply() {
            DispatchQueue.main.async { [weak self] in
                guard let scrollView = self?.enclosingScrollView ?? self?.findScrollView() else { return }
                HoverFlasher.install(on: scrollView)
            }
        }

        /// `.background` on a ScrollView puts the probe beside its content, not inside it.
        private func findScrollView() -> NSScrollView? {
            var view: NSView? = superview
            while let current = view {
                if let scroll = current.subviews.lazy.compactMap({ $0 as? NSScrollView }).first { return scroll }
                if let scroll = current as? NSScrollView { return scroll }
                view = current.superview
            }
            return nil
        }
    }
}

/// Keeps a scroll view on thin overlay scrollers and flashes them while the pointer is over it,
/// so the user sees there is more content and can grab the bar.
///
/// With "always show scroll bars" AppKit puts the wide legacy style back on its own (window
/// resizes, list reloads, the system setting changing), so the style is enforced again on every
/// scroll, resize and hover instead of once.
/// One per scroll view, kept alive by the scroll view itself (the probe that installs it can be
/// a list row that goes away when it scrolls out of sight).
private final class HoverFlasher: NSResponder {
    private static var key: UInt8 = 0
    private weak var scrollView: NSScrollView?
    private var lastFlash = Date.distantPast
    private var observers: [NSObjectProtocol] = []

    static func install(on scrollView: NSScrollView) {
        if let existing = objc_getAssociatedObject(scrollView, &key) as? HoverFlasher {
            existing.enforce()
            return
        }
        let flasher = HoverFlasher()
        flasher.scrollView = scrollView
        objc_setAssociatedObject(scrollView, &key, flasher, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        scrollView.addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect],
            owner: flasher, userInfo: nil
        ))
        flasher.observe(scrollView)
        flasher.enforce()
    }

    private func observe(_ scrollView: NSScrollView) {
        scrollView.postsFrameChangedNotifications = true
        scrollView.contentView.postsBoundsChangedNotifications = true
        let center = NotificationCenter.default
        let events: [(Notification.Name, Any?)] = [
            (NSView.frameDidChangeNotification, scrollView),
            (NSView.boundsDidChangeNotification, scrollView.contentView),
            (NSScroller.preferredScrollerStyleDidChangeNotification, nil),
        ]
        observers = events.map { name, object in
            center.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                // After AppKit's own reaction to the change, which is what resets the style.
                DispatchQueue.main.async { self?.enforce() }
            }
        }
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    func enforce() {
        guard let scrollView else { return }
        if scrollView.scrollerStyle != .overlay { scrollView.scrollerStyle = .overlay }
        if !scrollView.autohidesScrollers { scrollView.autohidesScrollers = true }
    }

    override func mouseEntered(with event: NSEvent) { flash(force: true) }
    override func mouseMoved(with event: NSEvent) { flash(force: false) }

    /// Each flash keeps the bar visible for about a second; throttle so moving the mouse
    /// doesn't restart the fade on every event.
    private func flash(force: Bool) {
        guard let scrollView, force || Date().timeIntervalSince(lastFlash) > 0.6 else { return }
        enforce()
        lastFlash = Date()
        scrollView.flashScrollers()
    }
}

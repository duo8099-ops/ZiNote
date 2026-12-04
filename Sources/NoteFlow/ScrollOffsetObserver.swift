import SwiftUI
import AppKit

/// SwiftUI's ScrollView does not re-run its content while scrolling on macOS,
/// so preference-based offset tricks stay at zero. Observing the enclosing
/// clip view is the only reliable signal there.
struct ScrollOffsetObserver: NSViewRepresentable {
    var initialOffset: CGFloat? = nil
    let onChange: (CGFloat) -> Void

    func makeNSView(context: Context) -> NSView { Probe(initialOffset: initialOffset, onChange: onChange) }

    func updateNSView(_ view: NSView, context: Context) {
        (view as? Probe)?.onChange = onChange
    }

    final class Probe: NSView {
        var onChange: (CGFloat) -> Void
        private weak var clipView: NSClipView?
        private var token: NSObjectProtocol?
        private let initialOffset: CGFloat?

        init(initialOffset: CGFloat?, onChange: @escaping (CGFloat) -> Void) {
            self.initialOffset = initialOffset
            self.onChange = onChange
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        deinit {
            if let token { NotificationCenter.default.removeObserver(token) }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            attach()
        }

        override func layout() {
            super.layout()
            if clipView == nil { attach() }
        }

        private func attach() {
            guard clipView == nil, let scrollView = enclosingScrollView else { return }
            let clip = scrollView.contentView
            clipView = clip
            clip.postsBoundsChangedNotifications = true
            token = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification,
                                                           object: clip, queue: .main) { [weak self] _ in
                self?.report()
            }
            DispatchQueue.main.async { [weak self, weak scrollView] in
                guard let self, let scrollView, self.window != nil else { return }
                if let initialOffset = self.initialOffset, initialOffset > 0 {
                    var bounds = clip.bounds
                    bounds.origin.y = initialOffset
                    clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
                    scrollView.reflectScrolledClipView(clip)
                }
                self.report()
            }
        }

        private func report() {
            guard let clipView else { return }
            onChange(max(0, clipView.bounds.origin.y))
        }
    }
}

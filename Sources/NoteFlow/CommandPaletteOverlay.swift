import SwiftUI
import AppKit

@MainActor final class CommandPaletteOverlay: ObservableObject {
    @Published private(set) var session: EditorSession?
    @Published private(set) var frame = CGRect.zero
    @Published private(set) var contentHeight: CGFloat = 0
    weak var hitBounds: NSView?
    weak var listBounds: NSView?
    private let rows = NSMapTable<NSNumber, NSView>.strongToWeakObjects()
    private weak var window: NSWindow?
    private var clickMonitor: Any?

    func registerRow(_ view: NSView, index: Int) {
        rows.setObject(view, forKey: NSNumber(value: index))
    }

    func show(session: EditorSession, owner: NSWindow, caret: NSRect) {
        guard let root = owner.contentView else { return }
        if let old = self.session, old !== session { old.closeCommands() }
        let height: CGFloat = session.actions.isEmpty ? 85 : min(256, CGFloat(session.actions.count) * (Theme.metrics.commandRowHeight + 2)) + 55
        let width: CGFloat = 310
        let point = root.convert(owner.convertFromScreen(caret), from: nil)
        let top = root.isFlipped ? point.minY : root.bounds.height - point.maxY
        let below = top + point.height + 5
        let x = min(max(point.minX, 10), max(10, root.bounds.width - width - 10))
        let y = below + height <= root.bounds.height - 10 ? below : max(10, top - height - 5)
        let next = CGRect(x: x, y: y, width: width, height: height)
        if frame != next { frame = next }
        if contentHeight != root.bounds.height { contentHeight = root.bounds.height }
        if self.session !== session { self.session = session }
        window = owner
        if clickMonitor == nil {
            clickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                guard let self else { return event }
                return self.routeClick(event)
            }
        }
    }

    private func routeClick(_ event: NSEvent) -> NSEvent? {
        guard let session, let hitBounds else { return event }
        let point = event.locationInWindow
        guard event.window === window, hitBounds.bounds.contains(hitBounds.convert(point, from: nil)) else {
            session.closeCommands()
            return event
        }
        if event.type == .leftMouseDown, let listBounds,
           listBounds.bounds.contains(listBounds.convert(point, from: nil)) {
            for (index, action) in session.actions.enumerated() {
                guard let row = rows.object(forKey: NSNumber(value: index)), row.window === window,
                      row.bounds.insetBy(dx: 0, dy: -1).contains(row.convert(point, from: nil)) else { continue }
                session.choose(action)
                return nil
            }
        }
        return event
    }

    func hide(for session: EditorSession) {
        guard self.session === session else { return }
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        rows.removeAllObjects()
        hitBounds = nil
        listBounds = nil
        self.session = nil
        window = nil
    }
}

struct CommandPaletteLayer: View {
    @ObservedObject var palette: CommandPaletteOverlay

    var body: some View {
        if let session = palette.session {
            GeometryReader { geometry in
                let chrome = max(0, palette.contentHeight - geometry.size.height)
                let midY = max(palette.frame.height / 2, palette.frame.midY - chrome)
                FloatingPanel(session: session, palette: palette)
                    .frame(width: palette.frame.width, height: palette.frame.height)
                    .background(PaletteHitBounds { palette.hitBounds = $0 })
                    .position(x: palette.frame.midX, y: midY)
            }
        }
    }
}

struct PaletteHitBounds: NSViewRepresentable {
    let register: (NSView) -> Void

    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) { register(view) }
}

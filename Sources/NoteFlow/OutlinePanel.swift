import SwiftUI
import AppKit

struct OutlineRail: View {
    let entries: [OutlineEntry]
    let current: OutlineEntry.ID?
    let expanded: Bool
    let pinned: Bool
    let pageTitle: String
    let width: CGFloat
    let availableHeight: CGFloat
    let onTogglePinned: () -> Void
    let onJumpToTop: () -> Void
    let onHover: (Bool) -> Void
    let onDismiss: () -> Void
    let onJump: (OutlineEntry) -> Void
    @ObservedObject private var skins = SkinStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered: OutlineEntry.ID?
    @State private var destination: OutlineEntry.ID?

    static let laneWidth: CGFloat = SkinMetrics.railWidth + 4
    private static let collapsedRowHeight: CGFloat = 14
    private static let expandedRowHeight: CGFloat = 32
    private static let horizontalInset: CGFloat = 6
    private static let verticalInset: CGFloat = 6
    static let panelWidth: CGFloat = 232

    var body: some View {
        ZStack(alignment: .leading) {
            if expanded || pinned {
                expandedOutline
                    .transition(.opacity)
            } else {
                collapsedOutline
            }
        }
        .contentShape(Rectangle())
        .background {
            if !pinned {
                OutlineHoverRegion(onHover: onHover, onOutsideClick: expanded ? onDismiss : nil)
            }
        }
        .onChange(of: expanded) { _, isExpanded in
            if !isExpanded {
                hovered = nil
                destination = nil
            }
        }
        .onChange(of: pinned) { _, _ in
            hovered = nil
            destination = nil
        }
    }

    private var collapsedOutline: some View {
        Button(action: onTogglePinned) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(visibleMarks) { entry in
                    mark(active: entry.id == current, level: entry.level)
                        .frame(height: Self.collapsedRowHeight)
                }
            }
            .padding(.leading, Self.horizontalInset)
            .frame(width: Self.laneWidth, alignment: .leading)
            .padding(.vertical, Self.verticalInset)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("展开页面大纲")
    }

    private var visibleMarks: ArraySlice<OutlineEntry> {
        let visibleCount = min(entries.count, max(1, min(24, Int(heightBudget / Self.collapsedRowHeight))))
        let activeIndex = entries.firstIndex { $0.id == current } ?? 0
        let start = max(0, min(activeIndex - visibleCount / 2, entries.count - visibleCount))
        return entries[start..<(start + visibleCount)]
    }

    private var expandedOutline: some View {
        let colors = skins.current.colors
        return VStack(alignment: .leading, spacing: 0) {
            outlineHeader
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 2) {
                        ForEach(entries) { entry in
                            row(entry).id(entry.id)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.bottom, 6)
                }
                .frame(width: width, height: min(pinned ? max(0, availableHeight - 38) : heightBudget + 6,
                                                CGFloat(entries.count) * (Self.expandedRowHeight + 2) + 6))
                .onAppear {
                    guard let current else { return }
                    proxy.scrollTo(current, anchor: .center)
                }
            }
        }
        .background {
            if !pinned {
                panelShape
                    .fill(colors.canvas.color)
                    .overlay { panelShape.strokeBorder(colors.hairline.color.opacity(0.95), lineWidth: 1) }
                    .shadow(color: skins.current.metrics.panelShadow.color.opacity(0.28), radius: 14, y: 5)
                    .allowsHitTesting(false)
            }
        }
    }

    private var outlineHeader: some View {
        let colors = skins.current.colors
        return HStack(spacing: 6) {
            if pinned {
                Button(action: onJumpToTop) {
                    Text(pageTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(current == nil ? colors.accent.color : colors.ink.color)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(pageTitle)
                .accessibilityAddTraits(current == nil ? .isSelected : [])
                OutlineToggleButton(pinned: true, action: onTogglePinned)
            } else {
                OutlineToggleButton(pinned: false, action: onTogglePinned)
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, pinned ? 2 : 5)
        .padding(.bottom, pinned ? 4 : 2)
        .frame(width: width)
    }

    private var panelShape: RoundedRectangle { RoundedRectangle(cornerRadius: SkinMetrics.Radius.lg, style: .continuous) }

    private var heightBudget: CGFloat {
        max(Self.expandedRowHeight, min(350, availableHeight - 60))
    }

    private func row(_ entry: OutlineEntry) -> some View {
        let active = entry.id == (pinned ? current : (destination ?? current))
        let underPointer = entry.id == hovered
        let titleSize: CGFloat = switch entry.level {
        case 1: 13
        case 2: 12.5
        default: 12
        }
        let titleWeight: Font.Weight = active ? .semibold : (entry.level == 1 ? .medium : .regular)
        return Button {
            destination = entry.id
            onJump(entry)
        } label: {
            HStack(spacing: 8) {
                if !pinned {
                    mark(active: active, level: entry.level)
                        .frame(width: 20, alignment: .leading)
                }
                Text(entry.title)
                    .font(.system(size: titleSize, weight: titleWeight))
                    .foregroundStyle(active ? Theme.colors.accent.color : (underPointer ? Theme.colors.ink.color : Theme.colors.ink2.color))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.leading, CGFloat(min(2, max(0, entry.level - 1))) * 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 8)
            .frame(height: Self.expandedRowHeight)
            .background(active ? skins.current.colors.accentSoft.color : (underPointer ? skins.current.colors.raised.color : .clear),
                        in: RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background {
            OutlineHoverRegion { inside in
                if inside {
                    hovered = entry.id
                } else if hovered == entry.id {
                    hovered = nil
                }
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: active)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.12), value: underPointer)
        .accessibilityAddTraits(active ? .isSelected : [])
        .help(entry.title)
    }

    private func mark(active: Bool, level: Int = 2) -> some View {
        let width: CGFloat = active ? 20 : (level == 1 ? 15 : 11)
        return Capsule()
            .fill(active ? Theme.colors.accent.color : Theme.colors.ink3.color.opacity(0.36))
            .frame(width: width, height: 2)
            .accessibilityHidden(true)
    }
}

private struct OutlineToggleButton: View {
    @ObservedObject private var skins = SkinStore.shared
    let pinned: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        let colors = skins.current.colors
        let shape = RoundedRectangle(cornerRadius: 6.5, style: .continuous)
        Button(action: action) {
            (pinned ? SidebarGlyph.outlineCollapse : SidebarGlyph.outlineExpand).icon(15)
                .foregroundStyle(hovered ? colors.ink.color : colors.ink3.color)
                .frame(width: 26, height: 26)
                .background(hovered ? colors.ink.color.opacity(0.055) : .clear, in: shape)
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .animation(.easeOut(duration: 0.12), value: hovered)
        .accessibilityLabel(pinned ? "收起页面大纲" : "固定展开页面大纲")
        .help(pinned ? "收起页面大纲" : "固定展开页面大纲")
    }
}

private struct OutlineHoverRegion: NSViewRepresentable {
    let onHover: (Bool) -> Void
    var onOutsideClick: (() -> Void)? = nil

    func makeNSView(context: Context) -> TrackingView {
        let view = TrackingView()
        view.onHover = onHover
        view.onOutsideClick = onOutsideClick
        return view
    }

    func updateNSView(_ view: TrackingView, context: Context) {
        view.onHover = onHover
        view.onOutsideClick = onOutsideClick
    }

    static func dismantleNSView(_ view: TrackingView, coordinator: ()) {
        view.onOutsideClick = nil
    }

    final class TrackingView: NSView {
        var onHover: ((Bool) -> Void)?
        var onOutsideClick: (() -> Void)? {
            didSet { updatePointerMonitor() }
        }
        private var pointerMonitor: Any?
        private weak var monitoredWindow: NSWindow?
        private var enabledMouseMovedEvents = false
        private var outlineTracking: NSTrackingArea?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            updatePointerMonitor()
        }

        private func updatePointerMonitor() {
            let target = onOutsideClick == nil ? nil : window
            if pointerMonitor != nil, let target, target === monitoredWindow { return }

            if let pointerMonitor { NSEvent.removeMonitor(pointerMonitor) }
            pointerMonitor = nil
            if enabledMouseMovedEvents { monitoredWindow?.acceptsMouseMovedEvents = false }
            monitoredWindow = target
            enabledMouseMovedEvents = false

            guard let target else { return }
            enabledMouseMovedEvents = !target.acceptsMouseMovedEvents
            if enabledMouseMovedEvents { target.acceptsMouseMovedEvents = true }

            // Track the whole panel even when its scroll view or the newly focused editor handles the pointer.
            pointerMonitor = NSEvent.addLocalMonitorForEvents(
                matching: [.mouseMoved, .mouseExited, .leftMouseDragged, .rightMouseDragged, .leftMouseDown, .rightMouseDown]
            ) { [weak self] event in
                if let self, let window = self.window, event.window === window {
                    self.handlePointerEvent(event.type, at: event.locationInWindow)
                }
                return event
            }
        }

        private var pointerBounds: CGRect { bounds.intersection(visibleRect) }

        private func handlePointerEvent(_ type: NSEvent.EventType, at location: CGPoint) {
            guard onOutsideClick != nil, !pointerBounds.contains(convert(location, from: nil)) else { return }
            switch type {
            case .leftMouseDown, .rightMouseDown:
                onOutsideClick?()
            default:
                onHover?(false)
            }
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            let rect = pointerBounds
            if outlineTracking?.rect == rect { return }
            if let outlineTracking { removeTrackingArea(outlineTracking) }
            outlineTracking = nil
            guard !rect.isEmpty else { return }
            let area = NSTrackingArea(rect: rect, options: [.mouseEnteredAndExited, .activeInKeyWindow],
                                      owner: self, userInfo: nil)
            addTrackingArea(area)
            outlineTracking = area
        }

        override func mouseEntered(with event: NSEvent) {
            guard pointerBounds.contains(convert(event.locationInWindow, from: nil)) else { return }
            onHover?(true)
        }

        override func mouseExited(with event: NSEvent) {
            // Ignore an exit from the old bounds if the panel expanded under the pointer.
            guard let window, !pointerBounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)) else { return }
            onHover?(false)
        }
    }
}

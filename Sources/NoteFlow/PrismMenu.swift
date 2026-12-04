import AppKit
import SwiftUI

/// 声明式 Prism 弹出菜单项（100% 纯 SwiftUI + 浮动无边框 NSPanel 渲染，严格遵循 HTML 设计稿且不受 macOS NSMenu 隐藏图标限制）。
enum PrismMenuEntry {
    case item(
        title: String,
        symbol: String? = nil,
        glyph: WorkspaceGlyph? = nil,
        designGlyph: DesignGlyph? = nil,
        swatch: NSColor? = nil,
        keyEquivalent: String = "",
        modifiers: NSEvent.ModifierFlags = [],
        checked: Bool = false,
        destructive: Bool = false,
        enabled: Bool = true,
        action: @MainActor () -> Void
    )
    case header(String)
    case submenu(title: String, symbol: String? = nil, designGlyph: DesignGlyph? = nil, enabled: Bool = true, items: [PrismMenuEntry])
    case divider
}

enum PrismMenuEdge {
    case bottom, top, trailing
}

/// 兼容旧 AppKit NSMenu 图标构造工具（用于系统右键/表格菜单等场景）。
@MainActor enum PrismMenuBuilder {
    static func symbolImage(_ name: String, color: NSColor? = nil) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return nil }
        guard let color else {
            base.isTemplate = true
            return base
        }
        let colored = base.withSymbolConfiguration(.init(paletteColors: [color])) ?? base
        colored.isTemplate = false
        return colored
    }
}

private final class PrismMenuPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor final class PrismMenuController {
    static let shared = PrismMenuController()

    private let shadowPad: CGFloat = 14
    private var panels: [NSPanel] = []
    private weak var currentAnchor: NSView?
    private var lastAnchorDismiss: (ObjectIdentifier, Date)?
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var resignObserver: NSObjectProtocol?
    private var activeAppearance: NSAppearance?

    func show(entries: [PrismMenuEntry], relativeTo anchorView: NSView, edge: PrismMenuEdge, alignTrailing: Bool) {
        let anchorID = ObjectIdentifier(anchorView)
        if let last = lastAnchorDismiss, last.0 == anchorID, Date().timeIntervalSince(last.1) < 0.22 {
            lastAnchorDismiss = nil
            return
        }
        if currentAnchor === anchorView && !panels.isEmpty {
            dismissAll()
            return
        }
        dismissAll()
        guard let window = anchorView.window else { return }
        let normalized = normalize(entries)
        guard !normalized.isEmpty else { return }
        currentAnchor = anchorView

        let anchorRectInWindow = anchorView.convert(anchorView.bounds, to: nil)
        let anchorScreenRect = window.convertToScreen(anchorRectInWindow)
        activeAppearance = window.effectiveAppearance

        let panel = makePanel(entries: normalized, depth: 0, appearance: activeAppearance)
        let cardWidth = panel.frame.width - shadowPad * 2
        let cardHeight = panel.frame.height - shadowPad * 2

        var cardOrigin: CGPoint
        switch edge {
        case .bottom:
            let x = alignTrailing ? anchorScreenRect.maxX - cardWidth : anchorScreenRect.minX
            let y = anchorScreenRect.minY - cardHeight - 4
            cardOrigin = CGPoint(x: x, y: y)
        case .top:
            let x = alignTrailing ? anchorScreenRect.maxX - cardWidth : anchorScreenRect.minX
            let y = anchorScreenRect.maxY + 4
            cardOrigin = CGPoint(x: x, y: y)
        case .trailing:
            let x = anchorScreenRect.maxX + 4
            let y = anchorScreenRect.maxY - cardHeight
            cardOrigin = CGPoint(x: x, y: y)
        }

        let visible = (window.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        // 若下方空间不足自动向上翻转，若上方不足自动向下翻转
        if edge == .bottom && cardOrigin.y < visible.minY + 8 {
            cardOrigin.y = anchorScreenRect.maxY + 4
        } else if edge == .top && cardOrigin.y + cardHeight > visible.maxY - 8 {
            cardOrigin.y = anchorScreenRect.minY - cardHeight - 4
        }
        cardOrigin.x = min(max(visible.minX + 8, cardOrigin.x), max(visible.minX + 8, visible.maxX - cardWidth - 8))
        cardOrigin.y = min(max(visible.minY + 8, cardOrigin.y), max(visible.minY + 8, visible.maxY - cardHeight - 8))

        panel.setFrameOrigin(NSPoint(x: cardOrigin.x - shadowPad, y: cardOrigin.y - shadowPad))
        window.addChildWindow(panel, ordered: .above)
        panel.orderFrontRegardless()
        panels = [panel]
        installMonitors()
    }

    func show(entries: [PrismMenuEntry], atScreenPoint point: CGPoint, in window: NSWindow) {
        dismissAll()
        let normalized = normalize(entries)
        guard !normalized.isEmpty else { return }

        activeAppearance = window.effectiveAppearance
        let panel = makePanel(entries: normalized, depth: 0, appearance: activeAppearance)
        let cardWidth = panel.frame.width - shadowPad * 2
        let cardHeight = panel.frame.height - shadowPad * 2
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        var x = point.x
        var y = point.y - cardHeight
        if x + cardWidth > visible.maxX - 8 { x = point.x - cardWidth }
        if y < visible.minY + 8 { y = point.y }
        x = min(max(visible.minX + 8, x), max(visible.minX + 8, visible.maxX - cardWidth - 8))
        y = min(max(visible.minY + 8, y), max(visible.minY + 8, visible.maxY - cardHeight - 8))

        panel.setFrameOrigin(NSPoint(x: x - shadowPad, y: y - shadowPad))
        window.addChildWindow(panel, ordered: .above)
        panel.orderFrontRegardless()
        panels = [panel]
        installMonitors()
    }

    func openSubmenu(_ entries: [PrismMenuEntry], fromRowScreenRect rowRect: NSRect, parentDepth: Int) {
        closePanels(above: parentDepth)
        let normalized = normalize(entries)
        guard !normalized.isEmpty, panels.indices.contains(parentDepth) else { return }
        let parentPanel = panels[parentDepth]

        let child = makePanel(entries: normalized, depth: parentDepth + 1, appearance: activeAppearance)
        let cardWidth = child.frame.width - shadowPad * 2
        let cardHeight = child.frame.height - shadowPad * 2
        let visible = (parentPanel.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let parentCardRight = parentPanel.frame.maxX - shadowPad
        let parentCardLeft = parentPanel.frame.minX + shadowPad
        var x = parentCardRight + 2
        if x + cardWidth > visible.maxX - 8 {
            x = parentCardLeft - cardWidth - 2
        }
        var y = rowRect.maxY + 5 - cardHeight
        x = min(max(visible.minX + 8, x), max(visible.minX + 8, visible.maxX - cardWidth - 8))
        y = min(max(visible.minY + 8, y), max(visible.minY + 8, visible.maxY - cardHeight - 8))

        child.setFrameOrigin(NSPoint(x: x - shadowPad, y: y - shadowPad))
        parentPanel.addChildWindow(child, ordered: .above)
        child.orderFrontRegardless()
        panels.append(child)
    }

    func closePanels(above depth: Int) {
        while panels.count > depth + 1 {
            let panel = panels.removeLast()
            panel.parent?.removeChildWindow(panel)
            panel.orderOut(nil)
        }
    }

    func dismissAll() {
        removeMonitors()
        for panel in panels.reversed() {
            panel.parent?.removeChildWindow(panel)
            panel.orderOut(nil)
        }
        panels.removeAll()
        currentAnchor = nil
    }

    private func makePanel(entries: [PrismMenuEntry], depth: Int, appearance: NSAppearance?) -> NSPanel {
        let isDark = appearance?.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let surface = PrismMenuSurface(
            entries: entries,
            depth: depth,
            shadowPad: shadowPad,
            onInvoke: { [weak self] action in
                self?.dismissAll()
                action()
            },
            onOpenSubmenu: { [weak self] subItems, rowRect in
                self?.openSubmenu(subItems, fromRowScreenRect: rowRect, parentDepth: depth)
            },
            onHoverLeaf: { [weak self] in
                self?.closePanels(above: depth)
            }
        )
        .preferredColorScheme(isDark ? .dark : .light)

        let hosting = NSHostingView(rootView: surface)
        hosting.appearance = appearance
        let fitting = hosting.fittingSize
        let size = NSSize(width: max(204 + shadowPad * 2, ceil(fitting.width)),
                          height: min(620, ceil(fitting.height)))
        hosting.frame = NSRect(origin: .zero, size: size)

        let panel = PrismMenuPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.appearance = appearance
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
        panel.contentView = hosting
        return panel
    }

    private func installMonitors() {
        removeMonitors()
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]) { [weak self] event in
            guard let self else { return event }
            if event.type == .keyDown {
                if event.keyCode == 53 { // Escape
                    self.dismissAll()
                    return nil
                }
                return event
            }
            let screenPoint = NSEvent.mouseLocation
            let insideAny = self.panels.contains { panel in
                panel.frame.insetBy(dx: self.shadowPad - 2, dy: self.shadowPad - 2).contains(screenPoint)
            }
            if !insideAny {
                if let anchor = self.currentAnchor, let win = anchor.window {
                    let anchorScreen = win.convertToScreen(anchor.convert(anchor.bounds, to: nil))
                    if anchorScreen.contains(screenPoint) {
                        self.lastAnchorDismiss = (ObjectIdentifier(anchor), Date())
                    }
                }
                self.dismissAll()
            }
            return event
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in self?.dismissAll() }
        }
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.dismissAll() }
        }
    }

    private func removeMonitors() {
        if let localMonitor { NSEvent.removeMonitor(localMonitor); self.localMonitor = nil }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor); self.globalMonitor = nil }
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver); self.resignObserver = nil }
    }

    private func normalize(_ entries: [PrismMenuEntry]) -> [PrismMenuEntry] {
        var result: [PrismMenuEntry] = []
        for entry in entries {
            if case .divider = entry {
                if result.isEmpty { continue }
                if case .divider = result.last! { continue }
            }
            result.append(entry)
        }
        while case .divider = result.last { result.removeLast() }
        return result
    }
}

/// 严格对齐 HTML 设计稿（`.mac-menu`）的 Prism 浮动菜单面板视图。
struct PrismMenuSurface: View {
    @ObservedObject private var skins = SkinStore.shared
    let entries: [PrismMenuEntry]
    let depth: Int
    let shadowPad: CGFloat
    let onInvoke: (@MainActor () -> Void) -> Void
    let onOpenSubmenu: ([PrismMenuEntry], NSRect) -> Void
    let onHoverLeaf: () -> Void
    @State private var hoveredIndex: Int?
    @State private var openSubmenuIndex: Int?

    var body: some View {
        let colors = skins.current.colors
        let shape = RoundedRectangle(cornerRadius: SkinMetrics.Radius.lg, style: .continuous)
        let needsScroll = entries.count > 16
        Group {
            if needsScroll {
                ScrollView(.vertical, showsIndicators: true) {
                    menuRows
                }
                .frame(maxHeight: 460)
            } else {
                menuRows
            }
        }
        .padding(5)
        .frame(minWidth: 196, maxWidth: 268)
        .background(colors.canvas.color, in: shape)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(colors.separatorStrong.color.opacity(0.88), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .shadow(color: skins.current.metrics.panelShadow.color.opacity(0.75), radius: 14, y: 6)
        .padding(shadowPad)
    }

    private var menuRows: some View {
        let colors = skins.current.colors
        return VStack(alignment: .leading, spacing: 1) {
            ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                switch entry {
                case .divider:
                    colors.hairline.color
                        .frame(height: 1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                case .header(let title):
                    Text(title)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(colors.ink3.color)
                        .padding(.horizontal, 10)
                        .padding(.top, 5)
                        .padding(.bottom, 2)
                case let .item(title, symbol, glyph, designGlyph, swatch, keyEquivalent, modifiers, checked, destructive, enabled, action):
                    PrismMenuRowView(
                        title: title,
                        symbol: symbol,
                        glyph: glyph,
                        designGlyph: designGlyph,
                        swatch: swatch,
                        shortcut: Self.formatShortcut(keyEquivalent, modifiers: modifiers),
                        checked: checked,
                        isSubmenu: false,
                        destructive: destructive,
                        enabled: enabled,
                        highlighted: hoveredIndex == index,
                        onHover: { inside in
                            if inside {
                                hoveredIndex = index
                                openSubmenuIndex = nil
                                onHoverLeaf()
                            } else if hoveredIndex == index {
                                hoveredIndex = nil
                            }
                        },
                        onTap: { _ in
                            guard enabled else { return }
                            onInvoke(action)
                        }
                    )
                case let .submenu(title, symbol, designGlyph, enabled, items):
                    PrismMenuRowView(
                        title: title,
                        symbol: symbol,
                        designGlyph: designGlyph,
                        swatch: nil,
                        shortcut: nil,
                        checked: false,
                        isSubmenu: true,
                        destructive: false,
                        enabled: enabled && !items.isEmpty,
                        highlighted: hoveredIndex == index || openSubmenuIndex == index,
                        onHover: { inside in
                            if inside {
                                hoveredIndex = index
                            } else if hoveredIndex == index {
                                hoveredIndex = nil
                            }
                        },
                        onHoverRect: { inside, rect in
                            guard inside, enabled, !items.isEmpty else { return }
                            openSubmenuIndex = index
                            onOpenSubmenu(items, rect)
                        },
                        onTap: { rect in
                            guard enabled, !items.isEmpty else { return }
                            openSubmenuIndex = index
                            onOpenSubmenu(items, rect)
                        }
                    )
                }
            }
        }
    }

    private static func formatShortcut(_ key: String, modifiers: NSEvent.ModifierFlags) -> String? {
        guard !key.isEmpty else { return nil }
        var out = ""
        if modifiers.contains(.control) { out += "⌃" }
        if modifiers.contains(.option) { out += "⌥" }
        if modifiers.contains(.shift) { out += "⇧" }
        if modifiers.contains(.command) { out += "⌘" }
        if key == "\u{8}" || key == "\u{7F}" {
            out += "⌫"
        } else {
            out += key.uppercased()
        }
        return out
    }
}

private struct PrismMenuRowView: View {
    @ObservedObject private var skins = SkinStore.shared
    let title: String
    let symbol: String?
    var glyph: WorkspaceGlyph? = nil
    var designGlyph: DesignGlyph? = nil
    let swatch: NSColor?
    let shortcut: String?
    let checked: Bool
    let isSubmenu: Bool
    let destructive: Bool
    let enabled: Bool
    let highlighted: Bool
    let onHover: (Bool) -> Void
    var onHoverRect: ((Bool, NSRect) -> Void)? = nil
    let onTap: (NSRect) -> Void
    @State private var rowNSView: NSView?

    private var screenRect: NSRect {
        guard let rowNSView, let window = rowNSView.window else { return .zero }
        return window.convertToScreen(rowNSView.convert(rowNSView.bounds, to: nil))
    }

    var body: some View {
        let colors = skins.current.colors
        let dangerColor = SkinColor("#DC2626", "#F87171").color
        let fg: Color = {
            if !enabled { return colors.ink3.color.opacity(0.55) }
            if destructive { return dangerColor }
            return highlighted ? colors.accent.color : colors.ink.color
        }()
        let iconColor: Color = {
            if !enabled { return colors.ink3.color.opacity(0.5) }
            if destructive { return dangerColor }
            return highlighted ? colors.accent.color : colors.ink2.color
        }()
        let bg: Color = {
            guard highlighted && enabled else { return .clear }
            return destructive ? dangerColor.opacity(0.10) : colors.accentSoft.color
        }()

        Button {
            onTap(screenRect)
        } label: {
            HStack(spacing: 8) {
                ZStack {
                    if let swatch {
                        Circle()
                            .fill(Color(nsColor: swatch))
                            .frame(width: 12, height: 12)
                            .overlay {
                                Circle().strokeBorder(colors.ink.color.opacity(0.18), lineWidth: 0.75)
                            }
                    } else if let designGlyph {
                        designGlyph.icon(15).foregroundStyle(iconColor)
                    } else if let glyph {
                        glyph.icon(14).foregroundStyle(iconColor)
                    } else if let symbol {
                        Image(systemName: symbol)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(iconColor)
                    } else if checked {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(colors.accent.color)
                    }
                }
                .frame(width: 16, height: 16)

                Text(title)
                    .font(.system(size: 12.5, weight: highlighted && enabled ? .medium : .regular))
                    .foregroundStyle(fg)
                    .lineLimit(1)

                Spacer(minLength: 12)

                if checked && (symbol != nil || glyph != nil || designGlyph != nil || swatch != nil) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(colors.accent.color)
                }

                if let shortcut {
                    Text(shortcut)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(highlighted && enabled ? colors.accent.color.opacity(0.8) : colors.ink3.color)
                }

                if isSubmenu {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(highlighted && enabled ? colors.accent.color : colors.ink3.color)
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 29)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(bg, in: RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .background {
            PrismMenuAnchor { view in
                if rowNSView !== view { rowNSView = view }
            }
        }
        .onHover { inside in
            onHover(inside)
            if let onHoverRect {
                onHoverRect(inside, screenRect)
            }
        }
    }
}

/// 纯 SwiftUI 外观 + 浮动 Prism 菜单弹出按钮（全应用所有下拉菜单统一入口）。
struct PrismMenuButton<Label: View>: View {
    var edge: PrismMenuEdge = .bottom
    var alignTrailing: Bool = false
    let entries: () -> [PrismMenuEntry]
    @ViewBuilder let label: () -> Label
    @State private var anchorView: NSView?

    var body: some View {
        Button {
            guard let anchorView else { return }
            PrismMenuController.shared.show(entries: entries(), relativeTo: anchorView,
                                            edge: edge, alignTrailing: alignTrailing)
        } label: {
            label()
        }
        .buttonStyle(.plain)
        .background {
            PrismMenuAnchor { view in
                if anchorView !== view { anchorView = view }
            }
        }
    }
}

private struct PrismMenuAnchor: NSViewRepresentable {
    let attach: (NSView) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { attach(view) }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { attach(nsView) }
    }
}

extension View {
    /// 右键点击弹出带自定义 Quiet-Line 图标的 Prism 浮动菜单（替代系统隐藏图标的 SwiftUI `.contextMenu`）。
    func prismContextMenu(entries: @escaping @MainActor () -> [PrismMenuEntry]) -> some View {
        overlay {
            PrismRightClickCatcher(entries: entries)
        }
    }
}

private struct PrismRightClickCatcher: NSViewRepresentable {
    let entries: @MainActor () -> [PrismMenuEntry]

    func makeNSView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.entries = entries
        return view
    }

    func updateNSView(_ view: CatcherView, context: Context) {
        view.entries = entries
    }

    final class CatcherView: NSView {
        var entries: (@MainActor () -> [PrismMenuEntry])?

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent else { return nil }
            let isRight = event.type == .rightMouseDown ||
                (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
            guard isRight, bounds.contains(convert(point, from: superview)) else { return nil }
            return self
        }

        override func rightMouseDown(with event: NSEvent) {
            present(for: event)
        }

        override func mouseDown(with event: NSEvent) {
            if event.modifierFlags.contains(.control) {
                present(for: event)
            } else {
                super.mouseDown(with: event)
            }
        }

        private func present(for event: NSEvent) {
            guard let window, let entries else { return }
            let screenPoint = window.convertPoint(toScreen: event.locationInWindow)
            Task { @MainActor in
                PrismMenuController.shared.show(entries: entries(), atScreenPoint: screenPoint, in: window)
            }
        }
    }
}

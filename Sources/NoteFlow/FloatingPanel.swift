import SwiftUI
import AppKit

struct FloatingPanel: View {
    @ObservedObject var session: EditorSession
    @ObservedObject private var skins = SkinStore.shared
    let palette: CommandPaletteOverlay
    @State private var hovered: Int?

    var body: some View {
        menu
            .padding(8)
            .background {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(skins.current.colors.canvas.color)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(Theme.colors.separatorStrong.color.opacity(0.75), lineWidth: Theme.metrics.hairlineWidth)
                    .allowsHitTesting(false)
            }
            .shadow(color: Theme.metrics.panelShadow.color, radius: Theme.metrics.shadowRadius, y: Theme.metrics.shadowY)
    }

    private var menu: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                if session.isChoosingColumns {
                    Button {
                        session.returnFromColumns()
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("返回插入菜单")
                }
                Text(session.isChoosingColumns ? "选择栏数" : session.isParagraphMenu ? "段落格式" : "插入内容")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.colors.ink3.color)
                Spacer()
                let badgeText: String = {
                    if let query = session.virtualCommandQuery, !query.isEmpty {
                        return "/\(query) · \(session.actions.count) 项"
                    }
                    return "\(session.actions.count) 项命令"
                }()
                Text(badgeText)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.colors.accent.color)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Theme.colors.accentSoft.color, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            if session.actions.isEmpty {
                Text("没有匹配的命令")
                    .font(.callout).foregroundStyle(.secondary)
                    .padding(8)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(Array(session.actions.enumerated()), id: \.offset) { index, action in
                            Button { session.choose(action) } label: {
                                let selected = index == (hovered ?? session.index)
                                HStack(spacing: 8) {
                                    action.commandIcon.frame(width: 20)
                                    Text(action.title)
                                    Spacer()
                                    Text(action.hint).font(.caption.monospaced()).foregroundStyle(.secondary)
                                    if action == .columnPicker {
                                        Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                                .foregroundStyle(selected ? Theme.colors.accent.color : Theme.colors.ink.color)
                                .padding(.horizontal, 8).frame(height: Theme.metrics.commandRowHeight)
                                .background(selected ? Theme.colors.accentSoft.color : .clear,
                                            in: RoundedRectangle(cornerRadius: Theme.metrics.itemRadius))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: Theme.metrics.itemRadius, style: .continuous))))
                            .background(PaletteHitBounds { palette.registerRow($0, index: index) })
                            .onHover { inside in if inside { hovered = index } else if hovered == index { hovered = nil } }
                            .id(index)
                        }
                    }
                }
                .frame(height: min(256, CGFloat(session.actions.count) * (Theme.metrics.commandRowHeight + 2)))
                .background(PaletteHitBounds { palette.listBounds = $0 })
                .onChange(of: session.index) { _, value in
                    hovered = nil
                    proxy.scrollTo(value)
                }
                .onChange(of: session.actions) { _, _ in hovered = nil }
            }
            Text(session.isChoosingColumns ? "↑ ↓ 选择    ↩ 插入    esc 返回"
                 : session.isParagraphMenu ? "↑ ↓ 选择    ↩ 应用    esc 关闭" : "↑ ↓ 选择    ↩ 插入    esc 关闭")
                .font(.caption2).foregroundStyle(.secondary).padding(.horizontal, 8)
        }
    }

}

enum AssistantReadingLayout {
    static func selectionSize(in viewport: CGSize, spaceBelow: CGFloat, hasAnswer: Bool) -> CGSize {
        let width = min(max(1, viewport.width - 24),
                        max(300, min(hasAnswer ? 760 : 530, viewport.width * (hasAnswer ? 0.82 : 0.68))))
        let height = min(max(1, viewport.height - 24), max(190, spaceBelow))
        return CGSize(width: floor(width), height: floor(height))
    }

    static func readingHeight(content: CGFloat, available: CGFloat, minimum: CGFloat) -> CGFloat {
        max(1, min(max(1, floor(available)), max(minimum, ceil(content))))
    }
}

enum AssistantPlacement: String {
    case right, bottom

    var alternate: Self { self == .right ? .bottom : .right }
}

enum AssistantResizeEdge: Equatable {
    case topLeft, top, topRight, left, right, bottomLeft, bottom, bottomRight

    var alignment: Alignment {
        switch self {
        case .topLeft: .topLeading
        case .top: .top
        case .topRight: .topTrailing
        case .left: .leading
        case .right: .trailing
        case .bottomLeft: .bottomLeading
        case .bottom: .bottom
        case .bottomRight: .bottomTrailing
        }
    }

    var cursor: NSCursor {
        switch self {
        case .left, .right: return .resizeLeftRight
        case .top, .bottom: return .resizeUpDown
        default: break
        }
        if #available(macOS 15, *) {
            let position: NSCursor.FrameResizePosition
            switch self {
            case .topLeft: position = .topLeft
            case .top: position = .top
            case .topRight: position = .topRight
            case .left: position = .left
            case .right: position = .right
            case .bottomLeft: position = .bottomLeft
            case .bottom: position = .bottom
            case .bottomRight: position = .bottomRight
            }
            return .frameResize(position: position, directions: .all)
        }
        return .crosshair
    }
}

struct AssistantFloatingLayout {
    let viewport: CGSize
    private let inset: CGFloat = 14
    private let headerClearance: CGFloat = 56

    private var bounds: CGRect {
        CGRect(x: inset, y: headerClearance, width: max(1, viewport.width - inset * 2),
               height: max(1, viewport.height - headerClearance - inset))
    }

    func frame(for saved: CGRect?, placement: AssistantPlacement) -> CGRect {
        let area = bounds
        let width = min(area.width, max(320, min(520, area.width * 0.64)))
        let height = min(area.height, max(280, min(380, area.height * 0.54)))
        let initial = CGRect(x: placement == .right ? area.maxX - width : area.midX - width / 2,
                             y: area.maxY - height, width: width, height: height)
        return clamped(saved ?? initial)
    }

    func adjusted(_ frame: CGRect, by translation: CGSize, edge: AssistantResizeEdge?) -> CGRect {
        guard let edge else {
            return clamped(frame.offsetBy(dx: translation.width, dy: translation.height))
        }
        let alignment = edge.alignment
        let minimumWidth = min(300, frame.width)
        let minimumHeight = min(250, frame.height)
        var left = frame.minX
        var right = frame.maxX
        var top = frame.minY
        var bottom = frame.maxY
        if alignment.horizontal == .leading {
            left = min(frame.maxX - minimumWidth, max(bounds.minX, left + translation.width))
        } else if alignment.horizontal == .trailing {
            right = max(frame.minX + minimumWidth, min(bounds.maxX, right + translation.width))
        }
        if alignment.vertical == .top {
            top = min(frame.maxY - minimumHeight, max(bounds.minY, top + translation.height))
        } else if alignment.vertical == .bottom {
            bottom = max(frame.minY + minimumHeight, min(bounds.maxY, bottom + translation.height))
        }
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    private func clamped(_ frame: CGRect) -> CGRect {
        let area = bounds
        let width = min(frame.width, area.width)
        let height = min(frame.height, area.height)
        return CGRect(x: min(max(frame.minX, area.minX), area.maxX - width),
                      y: min(max(frame.minY, area.minY), area.maxY - height),
                      width: width, height: height)
    }
}

struct FloatingAssistantChat: View {
    @ObservedObject var session: EditorSession
    @Binding var placement: AssistantPlacement
    @Binding var savedFrame: CGRect?
    let viewport: CGSize
    let close: () -> Void
    @GestureState private var dragFrame: CGRect?
    @State private var resizeFrame: CGRect?
    @Namespace private var dragSpace

    var body: some View {
        let layout = AssistantFloatingLayout(viewport: viewport)
        let base = layout.frame(for: savedFrame, placement: placement)
        let frame = resizeFrame ?? dragFrame ?? base
        CornerAssistantChat(
            session: session, placement: $placement, viewport: viewport,
            moveGesture: drag(from: base, layout: layout),
            reset: savedFrame == nil ? nil : { savedFrame = nil },
            close: close
        )
        .frame(width: frame.width, height: frame.height)
        .position(x: frame.midX, y: frame.midY)
        .overlay {
            AssistantResizeBorder { edge, translation, ended in
                let resized = layout.adjusted(base, by: translation, edge: edge)
                if ended {
                    if resized != base { savedFrame = resized }
                    resizeFrame = nil
                } else {
                    resizeFrame = resized
                }
            }
            .frame(width: frame.width + 2 * AssistantResizeBorder.overlayOutset,
                   height: frame.height + 2 * AssistantResizeBorder.overlayOutset)
            .accessibilityHidden(true)
            .position(x: frame.midX, y: frame.midY)
        }
        .coordinateSpace(name: dragSpace)
    }

    private func drag(from frame: CGRect, layout: AssistantFloatingLayout) -> AnyGesture<DragGesture.Value> {
        AnyGesture(DragGesture(minimumDistance: 3, coordinateSpace: .named(dragSpace))
            .updating($dragFrame) { value, state, _ in
                state = layout.adjusted(frame, by: value.translation, edge: nil)
            }
            .onEnded { value in
                savedFrame = layout.adjusted(frame, by: value.translation, edge: nil)
            })
    }
}

private struct AssistantResizeBorder: NSViewRepresentable {
    private static let edgeReach: CGFloat = 8
    private static let hoverBuffer: CGFloat = 2
    static let overlayOutset = edgeReach + hoverBuffer
    static let cornerRadius: CGFloat = 14
    typealias Resize = (AssistantResizeEdge, CGSize, Bool) -> Void
    let onResize: Resize

    func makeNSView(context: Context) -> BorderView { BorderView() }

    func updateNSView(_ view: BorderView, context: Context) {
        view.onResize = onResize
    }

    final class BorderView: NSView {
        var onResize: Resize?
        private var pointerMonitor: Any?
        private var hoveredEdge: AssistantResizeEdge?
        private var trackingArea: NSTrackingArea?
        private var drag: (edge: AssistantResizeEdge, start: CGPoint, apply: Resize)?
        override var isFlipped: Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }

        override func hitTest(_ point: NSPoint) -> NSView? {
            pointerEdge(at: convert(point, from: superview)) == nil ? nil : self
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            if let pointerMonitor { NSEvent.removeMonitor(pointerMonitor) }
            pointerMonitor = nil
            clearHover()
            guard let newWindow else { return }

            // The editor behind the panel also has cursor regions. Handle the
            // pointer before AppKit dispatches cursor updates to those views.
            pointerMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .cursorUpdate]) {
                [weak self, weak newWindow] event in
                guard let self, let newWindow, event.window === newWindow else { return event }
                return self.updatePointer(with: event)
            }
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            guard trackingArea == nil else { return }
            let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInKeyWindow,
                                                            .mouseEnteredAndExited, .mouseMoved, .cursorUpdate],
                                      owner: self, userInfo: nil)
            addTrackingArea(area)
            trackingArea = area
        }

        private func updatePointer(with event: NSEvent) -> NSEvent? {
            let location = window?.mouseLocationOutsideOfEventStream ?? event.locationInWindow
            guard let edge = drag?.edge ?? pointerEdge(at: convert(location, from: nil)) else {
                clearHover()
                return event
            }
            hoveredEdge = edge
            edge.cursor.set()
            return nil
        }

        override func mouseEntered(with event: NSEvent) { _ = updatePointer(with: event) }
        override func mouseExited(with event: NSEvent) { _ = updatePointer(with: event) }
        override func cursorUpdate(with event: NSEvent) {
            if updatePointer(with: event) != nil { super.cursorUpdate(with: event) }
        }

        private func clearHover() {
            guard hoveredEdge != nil else { return }
            hoveredEdge = nil
            NSCursor.arrow.set()
        }

        override func mouseDown(with event: NSEvent) {
            guard let edge = pointerEdge(at: convert(event.locationInWindow, from: nil)), let onResize else { return }
            drag = (edge, event.locationInWindow, onResize)
            hoveredEdge = edge
            edge.cursor.set()
        }

        override func mouseDragged(with event: NSEvent) {
            drag?.edge.cursor.set()
            resize(with: event, ended: false)
        }

        override func mouseUp(with event: NSEvent) {
            resize(with: event, ended: true)
            drag = nil
            _ = updatePointer(with: event)
        }

        private func resize(with event: NSEvent, ended: Bool) {
            guard let drag else { return }
            let location = event.locationInWindow
            let delta = CGSize(width: location.x - drag.start.x, height: drag.start.y - location.y)
            drag.apply(drag.edge, delta, ended)
        }

        private func pointerEdge(at point: CGPoint) -> AssistantResizeEdge? {
            let outset = AssistantResizeBorder.overlayOutset
            let panel = bounds.insetBy(dx: outset, dy: outset)
            let edge = AssistantResizeBorder.edge(at: point, around: panel)
            if let edge { return edge }
            // Keep the last direction in a small buffer to absorb hand jitter.
            let buffered = AssistantResizeBorder.edge(at: point, around: panel, buffer: AssistantResizeBorder.hoverBuffer)
            return buffered == hoveredEdge ? buffered : nil
        }
    }

    static func edge(at point: CGPoint, around panel: CGRect, buffer: CGFloat = 0) -> AssistantResizeEdge? {
        guard panel.width > 0, panel.height > 0 else { return nil }
        let left = point.x < panel.midX
        let top = point.y < panel.midY
        let x = left ? point.x - panel.minX : panel.maxX - point.x
        let y = top ? point.y - panel.minY : panel.maxY - point.y
        let reach = edgeReach + buffer
        let inside = min(reach, panel.width / 4, panel.height / 4)
        guard x >= -reach, y >= -reach, min(x, y) <= inside else { return nil }

        // Leave the top-right toolbar buttons clickable up to their edges.
        if !left, top, x >= 14, x <= 128, y >= 10, y <= 38 { return nil }
        let cornerReach = min(cornerRadius + 2, panel.width / 4, panel.height / 4)
        if max(x, y) <= cornerReach {
            if top { return left ? .topLeft : .topRight }
            return left ? .bottomLeft : .bottomRight
        }
        if x < y { return left ? .left : .right }
        return top ? .top : .bottom
    }
}

struct CornerAssistantChat: View {
    @ObservedObject var session: EditorSession
    @ObservedObject private var skins = SkinStore.shared
    @FocusState private var inputFocused: Bool
    @State private var scopeOpen = false
    @Binding var placement: AssistantPlacement
    let viewport: CGSize
    var docked = false
    var moveGesture: AnyGesture<DragGesture.Value>?
    var reset: (() -> Void)?
    let close: () -> Void

    private var colors: SkinColors { skins.current.colors }
    private var metrics: SkinMetrics { skins.current.metrics }
    private var accent: Color { WorkspaceControls.accent.color }
    private var ink3: Color { colors.ink3.color }
    private var pill: Bool { metrics.isPill }
    private let headHeight: CGFloat = 48
    private let pad: CGFloat = 14
    private let cornerRadius: CGFloat = 12

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            colors.hairline.color.frame(height: metrics.hairlineWidth)
            if session.panel == .ask { assistantControls }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        if !session.waiting.isEmpty { pendingDrafts }
                        content
                        Color.clear.frame(height: 1).id("chatEnd")
                    }
                }
                .defaultScrollAnchor(docked ? .top : .bottom)
                .onChange(of: session.submittedPrompt) { _, _ in proxy.scrollTo("chatEnd", anchor: .bottom) }
                .onChange(of: session.result) { _, _ in proxy.scrollTo("chatEnd", anchor: .bottom) }
                .onChange(of: session.error) { _, _ in proxy.scrollTo("chatEnd", anchor: .bottom) }
            }
            .frame(maxHeight: .infinity)
            VStack(spacing: 0) {
                composer
                if !docked || session.view != nil { footer }
                else { Color.clear.frame(height: 12) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(colors.ink.color)
        .tint(accent)
        .background(colors.canvas.color, in: RoundedRectangle(cornerRadius: docked ? cornerRadius : AssistantResizeBorder.cornerRadius, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: docked ? cornerRadius : AssistantResizeBorder.cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: docked ? cornerRadius : AssistantResizeBorder.cornerRadius, style: .continuous)
                .strokeBorder(docked ? colors.hairline.color : colors.separatorStrong.color.opacity(0.75),
                              lineWidth: metrics.hairlineWidth)
                .allowsHitTesting(false)
        }
        .shadow(color: metrics.panelShadow.color.opacity(docked ? 0.32 : 1),
                radius: docked ? 8 : metrics.shadowRadius,
                y: docked ? 2 : metrics.shadowY)
        .onAppear { DispatchQueue.main.async { inputFocused = true } }
        .onExitCommand(perform: close)
    }

    // MARK: 标题栏：存在感标记 + 引用范围 + 模型 + 关闭

    private var header: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(SkinColors.aiGradient)
                        .frame(width: 22, height: 22)
                    WorkspaceGlyph.ai.icon(12)
                        .foregroundStyle(.white)
                }
                Text("AI 助手")
                    .font(.system(size: 13.5, weight: .semibold))
                    .fixedSize()
                Spacer(minLength: 0)
                if moveGesture != nil {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(ink3)
                }
            }
            .frame(height: headHeight)
            .contentShape(Rectangle())
            .gesture(moveGesture)
            .help(moveGesture == nil ? "" : "拖动标题栏移动面板")
            if let reset {
                Button(action: reset) {
                    WorkspaceGlyph.reset.icon(13.5)
                }
                .buttonStyle(PrismIconButtonStyle(size: 26))
                .help("恢复默认位置和大小")
                .accessibilityLabel("恢复 AI 面板位置和大小")
            }
            placementButton
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: pill ? 10 : 9.5, weight: .semibold))
            }
            .buttonStyle(PrismIconButtonStyle(size: 26))
            .help("关闭（Esc）")
            .accessibilityLabel("关闭 AI 面板")
        }
        .padding(.horizontal, 14)
        .frame(height: headHeight)
    }

    private var placementButton: some View {
        let target = placement.alternate
        let title = target == .bottom ? "浮动到下方" : (viewport.width >= 860 ? "停靠到右侧" : "移到右下角")
        return Button { placement = target } label: {
            Group {
                if target == .bottom {
                    Image(systemName: "macwindow")
                        .font(.system(size: 13.5, weight: .medium))
                } else {
                    WorkspaceGlyph.panel.icon(14.5)
                }
            }
        }
        .buttonStyle(PrismIconButtonStyle(size: 26))
        .help(title)
        .accessibilityLabel(title)
    }

    private var assistantControls: some View {
        HStack {
            if session.view != nil {
                scopeMenu
            } else {
                Text("未引用正文")
                    .font(.system(size: 10.5))
                    .foregroundStyle(ink3)
            }
            Spacer(minLength: 8)
            Text(session.responseModel.isEmpty ? "AI" : session.responseModel)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(ink3)
        }
        .padding(.horizontal, pad)
        .frame(height: 36)
    }

    private var scopeTitle: String {
        guard session.hasContext else { return "未引用正文" }
        let label = session.contextLabel
        return label.isEmpty ? "引用 · \(session.scope.title)" : "引用 · \(label)"
    }

    private var scopeMenu: some View {
        Button { scopeOpen.toggle() } label: {
            Text(scopeTitle + " ▾")
                .font(.system(size: pill ? 12 : 10.5, weight: .medium))
                .lineLimit(1)
                .frame(maxWidth: 88)
                .foregroundStyle(accent)
                .padding(.horizontal, pill ? 11 : 7)
                .padding(.vertical, pill ? 5 : 2.5)
                .background(colors.accentSoft.color, in: metrics.chipShape)
                .contentShape(metrics.chipShape)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help("选择本次发送给 AI 的正文范围")
        .popover(isPresented: $scopeOpen, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(EditorSession.ContextScope.allCases) { scope in
                    Button {
                        session.setScope(scope)
                        scopeOpen = false
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 8, weight: .bold))
                                .opacity(scope == session.scope ? 1 : 0)
                            Text(scope.title).font(.system(size: 12))
                            Spacer(minLength: 16)
                        }
                        .foregroundStyle(colors.ink.color)
                        .padding(.horizontal, 8)
                        .frame(height: 26)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: metrics.itemRadius, style: .continuous))))
                    .disabled(scope == .selection && !session.hasSelection)
                }
            }
            .padding(6)
            .frame(width: 168)
        }
    }

    // MARK: 内容

    @ViewBuilder private var content: some View {
        VStack(alignment: .leading, spacing: pill ? 12 : 9) {
            ForEach(session.turns) { turn in
                historyRow(turn)
            }
            if session.panel == .improve {
                improveBody
            } else {
                askBody
            }
        }
        .padding(.horizontal, pad)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func historyRow(_ turn: EditorSession.Turn) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            questionBubble(turn.question)
            answerCard(MarkdownNote.renderAssistant(turn.answer), model: turn.model)
        }
    }

    @ViewBuilder private var askBody: some View {
        if !session.error.isEmpty {
            if !session.submittedPrompt.isEmpty { questionBubble(session.submittedPrompt) }
            errorCard
        } else if session.busy {
            if !session.submittedPrompt.isEmpty { questionBubble(session.submittedPrompt) }
            HStack(spacing: 7) {
                ProgressView().controlSize(.small)
                Text("正在生成…").font(.system(size: 11)).foregroundStyle(colors.ink2.color)
                Spacer(minLength: 4)
                PanelChip(title: "停止") { session.stop() }
            }
        } else if !session.result.isEmpty {
            if !session.submittedPrompt.isEmpty { questionBubble(session.submittedPrompt) }
            answerPreview
            actionsRow
        } else if session.stopped {
            Text("已停止生成")
                .font(.system(size: 11))
                .foregroundStyle(ink3)
            HStack(spacing: 6) {
                PanelChip(title: "重新生成", primary: true) { session.generate(reusingInput: true) }
                PanelChip(title: "修改问题") { session.editPrompt() }
                Spacer(minLength: 0)
            }
        } else {
            emptyHints
        }
    }

    @ViewBuilder private var improveBody: some View {
        if !session.error.isEmpty {
            errorCard
        } else if session.busy {
            HStack(spacing: 7) {
                ProgressView().controlSize(.small)
                Text("正在改写…").font(.system(size: 11)).foregroundStyle(colors.ink2.color)
                Spacer(minLength: 4)
                PanelChip(title: "停止") { session.stop() }
            }
        } else if session.result.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("原文")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(ink3)
                Text(session.original)
                    .font(Font(session.previewFont))
                    .foregroundStyle(ink3)
                    .lineLimit(4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                PanelChip(title: "开始改写", primary: true) { session.generate() }
                Spacer(minLength: 0)
            }
        } else {
            answerPreview
            if session.targetModified {
                Text("原文已修改，可复制结果或插到下方。")
                    .font(.system(size: 10))
                    .foregroundStyle(ink3)
            }
            actionsRow
        }
    }

    private func questionBubble(_ text: String) -> some View {
        HStack {
            Spacer(minLength: 28)
            Text(text)
                .font(.system(size: 12.5))
                .foregroundStyle(colors.ink.color)
                .padding(.horizontal, pill ? 12 : 10)
                .padding(.vertical, pill ? 8 : 7)
                .background(colors.accentSoft.color, in: RoundedRectangle(cornerRadius: 9))
                .overlay {
                    RoundedRectangle(cornerRadius: 9).strokeBorder(colors.hairline.color.opacity(0.5))
                        .allowsHitTesting(false)
                }
                .textSelection(.enabled)
        }
    }

    @ViewBuilder private var emptyHints: some View {
        if session.hasContext {
            HStack(spacing: 6) {
                ForEach(["续写本段", "总结本页", "解释这段"], id: \.self) { title in
                    PanelChip(title: title, hint: true) {
                        session.prompt = title
                        session.generate()
                    }
                }
                Spacer(minLength: 0)
            }
        } else {
            Text("输入问题开始对话。").frame(maxWidth: .infinity, alignment: .center)
                .font(.system(size: pill ? 12 : 11.5))
                .foregroundStyle(ink3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: 动作

    @ViewBuilder private var actionsRow: some View {
        HStack(spacing: pill ? 8 : 5) {
            if session.panel == .improve {
                PanelChip(title: "替换选中", primary: true) { session.accept() }
                    .disabled(session.targetModified)
                PanelChip(title: "插入下方") { session.accept(insertBelow: true) }
            } else {
                if session.view != nil {
                    PanelChip(title: "插入问答", primary: true) { session.accept(insertBelow: true) }
                }
            }
            PanelChip(title: "复制") { session.copyAnswer() }
            Spacer(minLength: 4)
            Button { session.generate(reusingInput: true) } label: {
                Text(session.panel == .improve ? "再来一版" : "重来")
                    .font(.system(size: 10))
                    .foregroundStyle(ink3)
            }
            .buttonStyle(.plain)
            .help("重新生成")
            if session.panel == .ask, !session.result.isEmpty {
                PrismMenuButton(edge: .top, alignTrailing: true, entries: {
                    var entries: [PrismMenuEntry] = []
                    if session.view != nil, !session.busy {
                        entries = AssistantReplyFormat.insertionMenu { format in
                            session.accept(insertBelow: true, replyFormat: format)
                        }
                        entries.append(.divider)
                    }
                    entries.append(.item(title: "修改问题", symbol: "pencil") { session.editPrompt() })
                    return entries
                }) {
                    WorkspaceGlyph.more.icon(14)
                        .foregroundStyle(ink3)
                        .frame(width: pill ? 24 : 20, height: 22)
                        .contentShape(Rectangle())
                }
                .help("更多")
                .accessibilityLabel("更多 AI 操作")
            }
        }
    }

    // MARK: 错误

    private var errorCard: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 9))
                Text(errorTitle).font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(Color.red)
            Text(session.error)
                .font(.system(size: 10.5))
                .foregroundStyle(Color.red.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                PanelChip(title: "重试", primary: true) { session.generate(reusingInput: true) }
                if session.failureKind == .unauthorized || session.failureKind == .quota {
                    PanelChip(title: "打开设置") { openSettings() }
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 2)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.red.opacity(0.07), in: RoundedRectangle(cornerRadius: metrics.blockRadius, style: .continuous))
    }

    private var errorTitle: String {
        switch session.failureKind {
        case .unauthorized: "API Key 被拒绝"
        case .quota: "账户余额不足"
        case .rateLimited: "请求过于频繁"
        case .timeout: "请求超时"
        case .network: "网络连接失败"
        case .other: "请求失败"
        }
    }

    private func openSettings() {
        if !NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil) {
            NSApp.sendAction(Selector(("showPreferencesWindow:")), to: nil, from: nil)
        }
    }

    // MARK: 输入与页脚

    private let composerRadius: CGFloat = 14

    @ViewBuilder private var composer: some View {
        if session.panel == .ask {
            HStack(spacing: pill ? 8 : 7) {
                TextField(session.result.isEmpty
                              ? (session.hasContext ? "问点什么…" : "直接输入问题…")
                              : "继续追问…", text: $session.prompt)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .focused($inputFocused)
                    .onSubmit { session.generate() }
                    .onExitCommand(perform: close)
                Button { session.generate() } label: {
                    WorkspaceGlyph.send.icon(15)
                        .frame(width: 28, height: 28)
                        .background {
                            if canSend {
                                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(SkinColors.aiGradient)
                            } else {
                                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(colors.raised.color)
                            }
                        }
                        .foregroundStyle(canSend ? .white : ink3)
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .accessibilityLabel("发送")
                .help("发送（↩）")
            }
            .padding(.leading, 12)
            .padding(.trailing, 6)
            .padding(.vertical, 5)
            .frame(minHeight: 40)
            .background(colors.raised.color, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(inputFocused ? accent : colors.separatorStrong.color,
                                  lineWidth: metrics.hairlineWidth)
                    .allowsHitTesting(false)
            }
            .padding(.horizontal, pad)
            .padding(.top, 8)
        }
    }

    private var canSend: Bool {
        !session.busy && !session.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var pendingDrafts: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("待处理 · \(session.waiting.count)")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(colors.ink2.color)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 4) {
                ForEach(session.waiting.reversed()) { draft in
                    Button { session.activate(draft.id) } label: {
                        HStack(spacing: 7) {
                            Text(draft.title)
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            if draft.busy {
                                Text("生成中").font(.caption2)
                            } else if !draft.result.isEmpty {
                                Text("有回答").font(.caption2)
                            }
                            Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                        }
                        .foregroundStyle(colors.ink.color)
                        .padding(.horizontal, 9)
                        .frame(height: 28)
                        .background(colors.accentSoft.color, in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("打开待处理内容")
                }
            }
        }
        .padding(.horizontal, pad)
        .padding(.vertical, 8)
    }

    private var footer: some View {
        Text(session.panel == .ask ? "↩ 发送 · Esc 关闭" : "Esc 关闭")
            .font(.system(size: pill ? 10.5 : 9.5))
            .foregroundStyle(ink3)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.horizontal, pad + 2)
            .padding(.top, 5)
            .padding(.bottom, 9)
    }

    private var answerPreview: some View {
        answerCard(session.renderedResult, model: session.responseModel)
    }

    private func answerCard(_ answer: NSAttributedString, model: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            if !model.isEmpty {
                Text(model)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(accent)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(colors.accentSoft.color, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .lineLimit(1)
            }
            AssistantAnswerText(text: answer, typeface: session.view?.typeface ?? .system)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(colors.raised.color, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(colors.hairline.color)
                .allowsHitTesting(false)
        }
    }

}

struct CompactAssistantChat: View {
    @ObservedObject var session: EditorSession
    @ObservedObject private var skins = SkinStore.shared
    let expand: () -> Void
    let close: () -> Void

    var body: some View {
        let colors = skins.current.colors
        HStack(spacing: 2) {
            Button(action: expand) {
                HStack(spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(SkinColors.aiGradient)
                            .frame(width: 22, height: 22)
                        WorkspaceGlyph.ai.icon(11.5)
                            .foregroundStyle(.white)
                    }
                    Text("AI 助手").font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 4)
                    if session.busy {
                        ProgressView().controlSize(.small)
                        Text("生成中…")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(colors.accent.color)
                    } else if !session.error.isEmpty {
                        Image(systemName: "exclamationmark.circle").foregroundStyle(Color.red)
                            .accessibilityLabel("请求失败")
                    } else if !session.result.isEmpty {
                        HStack(spacing: 5) {
                            Circle().fill(colors.accent.color).frame(width: 6, height: 6)
                            Text("回答已就绪")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(colors.accent.color)
                        }
                        .accessibilityLabel("回答已就绪")
                    }
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(colors.ink2.color)
                }
                .padding(.leading, 10)
                .padding(.trailing, 4)
                .frame(height: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("展开 AI 助手")
            .accessibilityLabel("展开 AI 助手")
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .semibold))
            }
            .buttonStyle(PrismIconButtonStyle(size: 26))
            .padding(.trailing, 4)
            .help("关闭 AI 面板")
            .accessibilityLabel("关闭 AI 面板")
        }
        .font(.system(size: 10))
        .foregroundStyle(colors.ink.color)
        .workspaceModalSurface(radius: SkinMetrics.Radius.lg)
    }
}

struct PanelChip: View {
    @ObservedObject private var skins = SkinStore.shared
    let title: String
    var primary = false
    var hint = false
    let action: () -> Void
    @State private var hovered = false

    private var metrics: SkinMetrics { skins.current.metrics }
    private var colors: SkinColors { skins.current.colors }
    private var pill: Bool { metrics.isPill }
    private var height: CGFloat { pill ? min(metrics.controlHeight, 36) : (hint ? 26 : 28) }
    private var shape: AnyShape { AnyShape(Capsule()) }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if hint {
                    WorkspaceGlyph.ai.icon(10)
                        .foregroundStyle(colors.accent.color)
                }
                Text(title)
                    .font(.system(size: pill ? 12.5 : (hint ? 11.5 : 12), weight: primary ? .semibold : .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, pill ? 14 : (hint ? 10 : 12))
            .frame(height: height)
            .background(background, in: shape)
            .overlay {
                if !primary {
                    Capsule()
                        .strokeBorder(hint ? colors.hairline.color : colors.separatorStrong.color, lineWidth: 1)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(SkinActionStyle(shape: shape, hovered: hovered, mutedHover: primary && pill))
        .onHover { hovered = $0 }
        .animation(Theme.type.motion, value: hovered)
    }

    private var foreground: Color {
        if primary {
            return colors.accentInk
        }
        return hint ? colors.ink2.color : colors.ink.color
    }

    private var background: Color {
        if primary { return colors.accent.color }
        return hint ? colors.raised.color : colors.canvas.color
    }
}

struct AssistantAnswerText: NSViewRepresentable {
    let text: NSAttributedString
    let typeface: EditorTypeface

    func makeNSView(context: Context) -> NSTextView {
        let storage = NSTextStorage()
        let manager = EditorLayoutManager()
        let container = NSTextContainer(size: NSSize(width: 1, height: CGFloat.greatestFiniteMagnitude))
        storage.addLayoutManager(manager)
        manager.addTextContainer(container)
        container.lineFragmentPadding = 0
        let view = NSTextView(frame: .zero, textContainer: container)
        view.isEditable = false
        view.isSelectable = true
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        view.drawsBackground = false
        view.textContainerInset = .zero
        context.coordinator.storage = storage
        return view
    }

    func updateNSView(_ view: NSTextView, context: Context) {
        let coordinator = context.coordinator
        guard coordinator.text !== text || coordinator.typeface != typeface else { return }
        let styled = NSMutableAttributedString(attributedString: text)
        typeface.apply(to: styled)
        coordinator.storage?.setAttributedString(styled)
        (view.layoutManager as? EditorLayoutManager)?.refreshQuotes()
        coordinator.text = text
        coordinator.typeface = typeface
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView view: NSTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0, let container = view.textContainer,
              let manager = view.layoutManager else { return nil }
        container.containerSize = NSSize(width: width, height: CGFloat.greatestFiniteMagnitude)
        manager.ensureLayout(for: container)
        return CGSize(width: width, height: max(20, ceil(manager.usedRect(for: container).maxY) + 2))
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var storage: NSTextStorage?
        var text: NSAttributedString?
        var typeface: EditorTypeface?
    }
}

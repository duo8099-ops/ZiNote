import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct WhiteboardEditor: View {
    private static let flushDraftsNotification = Notification.Name("ZiNote.WhiteboardEditor.flushDrafts")

    static func flushDrafts() {
        NotificationCenter.default.post(name: flushDraftsNotification, object: nil)
    }

    private enum Tool: String, CaseIterable, Identifiable {
        case select, hand, rectangle, rounded, ellipse, diamond, triangle
        case line, arrow, text, sticky, section, lane, mind
        var id: Self { self }
        var kind: WhiteboardElement.Kind? { WhiteboardElement.Kind(rawValue: rawValue) }
        var title: String {
            switch self {
            case .select: "选择（V）"
            case .hand: "移动画布（H）"
            case .rectangle: "矩形（S）"
            case .rounded: "圆角矩形（R）"
            case .ellipse: "椭圆（O）"
            case .diamond: "菱形（D）"
            case .triangle: "三角形"
            case .line: "直线"
            case .arrow: "箭头（L）"
            case .text: "文本（T）"
            case .sticky: "便签（N）"
            case .section: "分区（⇧S）"
            case .lane: "泳道图"
            case .mind: "思维导图（M）"
            }
        }
        var icon: String {
            switch self {
            case .select: "cursorarrow"
            case .hand: "hand.raised"
            case .rectangle: "rectangle"
            case .rounded: "rectangle.roundedtop"
            case .ellipse: "circle"
            case .diamond: "diamond"
            case .triangle: "triangle"
            case .line: "line.diagonal"
            case .arrow: "arrow.up.right"
            case .text: "textformat"
            case .sticky: "note.text"
            case .section: "viewfinder"
            case .lane: "rectangle.split.3x1"
            case .mind: "arrow.triangle.branch"
            }
        }
        @MainActor @ViewBuilder
        func glyph(size: CGFloat, weight: Font.Weight = .regular) -> some View {
            switch self {
            case .mind:
                DesignGlyph.wbMind.icon(size)
            case .text:
                DesignGlyph.tbFont.icon(size)
            case .sticky:
                DesignGlyph.wbSticky.icon(size)
            case .arrow:
                DesignGlyph.wbArrow.icon(size)
            case .section:
                DesignGlyph.wbFrame.icon(size)
            case .lane:
                DesignGlyph.wbLane.icon(size)
            case .rounded:
                DesignGlyph.wbGRounded.icon(size)
            case .rectangle:
                DesignGlyph.wbGRect.icon(size)
            case .ellipse:
                DesignGlyph.wbGEllipse.icon(size)
            case .diamond:
                DesignGlyph.wbGDiamond.icon(size)
            case .triangle:
                DesignGlyph.wbGTriangle.icon(size)
            default:
                Image(systemName: icon).font(.system(size: size, weight: weight))
            }
        }
    }

    private enum Drag {
        case pan(CGPoint, CGSize)
        case box(CGPoint, Set<UUID>)
        case move(CGPoint, Set<UUID>)
        case resize(UUID, CGPoint, CGRect, CGFloat, CGFloat)
        case rotate(UUID, CGPoint, CGFloat, CGFloat)
        case draw(WhiteboardElement, CGPoint)
        case quickAdd(WhiteboardElement, Int, CGPoint)
        case endpoint(WhiteboardElement, Bool)
        case lineControl(UUID)
    }

    private struct SavedTemplate: Codable, Identifiable {
        var id = UUID()
        var title: String
        var board: Whiteboard
    }

    private struct TextDraft {
        var element: WhiteboardElement
        var value: String
    }

    private enum Panel: String, Identifiable {
        case templates, find, comments, export, insertCode, translate, link, crop, lanes, customColor
        var id: Self { self }
    }

    let save: (Whiteboard) -> Void
    let close: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var skins = SkinStore.shared
    @State private var board: Whiteboard
    @State private var tool = Tool.select
    private static let shapeTools: [Tool] = [.rectangle, .rounded, .ellipse, .diamond, .triangle]

    @State private var lastShape = Tool.rectangle
    @State private var showShapePalette = false
    @State private var pinnedShapePalette = false
    @State private var shapeButtonHovered = false
    @State private var shapePaletteHovered = false
    @State private var shapePaletteFrame = CGRect.null
    @State private var ink = WhiteboardElement.Ink.blue
    @State private var sectionRatio: CGFloat? = 16.0 / 9.0
    @State private var verticalLane = false
    @State private var elbow = false
    @State private var curved = false
    @State private var styleClipboard: WhiteboardElement?
    @State private var templateQuery = ""
    @State private var selection = Set<UUID>()
    @State private var drag: Drag?
    @State private var transient: Whiteboard?
    @State private var marquee: CGRect?
    @State private var alignmentGuide: CGPoint?
    @State private var draft: TextDraft?
    @State private var pan: CGSize = .zero
    @State private var zoom: CGFloat = 1
    @State private var viewport: CGSize = .zero
    @State private var holdingSpace = false
    @State private var focus = 0
    @State private var undo: [Whiteboard] = []
    @State private var redo: [Whiteboard] = []
    @State private var panel: Panel?
    @State private var importType: ImportType?
    @State private var importerOpen = false
    @State private var error: String?
    @State private var query = ""
    @State private var replacement = ""
    @State private var commentText = ""
    @State private var code = ""
    @State private var templateName = ""
    @AppStorage("whiteboardLocalTemplates") private var templateData = Data()
    @State private var linkDraft = ""
    @State private var crop = [0.0, 0.0, 0.0, 0.0]
    @State private var laneDraft: [String] = []
    @State private var customColor = Color.blue
    @State private var editingFill = false
    @State private var exportPDF = false
    @State private var transparent = false
    @State private var exportScale: CGFloat = 2
    @State private var insertAt: CGPoint?
    @State private var quickMenu: CGPoint?
    @Namespace private var canvasSpace
    @GestureState private var draggedTool: ToolDrag?

    private struct ToolDrag {
        let tool: Tool
        let point: CGPoint
    }
    @State private var mindBarFolded = false
    @State private var mindBarOffset: CGSize = .zero
    @State private var lastActiveMindID: UUID?
    @FocusState private var textFocused: Bool

    private enum ImportType { case image, board }

    init(board: Whiteboard, initialSelection: Set<UUID> = [],
         save: @escaping (Whiteboard) -> Void, close: @escaping () -> Void) {
        _board = State(initialValue: board)
        _selection = State(initialValue: initialSelection)
        self.save = save
        self.close = close
    }

    private var shown: Whiteboard { transient ?? board }
    private var selected: [WhiteboardElement] { board.elements.filter { selection.contains($0.id) } }
    private var single: WhiteboardElement? { selected.count == 1 ? selected.first : nil }
    private var center: CGPoint { world(CGPoint(x: viewport.width / 2, y: viewport.height / 2)) }

    private var activeMindNode: WhiteboardElement? {
        if let single, single.kind == .mind { return single }
        if let lastActiveMindID, let match = board.elements.first(where: { $0.id == lastActiveMindID && $0.kind == .mind }) {
            return match
        }
        return board.elements.first(where: { $0.kind == .mind && $0.mindParentID == nil })
            ?? board.elements.first(where: { $0.kind == .mind })
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            ZStack {
                let _ = skins.current.id
                Canvas { context, size in
                    draw(in: context, size: size)
                }
                .background(board.configuration.theme.background)
                .accessibilityHidden(true)
                WhiteboardInput(pointer: pointer, key: key, focus: focus)
                    .accessibilityLabel("白板画布")
                overlays
                if let draft { textEditor(draft) }
                if let quickMenu { quickAddMenu(at: quickMenu) }
                if let draggedTool, canPlaceTool(at: draggedTool.point) {
                    draggedTool.tool.glyph(size: 16, weight: .medium)
                        .foregroundStyle(Theme.colors.accent.color)
                        .frame(width: 34, height: 34)
                        .background(Theme.colors.accentSoft.color, in: RoundedRectangle(cornerRadius: 8))
                        .position(draggedTool.point)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .coordinateSpace(name: canvasSpace)
            .clipped()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                let firstLayout = viewport == .zero
                viewport = size
                if firstLayout { fit() }
            }
            .dropDestination(for: URL.self) { urls, point in
                guard !urls.isEmpty else { return false }
                let location = world(point)
                for (index, url) in urls.enumerated() {
                    let offset = CGFloat(index) * 22
                    loadFile(url, kind: .image, at: CGPoint(x: location.x + offset, y: location.y + offset))
                }
                return true
            }
            navigation
        }
        .fileImporter(isPresented: $importerOpen,
                      allowedContentTypes: importType == .image ? [.image] : [.json, .xml, UTType(filenameExtension: "drawio") ?? .xml]) { result in
            let kind = importType ?? .image
            let point = insertAt ?? center
            importType = nil
            insertAt = nil
            switch result {
            case .success(let url): loadFile(url, kind: kind, at: point)
            case .failure(let issue): error = issue.localizedDescription
            }
        }
        .alert("白板", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("好", role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
        .onReceive(NotificationCenter.default.publisher(for: Self.flushDraftsNotification)) { _ in finishText() }
        .onChange(of: selection) { _, _ in
            if let single, single.kind == .mind {
                lastActiveMindID = single.id
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            WorkspaceGlyph.board.icon(15.5)
                .foregroundStyle(Theme.colors.accent.color)
            Text("白板")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.colors.ink.color)
            Spacer()
            Button { panel = .find } label: {
                WorkspaceGlyph.search.icon(15)
                    .foregroundStyle(Theme.colors.ink2.color)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous))))
            .help("查找和替换（⌘F）").accessibilityLabel("查找和替换")
            Button { panel = .comments } label: {
                WorkspaceGlyph.comment.icon(14.5)
                    .foregroundStyle(Theme.colors.ink2.color)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous))))
            .help("本地批注").accessibilityLabel("本地批注")
            Button { panel = .templates } label: {
                WorkspaceGlyph.templates.icon(14.5)
                    .foregroundStyle(Theme.colors.ink2.color)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous))))
            .help("模板库").accessibilityLabel("模板库")
            PrismMenuButton(edge: .bottom, alignTrailing: true, entries: {
                var items: [PrismMenuEntry] = [
                    .item(title: "导出 PNG 或 PDF…", symbol: "square.and.arrow.up") { panel = .export },
                    .item(title: "复制整张画板为图片", symbol: "photo.on.rectangle") { board.copyImage() },
                    .item(title: "复制所选为图片", symbol: "photo", enabled: !selection.isEmpty) { copySelectionImage() },
                    .divider,
                    .item(title: "导入画板文件…", symbol: "square.and.arrow.down") { openImporter(.board) },
                    .item(title: "导出可编辑画板…", symbol: "arrow.down.doc", action: exportBoard)
                ]
                if #available(macOS 15, *) {
                    items.append(.item(title: "翻译白板…", symbol: "globe") { panel = .translate })
                }
                items += [
                    .divider,
                    .item(title: "网格", symbol: "grid", checked: board.configuration.grid) {
                        setting(\.grid).wrappedValue.toggle()
                    },
                    .item(title: "快速添加", symbol: "plus.circle", checked: board.configuration.quickAdd) {
                        setting(\.quickAdd).wrappedValue.toggle()
                    },
                    .item(title: "显示尺寸", symbol: "ruler", checked: board.configuration.dimensions) {
                        setting(\.dimensions).wrappedValue.toggle()
                    },
                    .item(title: "精确选择", symbol: "scope", checked: board.configuration.preciseSelection) {
                        setting(\.preciseSelection).wrappedValue.toggle()
                    },
                    .submenu(title: "画布主题", symbol: "paintpalette", items: Whiteboard.Settings.Theme.allCases.map { theme in
                        .item(title: theme.title, swatch: theme.swatchColor, checked: board.configuration.theme == theme) {
                            setting(\.theme).wrappedValue = theme
                        }
                    })
                ]
                return items
            }) {
                WorkspaceGlyph.more.icon(15)
                    .foregroundStyle(Theme.colors.ink2.color)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .help("画板设置和导出")
            .accessibilityLabel("画板设置和导出")
            Button {
                finishText()
                close()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 9, weight: .semibold))
                    Text("返回文档")
                }
            }
            .buttonStyle(PrismButtonStyle(height: 28, horizontalPadding: 11, fontSize: 12))
            .keyboardShortcut(.cancelAction)
            .help("保存白板并返回文档")

        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .padding(.leading, 68)
        .frame(height: 48)
        .background(Theme.colors.canvas.color)
        .overlay(alignment: .bottom) {
            Theme.colors.hairline.color.frame(height: 1)
        }
        .popover(item: $panel, arrowEdge: .bottom) { active in panelContent(active) }
    }

    private var overlays: some View {
        ZStack {
            VStack {
                Spacer(minLength: 0)
                tools
                Spacer(minLength: 0)
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            if board.hasMindMap && viewport.width > 160 {
                let node = activeMindNode
                let nodeID = node?.id
                let rootID = nodeID.map { board.mindRootID(of: $0) }
                let rootNode = rootID.flatMap { id in board.elements.first(where: { $0.id == id }) }
                let hasKids = nodeID.map { !board.mindChildren(of: $0).isEmpty } ?? false
                let isSelectedNonMind = !selection.isEmpty && !selected.contains(where: { $0.kind == .mind })
                WhiteboardMindMapBar(
                    activeNode: node,
                    hasChildren: hasKids,
                    isCollapsed: node?.mindCollapsed == true,
                    isRoot: node?.mindParentID == nil,
                    hasBoundary: node?.mindBoundary == true,
                    hasSummary: (node?.mindSummary?.isEmpty == false),
                    currentLineStyle: node?.mindLineStyle ?? rootNode?.mindLineStyle ?? .curve,
                    dimmed: isSelectedNonMind,
                    isTyping: draft?.element.kind == .mind,
                    manuallyFolded: $mindBarFolded,
                    offset: $mindBarOffset,
                    viewport: viewport,
                    onAddChild: { if let node { addMindChild(of: node) } },
                    onAddSibling: { if let node { addMindSibling(of: node) } },
                    onToggleCollapse: { if let node { toggleMindCollapse(node) } },
                    onAddRelation: { if let node { addMindRelation(from: node) } },
                    onToggleSummary: { if let node { toggleMindSummary(node) } },
                    onToggleBoundary: { if let node { toggleMindBoundary(node) } },
                    onApplySkinDefault: { if let node { setMindSkinDefault(node) } },
                    onApplyPresetColor: { preset in if let node { setMindPresetColor(node, ink: preset) } },
                    onSetLineStyle: { style in if let node { setMindLineStyle(node, style: style) } },
                    onRelayout: { if let node { relayoutMindMap(of: node) } },
                    onExpandAll: { expandAllMindNodes() },
                    onCollapseLevel1: { collapseLevel1MindNodes() },
                    onDeleteBranch: { if let node { deleteMindBranch(node) } }
                )
            }
            if !selection.isEmpty, drag == nil, draft == nil, !(single?.kind == .mind) { selectionBar }
        }
        .padding(12)
        .overlayPreferenceValue(ShapeToolAnchor.self) { anchor in
            if showShapePalette, let anchor {
                GeometryReader { proxy in
                    let button = proxy[anchor]
                    shapePalette
                        .offset(x: button.maxX + 7, y: min(button.minY, max(0, proxy.size.height - 66)))
                }
            }
        }
        .task(id: [shapeButtonHovered, shapePaletteHovered, pinnedShapePalette, draggedTool != nil]) {
            guard !pinnedShapePalette, draggedTool == nil else { return }
            if shapeButtonHovered && !showShapePalette {
                try? await Task.sleep(for: .milliseconds(320))
                if !Task.isCancelled { showShapePalette = true }
            } else if !shapeButtonHovered && !shapePaletteHovered && showShapePalette {
                try? await Task.sleep(for: .milliseconds(240))
                if !Task.isCancelled { closeShapePalette() }
            }
        }
    }

    private struct ShapeToolAnchor: PreferenceKey {
        static var defaultValue: Anchor<CGRect>? { nil }
        static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
            value = nextValue() ?? value
        }
    }

    @State private var showMoreTools = false

    private var tools: some View {
        VStack(spacing: 3) {
            mindToolButton
            Theme.colors.hairline.color.frame(width: 24, height: 1).padding(.vertical, 2)
            shapeToolButton
            toolButton(.text)
            toolButton(.sticky)
            dockFlyoutButton(
                title: tool == .line ? "直线" : "连线与箭头（L）",
                active: tool == .line || tool == .arrow,
                dragTool: tool == .line ? .line : .arrow,
                entries: {
                    [
                        .item(title: "箭头（L）", symbol: "arrow.up.right", checked: tool == .arrow && !elbow && !curved) {
                            elbow = false; curved = false; selectTool(.arrow)
                        },
                        .item(title: "直线", symbol: "line.diagonal", checked: tool == .line) {
                            elbow = false; curved = false; selectTool(.line)
                        },
                        .item(title: "折线箭头", symbol: "arrow.turn.down.right", checked: tool == .arrow && elbow) {
                            elbow = true; curved = false; selectTool(.arrow)
                        },
                        .item(title: "曲线箭头", symbol: "point.topleft.down.to.point.bottomright.curvepath", checked: tool == .arrow && curved) {
                            elbow = false; curved = true; selectTool(.arrow)
                        }
                    ]
                }
            ) {
                if tool == .line {
                    Image(systemName: "line.diagonal").font(.system(size: 14, weight: .medium))
                } else if tool == .arrow && elbow {
                    Image(systemName: "arrow.turn.down.right").font(.system(size: 13.5, weight: .medium))
                } else if tool == .arrow && curved {
                    Image(systemName: "point.bottomleft.forward.to.point.topright.scurvepath")
                        .font(.system(size: 13.5, weight: .medium))
                } else {
                    DesignGlyph.wbArrow.icon(16)
                }
            }
            dockFlyoutButton(
                title: "分区",
                active: tool == .section,
                dragTool: .section,
                entries: {
                    [
                        .item(title: "分区 · 宽屏 16:9", symbol: "rectangle.ratio.16.to.9") { sectionRatio = 16.0 / 9.0; selectTool(.section) },
                        .item(title: "分区 · 经典 4:3", symbol: "rectangle.ratio.4.to.3") { sectionRatio = 4.0 / 3.0; selectTool(.section) },
                        .item(title: "分区 · 正方形 1:1", symbol: "square") { sectionRatio = 1; selectTool(.section) },
                        .item(title: "分区 · A4", symbol: "doc") { sectionRatio = 210.0 / 297.0; selectTool(.section) },
                        .item(title: "分区 · 自由比例", symbol: "viewfinder") { sectionRatio = nil; selectTool(.section) }
                    ]
                }
            ) {
                DesignGlyph.wbFrame.icon(16)
            }
            dockFlyoutButton(
                title: "泳道",
                active: tool == .lane,
                dragTool: .lane,
                entries: {
                    [
                        .item(title: "水平泳道", symbol: "rectangle.split.1x2", checked: !verticalLane) {
                            verticalLane = false
                            selectTool(.lane)
                        },
                        .item(title: "垂直泳道", symbol: "rectangle.split.3x1", checked: verticalLane) {
                            verticalLane = true
                            selectTool(.lane)
                        }
                    ]
                }
            ) {
                if verticalLane {
                    WorkspaceGlyph.laneVertical.icon(16)
                } else {
                    DesignGlyph.wbLane.icon(17)
                }
            }
            Theme.colors.hairline.color.frame(width: 20, height: 1).padding(.vertical, 3)
            Button {
                showMoreTools.toggle()
            } label: {
                DesignGlyph.more.icon(16)
                    .foregroundStyle(Theme.colors.ink2.color)
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: 9, style: .continuous))))
            .help("模板、图片与 PlantUML 文本绘图")
            .accessibilityLabel("更多白板工具")
            .popover(isPresented: $showMoreTools, arrowEdge: .trailing) { moreTools }
        }
        .padding(6)
        .frame(width: 46)
        .background(Theme.colors.canvas.color, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Theme.colors.separatorStrong.color.opacity(0.8), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .shadow(color: Theme.metrics.panelShadow.color, radius: 16, y: 6)
    }

    private var shapeToolButton: some View {
        let colors = Theme.colors
        let active = Self.shapeTools.contains(tool)
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return Button { selectTool(lastShape) } label: {
            ZStack(alignment: .bottomTrailing) {
                Group {
                    if lastShape == .rectangle {
                        DesignGlyph.wbShapes.icon(17)
                    } else {
                        lastShape.glyph(size: 17, weight: .medium)
                    }
                }
                .frame(width: 34, height: 34)
                Circle()
                    .fill(active ? colors.accentInk.opacity(0.75) : colors.ink3.color.opacity(0.40))
                    .frame(width: 3, height: 3)
                    .padding(4.5)
            }
            .foregroundStyle(active ? colors.accentInk : colors.ink2.color)
            .background(active ? colors.accent.color : showShapePalette ? colors.raised.color : .clear, in: shape)
            .contentShape(shape)
        }
        .buttonStyle(SkinActionStyle(shape: AnyShape(shape), mutedHover: active))
        .background(WhiteboardSecondaryClick(action: openShapePalette).allowsHitTesting(false))
        .onHover { shapeButtonHovered = $0 }
        .simultaneousGesture(toolDragGesture(lastShape))
        .anchorPreference(key: ShapeToolAnchor.self, value: .bounds) { $0 }
        .accessibilityLabel("形状，" + lastShape.title)
        .accessibilityAction(named: "展开形状面板", openShapePalette)
        .accessibilityAddTraits(active ? .isSelected : [])
        .help("形状 · 悬停或右键换形状，拖到画布添加")
    }

    private var shapePalette: some View {
        let colors = Theme.colors
        let itemShape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let cardShape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return HStack(spacing: 3) {
            ForEach(Self.shapeTools) { candidate in
                let current = lastShape == candidate
                Button { selectTool(candidate) } label: {
                    candidate.glyph(size: 18, weight: .medium)
                        .foregroundStyle(current ? colors.accent.color : colors.ink.color)
                        .frame(width: 32, height: 32)
                        .background(current ? colors.accentSoft.color : .clear, in: itemShape)
                        .contentShape(itemShape)
                }
                .buttonStyle(SkinActionStyle(shape: AnyShape(itemShape)))
                .help(candidate.title)
                .accessibilityLabel(candidate.title)
                .accessibilityAddTraits(current ? .isSelected : [])
                .simultaneousGesture(toolDragGesture(candidate))
            }
        }
        .padding(5)
        .background(colors.canvas.color, in: cardShape)
        .overlay {
            cardShape.strokeBorder(colors.separatorStrong.color.opacity(0.85), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .shadow(color: Theme.metrics.panelShadow.color, radius: 14, y: 5)
        .padding(.leading, 5)
        .contentShape(Rectangle())
        .onHover { shapePaletteHovered = $0 }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(canvasSpace)) } action: {
            shapePaletteFrame = $0
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("形状面板")
    }

    private func openShapePalette() {
        pinnedShapePalette = true
        showShapePalette = true
        focus &+= 1
    }

    private func closeShapePalette() {
        showShapePalette = false
        pinnedShapePalette = false
        shapePaletteHovered = false
        shapePaletteFrame = .null
    }

    private var mindToolButton: some View {
        let colors = Theme.colors
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return Button { selectTool(.mind) } label: {
            DesignGlyph.wbMind.icon(17)
                .foregroundStyle(tool == .mind ? colors.accentInk : colors.accent.color)
                .frame(width: 34, height: 34)
                .background(tool == .mind ? colors.accent.color : colors.accentSoft.color, in: shape)
                .contentShape(shape)
        }
        .buttonStyle(SkinActionStyle(shape: AnyShape(shape), mutedHover: tool == .mind))
        .simultaneousGesture(toolDragGesture(.mind))
        .accessibilityLabel(Tool.mind.title)
        .help("思维导图（M），可拖到画布添加")
        .accessibilityAddTraits(tool == .mind ? .isSelected : [])
    }

    @ViewBuilder
    private func draggableTool<Content: View>(_ candidate: Tool?, content: () -> Content) -> some View {
        if let candidate {
            content().simultaneousGesture(toolDragGesture(candidate))
        } else {
            content()
        }
    }

    private func toolDragGesture(_ candidate: Tool) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .named(canvasSpace))
            .updating($draggedTool) { value, state, _ in
                state = ToolDrag(tool: candidate, point: value.location)
            }
            .onEnded { value in
                guard canPlaceTool(at: value.location),
                      !showShapePalette || !shapePaletteFrame.contains(value.location) else { return }
                closeShapePalette()
                insertTool(candidate, at: world(value.location))
            }
    }

    private func canPlaceTool(at point: CGPoint) -> Bool {
        point.x >= 64 && CGRect(origin: .zero, size: viewport).contains(point)
    }

    private func dockFlyoutButton<Icon: View>(title: String, active: Bool, dragTool: Tool? = nil,
                                              entries: @escaping () -> [PrismMenuEntry],
                                              @ViewBuilder icon: @escaping () -> Icon) -> some View {
        draggableTool(dragTool) {
            PrismMenuButton(edge: .trailing, entries: entries) {
                DockFlyoutIcon(active: active, icon: icon)
            }
        }
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private struct DockFlyoutIcon<Icon: View>: View {
        @ObservedObject private var skins = SkinStore.shared
        let active: Bool
        @ViewBuilder let icon: () -> Icon
        @State private var hovered = false

        var body: some View {
            let colors = skins.current.colors
            let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
            ZStack(alignment: .bottomTrailing) {
                icon()
                    .foregroundStyle(active ? colors.accentInk : (hovered ? colors.ink.color : colors.ink2.color))
                    .frame(width: 34, height: 34)
                    .background(active ? colors.accent.color : (hovered ? colors.ink.color.opacity(0.06) : .clear), in: shape)
                Circle()
                    .fill(active ? colors.accentInk.opacity(0.75) : colors.ink3.color.opacity(hovered ? 0.72 : 0.36))
                    .frame(width: 3, height: 3)
                    .padding(4.5)
            }
            .contentShape(shape)
            .animation(.easeOut(duration: 0.12), value: hovered)
            .onHover { hovered = $0 }
        }
    }

    private var moreTools: some View {
        VStack(spacing: 2) {
            moreTool("模板库", icon: "square.grid.2x2") { panel = .templates }
            moreTool("插入图片…", icon: "photo") { openImporter(.image) }
            moreTool("从 PlantUML 文本绘图…", icon: "chevron.left.forwardslash.chevron.right") { panel = .insertCode }
        }
        .padding(6)
        .frame(width: 195)
    }

    private func moreTool(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button {
            showMoreTools = false
            action()
        } label: {
            Label(title, systemImage: icon)
                .font(.system(size: 12))
                .foregroundStyle(Theme.colors.ink.color)
                .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                .padding(.horizontal, 8)
                .contentShape(Rectangle())
        }
        .buttonStyle(SkinActionStyle())
    }

    private func toolButton(_ candidate: Tool) -> some View {
        let active = tool == candidate
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        if candidate == .text || candidate == .sticky {
            let glyph: DesignGlyph = candidate == .text ? .tbFont : .wbSticky
            return AnyView(
                Button { selectTool(candidate) } label: {
                    glyph.icon(candidate == .text ? 16 : 17)
                        .foregroundStyle(active ? Theme.colors.accentInk : Theme.colors.ink2.color)
                        .frame(width: 34, height: 34)
                        .background(active ? Theme.colors.accent.color : .clear, in: shape)
                        .contentShape(shape)
                }
                .buttonStyle(SkinActionStyle(shape: AnyShape(shape), mutedHover: active))
                .help(candidate.title).accessibilityLabel(candidate.title)
                .simultaneousGesture(toolDragGesture(candidate))
                .accessibilityAddTraits(active ? .isSelected : [])
            )
        }
        return AnyView(draggableTool(candidate.kind?.clickSize != nil ? candidate : nil) {
            iconButton(candidate.title, candidate.icon, active: active) { selectTool(candidate) }
        })
    }

    private var navigation: some View {
        HStack(spacing: 10) {
            undoRedoPill
            Spacer()
            zoomControlsPill
        }
        .padding(.horizontal, 14)
        .frame(height: 46)
        .background(Theme.colors.canvas.color)
        .overlay(alignment: .top) { Theme.colors.hairline.color.frame(height: 1) }
    }

    private var undoRedoPill: some View {
        let shape = RoundedRectangle(cornerRadius: SkinMetrics.Radius.md, style: .continuous)
        return HStack(spacing: 2) {
            Button(action: stepBack) {
                WorkspaceGlyph.undo.icon(14.5)
            }
            .buttonStyle(PrismIconButtonStyle(size: 30))
            .help("撤销（⌘Z）").accessibilityLabel("撤销（⌘Z）")
            .disabled(undo.isEmpty)

            Button(action: stepForward) {
                WorkspaceGlyph.redo.icon(14.5)
            }
            .buttonStyle(PrismIconButtonStyle(size: 30))
            .help("重做（⇧⌘Z）").accessibilityLabel("重做（⇧⌘Z）")
            .disabled(redo.isEmpty)
        }
        .padding(3)
        .background(Theme.colors.raised.color, in: shape)
        .overlay { shape.strokeBorder(Theme.colors.hairline.color).allowsHitTesting(false) }
    }

    private var zoomControlsPill: some View {
        let shape = RoundedRectangle(cornerRadius: SkinMetrics.Radius.md, style: .continuous)
        return HStack(spacing: 2) {
            iconButton("缩小", "minus") { setZoom(zoom / 1.25) }
            PrismMenuButton(edge: .top, entries: { zoomMenuEntries }) {
                HStack(spacing: 3) {
                    Text("\(Int((zoom * 100).rounded()))%")
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Theme.colors.ink3.color)
                }
                .foregroundStyle(Theme.colors.ink.color)
                .padding(.horizontal, 6)
                .frame(minWidth: 52, minHeight: 28)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("缩放")
            iconButton("放大", "plus") { setZoom(zoom * 1.25) }
            Rectangle()
                .fill(Theme.colors.hairline.color)
                .frame(width: 1, height: 16)
                .padding(.horizontal, 4)
            Button { fit() } label: {
                Text("适合画布")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.colors.ink2.color)
                    .padding(.horizontal, 8)
                    .frame(height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous))))
            .help("缩放至适合画布")
        }
        .padding(3)
        .background(Theme.colors.raised.color, in: shape)
        .overlay { shape.strokeBorder(Theme.colors.hairline.color).allowsHitTesting(false) }
    }

    private var zoomMenuEntries: [PrismMenuEntry] {
        [
            .item(title: "适合画布", symbol: "arrow.up.left.and.down.right.magnifyingglass") { fit() },
            .item(title: "缩放至 100%", symbol: "1.magnifyingglass") { setZoom(1) },
            .item(title: "放大到所选", symbol: "plus.magnifyingglass", enabled: !selection.isEmpty) {
                fit(selected.reduce(CGRect.null) { $0.union($1.visualBounds) })
            }
        ]
    }

    private var selectionBar: some View {
        let box = selected.reduce(CGRect.null) { $0.union($1.visualBounds) }
        let anchor = screen(CGPoint(x: box.midX, y: box.minY))
        let colors = Theme.colors
        return Group {
            if selection.count >= 2 {
                HStack(spacing: 4) {
                    Text("已框选 \(selection.count) 个对象")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(colors.accent.color)
                        .padding(.horizontal, 8)
                        .frame(height: 26)
                        .background(colors.accentSoft.color, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    multiAlignButton("左对齐") { arrange(.left) }
                    multiAlignButton("顶对齐") { arrange(.top) }
                    multiAlignButton("水平等距") { arrange(.distribute) }
                    multiAlignButton("相同大小") { arrange(.size) }
                    multiAlignButton("按网格整理") { arrange(.grid) }
                    Rectangle().fill(colors.hairline.color).frame(width: 1, height: 16).padding(.horizontal, 2)
                    Button { groupSelection() } label: {
                        Text("编组 (⌘G)")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(colors.accent.color)
                            .padding(.horizontal, 8)
                            .frame(height: 26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: 7, style: .continuous))))
                    PrismMenuButton(edge: .bottom, alignTrailing: true, entries: { selectionMenuEntries }) {
                        WorkspaceGlyph.more.icon(14)
                            .foregroundStyle(colors.ink2.color)
                            .frame(width: 26, height: 26)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("对象选项")
                }
            } else {
                HStack(spacing: 4) {
                    colorMenu("线条和文字色")
                        .padding(.horizontal, 2)
                    if let single, !single.isLine && !single.isStroke && single.kind != .text && single.kind != .image && single.kind != .symbol {
                        fillMenu
                    }
                    if let single, single.isLine {
                        Rectangle().fill(colors.hairline.color).frame(width: 1, height: 16).padding(.horizontal, 1)
                        lineStyleQuickMenu(single)
                    } else if let single, !single.isStroke && single.kind != .text && single.kind != .image && single.kind != .symbol {
                        borderStyleQuickMenu(single)
                    }
                    Rectangle().fill(colors.hairline.color).frame(width: 1, height: 16).padding(.horizontal, 1)
                    if single?.kind.textEditable == true {
                        Button {
                            updateSelected { $0.bold = $0.bold != true }
                        } label: {
                            DesignGlyph.tbBold.icon(15)
                                .foregroundStyle(single?.bold == true ? colors.accent.color : colors.ink2.color)
                                .frame(width: 28, height: 28)
                                .background(single?.bold == true ? colors.accentSoft.color : .clear,
                                            in: RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous)), mutedHover: single?.bold == true))
                        .help("切换粗体")
                        .accessibilityLabel("切换粗体")

                        Button { if let single { beginText(single) } } label: {
                            DesignGlyph.tbFont.icon(15)
                                .foregroundStyle(colors.ink2.color)
                                .frame(width: 28, height: 28)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))))
                        .help("编辑文字")
                        .accessibilityLabel("编辑文字")
                    }
                    Button { panel = .comments } label: {
                        DesignGlyph.wbComment.icon(15)
                            .foregroundStyle(colors.ink2.color)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))))
                    .help("本地批注")
                    .accessibilityLabel("本地批注")
                    PrismMenuButton(edge: .bottom, alignTrailing: true, entries: { selectionMenuEntries }) {
                        DesignGlyph.more.icon(15)
                            .foregroundStyle(colors.ink2.color)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .help("更多对象选项")
                    .accessibilityLabel("对象选项")
                }
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(colors.canvas.color, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(colors.separatorStrong.color.opacity(0.85), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .shadow(color: Theme.metrics.panelShadow.color, radius: 16, y: 6)
        .position(x: min(max(selection.count >= 2 ? 290 : 140, anchor.x), max(290, viewport.width - (selection.count >= 2 ? 290 : 120))),
                  y: min(max(30, anchor.y - (selection.count >= 2 ? 54 : 88)), max(30, viewport.height - 55)))
    }

    private func multiAlignButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.colors.ink.color)
                .padding(.horizontal, 7)
                .frame(height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: 7, style: .continuous))))
    }

    private var selectionMenuEntries: [PrismMenuEntry] {
        var items: [PrismMenuEntry] = [
            .item(title: "复制", symbol: "doc.on.doc", keyEquivalent: "c", modifiers: [.command], action: copySelection),
            .item(title: "原地复制", symbol: "plus.square.on.square", keyEquivalent: "d", modifiers: [.command]) { duplicateSelection() },
            .item(title: "复制为图片", symbol: "photo", action: copySelectionImage),
            .divider,
            .item(title: "置于顶层", symbol: "square.3.layers.3d.top.filled") { changeLayer(top: true) },
            .item(title: "置于底层", symbol: "square.3.layers.3d.bottom.filled") { changeLayer(top: false) },
            .item(title: "复制样式", symbol: "paintbrush", enabled: single != nil) { styleClipboard = single },
            .item(title: "粘贴样式", symbol: "paintbrush.pointed", enabled: styleClipboard != nil) {
                if let styleClipboard { updateSelected { $0.applyStyle(of: styleClipboard) } }
            },
            .item(title: selected.allSatisfy { $0.locked == true } ? "解锁" : "锁定",
                  symbol: selected.allSatisfy { $0.locked == true } ? "lock.open" : "lock") { toggleLock() },
            .item(title: "编组", symbol: "rectangle.3.group", keyEquivalent: "g", modifiers: [.command], enabled: selection.count >= 2) {
                groupSelection()
            },
            .item(title: "取消编组", symbol: "square.split.2x2", enabled: selected.contains { $0.group != nil }) {
                updateSelected { $0.group = nil }
            }
        ]
        if let single, single.kind == .image {
            items.append(.item(title: "修剪图片…", symbol: "crop") { crop = [0, 0, 0, 0]; panel = .crop })
        }
        if let single, single.kind == .lane {
            items.append(.item(title: "编辑泳道…", symbol: "rectangle.split.3x1") { laneDraft = single.lanes; panel = .lanes })
            items.append(.item(title: single.vertical == true ? "转为水平泳道" : "转为垂直泳道", symbol: "arrow.left.and.right") {
                updateSelected { $0.vertical = $0.vertical != true }
            })
        }
        if let single, single.kind.textEditable {
            items.append(.item(title: "设置链接…", symbol: "link") { linkDraft = single.link ?? ""; panel = .link })
            if let link = single.link, let url = URL(string: link), ["https", "http"].contains(url.scheme?.lowercased() ?? "") {
                items.append(.item(title: "打开链接", symbol: "safari") { NSWorkspace.shared.open(url) })
            }
        }
        if let single, [.rectangle, .rounded, .diamond, .triangle, .ellipse].contains(single.kind) {
            items.append(.item(title: "水平翻转", symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right") {
                updateSelected { $0.flippedHorizontal = $0.flippedHorizontal != true }
            })
            items.append(.item(title: "垂直翻转", symbol: "arrow.up.and.down.righttriangle.up.righttriangle.down") {
                updateSelected { $0.flippedVertical = $0.flippedVertical != true }
            })
            items.append(.submenu(title: "替换图形", symbol: "square.on.circle", items: [Tool.rounded, .rectangle, .ellipse, .diamond, .triangle].map { candidate in
                .item(title: candidate.title, symbol: candidate.icon) {
                    if let kind = candidate.kind { updateSelected { $0.kind = kind } }
                }
            }))
        }
        if selection.count >= 2 {
            items.append(.submenu(title: "对齐和排版", symbol: "align.horizontal.left", items: [
                .item(title: "左对齐", symbol: "align.horizontal.left") { arrange(.left) },
                .item(title: "顶对齐", symbol: "align.vertical.top") { arrange(.top) },
                .item(title: "水平等距", symbol: "distribute.horizontal.center") { arrange(.distribute) },
                .item(title: "等宽", symbol: "arrow.left.and.right") { arrange(.width) },
                .item(title: "等高", symbol: "arrow.up.and.down") { arrange(.height) },
                .item(title: "相同大小", symbol: "rectangle.on.rectangle") { arrange(.size) },
                .item(title: "按网格整理", symbol: "square.grid.2x2") { arrange(.grid) }
            ]))
        }
        var appearanceItems: [PrismMenuEntry] = [
            .submenu(title: "填充颜色", symbol: "drop.fill", items: WhiteboardElement.Ink.allCases.map { color in
                .item(title: color.name, swatch: color.nsColor) {
                    updateSelected { $0.appearance = color; $0.overrideFill = nil; $0.fillOpacity = 0.25 }
                }
            } + [
                .divider,
                .item(title: "自定义填充色…", symbol: "eyedropper") { editingFill = true; panel = .customColor },
                .item(title: "透明", symbol: "nosign") { updateSelected { $0.fillOpacity = 0 } }
            ]),
            .submenu(title: "填充不透明度", symbol: "circle.lefthalf.filled", items: [10, 25, 50, 75, 100].map { value in
                .item(title: "\(value)%") { updateSelected { $0.fillOpacity = Double(value) / 100 } }
            }),
            .divider,
            .item(title: "实线边框", symbol: "square") { updateSelected { $0.dashed = false; $0.dotted = false; $0.noBorder = false } },
            .item(title: "虚线边框", symbol: "square.dashed") { updateSelected { $0.dashed = true; $0.dotted = false; $0.noBorder = false } },
            .item(title: "点状边框", symbol: "ellipsis.rectangle") { updateSelected { $0.dotted = true; $0.noBorder = false } },
            .item(title: "无边框", symbol: "nosign") { updateSelected { $0.noBorder = true } },
            .submenu(title: "线条粗细", symbol: "lineweight", items: [1, 2, 4, 8, 14].map { value in
                .item(title: "\(value) pt") { updateSelected { $0.thickness = CGFloat(value) } }
            }),
            .divider,
            .submenu(title: "字号", symbol: "textformat.size", items: [12, 16, 20, 26, 36].map { value in
                .item(title: "\(value) pt") { updateSelected { $0.fontSize = CGFloat(value) } }
            }),
            .item(title: "切换粗体", symbol: "bold") { updateSelected { $0.bold = $0.bold != true } },
            .item(title: "切换下划线", symbol: "underline") { updateSelected { $0.underline = $0.underline != true } },
            .item(title: "切换删除线", symbol: "strikethrough") { updateSelected { $0.strikethrough = $0.strikethrough != true } },
            .submenu(title: "文字对齐", symbol: "text.alignleft", items: [
                .item(title: "左对齐", symbol: "text.alignleft") { updateSelected { $0.textAlign = .leading } },
                .item(title: "居中", symbol: "text.aligncenter") { updateSelected { $0.textAlign = .center } },
                .item(title: "右对齐", symbol: "text.alignright") { updateSelected { $0.textAlign = .trailing } }
            ])
        ]
        if single?.isLine == true {
            appearanceItems += [
                .divider,
                .submenu(title: "连线类型", symbol: "line.diagonal", items: [
                    .item(title: "直线", symbol: "line.diagonal") { updateSelected { $0.routed = false; $0.curve = false; $0.lineControl = nil } },
                    .item(title: "折线", symbol: "arrow.turn.down.right") { updateSelected { $0.routed = true; $0.curve = false; $0.lineControl = nil } },
                    .item(title: "曲线", symbol: "point.topleft.down.to.point.bottomright.curvepath") { updateSelected { $0.routed = false; $0.curve = true; $0.lineControl = nil } }
                ]),
                .submenu(title: "起点样式", symbol: "arrow.left.to.line", items: WhiteboardElement.LineCap.allCases.map { cap in
                    .item(title: cap.title) { updateSelected { $0.startCap = cap } }
                }),
                .submenu(title: "终点样式", symbol: "arrow.right.to.line", items: WhiteboardElement.LineCap.allCases.map { cap in
                    .item(title: cap.title) { updateSelected { $0.endCap = cap } }
                }),
                .item(title: "反转连线方向", symbol: "arrow.left.arrow.right") {
                    updateSelected {
                        $0.points.reverse()
                        let start = $0.startAttachment
                        $0.startAttachment = $0.endAttachment
                        $0.endAttachment = start
                        let startCap = $0.startCap ?? WhiteboardElement.LineCap.none
                        $0.startCap = $0.endCap ?? ($0.kind == .arrow ? WhiteboardElement.LineCap.arrow : .none)
                        $0.endCap = startCap
                    }
                }
            ]
        }
        items.append(.submenu(title: "外观", symbol: "paintpalette", items: appearanceItems))
        items.append(.divider)
        if single?.kind == .section {
            items.append(.item(title: "移除分区框", symbol: "viewfinder") { removeSelection(includingSectionContents: false) })
        }
        items.append(.item(title: "删除", symbol: "trash", keyEquivalent: "\u{8}", destructive: true) { removeSelection() })
        return items
    }

    private func iconButton(_ title: String, _ icon: String, active: Bool = false,
                            action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous)
        return Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(active ? Theme.colors.accentInk : Theme.colors.ink2.color)
                .frame(width: 30, height: 30)
                .background(active ? Theme.colors.accent.color : .clear, in: shape)
                .contentShape(shape)
        }
        .buttonStyle(SkinActionStyle(shape: AnyShape(shape), mutedHover: active))
        .help(title).accessibilityLabel(title)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var fillMenu: some View {
        let swatch = (single?.appearance ?? single?.ink ?? ink).color
        let opaque = (single?.fillOpacity ?? 0.15) > 0.01
        return PrismMenuButton(edge: .bottom, entries: {
            WhiteboardElement.Ink.allCases.map { color in
                .item(title: color.name, swatch: color.nsColor, checked: single?.appearance == color && opaque) {
                    updateSelected { $0.appearance = color; $0.overrideFill = nil; $0.fillOpacity = 0.22 }
                }
            } + [
                .divider,
                .item(title: "自定义填充色…", symbol: "eyedropper") { editingFill = true; panel = .customColor },
                .item(title: "无填充", symbol: "nosign", checked: !opaque) { updateSelected { $0.fillOpacity = 0 } }
            ]
        }) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(opaque ? swatch.opacity(0.28) : .clear)
                .frame(width: 15, height: 15)
                .overlay {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(opaque ? swatch.opacity(0.6) : Theme.colors.separatorStrong.color, lineWidth: 1.3)
                }
                .frame(width: 24, height: 24)
        }
        .fixedSize()
        .help("填充颜色")
        .accessibilityLabel("填充颜色")
    }

    private func borderStyleQuickMenu(_ item: WhiteboardElement) -> some View {
        let isSolid = item.noBorder != true && item.dashed != true && item.dotted != true
        let symbol = item.noBorder == true ? "nosign" : item.dashed == true ? "square.dashed" : "ellipsis.rectangle"
        return PrismMenuButton(edge: .bottom, entries: {
            [
                .item(title: "实线边框", designGlyph: .wbBorder, checked: isSolid) {
                    updateSelected { $0.dashed = false; $0.dotted = false; $0.noBorder = false }
                },
                .item(title: "虚线边框", symbol: "square.dashed", checked: item.dashed == true && item.noBorder != true) {
                    updateSelected { $0.dashed = true; $0.dotted = false; $0.noBorder = false }
                },
                .item(title: "点状边框", symbol: "ellipsis.rectangle", checked: item.dotted == true && item.noBorder != true) {
                    updateSelected { $0.dotted = true; $0.noBorder = false }
                },
                .item(title: "无边框", symbol: "nosign", checked: item.noBorder == true) {
                    updateSelected { $0.noBorder = true }
                }
            ]
        }) {
            Group {
                if isSolid {
                    DesignGlyph.wbBorder.icon(15)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 12.5, weight: .medium))
                }
            }
            .foregroundStyle(Theme.colors.ink2.color)
            .frame(width: 28, height: 28)
            .contentShape(Rectangle())
        }
        .help("边框样式")
        .accessibilityLabel("边框样式")
    }

    private func lineStyleQuickMenu(_ item: WhiteboardElement) -> some View {
        let symbol = item.curve == true ? "point.topleft.down.to.point.bottomright.curvepath" : item.routed == true ? "arrow.turn.down.right" : "line.diagonal"
        return PrismMenuButton(edge: .bottom, entries: {
            [
                .item(title: "直线", symbol: "line.diagonal", checked: item.curve != true && item.routed != true) {
                    updateSelected { $0.routed = false; $0.curve = false; $0.lineControl = nil }
                },
                .item(title: "折线", symbol: "arrow.turn.down.right", checked: item.routed == true && item.curve != true) {
                    updateSelected { $0.routed = true; $0.curve = false; $0.lineControl = nil }
                },
                .item(title: "曲线", symbol: "point.topleft.down.to.point.bottomright.curvepath", checked: item.curve == true) {
                    updateSelected { $0.routed = false; $0.curve = true; $0.lineControl = nil }
                }
            ]
        }) {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Theme.colors.ink2.color)
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .help("连线类型")
        .accessibilityLabel("连线类型")
    }

    private func colorMenu(_ title: String) -> some View {
        let currentInk = single?.ink ?? ink
        let swatch = single.flatMap { $0.kind == .text ? $0.canvasTextColor(in: colorScheme) : nil } ?? currentInk.color
        return PrismMenuButton(edge: .bottom, entries: {
            var items: [PrismMenuEntry] = WhiteboardElement.Ink.allCases.map { color in
                .item(title: color.name, swatch: color.nsColor, checked: currentInk == color) {
                    ink = color
                    updateSelected {
                        $0.ink = color
                        $0.overrideRGBA = nil
                        if $0.kind == .text { $0.usesPresetTextInk = true }
                    }
                }
            }
            if !selection.isEmpty {
                items.append(.divider)
                items.append(.item(title: "自定义颜色…", symbol: "eyedropper") { editingFill = false; panel = .customColor })
            }
            return items
        }) {
            Circle()
                .fill(swatch)
                .frame(width: 15, height: 15)
                .padding(2)
                .overlay {
                    Circle().strokeBorder(swatch.opacity(0.45), lineWidth: 1.5)
                }
                .frame(width: 24, height: 24)
        }
        .fixedSize()
        .help(title).accessibilityLabel(title)
    }

    private func selectTool(_ candidate: Tool) {
        finishText()
        quickMenu = nil
        closeShapePalette()
        tool = tool == .hand && candidate == .hand ? .select : candidate
        if Self.shapeTools.contains(candidate) { lastShape = candidate }
        if tool != .select { selection.removeAll() }
        focus &+= 1
    }

    private func screen(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x * zoom + pan.width, y: point.y * zoom + pan.height)
    }

    private func world(_ point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x - pan.width) / zoom, y: (point.y - pan.height) / zoom)
    }

    private func translated(_ point: CGPoint, by amount: CGSize) -> CGPoint {
        CGPoint(x: point.x + amount.width, y: point.y + amount.height)
    }

    private func setZoom(_ requested: CGFloat, at point: CGPoint? = nil) {
        let anchor = point ?? CGPoint(x: viewport.width / 2, y: viewport.height / 2)
        let fixed = world(anchor)
        zoom = min(8, max(0.05, requested))
        pan = CGSize(width: anchor.x - fixed.x * zoom, height: anchor.y - fixed.y * zoom)
    }

    private func fit(_ rect: CGRect? = nil) {
        let box = rect ?? board.bounds
        guard !box.isNull, viewport.width > 140, viewport.height > 120 else {
            zoom = 1
            pan = .zero
            return
        }
        let topClearance: CGFloat = board.hasMindMap ? 56 : 0
        let usableHeight = max(80, viewport.height - 128 - topClearance)
        zoom = max(0.05, min(1.5, (viewport.width - 160) / max(1, box.width), usableHeight / max(1, box.height)))
        pan = CGSize(width: viewport.width / 2 - box.midX * zoom,
                     height: topClearance / 2 + viewport.height / 2 - box.midY * zoom)
    }

    private func draw(in context: GraphicsContext, size: CGSize) {
        let accent = Theme.colors.accent.color
        if board.configuration.grid {
            let gap = max(12, 22 * zoom)
            let x0 = pan.width.truncatingRemainder(dividingBy: gap)
            let y0 = pan.height.truncatingRemainder(dividingBy: gap)
            let dots = Path { path in
                for x in stride(from: x0, to: size.width, by: gap) {
                    for y in stride(from: y0, to: size.height, by: gap) {
                        path.addEllipse(in: CGRect(x: x, y: y, width: 1.5, height: 1.5))
                    }
                }
            }
            context.fill(dots, with: .color(Theme.colors.separatorStrong.color.opacity(0.65)))
        }
        var space = context
        space.translateBy(x: pan.width, y: pan.height)
        space.scaleBy(x: zoom, y: zoom)
        shown.drawMindMapChrome(in: space)
        for item in shown.drawingOrder {
            var element = item
            let isEditing = draft?.element.id == item.id
            if isEditing, item.kind == .text, let draft { element.text = draft.value }
            let collapsedCount = element.mindCollapsed == true ? shown.mindDescendants(of: element.id).count : 0
            element.draw(in: space, selected: selection.contains(item.id), collapsedChildCount: collapsedCount,
                         hidesText: isEditing, colorScheme: colorScheme)
        }
        if selection.count >= 2, draft == nil {
            let groupBox = shown.drawingOrder
                .filter { selection.contains($0.id) }
                .reduce(CGRect.null) { $0.union($1.visualBounds) }
                .insetBy(dx: -14 / zoom, dy: -14 / zoom)
            if !groupBox.isNull {
                space.fill(Path(roundedRect: groupBox, cornerRadius: 8 / zoom), with: .color(accent.opacity(0.045)))
                space.stroke(Path(roundedRect: groupBox, cornerRadius: 8 / zoom), with: .color(accent),
                             style: StrokeStyle(lineWidth: 1.4 / zoom, dash: [5 / zoom, 4 / zoom]))
                let corners = [
                    CGPoint(x: groupBox.minX, y: groupBox.minY), CGPoint(x: groupBox.maxX, y: groupBox.minY),
                    CGPoint(x: groupBox.minX, y: groupBox.maxY), CGPoint(x: groupBox.maxX, y: groupBox.maxY)
                ]
                for pt in corners { drawHandle(pt, in: space) }
                drawDimensionPill("\(Int(groupBox.width)) × \(Int(groupBox.height)) (\(selection.count) 项)",
                                  at: CGPoint(x: groupBox.midX, y: groupBox.maxY + 20 / zoom),
                                  fill: accent, foreground: Theme.colors.accentInk, in: space)
            }
        }
        if let single = shown.drawingOrder.first(where: { selection.count == 1 && selection.contains($0.id) }),
           single.locked != true, draft == nil {
            if single.kind == .mind {
                // XMind 2021 风格：仅在选中节点右侧展示简洁的「+」添加子主题按钮（若未折叠）
                if single.mindCollapsed != true {
                    let box = single.visualBounds
                    drawQuickAddHandle(CGPoint(x: box.maxX + 16 / zoom, y: box.midY), in: space)
                }
            } else if single.canResize {
                let box = single.visualBounds
                for (handle, _, _) in resizeHandles(box) { drawHandle(handle, in: space) }
                // 顶部居中旋转手柄 + 连接细线
                let rotPoint = CGPoint(x: box.midX, y: box.minY - 22 / zoom)
                var stem = Path()
                stem.move(to: CGPoint(x: box.midX, y: box.minY))
                stem.addLine(to: rotPoint)
                space.stroke(stem, with: .color(accent), lineWidth: 1.4 / zoom)
                drawHandle(rotPoint, in: space, circle: true)
                if board.configuration.quickAdd && (single.kind.canConnect || single.kind == .sticky) {
                    for point in quickHandles(box) { drawQuickAddHandle(point, in: space) }
                }
                if board.configuration.dimensions {
                    drawDimensionPill("\(Int(box.width)) × \(Int(box.height))",
                                      at: CGPoint(x: box.midX, y: box.maxY + 42 / zoom),
                                      fill: Color(red: 0.08, green: 0.09, blue: 0.12), foreground: .white, in: space)
                }
            } else if single.isLine {
                if let start = single.points.first { drawHandle(start, in: space, circle: true) }
                if let end = single.points.last { drawHandle(end, in: space, circle: true) }
                if let control = single.controlPoint { drawHandle(control, in: space) }
            }
        }
        if let alignmentGuide {
            var lines = Path()
            if alignmentGuide.x.isFinite {
                let x = screen(alignmentGuide).x
                lines.move(to: CGPoint(x: x, y: 0))
                lines.addLine(to: CGPoint(x: x, y: size.height))
            }
            if alignmentGuide.y.isFinite {
                let y = screen(alignmentGuide).y
                lines.move(to: CGPoint(x: 0, y: y))
                lines.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(lines, with: .color(Color(red: 0.96, green: 0.25, blue: 0.37).opacity(0.85)),
                           style: StrokeStyle(lineWidth: 1.2, dash: [4, 4]))
        }
        if let marquee {
            space.fill(Path(marquee), with: .color(accent.opacity(0.08)))
            space.stroke(Path(marquee), with: .color(accent.opacity(0.75)),
                         style: StrokeStyle(lineWidth: 1.2 / zoom, dash: [5 / zoom, 3 / zoom]))
        }
    }

    private func drawDimensionPill(_ text: String, at center: CGPoint, fill: Color, foreground: Color = .white, in context: GraphicsContext) {
        let label = Text(text)
            .font(.system(size: 10.5 / zoom, weight: .semibold, design: .monospaced))
            .foregroundStyle(foreground)
        let resolved = context.resolve(label)
        let measured = resolved.measure(in: CGSize(width: 240 / zoom, height: 40 / zoom))
        let padX = 9 / zoom
        let padY = 4 / zoom
        let pillRect = CGRect(
            x: center.x - measured.width / 2 - padX,
            y: center.y - measured.height / 2 - padY,
            width: measured.width + padX * 2,
            height: measured.height + padY * 2
        )
        context.fill(Path(roundedRect: pillRect, cornerRadius: 6 / zoom), with: .color(fill))
        context.draw(resolved, at: center)
    }

    private func drawQuickAddHandle(_ point: CGPoint, in context: GraphicsContext) {
        let accent = Theme.colors.accent.color
        let r = 8 / zoom
        let rect = CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2)
        context.fill(Path(ellipseIn: rect), with: .color(accent))
        let arm = 3.5 / zoom
        var plus = Path()
        plus.move(to: CGPoint(x: point.x - arm, y: point.y))
        plus.addLine(to: CGPoint(x: point.x + arm, y: point.y))
        plus.move(to: CGPoint(x: point.x, y: point.y - arm))
        plus.addLine(to: CGPoint(x: point.x, y: point.y + arm))
        context.stroke(plus, with: .color(Theme.colors.accentInk), style: StrokeStyle(lineWidth: 1.5 / zoom, lineCap: .round))
    }

    private func drawHandle(_ point: CGPoint, in context: GraphicsContext, circle: Bool = false) {
        let accent = Theme.colors.accent.color
        let radius = (circle ? 4.5 : 4) / zoom
        let rect = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
        let path = circle ? Path(ellipseIn: rect) : Path(roundedRect: rect, cornerRadius: 2 / zoom)
        context.fill(path, with: .color(.white))
        context.stroke(path, with: .color(accent), lineWidth: 1.6 / zoom)
    }

    private func resizeHandles(_ box: CGRect) -> [(CGPoint, CGFloat, CGFloat)] {
        let positions: [CGFloat] = [-1, 0, 1]
        return positions.flatMap { x in
            positions.filter { x != 0 || $0 != 0 }.map { y in
                (CGPoint(x: box.midX + x * box.width / 2, y: box.midY + y * box.height / 2), x, y)
            }
        }
    }

    private func quickHandles(_ box: CGRect) -> [CGPoint] {
        let gap = 18 / zoom
        return [CGPoint(x: box.maxX + gap, y: box.midY), CGPoint(x: box.midX, y: box.maxY + gap),
                CGPoint(x: box.minX - gap, y: box.midY), CGPoint(x: box.midX, y: box.minY - 42 / zoom)]
    }

    private func near(_ a: CGPoint, _ b: CGPoint, pixels: CGFloat = 7) -> Bool {
        hypot(a.x - b.x, a.y - b.y) <= pixels / zoom
    }

    private func hit(_ point: CGPoint, where applies: (WhiteboardElement) -> Bool = { _ in true }) -> WhiteboardElement? {
        shown.drawingOrder.reversed().first {
            applies($0) && $0.contains(point, tolerance: 7 / zoom, precise: board.configuration.preciseSelection)
        }
    }

    private func pointer(_ action: WhiteboardInput.Pointer) {
        switch action {
        case let .down(point, event): pointerDown(point, event: event)
        case let .drag(point, event): pointerDrag(point, event: event)
        case let .up(point, event): pointerUp(point, event: event)
        case let .scroll(point, event):
            guard drag == nil else { return }
            if event.modifierFlags.contains(.command) {
                setZoom(zoom * exp(event.scrollingDeltaY * 0.025), at: point)
            } else {
                pan.width += event.scrollingDeltaX
                pan.height += event.scrollingDeltaY
            }
        case let .magnify(point, event):
            if drag == nil { setZoom(zoom * max(0.1, 1 + event.magnification), at: point) }
        }
    }

    private func pointerDown(_ point: CGPoint, event: NSEvent) {
        closeShapePalette()
        finishText()
        quickMenu = nil
        let location = world(point)
        if holdingSpace || tool == .hand || event.buttonNumber == 1 {
            drag = .pan(point, pan)
            return
        }
        if tool == .select {
            if event.clickCount == 2 {
                if let item = hit(location) {
                    selection = [item.id]
                    if item.locked != true, item.kind.textEditable { beginText(item) }
                } else {
                    quickMenu = point
                }
                return
            }
            if let element = single, element.locked != true, startHandle(for: element, at: location) { return }
            // 点击折叠的思维导图徽章直接展开
            if let collapsedNode = shown.drawingOrder.first(where: {
                $0.kind == .mind && $0.mindCollapsed == true &&
                near(CGPoint(x: $0.bounds.maxX + 12, y: $0.bounds.midY), location, pixels: 12)
            }) {
                toggleMindCollapse(collapsedNode)
                selection = [collapsedNode.id]
                return
            }
            if let item = hit(location) {
                let ids = groupMembers(of: item)
                if event.modifierFlags.contains(.shift) {
                    if !selection.isDisjoint(with: ids) { selection.subtract(ids) }
                    else { selection.formUnion(ids) }
                } else if !selection.contains(item.id) { selection = ids }
                drag = .move(location, movableIDs(in: selection))
            } else {
                let original = event.modifierFlags.contains(.shift) ? selection : []
                selection = original
                drag = .box(location, original)
            }
        } else if let kind = tool.kind {
            var element = WhiteboardElement(kind: kind, ink: kind == .text ? .graphite : ink, points: [location])
            if element.isLine {
                element.routed = elbow
                element.curve = curved
                element.startAttachment = hit(location) { $0.kind.canConnect }?.id
            }
            if kind == .lane { element.vertical = verticalLane }
            if kind == .mind { element.text = "主题" }
            drag = .draw(element, location)
        }
    }

    private func startHandle(for original: WhiteboardElement, at point: CGPoint) -> Bool {
        let item = board.drawingOrder.first { $0.id == original.id } ?? original
        let box = item.visualBounds
        if item.kind == .mind {
            if item.mindCollapsed != true, near(CGPoint(x: box.maxX + 16 / zoom, y: box.midY), point, pixels: 11) {
                addMindChild(of: item)
                return true
            }
            return false
        }
        if item.canResize {
            if let (_, x, y) = resizeHandles(box).first(where: { near($0.0, point) }) {
                drag = .resize(item.id, point, item.bounds, x, y)
                return true
            }
            if near(CGPoint(x: box.midX, y: box.minY - 22 / zoom), point) {
                drag = .rotate(item.id, item.bounds.center, atan2(point.y - box.midY, point.x - box.midX), item.rotation ?? 0)
                return true
            }
            if board.configuration.quickAdd, item.kind.canConnect,
               let direction = quickHandles(box).firstIndex(where: { near($0, point) }) {
                drag = .quickAdd(item, direction, point)
                return true
            }
        }
        if item.isLine {
            if let first = item.points.first, near(first, point) { drag = .endpoint(item, true); return true }
            if let last = item.points.last, near(last, point) { drag = .endpoint(item, false); return true }
            if let control = item.controlPoint, near(control, point) { drag = .lineControl(item.id); return true }
        }
        return false
    }

    private func pointerDrag(_ point: CGPoint, event: NSEvent) {
        let location = world(point)
        let shift = event.modifierFlags.contains(.shift)
        switch drag {
        case let .pan(start, original):
            pan = CGSize(width: original.width + point.x - start.x, height: original.height + point.y - start.y)
        case let .box(start, base):
            let box = rect(from: start, to: location)
            marquee = box
            let ids = board.drawingOrder.filter { $0.kind != .section && box.intersects($0.visualBounds) }.map(\.id)
            selection = base.union(ids)
        case let .move(start, ids):
            var dx = location.x - start.x, dy = location.y - start.y
            guard !ids.isEmpty, hypot(dx, dy) > 2 / zoom else { transient = nil; alignmentGuide = nil; return }
            if shift {
                if abs(dx) > abs(dy) { dy = 0 } else { dx = 0 }
                alignmentGuide = nil
            } else if let item = single, item.kind != .section, ids.count == 1 {
                let snap = snapOffset(for: item, dx: dx, dy: dy)
                dx += snap.width
                dy += snap.height
            }
            var next = board
            for index in next.elements.indices where ids.contains(next.elements[index].id) {
                next.elements[index].move(by: CGSize(width: dx, height: dy))
            }
            transient = next
        case let .resize(id, start, original, x, y):
            var next = board
            guard let index = next.elements.firstIndex(where: { $0.id == id }) else { return }
            let dx = location.x - start.x, dy = location.y - start.y
            var width = max(18, original.width + x * dx), height = max(18, original.height + y * dy)
            if shift || next.elements[index].kind == .image {
                let ratio = original.width / max(1, original.height)
                if x == 0 || (y != 0 && abs(dy) > abs(dx)) { width = height * ratio }
                else { height = width / max(0.01, ratio) }
            }
            let left = x < 0 ? original.maxX - width : x == 0 ? original.midX - width / 2 : original.minX
            let top = y < 0 ? original.maxY - height : y == 0 ? original.midY - height / 2 : original.minY
            next.elements[index].resize(to: CGRect(x: left, y: top, width: width, height: height))
            transient = next
        case let .rotate(id, center, initial, rotation):
            var next = board
            guard let index = next.elements.firstIndex(where: { $0.id == id }) else { return }
            let angle = rotation + atan2(location.y - center.y, location.x - center.x) - initial
            next.elements[index].rotation = shift ? (angle / (.pi / 12)).rounded() * (.pi / 12) : angle
            transient = next
        case let .draw(element, start):
            var item = element
            item.points = [start, location]
            if item.isLine {
                item.endAttachment = hit(location) { $0.kind.canConnect && $0.id != item.startAttachment }?.id
            } else if !near(start, location, pixels: 3) {
                item.resize(to: drawingRect(from: start, to: location, item: item, shift: shift))
            }
            drag = .draw(item, start)
            var next = board
            next.elements.append(item)
            transient = next
        case let .quickAdd(item, _, start):
            guard !near(start, location) else { transient = nil; return }
            var next = board
            next.elements.append(connection(from: item, to: location))
            transient = next
        case let .endpoint(item, starts):
            var next = board
            guard let index = next.elements.firstIndex(where: { $0.id == item.id }),
                  let first = item.points.first, let last = item.points.last else { return }
            next.elements[index].points = starts ? [location, last] : [first, location]
            let other = starts ? item.endAttachment : item.startAttachment
            let target = hit(location) { $0.kind.canConnect && $0.id != other }?.id
            if starts { next.elements[index].startAttachment = target }
            else { next.elements[index].endAttachment = target }
            transient = next
        case let .lineControl(id):
            var next = board
            guard let index = next.elements.firstIndex(where: { $0.id == id }) else { return }
            next.elements[index].lineControl = location
            transient = next
        case nil: break
        }
    }

    private func pointerUp(_ point: CGPoint, event: NSEvent) {
        let location = world(point)
        defer { drag = nil; transient = nil; marquee = nil; alignmentGuide = nil }
        switch drag {
        case let .pan(start, _):
            if event.buttonNumber == 1, hypot(point.x - start.x, point.y - start.y) < 3 {
                if let element = hit(location) { selection = groupMembers(of: element) }
                quickMenu = point
            }
        case let .draw(element, origin):
            var item = element
            if item.isLine {
                guard !near(origin, location, pixels: 3) else { return }
                item.points = [origin, location]
                item.endAttachment = hit(location) { $0.kind.canConnect && $0.id != item.startAttachment }?.id
            } else if near(origin, location, pixels: 4) || item.points.count == 1 {
                if item.kind == .mind {
                    insertStarterMindMap(at: location)
                    return
                }
                guard var size = item.kind.clickSize else { return }
                if item.kind == .section, let sectionRatio { size.height = size.width / sectionRatio }
                if item.kind == .lane, verticalLane { size = CGSize(width: size.height, height: size.width) }
                item.resize(to: CGRect(origin: location, size: size))
            } else {
                let box = drawingRect(from: origin, to: location, item: item, shift: event.modifierFlags.contains(.shift))
                item.resize(to: CGRect(origin: box.origin, size: CGSize(width: max(8, box.width), height: max(8, box.height))))
                if item.kind == .mind {
                    item.mindLevel = 0
                    item.mindLineStyle = .curve
                }
            }
            var next = board
            next.elements.append(item)
            commit(next)
            tool = .select
            selection = [item.id]
            if item.kind.usesFormattedText || item.kind == .mind { beginText(item) }
        case let .quickAdd(source, direction, start):
            quickAdd(from: source, direction: direction, location: near(start, location) ? nil : location)
        case .move, .resize, .rotate, .endpoint, .lineControl:
            if let transient { commit(transient) }
        case .box, nil: break
        }
    }

    private func snapOffset(for item: WhiteboardElement, dx: CGFloat, dy: CGFloat) -> CGSize {
        let rect = item.visualBounds.offsetBy(dx: dx, dy: dy)
        var x: (delta: CGFloat, target: CGFloat)?
        var y: (delta: CGFloat, target: CGFloat)?
        let threshold = 5 / zoom
        for other in board.elements where other.id != item.id && other.kind.canConnect {
            let bounds = other.visualBounds
            for (value, target) in zip([rect.minX, rect.midX, rect.maxX], [bounds.minX, bounds.midX, bounds.maxX]) {
                let delta = target - value
                if abs(delta) < min(threshold, abs(x?.delta ?? .infinity)) { x = (delta, target) }
            }
            for (value, target) in zip([rect.minY, rect.midY, rect.maxY], [bounds.minY, bounds.midY, bounds.maxY]) {
                let delta = target - value
                if abs(delta) < min(threshold, abs(y?.delta ?? .infinity)) { y = (delta, target) }
            }
        }
        alignmentGuide = x != nil || y != nil ? CGPoint(x: x?.target ?? .infinity, y: y?.target ?? .infinity) : nil
        return CGSize(width: x?.delta ?? 0, height: y?.delta ?? 0)
    }

    private func rect(from start: CGPoint, to end: CGPoint) -> CGRect {
        CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
               width: abs(end.x - start.x), height: abs(end.y - start.y))
    }

    private func drawingRect(from start: CGPoint, to end: CGPoint, item: WhiteboardElement, shift: Bool) -> CGRect {
        let box = rect(from: start, to: end)
        let ratio = item.kind == .section ? sectionRatio : (shift ? 1 : nil)
        guard let ratio else { return box }
        let width = max(box.width, box.height * ratio)
        let height = width / ratio
        return CGRect(x: end.x < start.x ? start.x - width : start.x,
                      y: end.y < start.y ? start.y - height : start.y, width: width, height: height)
    }

    private func connection(from source: WhiteboardElement, to location: CGPoint, target: UUID? = nil) -> WhiteboardElement {
        WhiteboardElement(kind: .arrow, ink: source.ink, points: [source.bounds.center, location],
                          startAttachment: source.id, endAttachment: target, routed: elbow, curve: curved)
    }

    private func quickAdd(from source: WhiteboardElement, direction: Int, location: CGPoint?) {
        var next = board
        if let location, let target = hit(location, where: { $0.kind.canConnect && $0.id != source.id }) {
            next.elements.append(connection(from: source, to: location, target: target.id))
            commit(next)
            return
        }
        let step: [(CGFloat, CGFloat)] = [(1, 0), (0, 1), (-1, 0), (0, -1)]
        let (dx, dy) = step[direction]
        var copy = source
        copy.id = UUID()
        copy.group = nil
        copy.locked = nil
        if source.kind == .sticky || source.kind == .mind { copy.text = "" }
        let box = source.bounds
        let target = location ?? CGPoint(x: box.midX + dx * (box.width + 74), y: box.midY + dy * (box.height + 74))
        copy.move(by: CGSize(width: target.x - box.midX, height: target.y - box.midY))
        next.elements.append(copy)
        if source.kind != .sticky { next.elements.append(connection(from: source, to: target, target: copy.id)) }
        commit(next)
        selection = [copy.id]
        if copy.kind == .sticky || copy.kind == .mind { beginText(copy) }
    }

    @discardableResult
    private func insertTool(_ candidate: Tool, at origin: CGPoint) -> Bool {
        guard let kind = candidate.kind else { return false }
        if Self.shapeTools.contains(candidate) { lastShape = candidate }
        if kind == .mind {
            finishText()
            quickMenu = nil
            insertStarterMindMap(at: origin)
            return true
        }
        var item = WhiteboardElement(kind: kind, ink: kind == .text ? .graphite : ink, points: [])
        if let initial = kind.clickSize {
            var size = initial
            if kind == .section, let sectionRatio { size.height = size.width / sectionRatio }
            if kind == .lane, verticalLane { size = CGSize(width: size.height, height: size.width) }
            item.resize(to: CGRect(origin: origin, size: size))
            if kind == .lane { item.vertical = verticalLane }
        } else if item.isLine {
            item.points = [origin, CGPoint(x: origin.x + 120, y: origin.y)]
            item.routed = elbow
            item.curve = curved
        } else {
            return false
        }
        finishText()
        quickMenu = nil
        add([item])
        if kind == .text || kind == .sticky { beginText(item) }
        return true
    }

    private func quickAddMenu(at point: CGPoint) -> some View {
        let colors = Theme.colors
        let choices: [Tool] = [.mind, .sticky, .text, .rounded, .rectangle, .ellipse, .diamond, .triangle]
        let width: CGFloat = 224
        let height: CGFloat = selection.isEmpty ? 120 : 164
        let isDark = colorScheme == .dark
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 4)
        let cardShape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(choices) { candidate in
                    let isMind = candidate == .mind
                    let isSticky = candidate == .sticky
                    let iconSize: CGFloat = isMind ? 21 : (isSticky ? 20 : (candidate == .text ? 18 : 22))
                    let tileBg: Color = isMind
                        ? colors.accentSoft.color
                        : isSticky
                            ? (isDark ? Color(red: 0.92, green: 0.69, blue: 0.29).opacity(0.18) : Color(red: 1.0, green: 0.93, blue: 0.65).opacity(0.45))
                            : colors.raised.color
                    let tileFg: Color = isMind
                        ? colors.accent.color
                        : isSticky
                            ? (isDark ? Color(red: 0.92, green: 0.69, blue: 0.29) : Color(red: 0.60, green: 0.42, blue: 0.07))
                            : colors.ink.color
                    let tileShape = RoundedRectangle(cornerRadius: 9.5, style: .continuous)
                    Button { insertTool(candidate, at: world(point)) } label: {
                        candidate.glyph(size: iconSize)
                            .foregroundStyle(tileFg)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(tileBg, in: tileShape)
                            .contentShape(tileShape)
                    }
                    .buttonStyle(SkinActionStyle(shape: AnyShape(tileShape)))
                    .help(candidate.title.components(separatedBy: "（")[0])
                    .accessibilityLabel(candidate.title.components(separatedBy: "（")[0])
                }
            }
            if !selection.isEmpty {
                Rectangle()
                    .fill(colors.hairline.color)
                    .frame(height: 1)
                    .padding(.vertical, 8)
                HStack(spacing: 3) {
                    Spacer()
                    Button(action: copySelection) {
                        DesignGlyph.wbCopy.icon(14)
                            .foregroundStyle(colors.ink2.color)
                            .frame(width: 26, height: 26)
                            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: 7, style: .continuous))))
                    .help("复制")
                    .accessibilityLabel("复制")
                    Button {
                        removeSelection()
                        quickMenu = nil
                    } label: {
                        DesignGlyph.cmTrash.icon(14)
                            .foregroundStyle(Color.red.opacity(0.85))
                            .frame(width: 26, height: 26)
                            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: 7, style: .continuous))))
                    .help("删除")
                    .accessibilityLabel("删除")
                }
            }
        }
        .padding(10)
        .frame(width: width)
        .background(colors.canvas.color, in: cardShape)
        .overlay {
            cardShape.strokeBorder(colors.separatorStrong.color, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .shadow(color: Theme.metrics.panelShadow.color, radius: 18, y: 6)
        .position(x: max(width / 2 + 8, min(viewport.width - width / 2 - 8, point.x + width / 2)),
                  y: max(height / 2 + 8, min(viewport.height - height / 2 - 8, point.y + height / 2)))
    }

    @ViewBuilder
    private func textEditor(_ editing: TextDraft) -> some View {
        if editing.element.kind.usesFormattedText {
            formattedTextEditor(editing)
        } else {
            elementTextEditor(editing)
        }
    }

    private func formattedTextEditor(_ editing: TextDraft) -> some View {
        var element = editing.element
        element.text = editing.value
        let area = element.canvasTextArea
        let width = max(1, area.width * zoom)
        let style = WhiteboardTextStyle(element: element, zoom: zoom, colorScheme: colorScheme)
        let height = area.height * zoom
        let angle = element.rotation ?? 0
        let center = element.bounds.center
        let dx = area.midX - center.x
        let dy = area.minY + height / (2 * zoom) - center.y
        let position = screen(CGPoint(x: center.x + dx * cos(angle) - dy * sin(angle),
                                      y: center.y + dx * sin(angle) + dy * cos(angle)))
        let isSticky = element.kind == .sticky
        return WhiteboardTextInput(
            value: editing.value, style: style, scrolls: isSticky,
            change: { value in
                if draft?.element.id == element.id { draft?.value = value }
            },
            finish: finishText,
            onTab: isSticky ? { advanceStickyText(element.id) } : nil
        )
        .frame(width: width, height: height)
        .clipped()
        .rotationEffect(.radians(angle))
        .position(position)
        .id(element.id)
    }

    private func elementTextEditor(_ editing: TextDraft) -> some View {
        let element = editing.element
        let level = element.mindLevel ?? (element.mindParentID == nil ? 0 : 1)
        let isMind = element.kind == .mind
        let area = element.canvasTextArea
        let size = max(1, (element.fontSize ?? (isMind ? (level == 0 ? 17 : level == 1 ? 14 : 13.5) : 16)) * zoom)
        let weight: Font.Weight = isMind
            ? (element.bold == true ? .bold : level == 0 ? .semibold : level == 1 ? .medium : .regular)
            : (element.bold == true ? .semibold : .regular)
        let alignment: TextAlignment = switch element.canvasTextAlignment {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
        let value = Binding(get: { draft?.value ?? "" }, set: { draft?.value = $0 })
        let height = max(1, area.height * zoom)
        let angle = element.rotation ?? 0
        let center = element.bounds.center
        let dx = area.midX - center.x
        let dy = area.midY - center.y
        let position = screen(CGPoint(x: center.x + dx * cos(angle) - dy * sin(angle),
                                      y: center.y + dx * sin(angle) + dy * cos(angle)))

        return Group {
            if isMind {
                TextField("", text: value)
                    .onSubmit { advanceMindText(element, child: false) }
                    .accessibilityLabel("思维导图节点文字")
            } else {
                TextField("", text: value, axis: .vertical)
                    .lineLimit(1...max(1, Int(height / (size * 1.2))))
                    .accessibilityLabel("白板文字")
            }
        }
        .textFieldStyle(.plain)
        .font(.system(size: size, weight: weight))
        .foregroundStyle(element.canvasTextColor(in: colorScheme))
        .multilineTextAlignment(alignment)
        .focused($textFocused)
        .onKeyPress(.escape) {
            guard !isComposingWhiteboardText else { return .ignored }
            finishText()
            return .handled
        }
        .onKeyPress(.tab) {
            guard !isComposingWhiteboardText else { return .ignored }
            if isMind {
                advanceMindText(element, child: true)
            } else {
                return .ignored
            }
            return .handled
        }
        .frame(width: max(1, area.width * zoom), height: height,
               alignment: element.centersCanvasText ? .center : .top)
        .clipped()
        .rotationEffect(.radians(angle))
        .position(position)
        .id(element.id)
        .task(id: element.id) {
            await Task.yield()
            guard draft?.element.id == element.id else { return }
            textFocused = true
        }
    }

    private var isComposingWhiteboardText: Bool {
        (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() == true
    }

    private func advanceStickyText(_ id: UUID) {
        finishText()
        if let latest = board.elements.first(where: { $0.id == id }) {
            quickAdd(from: latest, direction: 0, location: nil)
        }
    }

    private func advanceMindText(_ element: WhiteboardElement, child: Bool) {
        guard !isComposingWhiteboardText else { return }
        finishText()
        guard let latest = board.elements.first(where: { $0.id == element.id }) else { return }
        if child || latest.mindParentID == nil {
            addMindChild(of: latest)
        } else {
            addMindSibling(of: latest)
        }
    }

    private func beginText(_ element: WhiteboardElement) {
        guard element.kind.textEditable, element.locked != true else { return }
        draft = TextDraft(element: element, value: element.text)
        selection = [element.id]
    }

    private func finishText() {
        guard let draft else { return }
        self.draft = nil
        textFocused = false
        var next = board
        var relayoutRoot: UUID?
        if let index = next.elements.firstIndex(where: { $0.id == draft.element.id }) {
            if draft.element.kind == .text && draft.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                next.elements.remove(at: index)
                selection.remove(draft.element.id)
            } else {
                let cleaned = draft.value
                next.elements[index].text = draft.element.kind == .mind && cleaned.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? (next.mindLevel(of: next.elements[index]) == 0 ? "中心主题" : "分支主题")
                    : cleaned
                if next.elements[index].kind == .mind {
                    relayoutRoot = next.mindRootID(of: next.elements[index].id)
                }
            }
        }
        if let rootID = relayoutRoot {
            next.layoutMindMap(rootID: rootID)
        }
        commit(next)
        focus &+= 1
    }

    private func key(_ event: NSEvent, _ pressed: Bool) -> Bool {
        let flags = event.modifierFlags
        let command = flags.contains(.command)
        let shift = flags.contains(.shift)
        if event.keyCode == 49, !command {
            holdingSpace = pressed
            return true
        }
        guard pressed else { return false }
        if event.keyCode == 53 {
            if showShapePalette {
                closeShapePalette()
                return true
            }
            if let drag, case let .pan(_, original) = drag { pan = original }
            drag = nil
            transient = nil
            marquee = nil
            alignmentGuide = nil
            quickMenu = nil
            if tool == .select { selection.removeAll() } else { selectTool(.select) }
            return true
        }
        if event.keyCode == 51 || event.keyCode == 117 { removeSelection(); return true }
        if [123, 124, 125, 126].contains(event.keyCode), !command {
            let distance: CGFloat = shift ? 10 : 1
            let offsets: [UInt16: CGSize] = [
                123: CGSize(width: -distance, height: 0), 124: CGSize(width: distance, height: 0),
                125: CGSize(width: 0, height: distance), 126: CGSize(width: 0, height: -distance)
            ]
            if let amount = offsets[event.keyCode] {
                let ids = movableIDs(in: selection)
                var next = board
                for index in next.elements.indices where ids.contains(next.elements[index].id) { next.elements[index].move(by: amount) }
                commit(next)
            }
            return true
        }
        if (event.keyCode == 36 || event.keyCode == 48), let single, single.kind == .mind {
            if event.keyCode == 48 {
                addMindChild(of: single)
            } else if single.mindParentID != nil {
                addMindSibling(of: single)
            } else {
                addMindChild(of: single)
            }
            return true
        }
        guard let char = event.charactersIgnoringModifiers?.lowercased() else { return false }
        if command {
            switch char {
            case "z": if shift { stepForward() } else { stepBack() }
            case "a": selection = Set(board.elements.map(\.id))
            case "c": if shift { copySelectionImage() } else { copySelection() }
            case "x": copySelection(); removeSelection()
            case "v": paste()
            case "d": duplicateSelection()
            case "f": panel = .find
            case "0": fit()
            case "+", "=": setZoom(zoom * 1.25)
            case "-": setZoom(zoom / 1.25)
            default: return false
            }
            return true
        }
        if flags.contains(.control) && flags.contains(.option) && char == "t" { arrange(.grid); return true }
        guard !flags.contains(.control), !flags.contains(.option) else { return false }
        if char == "/" && !event.isARepeat {
            quickMenu = CGPoint(x: viewport.width / 2, y: viewport.height / 2)
            return true
        }
        let bindings: [String: Tool] = ["v": .select, "h": .hand,
            "s": shift ? .section : .rectangle, "r": .rounded, "o": .ellipse, "d": .diamond,
            "l": .arrow, "t": .text, "n": .sticky, "m": .mind]
        guard let candidate = bindings[char], !event.isARepeat else { return false }
        selectTool(candidate)
        return true
    }

    private func commit(_ next: Whiteboard) {
        guard next != board else { return }
        if undo.count >= 45 { undo.removeFirst() }
        undo.append(board)
        redo.removeAll()
        board = next
        save(next)
    }

    private func stepBack() {
        finishText()
        guard let previous = undo.popLast() else { return }
        redo.append(board)
        board = previous
        selection.formIntersection(previous.elements.map(\.id))
        save(previous)
    }

    private func stepForward() {
        finishText()
        guard let next = redo.popLast() else { return }
        undo.append(board)
        board = next
        selection.formIntersection(next.elements.map(\.id))
        save(next)
    }

    private func setting<Value>(_ key: WritableKeyPath<Whiteboard.Settings, Value>) -> Binding<Value> {
        Binding(get: { board.configuration[keyPath: key] }, set: { value in
            var next = board
            var settings = board.configuration
            settings[keyPath: key] = value
            next.settings = settings
            commit(next)
        })
    }

    private func groupMembers(of item: WhiteboardElement) -> Set<UUID> {
        guard let group = item.group else { return [item.id] }
        return Set(board.elements.filter { $0.group == group }.map(\.id))
    }

    private func movableIDs(in ids: Set<UUID>, includingSections: Bool = true) -> Set<UUID> {
        let items = board.elements.filter { ids.contains($0.id) && $0.locked != true }
        let sections = includingSections ? items.filter { $0.kind == .section || $0.kind == .lane }.map(\.bounds) : []
        var result = Set(items.map(\.id))
        for item in items where item.kind == .mind {
            result.formUnion(board.mindDescendants(of: item.id))
        }
        for item in board.elements where item.locked != true && sections.contains(where: { $0.contains(item.visualBounds) }) {
            result.insert(item.id)
        }
        return result
    }

    private func add(_ items: [WhiteboardElement]) {
        var next = board
        next.elements.append(contentsOf: items)
        commit(next)
        selection = Set(items.map(\.id))
        tool = .select
    }

    private func updateSelected(includeLocked: Bool = false, _ change: (inout WhiteboardElement) -> Void) {
        var next = board
        for index in next.elements.indices {
            let item = next.elements[index]
            if selection.contains(item.id), includeLocked || item.locked != true { change(&next.elements[index]) }
        }
        commit(next)
    }

    private func toggleLock() {
        let locked = !selected.allSatisfy { $0.locked == true }
        updateSelected(includeLocked: true) { $0.locked = locked }
    }

    private func groupSelection() {
        let group = UUID()
        updateSelected { $0.group = group }
    }

    private func changeLayer(top: Bool) {
        let ids = movableIDs(in: selection, includingSections: false)
        var next = board
        let moved = next.elements.filter { ids.contains($0.id) }
        next.elements.removeAll { ids.contains($0.id) }
        if top { next.elements.append(contentsOf: moved) }
        else { next.elements.insert(contentsOf: moved, at: 0) }
        commit(next)
    }

    private func removeSelection(includingSectionContents: Bool = true) {
        let ids = movableIDs(in: selection, includingSections: includingSectionContents)
        guard !ids.isEmpty else { return }
        let affectedMindRoots: Set<UUID> = Set(
            board.elements.filter { ids.contains($0.id) && $0.kind == .mind }.compactMap { item in
                let root = board.mindRootID(of: item.id)
                return ids.contains(root) ? nil : root
            }
        )
        var next = board
        let current = Dictionary(board.drawingOrder.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        next.elements.removeAll { ids.contains($0.id) }
        for index in next.elements.indices where next.elements[index].isLine {
            let element = next.elements[index]
            if let from = element.startAttachment, ids.contains(from) {
                next.elements[index].startAttachment = nil
                if let start = current[element.id]?.points.first, !element.points.isEmpty { next.elements[index].points[0] = start }
            }
            if let to = element.endAttachment, ids.contains(to) {
                next.elements[index].endAttachment = nil
                if let end = current[element.id]?.points.last, !element.points.isEmpty { next.elements[index].points[element.points.count - 1] = end }
            }
        }
        for rootID in affectedMindRoots {
            next.layoutMindMap(rootID: rootID)
        }
        selection.subtract(ids)
        commit(next)
    }

    // MARK: - 嵌入式思维导图操作（XMind 2021 风格 + 跟随皮肤）

    private func insertStarterMindMap(at origin: CGPoint) {
        let map = Whiteboard.starterMindMap(at: origin, ink: ink)
        guard let root = map.elements.first else { return }
        var next = board
        next.elements.append(contentsOf: map.elements)
        commit(next)
        tool = .select
        selection = [root.id]
        lastActiveMindID = root.id
        if let updatedRoot = next.elements.first(where: { $0.id == root.id }) {
            beginText(updatedRoot)
        }
    }

    private func addMindChild(of parent: WhiteboardElement) {
        var next = board
        guard let parentIndex = next.elements.firstIndex(where: { $0.id == parent.id }) else { return }
        if next.elements[parentIndex].mindCollapsed == true {
            next.elements[parentIndex].mindCollapsed = false
        }
        let parentLevel = next.mindLevel(of: next.elements[parentIndex])
        let childLevel = parentLevel + 1
        let siblings = next.mindChildren(of: parent.id)
        let defaultText = childLevel == 1 ? "分支主题 \(siblings.count + 1)" : "子主题 \(siblings.count + 1)"
        var child = WhiteboardElement(kind: .mind, ink: parent.ink, points: [], text: defaultText)
        child.mindParentID = parent.id
        child.mindLevel = childLevel
        let size = Whiteboard.idealMindNodeSize(text: defaultText, level: childLevel, fontSize: nil)
        let lastY = siblings.last?.bounds.maxY ?? (parent.bounds.midY - size.height / 2)
        child.resize(to: CGRect(x: parent.bounds.maxX + 56, y: lastY + 14, width: size.width, height: size.height))
        next.elements.append(child)
        let rootID = next.mindRootID(of: parent.id)
        next.layoutMindMap(rootID: rootID)
        commit(next)
        selection = [child.id]
        lastActiveMindID = child.id
        if let placed = next.elements.first(where: { $0.id == child.id }) {
            beginText(placed)
        }
    }

    private func addMindSibling(of node: WhiteboardElement) {
        guard let parentID = node.mindParentID,
              let parent = board.elements.first(where: { $0.id == parentID }) else { return }
        var next = board
        let level = next.mindLevel(of: node)
        let siblings = next.mindChildren(of: parentID)
        let defaultText = level == 1 ? "分支主题 \(siblings.count + 1)" : "同级主题 \(siblings.count + 1)"
        var sibling = WhiteboardElement(kind: .mind, ink: node.ink, points: [], text: defaultText)
        sibling.mindParentID = parentID
        sibling.mindLevel = level
        let size = Whiteboard.idealMindNodeSize(text: defaultText, level: level, fontSize: nil)
        // 紧跟当前节点下方插入，保持直观顺序
        sibling.resize(to: CGRect(x: node.bounds.minX, y: node.bounds.maxY + 2, width: size.width, height: size.height))
        next.elements.append(sibling)
        let rootID = next.mindRootID(of: parent.id)
        next.layoutMindMap(rootID: rootID)
        commit(next)
        selection = [sibling.id]
        lastActiveMindID = sibling.id
        if let placed = next.elements.first(where: { $0.id == sibling.id }) {
            beginText(placed)
        }
    }

    private func toggleMindCollapse(_ node: WhiteboardElement) {
        guard !board.mindChildren(of: node.id).isEmpty else { return }
        var next = board
        guard let idx = next.elements.firstIndex(where: { $0.id == node.id }) else { return }
        next.elements[idx].mindCollapsed = !(next.elements[idx].mindCollapsed == true)
        next.layoutMindMap(rootID: next.mindRootID(of: node.id))
        commit(next)
    }

    private func addMindRelation(from source: WhiteboardElement) {
        let candidates = board.elements.filter { $0.kind == .mind && $0.id != source.id && !board.hiddenMindElementIDs.contains($0.id) }
        guard let target = candidates.first(where: { $0.mindParentID == source.mindParentID }) ?? candidates.first else { return }
        let midX = (source.bounds.midX + target.bounds.midX) / 2 + 54
        let midY = (source.bounds.midY + target.bounds.midY) / 2
        var relation = WhiteboardElement(
            kind: .arrow,
            ink: .blue,
            points: [source.bounds.center, target.bounds.center],
            text: "联系",
            startAttachment: source.id,
            endAttachment: target.id,
            thickness: 1.8,
            dashed: true,
            curve: true,
            lineControl: CGPoint(x: midX, y: midY),
            startCap: .dot,
            endCap: .arrow
        )
        relation.fontSize = 11.5
        var next = board
        next.elements.append(relation)
        commit(next)
        selection = [relation.id]
    }

    private func toggleMindSummary(_ node: WhiteboardElement) {
        var next = board
        guard let idx = next.elements.firstIndex(where: { $0.id == node.id }) else { return }
        if let existing = next.elements[idx].mindSummary, !existing.isEmpty {
            next.elements[idx].mindSummary = nil
        } else {
            next.elements[idx].mindSummary = "概要"
        }
        commit(next)
    }

    private func toggleMindBoundary(_ node: WhiteboardElement) {
        var next = board
        guard let idx = next.elements.firstIndex(where: { $0.id == node.id }) else { return }
        next.elements[idx].mindBoundary = !(next.elements[idx].mindBoundary == true)
        commit(next)
    }

    private func setMindSkinDefault(_ node: WhiteboardElement) {
        var next = board
        guard let idx = next.elements.firstIndex(where: { $0.id == node.id }) else { return }
        next.elements[idx].appearance = nil
        next.elements[idx].overrideFill = nil
        next.elements[idx].overrideRGBA = nil
        next.elements[idx].fillOpacity = nil
        commit(next)
    }

    private func setMindPresetColor(_ node: WhiteboardElement, ink preset: WhiteboardElement.Ink) {
        var next = board
        guard let idx = next.elements.firstIndex(where: { $0.id == node.id }) else { return }
        next.elements[idx].appearance = preset
        next.elements[idx].overrideFill = nil
        next.elements[idx].fillOpacity = next.mindLevel(of: next.elements[idx]) == 0 ? 1.0 : 0.16
        commit(next)
    }

    private func setMindLineStyle(_ node: WhiteboardElement, style: WhiteboardElement.MindLineStyle) {
        var next = board
        let rootID = next.mindRootID(of: node.id)
        let treeIDs = next.mindDescendants(of: rootID).union([rootID])
        for idx in next.elements.indices where treeIDs.contains(next.elements[idx].id) {
            next.elements[idx].mindLineStyle = style
        }
        commit(next)
    }

    private func relayoutMindMap(of node: WhiteboardElement) {
        var next = board
        next.layoutMindMap(rootID: next.mindRootID(of: node.id))
        commit(next)
    }

    private func expandAllMindNodes() {
        var next = board
        var roots: Set<UUID> = []
        for idx in next.elements.indices where next.elements[idx].kind == .mind {
            next.elements[idx].mindCollapsed = false
            roots.insert(next.mindRootID(of: next.elements[idx].id))
        }
        for rootID in roots { next.layoutMindMap(rootID: rootID) }
        commit(next)
    }

    private func collapseLevel1MindNodes() {
        var next = board
        var roots: Set<UUID> = []
        for idx in next.elements.indices where next.elements[idx].kind == .mind {
            let level = next.mindLevel(of: next.elements[idx])
            if level == 1 && !next.mindChildren(of: next.elements[idx].id).isEmpty {
                next.elements[idx].mindCollapsed = true
            }
            roots.insert(next.mindRootID(of: next.elements[idx].id))
        }
        for rootID in roots { next.layoutMindMap(rootID: rootID) }
        commit(next)
    }

    private func deleteMindBranch(_ node: WhiteboardElement) {
        selection = [node.id]
        removeSelection()
    }

    private enum Arrangement { case left, top, distribute, width, height, size, grid }

    private func arrange(_ mode: Arrangement) {
        let items = selected.filter { $0.canResize && $0.kind != .lane && $0.kind != .section }
        guard items.count >= 2 else { return }
        let layout = items.reduce(CGRect.null) { $0.union($1.bounds) }
        let width = items.map(\.bounds.width).max() ?? 0
        let height = items.map(\.bounds.height).max() ?? 0
        let sorted = items.sorted { $0.bounds.minX < $1.bounds.minX }
        let gap = (layout.width - items.reduce(0) { $0 + $1.bounds.width }) / CGFloat(items.count - 1)
        let columns = Int(ceil(sqrt(Double(items.count))))
        var next = board
        var x = layout.minX
        for (offset, item) in sorted.enumerated() {
            guard let index = next.elements.firstIndex(where: { $0.id == item.id }) else { continue }
            var bounds = item.bounds
            switch mode {
            case .left: bounds.origin.x = layout.minX
            case .top: bounds.origin.y = layout.minY
            case .distribute: bounds.origin.x = x; x += bounds.width + max(0, gap)
            case .width: bounds.size.width = width
            case .height: bounds.size.height = height
            case .size: bounds.size = CGSize(width: width, height: height)
            case .grid:
                bounds.origin.x = layout.minX + CGFloat(offset % columns) * (width + 24)
                bounds.origin.y = layout.minY + CGFloat(offset / columns) * (height + 24)
            }
            next.elements[index].resize(to: bounds)
        }
        commit(next)
    }

    private var selectionBoard: Whiteboard {
        let ids = movableIDs(in: selection, includingSections: true).union(selection)
        return Whiteboard(elements: board.drawingOrder.filter { ids.contains($0.id) }, settings: board.settings)
    }

    private static let boardClipboardType = NSPasteboard.PasteboardType("com.noteflow.whiteboard-elements")

    private func copySelection() {
        guard !selection.isEmpty, let data = try? JSONEncoder().encode(selectionBoard) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(data, forType: Self.boardClipboardType)
        if let image = selectionBoard.previewPNG() { NSPasteboard.general.setData(image, forType: .png) }
    }

    private func copySelectionImage() {
        if !selection.isEmpty { selectionBoard.copyImage() }
    }

    private func remap(_ elements: [WhiteboardElement], offset: CGSize) -> [WhiteboardElement] {
        let ids = Dictionary(elements.map { ($0.id, UUID()) }, uniquingKeysWith: { first, _ in first })
        let groups = Dictionary(elements.compactMap { $0.group }.map { ($0, UUID()) }, uniquingKeysWith: { first, _ in first })
        return elements.compactMap { item in
            guard let id = ids[item.id] else { return nil }
            var copy = item
            copy.id = id
            copy.startAttachment = item.startAttachment.flatMap { ids[$0] }
            copy.endAttachment = item.endAttachment.flatMap { ids[$0] }
            copy.mindParentID = item.mindParentID.flatMap { ids[$0] }
            copy.group = item.group.flatMap { groups[$0] }
            copy.move(by: offset)
            return copy
        }
    }

    private func duplicateSelection() {
        if !selection.isEmpty { add(remap(selectionBoard.elements, offset: CGSize(width: 24, height: 24))) }
    }

    private func paste() {
        let clipboard = NSPasteboard.general
        if let data = clipboard.data(forType: Self.boardClipboardType),
           let pasted = try? JSONDecoder().decode(Whiteboard.self, from: data) {
            insert(pasted, at: center)
        } else if let image = NSImage(pasteboard: clipboard) {
            addImage(image, at: center)
        } else if let string = clipboard.string(forType: .string), !string.isEmpty {
            let clean = string.trimmingCharacters(in: .whitespacesAndNewlines)
            if (clean.hasPrefix("<mxfile") || clean.hasPrefix("<mxGraphModel") || clean.hasPrefix("<?xml")),
               let imported = try? Whiteboard.importDrawIO(Data(clean.utf8)) {
                insert(imported, at: center)
                return
            }
            var element = WhiteboardElement(kind: .text, ink: .graphite, points: [], text: string)
            element.resize(to: CGRect(origin: center, size: CGSize(width: 240, height: 110)))
            add([element])
        }
    }

    private func insert(_ incoming: Whiteboard, at point: CGPoint) {
        let bounds = incoming.bounds
        guard !bounds.isNull else { return }
        add(remap(incoming.elements, offset: CGSize(width: point.x - bounds.midX, height: point.y - bounds.midY)))
    }

    private func openImporter(_ kind: ImportType) {
        importType = kind
        insertAt = center
        importerOpen = true
    }

    private func loadFile(_ url: URL, kind: ImportType, at point: CGPoint) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            switch kind {
            case .image:
                guard let image = NSImage(data: data) else { throw StorageLocationError("请选择有效的图片文件。") }
                addImage(image, at: point)
            case .board:
                let imported = url.pathExtension.lowercased() == "json"
                    ? try JSONDecoder().decode(Whiteboard.self, from: data)
                    : try Whiteboard.importDrawIO(data)
                insert(imported, at: point)
            }
        } catch { self.error = error.localizedDescription }
    }

    private func addImage(_ source: NSImage, at point: CGPoint) {
        guard source.size.width > 0, source.size.height > 0 else { return }
        let scale = min(1, 1600 / max(source.size.width, source.size.height))
        let size = CGSize(width: source.size.width * scale, height: source.size.height * scale)
        let image = NSImage(size: size, flipped: false) { bounds in
            source.draw(in: bounds)
            return true
        }
        guard let data = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data),
              let png = bitmap.representation(using: .png, properties: [:]) else { return }
        let ratio = min(1, 340 / max(size.width, size.height))
        var element = WhiteboardElement(kind: .image, ink: .graphite, points: [], image: png)
        element.resize(to: CGRect(origin: point, size: CGSize(width: size.width * ratio, height: size.height * ratio)))
        add([element])
    }

    private func exportBoard() {
        let save = NSSavePanel()
        save.allowedContentTypes = [.json]
        save.nameFieldStringValue = "白板.json"
        guard save.runModal() == .OK, let url = save.url else { return }
        do { try JSONEncoder().encode(board).write(to: url, options: .atomic) }
        catch { self.error = error.localizedDescription }
    }

    @ViewBuilder private func panelContent(_ active: Panel) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            switch active {
            case .templates: templatePanel
            case .find: findPanel
            case .comments: commentPanel
            case .export: exportPanel
            case .crop: cropPanel
            case .lanes: lanesPanel
            case .customColor:
                ColorPicker(editingFill ? "填充颜色" : "线条颜色", selection: $customColor)
                Button("应用") {
                    if let color = NSColor(customColor).usingColorSpace(.sRGB) {
                        let value = [color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent].map(Double.init)
                        updateSelected {
                            if editingFill { $0.overrideFill = value; $0.fillOpacity = 1 }
                            else { $0.overrideRGBA = value }
                        }
                    }
                    panel = nil
                }
            case .translate:
                if #available(macOS 15, *) {
                    WhiteboardTranslation(items: selection.isEmpty ? board.elements : selected) { translated in
                        var next = board
                        for index in next.elements.indices {
                            let item = next.elements[index]
                            if item.locked != true, let result = translated[item.id], result.source == item.text {
                                next.elements[index].text = result.target
                            }
                        }
                        commit(next)
                        panel = nil
                    }
                }
            case .link:
                TextField("输入网页链接", text: $linkDraft)
                Button("应用") {
                    let input = linkDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    if input.isEmpty {
                        updateSelected { $0.link = nil }
                    } else {
                        guard let url = URL(string: input), url.host != nil,
                              ["https", "http"].contains(url.scheme?.lowercased() ?? "") else {
                            panel = nil
                            error = "请输入有效的 HTTP 或 HTTPS 链接。"
                            return
                        }
                        updateSelected { $0.link = url.absoluteString }
                    }
                    panel = nil
                }
            case .insertCode:
                Text("PlantUML 文本绘图").font(.headline)
                Text("支持活动流程中的动作和顺序连线。").font(.caption).foregroundStyle(.secondary)
                TextEditor(text: $code).font(.system(.body, design: .monospaced)).frame(height: 136)
                Button("插入") {
                    do {
                        insert(try Whiteboard.importPlantUML(code), at: center)
                        panel = nil
                    } catch { self.error = error.localizedDescription; panel = nil }
                }.disabled(code.isEmpty)
            }
        }
        .padding(14)
        .frame(width: active == .templates ? 480 : 325)
        .onDisappear { focus &+= 1 }
    }

    private var cropPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("修剪图片").font(.headline)
            if let image = single?.image.flatMap(NSImage.init(data:)) {
                GeometryReader { proxy in
                    let scale = min(proxy.size.width / image.size.width, proxy.size.height / image.size.height)
                    let width = image.size.width * scale
                    let height = image.size.height * scale
                    ZStack(alignment: .topLeading) {
                        Image(nsImage: image).resizable().frame(width: width, height: height).opacity(0.42)
                        Image(nsImage: image).resizable().frame(width: width, height: height)
                            .mask(alignment: .topLeading) {
                                Rectangle().frame(width: width * (1 - crop[0] - crop[1]),
                                                  height: height * (1 - crop[2] - crop[3]))
                                    .offset(x: width * crop[0], y: height * crop[2])
                            }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(height: 135)
            }
            ForEach(Array(["左", "右", "上", "下"].enumerated()), id: \.offset) { index, name in
                Slider(value: $crop[index], in: 0...0.45) { Text(name) }
            }
            Button("应用修剪", action: cropImage)
        }
    }

    private func cropImage() {
        guard let item = single, let data = item.image, let source = NSBitmapImageRep(data: data),
              let image = source.cgImage else { return }
        let width = CGFloat(image.width), height = CGFloat(image.height)
        let clip = CGRect(x: width * crop[0], y: height * crop[2],
                          width: width * (1 - crop[0] - crop[1]), height: height * (1 - crop[2] - crop[3]))
        guard let cropped = image.cropping(to: clip.integral),
              let png = NSBitmapImageRep(cgImage: cropped).representation(using: .png, properties: [:]) else { return }
        updateSelected {
            $0.image = png
            var bounds = item.bounds
            bounds.size = CGSize(width: bounds.width * clip.width / width, height: bounds.height * clip.height / height)
            $0.resize(to: bounds)
        }
        panel = nil
    }

    private var lanesPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("编辑泳道").font(.headline)
            ScrollView {
                ForEach(laneDraft.indices, id: \.self) { index in
                    HStack {
                        TextField("泳道名称", text: $laneDraft[index])
                        Button { laneDraft.swapAt(index, index - 1) } label: { Image(systemName: "arrow.up") }
                            .disabled(index == 0).accessibilityLabel("上移")
                        Button { laneDraft.remove(at: index) } label: { Image(systemName: "minus.circle") }
                            .disabled(laneDraft.count < 2).accessibilityLabel("删除泳道")
                    }
                }
            }
            .frame(maxHeight: 200)
            HStack {
                Button("添加泳道") { laneDraft.append("阶段 \(laneDraft.count + 1)") }.disabled(laneDraft.count >= 20)
                Spacer()
                Button("应用") { updateSelected { $0.laneLabels = laneDraft }; panel = nil }
            }
        }
    }

    private var templates: [SavedTemplate] {
        (try? JSONDecoder().decode([SavedTemplate].self, from: templateData)) ?? []
    }

    private var templatePanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("模板库").font(.headline)
                Spacer()
                Button("导入共享模板…") { panel = nil; openImporter(.board) }
            }
            TextField("搜索模板", text: $templateQuery)
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ForEach(Whiteboard.Template.allCases.filter { matchesTemplate($0.name) }) { template in
                        templateCard(template.board, title: template.name)
                    }
                    ForEach(templates.filter { matchesTemplate($0.title) }) { template in
                        templateCard(template.board, title: template.title)
                            .contextMenu {
                                Button("移除本地模板", systemImage: "trash", role: .destructive) {
                                    writeTemplates(templates.filter { $0.id != template.id })
                                }
                            }
                    }
                }
            }
            .frame(minHeight: 240, maxHeight: 345)
            HStack {
                TextField("将当前白板存为模板", text: $templateName)
                Button("保存模板") {
                    let name = templateName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !name.isEmpty, !board.elements.isEmpty else { return }
                    writeTemplates(templates + [SavedTemplate(title: name, board: Whiteboard(elements: board.elements, settings: board.settings))])
                    templateName = ""
                }
                .disabled(board.elements.isEmpty || templateName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private func matchesTemplate(_ title: String) -> Bool {
        let query = templateQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty || title.localizedCaseInsensitiveContains(query)
    }

    private func writeTemplates(_ templates: [SavedTemplate]) {
        do { templateData = try JSONEncoder().encode(templates) }
        catch { panel = nil; self.error = error.localizedDescription }
    }

    private func templateCard(_ template: Whiteboard, title: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            WhiteboardArtwork(board: template).frame(height: 92)
                .clipShape(.rect(cornerRadius: 6))
            HStack {
                Text(title).font(.caption).lineLimit(1)
                Spacer()
                Button("使用") { insert(template, at: center); fit(); panel = nil }
            }
        }
    }

    private var hits: [WhiteboardElement] {
        guard !query.isEmpty else { return [] }
        return board.elements.filter { $0.kind.textEditable && $0.text.localizedCaseInsensitiveContains(query) }
    }

    private var findPanel: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("查找和替换").font(.headline)
            TextField("查找文字", text: $query).onSubmit(findNext)
            TextField("替换为", text: $replacement)
            HStack {
                Text("\(hits.count) 个对象").foregroundStyle(.secondary)
                Spacer()
                Button("下一个", action: findNext).disabled(hits.isEmpty)
                Button("替换") { replaceText(all: false) }.disabled(hits.isEmpty)
                Button("全部替换") { replaceText(all: true) }.disabled(hits.isEmpty)
            }
        }
    }

    private func findNext() {
        let matches = hits
        guard !matches.isEmpty else { return }
        let current = matches.firstIndex { selection.contains($0.id) }
        let match = matches[current.map { ($0 + 1) % matches.count } ?? 0]
        selection = [match.id]
        fit(match.visualBounds)
    }

    private func replaceText(all: Bool) {
        if !all, !hits.contains(where: { selection.contains($0.id) }) { findNext() }
        let ids = Set(hits.filter { all || selection.contains($0.id) }.map(\.id))
        var next = board
        for index in next.elements.indices where ids.contains(next.elements[index].id) && next.elements[index].locked != true {
            if all { next.elements[index].text = next.elements[index].text.replacingOccurrences(of: query, with: replacement, options: .caseInsensitive) }
            else if let range = next.elements[index].text.range(of: query, options: .caseInsensitive) {
                next.elements[index].text.replaceSubrange(range, with: replacement)
            }
        }
        commit(next)
    }

    private var commentPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(single == nil ? "白板批注" : "对象批注").font(.headline)
            let comments = (board.comments ?? []).filter { single == nil || $0.element == single?.id }
            if !comments.isEmpty {
                ScrollView {
                    ForEach(comments) { comment in
                        HStack {
                            Text(comment.text)
                            Spacer()
                            Button("删除") {
                                var next = board
                                next.comments?.removeAll { $0.id == comment.id }
                                commit(next)
                            }.buttonStyle(.plain).foregroundStyle(.secondary)
                        }
                    }
                }.frame(maxHeight: 150)
            }
            TextField("添加本地批注", text: $commentText).onSubmit(addComment)
            Button("添加", action: addComment).disabled(commentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func addComment() {
        let value = commentText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        var next = board
        var comments = board.comments ?? []
        comments.append(Whiteboard.Comment(element: single?.id, text: value))
        next.comments = comments
        commentText = ""
        commit(next)
    }

    private var exportPanel: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("导出画板").font(.headline)
            Picker("格式", selection: $exportPDF) {
                Text("PNG").tag(false)
                Text("PDF").tag(true)
            }.pickerStyle(.segmented)
            if !exportPDF {
                Picker("尺寸", selection: $exportScale) {
                    Text("小").tag(CGFloat(1))
                    Text("中").tag(CGFloat(2))
                    Text("大").tag(CGFloat(3))
                }
            }
            Toggle("透明背景", isOn: $transparent)
            HStack {
                Spacer()
                Button("保存…") {
                    panel = nil
                    do { try board.exportPicture(pdf: exportPDF, scale: exportScale, transparent: transparent) }
                    catch { self.error = error.localizedDescription }
                }
            }
        }
    }
}

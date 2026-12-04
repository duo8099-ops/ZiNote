import SwiftUI
import AppKit

/// 白板内嵌思维导图的顶部悬浮可拖拽、可折叠迷你工具栏（打字时自动收起为静默胶囊）。
struct WhiteboardMindMapBar: View {
    let activeNode: WhiteboardElement?
    let hasChildren: Bool
    let isCollapsed: Bool
    let isRoot: Bool
    let hasBoundary: Bool
    let hasSummary: Bool
    let currentLineStyle: WhiteboardElement.MindLineStyle
    let dimmed: Bool
    let isTyping: Bool
    @Binding var manuallyFolded: Bool
    @Binding var offset: CGSize
    let viewport: CGSize

    let onAddChild: () -> Void
    let onAddSibling: () -> Void
    let onToggleCollapse: () -> Void
    let onAddRelation: () -> Void
    let onToggleSummary: () -> Void
    let onToggleBoundary: () -> Void
    let onApplySkinDefault: () -> Void
    let onApplyPresetColor: (WhiteboardElement.Ink) -> Void
    let onSetLineStyle: (WhiteboardElement.MindLineStyle) -> Void
    let onRelayout: () -> Void
    let onExpandAll: () -> Void
    let onCollapseLevel1: () -> Void
    let onDeleteBranch: () -> Void

    @State private var dragStartOffset: CGSize?
    @State private var hoverChild = false
    @State private var hoverSibling = false
    @State private var hoverCollapse = false
    @State private var hoverRelation = false
    @State private var hoverSummary = false
    @State private var hoverBoundary = false
    @State private var hoverFold = false
    @State private var hoverCapsule = false
    @State private var hoverGrip = false
    @State private var hoverStyle = false
    @State private var hoverMore = false
    @State private var forceExpandWhileTyping = false

    @ObservedObject private var skins = SkinStore.shared
    private var colors: SkinColors { skins.current.colors }
    private var isFolded: Bool {
        if isTyping && !forceExpandWhileTyping { return true }
        return manuallyFolded
    }

    var body: some View {
        let baseX = viewport.width / 2
        let baseY: CGFloat = 28
        let halfW: CGFloat = isFolded ? 35 : 300
        let clampedX = min(max(halfW + 16, baseX + offset.width), max(halfW + 16, viewport.width - halfW - 16))
        let clampedY = min(max(26, baseY + offset.height), max(26, viewport.height - 32))

        Group {
            if isFolded {
                foldedCapsule
            } else {
                expandedBar
            }
        }
        .opacity(dimmed && !isTyping ? 0.72 : 1)
        .animation(.easeOut(duration: 0.16), value: isFolded)
        .animation(.easeOut(duration: 0.15), value: dimmed)
        .position(x: clampedX, y: clampedY)
        .onChange(of: isTyping) { _, typing in
            if !typing { forceExpandWhileTyping = false }
        }
    }

    private var dragGrip: some View {
        HStack(spacing: 2) {
            VStack(spacing: 2.5) {
                Circle().frame(width: 2.3, height: 2.3)
                Circle().frame(width: 2.3, height: 2.3)
                Circle().frame(width: 2.3, height: 2.3)
            }
            VStack(spacing: 2.5) {
                Circle().frame(width: 2.3, height: 2.3)
                Circle().frame(width: 2.3, height: 2.3)
                Circle().frame(width: 2.3, height: 2.3)
            }
        }
        .foregroundStyle(hoverGrip ? colors.ink2.color : colors.ink3.color.opacity(0.65))
        .frame(width: 18, height: 26)
        .contentShape(Rectangle())
        .onHover { inside in
            hoverGrip = inside
            if inside { NSCursor.openHand.push() } else { NSCursor.pop() }
        }
        .gesture(
            DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .onChanged { value in
                    if dragStartOffset == nil { dragStartOffset = offset }
                    let base = dragStartOffset ?? .zero
                    offset = CGSize(width: base.width + value.translation.width,
                                    height: base.height + value.translation.height)
                }
                .onEnded { _ in
                    dragStartOffset = nil
                }
        )
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                withAnimation(.easeOut(duration: 0.18)) { offset = .zero }
            }
        )
        .help("拖动调整位置（双击回到顶部居中）")
        .accessibilityLabel("拖动脑图工具栏位置")
    }

    private var foldedCapsule: some View {
        HStack(spacing: 6) {
            dragGrip
            Button {
                if isTyping {
                    forceExpandWhileTyping = true
                } else {
                    manuallyFolded = false
                }
            } label: {
                HStack(spacing: 6) {
                    WorkspaceGlyph.mindMap.icon(18)
                        .foregroundStyle(colors.accent.color)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(colors.ink3.color)
                }
                .padding(.trailing, 8)
                .frame(height: 28)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .onHover { hoverCapsule = $0 }
            .help("展开脑图工具栏")
            .accessibilityLabel("展开脑图工具栏")
        }
        .padding(.leading, 6)
        .padding(.trailing, 4)
        .frame(height: 32)
        .background(hoverCapsule ? colors.raised.color : colors.canvas.color, in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(colors.separatorStrong.color.opacity(0.85), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .shadow(color: Theme.metrics.panelShadow.color.opacity(0.85), radius: 12, y: 4)
    }

    private var expandedBar: some View {
        let disabledNode = activeNode == nil
        return HStack(spacing: 3) {
            dragGrip

            // 子主题 Tab（悬停高对比反转：文字与 Tab 徽章统一切换为 accentInk）
            Button(action: onAddChild) {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.turn.down.right")
                        .font(.system(size: 11, weight: .semibold))
                    Text("子主题")
                        .font(.system(size: 12, weight: .semibold))
                    Text("Tab")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(
                            hoverChild ? colors.accentInk.opacity(0.18) : colors.accent.color.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 4, style: .continuous)
                        )
                }
                .foregroundStyle(hoverChild ? colors.accentInk : colors.accent.color)
                .padding(.horizontal, 9)
                .frame(height: 28)
                .background(hoverChild ? colors.accent.color : colors.accentSoft.color,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(disabledNode)
            .onHover { hoverChild = $0 && !disabledNode }
            .help("添加子主题（Tab）")
            .accessibilityLabel("添加子主题")

            // 同级 ↵
            barButton(
                icon: "rectangle.stack.badge.plus",
                title: "同级",
                shortcut: "↵",
                active: false,
                hovered: $hoverSibling,
                disabled: disabledNode || isRoot,
                helpText: isRoot ? "中心主题不可添加同级" : "添加同级主题（回车）",
                action: onAddSibling
            )

            // 折叠 / 展开分支
            Button(action: onToggleCollapse) {
                Image(systemName: isCollapsed ? "plus.circle" : "minus.circle")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(isCollapsed ? colors.accent.color : colors.ink2.color)
                    .frame(width: 28, height: 28)
                    .background(hoverCollapse ? colors.raised.color : isCollapsed ? colors.accentSoft.color : .clear,
                                in: RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(disabledNode || !hasChildren)
            .opacity(disabledNode || !hasChildren ? 0.4 : 1)
            .onHover { hoverCollapse = $0 && !disabledNode && hasChildren }
            .help(isCollapsed ? "展开子分支" : "折叠子分支")
            .accessibilityLabel(isCollapsed ? "展开子分支" : "折叠子分支")

            divider

            // 联系
            barButton(
                icon: "arrow.uturn.right",
                title: "联系",
                shortcut: nil,
                active: false,
                hovered: $hoverRelation,
                disabled: disabledNode,
                helpText: "添加分支间联系曲线",
                action: onAddRelation
            )

            // 概要
            barButton(
                icon: "curlybraces",
                title: "概要",
                shortcut: nil,
                active: hasSummary,
                hovered: $hoverSummary,
                disabled: disabledNode,
                helpText: hasSummary ? "移除概要括号" : "为当前分支添加概要括号",
                action: onToggleSummary
            )

            // 外框
            barButton(
                icon: "square.dashed",
                title: "外框",
                shortcut: nil,
                active: hasBoundary,
                hovered: $hoverBoundary,
                disabled: disabledNode,
                helpText: hasBoundary ? "移除外框" : "为当前分支添加虚线外框",
                action: onToggleBoundary
            )

            divider

            // 样式 ▾
            PrismMenuButton(edge: .bottom, alignTrailing: true, entries: {
                var items: [PrismMenuEntry] = [
                    .item(title: "跟随皮肤主题色", symbol: "sparkles", swatch: colors.accent.nsColor(),
                          checked: activeNode?.overrideFill == nil && activeNode?.appearance == nil) {
                        onApplySkinDefault()
                    },
                    .divider
                ]
                items += WhiteboardElement.Ink.allCases.map { preset in
                    .item(title: preset.name, swatch: preset.nsColor,
                          checked: activeNode?.appearance == preset && activeNode?.overrideFill == nil) {
                        onApplyPresetColor(preset)
                    }
                }
                items.append(.divider)
                items += WhiteboardElement.MindLineStyle.allCases.map { style in
                    let icon: String = switch style {
                    case .curve: "point.topleft.down.to.point.bottomright.curvepath"
                    case .elbow: "arrow.turn.down.right"
                    case .straight: "line.diagonal"
                    }
                    return .item(title: "连线：\(style.title)", symbol: icon, checked: currentLineStyle == style) {
                        onSetLineStyle(style)
                    }
                }
                return items
            }) {
                HStack(spacing: 4) {
                    Circle()
                        .fill(activeNode?.appearance?.color ?? colors.accent.color)
                        .frame(width: 11, height: 11)
                        .overlay { Circle().strokeBorder(colors.separatorStrong.color, lineWidth: 0.75) }
                    Text("样式")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(colors.ink.color)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(colors.ink3.color)
                }
                .padding(.horizontal, 7)
                .frame(height: 28)
                .background(hoverStyle ? colors.raised.color : .clear,
                            in: RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous))
            }
            .onHover { hoverStyle = $0 && !disabledNode }
            .disabled(disabledNode)
            .help("节点配色与分支线型")
            .accessibilityLabel("脑图样式")

            // ⋯ 更多脑图操作
            PrismMenuButton(edge: .bottom, alignTrailing: true, entries: {
                [
                    .item(title: "展开全部节点", symbol: "arrow.up.left.and.arrow.down.right", action: onExpandAll),
                    .item(title: "折叠全部一级分支", symbol: "arrow.down.right.and.arrow.up.left", action: onCollapseLevel1),
                    .item(title: "一键整理布局", symbol: "wand.and.stars", action: onRelayout),
                    .divider,
                    .item(title: "删除当前分支", symbol: "trash", destructive: true, enabled: !disabledNode, action: onDeleteBranch)
                ]
            }) {
                WorkspaceGlyph.more.icon(14.5)
                    .foregroundStyle(hoverMore ? colors.ink.color : colors.ink2.color)
                    .frame(width: 28, height: 28)
                    .background(hoverMore ? colors.raised.color : .clear,
                                in: RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous))
            }
            .onHover { hoverMore = $0 }
            .help("更多脑图操作")
            .accessibilityLabel("更多脑图操作")

            divider

            // 手动收起按钮 ︿
            Button {
                manuallyFolded = true
                forceExpandWhileTyping = false
            } label: {
                Image(systemName: "chevron.up")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(hoverFold ? colors.ink.color : colors.ink3.color)
                    .frame(width: 26, height: 28)
                    .background(hoverFold ? colors.raised.color : .clear,
                                in: RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { hoverFold = $0 }
            .help("收起脑图工具栏")
            .accessibilityLabel("收起脑图工具栏")
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(colors.canvas.color, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(colors.separatorStrong.color.opacity(0.85), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .shadow(color: Theme.metrics.panelShadow.color, radius: 16, y: 6)
    }

    private var divider: some View {
        Rectangle()
            .fill(colors.hairline.color)
            .frame(width: 1, height: 16)
            .padding(.horizontal, 2)
    }

    private func barButton(icon: String, title: String, shortcut: String?, active: Bool,
                           hovered: Binding<Bool>, disabled: Bool, helpText: String,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: .medium))
                Text(title)
                    .font(.system(size: 12, weight: active ? .semibold : .medium))
                if let shortcut {
                    Text(shortcut)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(colors.ink3.color)
                }
            }
            .foregroundStyle(active ? colors.accent.color : colors.ink.color)
            .padding(.horizontal, 7)
            .frame(height: 28)
            .background(active ? colors.accentSoft.color : hovered.wrappedValue ? colors.raised.color : .clear,
                        in: RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
        .onHover { hovered.wrappedValue = $0 && !disabled }
        .help(helpText)
        .accessibilityLabel(title)
    }
}

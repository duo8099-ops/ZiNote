import SwiftUI

struct PageBreadcrumb: View {
    @ObservedObject private var skins = SkinStore.shared
    let locationName: String
    let parents: [Note]
    let current: String
    let openLocation: () -> Void
    let open: (UUID) -> Void

    var body: some View {
        let colors = skins.current.colors
        let itemShape = RoundedRectangle(cornerRadius: SkinMetrics.Radius.xs, style: .continuous)
        HStack(spacing: 3) {
            Button(action: openLocation) {
                Text(locationName)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 3)
                    .contentShape(itemShape)
            }
            .buttonStyle(SkinActionStyle(shape: AnyShape(itemShape)))
            .foregroundStyle(colors.ink3.color)
            .help("在侧栏显示「\(locationName)」")
            .accessibilityIdentifier("page-breadcrumb-location")
            ForEach(parents) { parent in
                separator
                Button { open(parent.id) } label: {
                    Text(parent.name)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 3)
                        .contentShape(itemShape)
                }
                .buttonStyle(SkinActionStyle(shape: AnyShape(itemShape)))
                .foregroundStyle(colors.accent.color)
                .help("返回「\(parent.name)」")
                .accessibilityIdentifier("page-breadcrumb-\(parent.id.uuidString)")
            }
            separator
            Text(current)
                .foregroundStyle(colors.ink.color)
                .padding(.leading, 3)
                .layoutPriority(1)
        }
        .font(.system(size: 13, weight: .semibold))
        .lineLimit(1)
    }

    private var separator: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 8.5, weight: .semibold))
            .foregroundStyle(skins.current.colors.ink3.color.opacity(0.65))
            .accessibilityHidden(true)
    }
}

/// 与文档标题同排的页面操作。
struct PageTitleActions: View {
    @ObservedObject private var skins = SkinStore.shared
    let parentName: String
    let onBack: () -> Void

    var body: some View {
        Button(action: onBack) {
            Image(systemName: "arrow.left")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(skins.current.colors.ink2.color)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous))))
        .accessibilityLabel("返回父页面")
        .help("返回「\(parentName)」")
    }
}

struct PageMoreMenu: View {
    @ObservedObject private var skins = SkinStore.shared
    let entries: () -> [PrismMenuEntry]
    @State private var hovered = false

    var body: some View {
        let colors = skins.current.colors
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        PrismMenuButton(edge: .bottom, alignTrailing: true, entries: entries) {
            WorkspaceGlyph.more.icon(16)
                .foregroundStyle(hovered ? colors.ink.color : colors.ink2.color)
                .frame(width: 28, height: 28)
                .background(hovered ? colors.raised.color : .clear, in: shape)
                .contentShape(shape)
        }
        .onHover { hovered = $0 }
        .help("页面操作")
        .accessibilityLabel("页面操作")
    }
}

/// 没有选中页面时的起始页。
struct WorkspaceEmptyState: View {
    @ObservedObject private var skins = SkinStore.shared
    @Environment(\.colorScheme) private var colorScheme
    var sidebarVisible = true
    var toggleSidebar: (() -> Void)? = nil
    let create: () -> Void
    let importAction: () -> Void

    var body: some View {
        let colors = skins.current.colors
        let useSheet = skins.current.insetWorkspace
        let shape = RoundedRectangle(cornerRadius: useSheet ? 12 : 0, style: .continuous)
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if !sidebarVisible, let toggleSidebar {
                    Button(action: toggleSidebar) {
                        WorkspaceGlyph.sidebar.icon(15)
                            .foregroundStyle(colors.ink2.color)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous))))
                    .help("显示侧边栏")
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, sidebarVisible ? 18 : 78)
            .padding(.trailing, 16)
            .frame(height: 48)
            .background(WindowDragArea())
            Spacer(minLength: 20)
            VStack(spacing: 0) {
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(colors.accentSoft.color)
                        .frame(width: 64, height: 64)
                        .overlay {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(colors.accent.color.opacity(0.22), lineWidth: 1)
                        }
                    WorkspaceGlyph.page.icon(26)
                        .foregroundStyle(colors.accent.color)
                }
                .padding(.bottom, 18)

                Text("开始你的第一篇页面")
                    .font(.system(size: 23, weight: .bold))
                    .foregroundStyle(colors.ink.color)
                    .padding(.bottom, 7)

                Text("笔记以 Markdown 保存在本地，随时可以带走。")
                    .font(.system(size: 13))
                    .foregroundStyle(colors.ink2.color)
                    .padding(.bottom, 22)

                HStack(spacing: 10) {
                    Button(action: create) {
                        Label("新建页面", systemImage: "plus")
                    }
                    .buttonStyle(PrismButtonStyle(prominent: true, height: 34, horizontalPadding: 16))
                    .keyboardShortcut(.defaultAction)

                    Button(action: importAction) {
                        Label("导入 Markdown…", systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(PrismButtonStyle(prominent: false, height: 34, horizontalPadding: 14))
                }
            }
            Spacer(minLength: 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            shape.fill(colors.canvas.color)
                .shadow(color: useSheet ? skins.current.metrics.panelShadow.color.opacity(0.28) : .clear, radius: 10, y: 2)
                .overlay { shape.strokeBorder(colors.hairline.color, lineWidth: 1).allowsHitTesting(false) }
        }
        .clipShape(shape)
        .padding(.top, useSheet ? 8 : 0)
        .padding(.leading, useSheet && !sidebarVisible ? 8 : 0)
        .padding(.trailing, useSheet ? 8 : 0)
        .padding(.bottom, useSheet ? 8 : 0)
        .background(colors.windowBg.color)
    }
}

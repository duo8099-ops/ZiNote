import SwiftUI

/// 左侧边栏专属 Quiet-Line 16×16 线性图标系（统一 1.45pt 圆头圆角光学线宽，仅作用于左侧导航栏）。
enum SidebarGlyph {
    case notes, todo, calendar, sidebar
    case favorites, pages, localFiles
    case page, pageActive, folder, tag, hash
    case search, plus, more, settings
    case chevronDown, chevronRight
    case outlineExpand, outlineCollapse

    @MainActor @ViewBuilder func icon(_ size: CGFloat = 16) -> some View {
        SidebarGlyphView(glyph: self, size: size)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

private struct SidebarGlyphView: View {
    let glyph: SidebarGlyph
    let size: CGFloat

    var body: some View {
        let scale = size / 16
        ZStack {
            if let tinted = glyph.tintedFillPath {
                ScaledGlyphPath(base: tinted)
                    .fill(style: FillStyle(eoFill: false, antialiased: true))
                    .opacity(glyph.tintedFillOpacity)
            }
            if let solid = glyph.solidFillPath {
                ScaledGlyphPath(base: solid)
                    .fill(style: FillStyle(eoFill: false, antialiased: true))
            }
            if let secondary = glyph.secondaryStrokePath {
                ScaledGlyphPath(base: secondary)
                    .stroke(
                        style: StrokeStyle(
                            lineWidth: glyph.secondaryStrokeWidth * scale,
                            lineCap: .round,
                            lineJoin: .round
                        )
                    )
                    .opacity(glyph.secondaryStrokeOpacity)
            }
            if let stroke = glyph.strokePath {
                ScaledGlyphPath(base: stroke)
                    .stroke(
                        style: StrokeStyle(
                            lineWidth: glyph.strokeWidth * scale,
                            lineCap: .round,
                            lineJoin: .round
                        )
                    )
            }
        }
    }
}

private struct ScaledGlyphPath: Shape {
    let base: Path

    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let scale = side / 16
        let tx = rect.midX - side / 2
        let ty = rect.midY - side / 2
        let transform = CGAffineTransform(translationX: tx, y: ty).scaledBy(x: scale, y: scale)
        return base.applying(transform)
    }
}

private extension SidebarGlyph {
    var strokeWidth: CGFloat {
        switch self {
        case .plus: 1.55
        case .chevronDown, .chevronRight: 1.5
        case .favorites, .pages, .localFiles, .tag: 1.42
        case .hash: 1.38
        case .page, .folder: 1.4
        default: 1.45
        }
    }

    var secondaryStrokeWidth: CGFloat {
        switch self {
        case .pages: 1.38
        case .localFiles: 1.35
        default: 1.35
        }
    }

    var secondaryStrokeOpacity: Double {
        switch self {
        case .pages: 0.58
        case .localFiles: 0.85
        default: 0.65
        }
    }

    var tintedFillOpacity: Double {
        switch self {
        case .sidebar: 0.16
        default: 0
        }
    }

    var tintedFillPath: Path? {
        switch self {
        case .sidebar:
            return Path(roundedRect: CGRect(x: 2.75, y: 3.5, width: 3.5, height: 9.0),
                        cornerSize: CGSize(width: 1.2, height: 1.2), style: .continuous)
        default:
            return nil
        }
    }

    var solidFillPath: Path? {
        switch self {
        case .calendar:
            return Path(ellipseIn: CGRect(x: 5.75 - 0.85, y: 9.9 - 0.85, width: 1.7, height: 1.7))
        case .localFiles:
            return Path(ellipseIn: CGRect(x: 11.1 - 0.9, y: 11.0 - 0.9, width: 1.8, height: 1.8))
        case .tag:
            return Path(ellipseIn: CGRect(x: 5.75 - 1.05, y: 5.75 - 1.05, width: 2.1, height: 2.1))
        case .more:
            var path = Path()
            let r: CGFloat = 1.08
            for cx in [3.5, 8.0, 12.5] as [CGFloat] {
                path.addEllipse(in: CGRect(x: cx - r, y: 8.0 - r, width: r * 2, height: r * 2))
            }
            return path
        default:
            return nil
        }
    }

    var secondaryStrokePath: Path? {
        var path = Path()
        switch self {
        case .pages:
            // 后层轻叠纸页露出边角（与单页文档图标区分）
            path.move(to: CGPoint(x: 5.6, y: 2.4))
            path.addLine(to: CGPoint(x: 11.1, y: 2.4))
            path.addQuadCurve(to: CGPoint(x: 12.9, y: 4.2), control: CGPoint(x: 12.9, y: 2.4))
            path.addLine(to: CGPoint(x: 12.9, y: 10.6))
            return path
        case .localFiles:
            // 磁盘前舱柔和凹槽线（右侧指示点由 solidFillPath 绘制）
            path.move(to: CGPoint(x: 4.65, y: 11.0))
            path.addLine(to: CGPoint(x: 7.35, y: 11.0))
            return path
        default:
            return nil
        }
    }

    var strokePath: Path? {
        var path = Path()
        switch self {
        case .notes:
            // 圆角书脊笔记本：3 笔成形，与待办/日历轮廓等宽等重
            path.addRoundedRect(in: CGRect(x: 2.75, y: 2.25, width: 10.5, height: 11.5),
                                cornerSize: CGSize(width: 2.25, height: 2.25), style: .continuous)
            path.move(to: CGPoint(x: 5.85, y: 2.4))
            path.addLine(to: CGPoint(x: 5.85, y: 13.6))
            path.move(to: CGPoint(x: 8.35, y: 6.0))
            path.addLine(to: CGPoint(x: 10.75, y: 6.0))
            return path

        case .todo:
            // 单圆角方框 + 居中利落对勾
            path.addRoundedRect(in: CGRect(x: 2.5, y: 2.5, width: 11.0, height: 11.0),
                                cornerSize: CGSize(width: 2.75, height: 2.75), style: .continuous)
            path.move(to: CGPoint(x: 5.5, y: 8.15))
            path.addLine(to: CGPoint(x: 7.25, y: 10.0))
            path.addLine(to: CGPoint(x: 10.7, y: 6.15))
            return path

        case .calendar:
            // 通透均匀线框 + 顶部双微挂耳 + 分隔横线（圆点由 solidFillPath 绘制）
            path.addRoundedRect(in: CGRect(x: 2.25, y: 3.25, width: 11.5, height: 10.25),
                                cornerSize: CGSize(width: 2.25, height: 2.25), style: .continuous)
            path.move(to: CGPoint(x: 5.5, y: 2.0))
            path.addLine(to: CGPoint(x: 5.5, y: 4.25))
            path.move(to: CGPoint(x: 10.5, y: 2.0))
            path.addLine(to: CGPoint(x: 10.5, y: 4.25))
            path.move(to: CGPoint(x: 2.5, y: 6.85))
            path.addLine(to: CGPoint(x: 13.5, y: 6.85))
            return path

        case .sidebar:
            // 圆润窗口框 + 左栏分隔线（左栏 16% 雾填由 tintedFillPath 绘制）
            path.addRoundedRect(in: CGRect(x: 2.0, y: 2.75, width: 12.0, height: 10.5),
                                cornerSize: CGSize(width: 2.25, height: 2.25), style: .continuous)
            path.move(to: CGPoint(x: 6.25, y: 2.9))
            path.addLine(to: CGPoint(x: 6.25, y: 13.1))
            return path

        case .favorites:
            // 柔润光学五角星（11% 同色轻填由 tintedFillPath 绘制）
            return Self.favoritesStarPath()

        case .pages:
            // 双页叠放文档库（后层轻叠由 secondaryStrokePath 绘制，前卡 11% 雾填由 tintedFillPath 绘制）
            path.addRoundedRect(in: CGRect(x: 2.9, y: 4.3, width: 8.3, height: 9.4),
                                cornerSize: CGSize(width: 2.0, height: 2.0), style: .continuous)
            path.move(to: CGPoint(x: 5.15, y: 7.4))
            path.addLine(to: CGPoint(x: 8.95, y: 7.4))
            path.move(to: CGPoint(x: 5.15, y: 10.1))
            path.addLine(to: CGPoint(x: 7.8, y: 10.1))
            return path

        case .localFiles:
            // 本机磁盘/本地目录托盘：圆润斜面外壳 + 前舱分隔线（上盖 11% 雾填 + 前舱槽线与指示点）
            path.addPath(Self.localFilesBodyPath())
            path.move(to: CGPoint(x: 2.4, y: 8.85))
            path.addLine(to: CGPoint(x: 13.6, y: 8.85))
            return path

        case .page, .pageActive:
            // 纯空心轻折角纸面，移除内部密集横线
            path.addPath(Self.pageOutlinePath())
            path.move(to: CGPoint(x: 9.15, y: 2.6))
            path.addLine(to: CGPoint(x: 9.15, y: 4.95))
            path.addQuadCurve(to: CGPoint(x: 9.95, y: 5.75), control: CGPoint(x: 9.15, y: 5.75))
            path.addLine(to: CGPoint(x: 12.35, y: 5.75))
            return path

        case .folder:
            // 一体化流畅圆润文件夹
            path.move(to: CGPoint(x: 2.25, y: 4.85))
            path.addQuadCurve(to: CGPoint(x: 3.7, y: 3.4), control: CGPoint(x: 2.25, y: 3.4))
            path.addLine(to: CGPoint(x: 6.05, y: 3.4))
            path.addCurve(to: CGPoint(x: 7.03, y: 3.86),
                          control1: CGPoint(x: 6.43, y: 3.4),
                          control2: CGPoint(x: 6.79, y: 3.57))
            path.addLine(to: CGPoint(x: 7.68, y: 4.65))
            path.addCurve(to: CGPoint(x: 8.66, y: 5.11),
                          control1: CGPoint(x: 7.92, y: 4.94),
                          control2: CGPoint(x: 8.28, y: 5.11))
            path.addLine(to: CGPoint(x: 12.3, y: 5.11))
            path.addQuadCurve(to: CGPoint(x: 13.75, y: 6.56), control: CGPoint(x: 13.75, y: 5.11))
            path.addLine(to: CGPoint(x: 13.75, y: 11.6))
            path.addQuadCurve(to: CGPoint(x: 12.3, y: 13.05), control: CGPoint(x: 13.75, y: 13.05))
            path.addLine(to: CGPoint(x: 3.7, y: 13.05))
            path.addQuadCurve(to: CGPoint(x: 2.25, y: 11.6), control: CGPoint(x: 2.25, y: 13.05))
            path.closeSubpath()
            return path

        case .tag:
            // 45° 斜切圆润吊牌（11% 同色雾填 + 中心实心圆点）
            return Self.tagOutlinePath()

        case .hash:
            // 子级标签轻井号（避免与一级「标签」吊牌图标重复）
            path.move(to: CGPoint(x: 6.4, y: 3.1))
            path.addLine(to: CGPoint(x: 5.1, y: 12.9))
            path.move(to: CGPoint(x: 10.9, y: 3.1))
            path.addLine(to: CGPoint(x: 9.6, y: 12.9))
            path.move(to: CGPoint(x: 3.3, y: 6.2))
            path.addLine(to: CGPoint(x: 12.9, y: 6.2))
            path.move(to: CGPoint(x: 2.9, y: 9.9))
            path.addLine(to: CGPoint(x: 12.5, y: 9.9))
            return path

        case .search:
            path.addEllipse(in: CGRect(x: 7.2 - 4.45, y: 7.2 - 4.45, width: 8.9, height: 8.9))
            path.move(to: CGPoint(x: 10.55, y: 10.55))
            path.addLine(to: CGPoint(x: 13.4, y: 13.4))
            return path

        case .plus:
            path.move(to: CGPoint(x: 8.0, y: 3.25))
            path.addLine(to: CGPoint(x: 8.0, y: 12.75))
            path.move(to: CGPoint(x: 3.25, y: 8.0))
            path.addLine(to: CGPoint(x: 12.75, y: 8.0))
            return path

        case .more:
            return nil

        case .settings:
            // 极简圆润六边形外圈 + 中心正圆
            let verts: [CGPoint] = [
                CGPoint(x: 8.0, y: 2.1),
                CGPoint(x: 13.1, y: 5.05),
                CGPoint(x: 13.1, y: 10.95),
                CGPoint(x: 8.0, y: 13.9),
                CGPoint(x: 2.9, y: 10.95),
                CGPoint(x: 2.9, y: 5.05)
            ]
            path.move(to: CGPoint(x: 5.45, y: 3.575))
            for i in 0..<verts.count {
                let corner = verts[i]
                let next = verts[(i + 1) % verts.count]
                path.addArc(tangent1End: corner, tangent2End: next, radius: 1.45)
            }
            path.closeSubpath()
            path.addEllipse(in: CGRect(x: 8.0 - 2.05, y: 8.0 - 2.05, width: 4.1, height: 4.1))
            return path

        case .chevronDown:
            path.move(to: CGPoint(x: 4.5, y: 6.25))
            path.addLine(to: CGPoint(x: 8.0, y: 9.75))
            path.addLine(to: CGPoint(x: 11.5, y: 6.25))
            return path

        case .chevronRight:
            path.move(to: CGPoint(x: 6.25, y: 4.5))
            path.addLine(to: CGPoint(x: 9.75, y: 8.0))
            path.addLine(to: CGPoint(x: 6.25, y: 11.5))
            return path

        case .outlineExpand:
            // 竖线 + 向右箭头（|→）：固定展开页面大纲
            path.move(to: CGPoint(x: 3.25, y: 3.25))
            path.addLine(to: CGPoint(x: 3.25, y: 12.75))
            path.move(to: CGPoint(x: 6.5, y: 8.0))
            path.addLine(to: CGPoint(x: 12.75, y: 8.0))
            path.move(to: CGPoint(x: 9.85, y: 5.15))
            path.addLine(to: CGPoint(x: 12.75, y: 8.0))
            path.addLine(to: CGPoint(x: 9.85, y: 10.85))
            return path

        case .outlineCollapse:
            // 竖线 + 向左箭头（|←）：向左收起页面大纲
            path.move(to: CGPoint(x: 3.25, y: 3.25))
            path.addLine(to: CGPoint(x: 3.25, y: 12.75))
            path.move(to: CGPoint(x: 12.75, y: 8.0))
            path.addLine(to: CGPoint(x: 6.5, y: 8.0))
            path.move(to: CGPoint(x: 9.4, y: 5.15))
            path.addLine(to: CGPoint(x: 6.5, y: 8.0))
            path.addLine(to: CGPoint(x: 9.4, y: 10.85))
            return path
        }
    }

    static func favoritesStarPath() -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 8.0, y: 2.25))
        path.addCurve(to: CGPoint(x: 8.74, y: 2.74),
                      control1: CGPoint(x: 8.32, y: 2.25),
                      control2: CGPoint(x: 8.61, y: 2.44))
        path.addLine(to: CGPoint(x: 10.05, y: 5.62))
        path.addLine(to: CGPoint(x: 13.18, y: 5.96))
        path.addCurve(to: CGPoint(x: 13.63, y: 7.33),
                      control1: CGPoint(x: 13.86, y: 6.03),
                      control2: CGPoint(x: 14.14, y: 6.87))
        path.addLine(to: CGPoint(x: 11.29, y: 9.45))
        path.addLine(to: CGPoint(x: 11.93, y: 12.53))
        path.addCurve(to: CGPoint(x: 10.77, y: 13.36),
                      control1: CGPoint(x: 12.07, y: 13.20),
                      control2: CGPoint(x: 11.36, y: 13.71))
        path.addLine(to: CGPoint(x: 8.0, y: 11.74))
        path.addLine(to: CGPoint(x: 5.23, y: 13.36))
        path.addCurve(to: CGPoint(x: 4.07, y: 12.53),
                      control1: CGPoint(x: 4.64, y: 13.71),
                      control2: CGPoint(x: 3.93, y: 13.20))
        path.addLine(to: CGPoint(x: 4.71, y: 9.45))
        path.addLine(to: CGPoint(x: 2.37, y: 7.33))
        path.addCurve(to: CGPoint(x: 2.82, y: 5.96),
                      control1: CGPoint(x: 1.86, y: 6.87),
                      control2: CGPoint(x: 2.14, y: 6.03))
        path.addLine(to: CGPoint(x: 5.95, y: 5.62))
        path.addLine(to: CGPoint(x: 7.26, y: 2.74))
        path.addCurve(to: CGPoint(x: 8.0, y: 2.25),
                      control1: CGPoint(x: 7.39, y: 2.44),
                      control2: CGPoint(x: 7.68, y: 2.25))
        path.closeSubpath()
        return path
    }

    static func localFilesBodyPath() -> Path {
        var path = Path()
        let topLeft = CGPoint(x: 3.45, y: 3.0)
        let topRight = CGPoint(x: 12.55, y: 3.0)
        let midRight = CGPoint(x: 13.75, y: 8.85)
        let botRight = CGPoint(x: 13.75, y: 13.15)
        let botLeft = CGPoint(x: 2.25, y: 13.15)
        let midLeft = CGPoint(x: 2.25, y: 8.85)
        path.move(to: CGPoint(x: 8.0, y: 3.0))
        path.addArc(tangent1End: topRight, tangent2End: midRight, radius: 1.6)
        path.addArc(tangent1End: midRight, tangent2End: botRight, radius: 1.5)
        path.addArc(tangent1End: botRight, tangent2End: botLeft, radius: 1.75)
        path.addArc(tangent1End: botLeft, tangent2End: midLeft, radius: 1.75)
        path.addArc(tangent1End: midLeft, tangent2End: topLeft, radius: 1.5)
        path.addArc(tangent1End: topLeft, tangent2End: topRight, radius: 1.6)
        path.closeSubpath()
        return path
    }

    static func tagOutlinePath() -> Path {
        var path = Path()
        let p1 = CGPoint(x: 2.6, y: 2.6)
        let p2 = CGPoint(x: 8.05, y: 2.6)
        let p3 = CGPoint(x: 13.75, y: 8.3)
        let p4 = CGPoint(x: 8.3, y: 13.75)
        let p5 = CGPoint(x: 2.6, y: 8.05)
        path.move(to: CGPoint(x: 2.6, y: 5.3))
        path.addArc(tangent1End: p1, tangent2End: p2, radius: 1.55)
        path.addArc(tangent1End: p2, tangent2End: p3, radius: 1.45)
        path.addArc(tangent1End: p3, tangent2End: p4, radius: 1.65)
        path.addArc(tangent1End: p4, tangent2End: p5, radius: 1.65)
        path.addArc(tangent1End: p5, tangent2End: p1, radius: 1.45)
        path.closeSubpath()
        return path
    }

    static func pageOutlinePath() -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 4.5, y: 2.5))
        path.addLine(to: CGPoint(x: 9.25, y: 2.5))
        path.addLine(to: CGPoint(x: 12.5, y: 5.75))
        path.addLine(to: CGPoint(x: 12.5, y: 12.25))
        path.addQuadCurve(to: CGPoint(x: 11.25, y: 13.5), control: CGPoint(x: 12.5, y: 13.5))
        path.addLine(to: CGPoint(x: 4.5, y: 13.5))
        path.addQuadCurve(to: CGPoint(x: 3.25, y: 12.25), control: CGPoint(x: 3.25, y: 13.5))
        path.addLine(to: CGPoint(x: 3.25, y: 3.75))
        path.addQuadCurve(to: CGPoint(x: 4.5, y: 2.5), control: CGPoint(x: 3.25, y: 2.5))
        path.closeSubpath()
        return path
    }
}

/// 左侧栏统一一级目录行（收藏 / 页面 / 本地文件 / 标签）：完全一致的 34pt 高度、13.5pt 字号与 15.5pt Quiet-Line 图标。
struct SidebarPrimaryHeader<Trailing: View>: View {
    let title: String
    let glyph: SidebarGlyph
    let expanded: Bool
    let action: () -> Void
    let trailing: (Bool) -> Trailing

    @ObservedObject private var skins = SkinStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    init(_ title: String, glyph: SidebarGlyph, expanded: Bool, action: @escaping () -> Void,
         @ViewBuilder trailing: @escaping (Bool) -> Trailing) {
        self.title = title
        self.glyph = glyph
        self.expanded = expanded
        self.action = action
        self.trailing = trailing
    }

    var body: some View {
        let colors = skins.current.colors
        let shape = RoundedRectangle(cornerRadius: 8.5, style: .continuous)
        HStack(spacing: 4) {
            Button(action: action) {
                HStack(spacing: 9) {
                    glyph.icon(15.5)
                        .foregroundStyle(hovered ? colors.ink.color : colors.ink2.color.opacity(0.84))
                        .frame(width: 16, height: 16)
                    Text(title)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(colors.ink.color.opacity(0.94))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                }
                .frame(height: 33)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue(expanded ? "已展开" : "已折叠")
            .accessibilityAddTraits(.isHeader)

            trailing(hovered)

            Button(action: action) {
                SidebarDisclosure(expanded: expanded, hovered: hovered)
                    .frame(width: 16, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 9)
        .frame(height: 33)
        .background(shape.fill(hovered ? colors.ink.color.opacity(0.045) : .clear))
        .contentShape(shape)
        .onHover { hovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.13), value: hovered)
    }
}

extension SidebarPrimaryHeader where Trailing == EmptyView {
    init(_ title: String, glyph: SidebarGlyph, expanded: Bool, action: @escaping () -> Void) {
        self.init(title, glyph: glyph, expanded: expanded, action: action) { _ in EmptyView() }
    }
}

/// 左侧栏统一子级缩进容器（统一 11pt 层级步进，无纵向参考线）。
struct SidebarChildrenContainer<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            content()
        }
        .padding(.leading, 11)
    }
}

/// 左侧栏统一折叠箭头。
struct SidebarDisclosure: View {
    let expanded: Bool
    var hovered: Bool = false
    @ObservedObject private var skins = SkinStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        SidebarGlyph.chevronDown.icon(12)
            .rotationEffect(.degrees(expanded ? 0 : -90))
            .foregroundStyle(skins.current.colors.ink3.color.opacity(hovered ? 0.92 : 0.72))
            .frame(width: 14, alignment: .center)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: expanded)
            .accessibilityHidden(true)
    }
}

/// 左侧栏统一空态提示行（位于子级缩进容器内，文字左缘与一级标题文字严格垂直对齐于 x = 34pt）。
struct SidebarEmptyRow: View {
    let text: String
    var action: (() -> Void)? = nil
    @ObservedObject private var skins = SkinStore.shared
    @State private var hovered = false

    init(_ text: String, action: (() -> Void)? = nil) {
        self.text = text
        self.action = action
    }

    var body: some View {
        let colors = skins.current.colors
        let shape = RoundedRectangle(cornerRadius: 8.5, style: .continuous)
        let row = HStack(spacing: 0) {
            Text(text)
                .font(.system(size: 12.5))
                .foregroundStyle(colors.ink3.color.opacity(hovered && action != nil ? 0.98 : 0.78))
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.leading, 23)
        .padding(.trailing, 9)
        .frame(height: 28, alignment: .leading)
        .contentShape(shape)

        if let action {
            Button(action: action) { row }
                .buttonStyle(.plain)
                .background(shape.fill(hovered ? colors.ink.color.opacity(0.045) : .clear))
                .onHover { hovered = $0 }
        } else {
            row
        }
    }
}

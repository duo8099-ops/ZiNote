import AppKit
import SwiftUI

enum WorkspaceControls {
    static var accent: SkinColor { Theme.colors.accent }
    static var accentFill: Color { accent.color.opacity(0.12) }
}

/// ZiNote 统一原生光学图标系（标准界面图标采用 Apple SF Symbols 保证光学字重与基线一致，仅领域专属图标保留定制矢量路径）。
enum WorkspaceGlyph: CaseIterable {
    case page, more, ai, search, trash, folder, plus, grip
    case row, column, send, board, mindMap, table, panel, settings, text
    case todo, calendar, sidebar, tag, star, starFilled
    case undo, redo, swap, listSplit, reset, templates, comment
    case sticky, section, lane, laneVertical, arrow, rectShape

    /// 标准界面图标映射至光学对齐的 Apple SF Symbols；返回 nil 时使用定制矢量路径（避免中文本地化文字图标并确保白板专属语义清晰）。
    var symbolName: String? {
        switch self {
        case .page: "doc.text"
        case .more: "ellipsis"
        case .ai: "sparkles"
        case .search: "magnifyingglass"
        case .trash: "trash"
        case .folder: "folder"
        case .plus: "plus"
        case .grip: nil
        case .row: "rectangle.split.1x2"
        case .column: "rectangle.split.2x1"
        case .send: "arrow.up"
        case .board: "rectangle.3.group"
        case .mindMap: nil
        case .table: "tablecells"
        case .panel: "sidebar.right"
        case .settings: "gearshape"
        case .text: nil
        case .todo: "checklist"
        case .calendar: "calendar"
        case .sidebar: "sidebar.left"
        case .tag: "tag"
        case .star: "star"
        case .starFilled: "star.fill"
        case .undo: "arrow.uturn.backward"
        case .redo: "arrow.uturn.forward"
        case .swap: "arrow.up.arrow.down"
        case .listSplit: "rectangle.bottomhalf.inset.filled"
        case .reset: "arrow.counterclockwise"
        case .templates: "square.grid.2x2"
        case .comment: "bubble.left"
        case .sticky: "note.text"
        case .section: nil
        case .lane: nil
        case .laneVertical: nil
        case .arrow: nil
        case .rectShape: "rectangle"
        }
    }

    var isFilled: Bool {
        self == .more || self == .grip || self == .starFilled
    }

    var strokeWeight: CGFloat {
        switch self {
        case .mindMap: 1.25
        case .ai: 1.3
        case .text, .section, .lane, .laneVertical, .arrow: 1.35
        default: 1.4
        }
    }

    var path: CGPath {
        let path = CGMutablePath()

        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        func line(_ points: [CGPoint], closed: Bool = false) {
            path.addLines(between: points)
            if closed { path.closeSubpath() }
        }
        func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, r: CGFloat = 1.6) {
            let clamped = min(r, min(w, h) / 2)
            path.addRoundedRect(in: CGRect(x: x, y: y, width: w, height: h),
                                cornerWidth: clamped, cornerHeight: clamped)
        }
        func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
            path.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
        }

        switch self {
        case .page:
            // 圆润折角文档 + 两条轻盈排版线
            path.move(to: pt(4.6, 2.2))
            path.addLine(to: pt(9.0, 2.2))
            path.addLine(to: pt(12.4, 5.6))
            path.addLine(to: pt(12.4, 12.4))
            path.addQuadCurve(to: pt(11.0, 13.8), control: pt(12.4, 13.8))
            path.addLine(to: pt(4.8, 13.8))
            path.addQuadCurve(to: pt(3.4, 12.4), control: pt(3.4, 13.8))
            path.addLine(to: pt(3.4, 3.6))
            path.addQuadCurve(to: pt(4.6, 2.2), control: pt(3.4, 2.2))
            path.closeSubpath()
            path.move(to: pt(8.8, 2.4))
            path.addLine(to: pt(8.8, 4.9))
            path.addQuadCurve(to: pt(9.7, 5.8), control: pt(8.8, 5.8))
            path.addLine(to: pt(12.2, 5.8))
            line([pt(5.6, 8.6), pt(10.2, 8.6)])
            line([pt(5.6, 11.0), pt(8.6, 11.0)])

        case .todo:
            // 简洁圆润勾选清单图标
            box(2.4, 2.8, 4.4, 4.4, r: 1.2)
            line([pt(3.6, 5.1), pt(4.4, 5.9), pt(5.8, 4.2)])
            line([pt(8.8, 5.0), pt(13.6, 5.0)])
            circle(4.6, 11.1, 2.1)
            line([pt(8.8, 11.1), pt(13.6, 11.1)])

        case .calendar:
            // 极简日历外框 + 顶部双扣 + 干净日期横栏与焦点圆点
            box(2.4, 3.3, 11.2, 10.3, r: 2.0)
            line([pt(5.5, 1.9), pt(5.5, 4.3)])
            line([pt(10.5, 1.9), pt(10.5, 4.3)])
            line([pt(2.6, 6.6), pt(13.4, 6.6)])
            box(5.1, 8.8, 1.9, 1.9, r: 0.6)
            line([pt(9.2, 9.75), pt(11.1, 9.75)])

        case .sidebar:
            // 左侧栏切换图标（柔和圆角面板 + 左侧栏线）
            box(2.2, 3.0, 11.6, 10.0, r: 2.0)
            line([pt(6.0, 3.2), pt(6.0, 12.8)])
            line([pt(3.7, 5.8), pt(4.5, 5.8)])
            line([pt(3.7, 8.0), pt(4.5, 8.0)])

        case .more:
            for x in [3.8, 8.0, 12.2] { circle(x, 8.0, 0.95) }

        case .ai:
            // 优雅四芒弧星（内凹贝塞尔曲线）+ 右上微光点
            path.move(to: pt(7.6, 2.0))
            path.addQuadCurve(to: pt(13.0, 7.6), control: pt(8.1, 7.1))
            path.addQuadCurve(to: pt(7.6, 13.2), control: pt(8.1, 8.1))
            path.addQuadCurve(to: pt(2.2, 7.6), control: pt(7.1, 8.1))
            path.addQuadCurve(to: pt(7.6, 2.0), control: pt(7.1, 7.1))
            path.closeSubpath()
            line([pt(12.6, 2.2), pt(12.6, 4.2)])
            line([pt(11.6, 3.2), pt(13.6, 3.2)])

        case .search:
            circle(7.1, 7.1, 4.1)
            line([pt(10.2, 10.2), pt(13.4, 13.4)])

        case .trash:
            line([pt(3.2, 4.7), pt(12.8, 4.7)])
            path.move(to: pt(6.1, 4.7))
            path.addLine(to: pt(6.1, 3.5))
            path.addQuadCurve(to: pt(7.0, 2.7), control: pt(6.1, 2.7))
            path.addLine(to: pt(9.0, 2.7))
            path.addQuadCurve(to: pt(9.9, 3.5), control: pt(9.9, 2.7))
            path.addLine(to: pt(9.9, 4.7))
            path.move(to: pt(4.5, 4.7))
            path.addLine(to: pt(5.1, 12.1))
            path.addQuadCurve(to: pt(6.4, 13.3), control: pt(5.2, 13.3))
            path.addLine(to: pt(9.6, 13.3))
            path.addQuadCurve(to: pt(10.9, 12.1), control: pt(10.8, 13.3))
            path.addLine(to: pt(11.5, 4.7))
            line([pt(6.9, 7.2), pt(6.9, 10.8)])
            line([pt(9.1, 7.2), pt(9.1, 10.8)])

        case .folder:
            path.move(to: pt(2.5, 4.8))
            path.addQuadCurve(to: pt(3.9, 3.4), control: pt(2.5, 3.4))
            path.addLine(to: pt(6.2, 3.4))
            path.addLine(to: pt(7.6, 5.0))
            path.addLine(to: pt(12.1, 5.0))
            path.addQuadCurve(to: pt(13.5, 6.4), control: pt(13.5, 5.0))
            path.addLine(to: pt(13.5, 11.4))
            path.addQuadCurve(to: pt(12.1, 12.8), control: pt(13.5, 12.8))
            path.addLine(to: pt(3.9, 12.8))
            path.addQuadCurve(to: pt(2.5, 11.4), control: pt(2.5, 12.8))
            path.closeSubpath()

        case .tag:
            path.move(to: pt(3.0, 3.8))
            path.addQuadCurve(to: pt(4.1, 2.7), control: pt(3.0, 2.7))
            path.addLine(to: pt(7.6, 2.7))
            path.addLine(to: pt(13.1, 8.2))
            path.addQuadCurve(to: pt(13.1, 9.7), control: pt(13.8, 8.95))
            path.addLine(to: pt(9.7, 13.1))
            path.addQuadCurve(to: pt(8.2, 13.1), control: pt(8.95, 13.8))
            path.addLine(to: pt(2.7, 7.6))
            path.closeSubpath()
            circle(5.5, 5.5, 0.85)

        case .star, .starFilled:
            let cx: CGFloat = 8.0, cy: CGFloat = 8.2
            let outer: CGFloat = 5.6, inner: CGFloat = 2.55
            var pts: [CGPoint] = []
            for i in 0..<10 {
                let angle = -CGFloat.pi / 2 + CGFloat(i) * .pi / 5
                let r = i % 2 == 0 ? outer : inner
                pts.append(pt(cx + cos(angle) * r, cy + sin(angle) * r))
            }
            line(pts, closed: true)

        case .plus:
            line([pt(8.0, 3.3), pt(8.0, 12.7)])
            line([pt(3.3, 8.0), pt(12.7, 8.0)])

        case .grip:
            for y in [4.4, 8.0, 11.6] {
                circle(6.0, y, 0.92)
                circle(10.0, y, 0.92)
            }

        case .row:
            box(2.6, 4.0, 10.8, 8.0, r: 1.6)
            line([pt(2.6, 7.8), pt(13.4, 7.8)])

        case .column:
            box(4.0, 2.6, 8.0, 10.8, r: 1.6)
            line([pt(8.0, 2.6), pt(8.0, 13.4)])

        case .send:
            line([pt(8.0, 12.8), pt(8.0, 3.6)])
            line([pt(4.5, 7.1), pt(8.0, 3.6), pt(11.5, 7.1)])

        case .board:
            box(2.3, 3.1, 11.4, 9.8, r: 2.0)
            path.move(to: pt(4.5, 10.1))
            path.addCurve(to: pt(8.0, 7.1), control1: pt(6.1, 10.1), control2: pt(6.5, 7.1))
            path.addCurve(to: pt(11.4, 9.1), control1: pt(9.5, 7.1), control2: pt(9.7, 9.1))

        case .mindMap:
            box(1.2, 5.9, 4.2, 4.2, r: 1.1)
            for y in [2.9, 8.0, 13.1] {
                path.move(to: pt(5.4, 8.0))
                path.addCurve(to: pt(10.8, y), control1: pt(8.1, 8.0), control2: pt(8.1, y))
                box(10.8, y - 1.35, 4.0, 2.7, r: 0.85)
            }

        case .table:
            box(2.4, 3.2, 11.2, 9.6, r: 1.8)
            line([pt(2.4, 6.5), pt(13.6, 6.5)])
            line([pt(2.4, 9.7), pt(13.6, 9.7)])
            line([pt(6.5, 3.2), pt(6.5, 12.8)])

        case .panel:
            box(2.2, 3.0, 11.6, 10.0, r: 2.0)
            line([pt(10.0, 3.2), pt(10.0, 12.8)])

        case .settings:
            // 极简双滑块调节图标（光学平衡）
            line([pt(2.6, 5.2), pt(6.1, 5.2)])
            line([pt(9.3, 5.2), pt(13.4, 5.2)])
            circle(7.7, 5.2, 1.6)
            line([pt(2.6, 10.8), pt(5.5, 10.8)])
            line([pt(8.7, 10.8), pt(13.4, 10.8)])
            circle(7.1, 10.8, 1.6)

        case .text:
            // 纯图形文本段落 + 输入光标图标（不含任何本地化文字，清晰区分便签）
            line([pt(2.6, 4.1), pt(13.4, 4.1)])
            line([pt(2.6, 7.9), pt(11.4, 7.9)])
            line([pt(2.6, 11.7), pt(7.8, 11.7)])
            line([pt(11.8, 9.5), pt(11.8, 13.7)])
            line([pt(10.7, 9.5), pt(12.9, 9.5)])
            line([pt(10.7, 13.7), pt(12.9, 13.7)])

        case .undo:
            path.move(to: pt(5.4, 4.3))
            path.addLine(to: pt(2.7, 6.8))
            path.addLine(to: pt(5.4, 9.3))
            path.move(to: pt(3.1, 6.8))
            path.addLine(to: pt(9.6, 6.8))
            path.addArc(center: pt(9.6, 9.7), radius: 2.9, startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: false)
            path.addLine(to: pt(6.2, 12.6))

        case .redo:
            path.move(to: pt(10.6, 4.3))
            path.addLine(to: pt(13.3, 6.8))
            path.addLine(to: pt(10.6, 9.3))
            path.move(to: pt(12.9, 6.8))
            path.addLine(to: pt(6.4, 6.8))
            path.addArc(center: pt(6.4, 9.7), radius: 2.9, startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: true)
            path.addLine(to: pt(9.8, 12.6))

        case .swap:
            line([pt(5.5, 3.0), pt(5.5, 12.8)])
            line([pt(3.3, 5.2), pt(5.5, 3.0), pt(7.7, 5.2)])
            line([pt(10.5, 13.0), pt(10.5, 3.2)])
            line([pt(8.3, 10.8), pt(10.5, 13.0), pt(12.7, 10.8)])

        case .listSplit:
            box(2.4, 2.6, 11.2, 10.8, r: 2.0)
            line([pt(2.6, 8.4), pt(13.4, 8.4)])
            line([pt(5.0, 10.9), pt(11.0, 10.9)])

        case .reset:
            path.addArc(center: pt(8.2, 8.2), radius: 4.5, startAngle: -.pi * 0.72, endAngle: .pi * 1.15, clockwise: false)
            line([pt(4.6, 3.1), pt(4.8, 6.0), pt(7.6, 5.7)])

        case .templates:
            box(2.5, 2.5, 4.7, 4.7, r: 1.3)
            box(8.8, 2.5, 4.7, 4.7, r: 1.3)
            box(2.5, 8.8, 4.7, 4.7, r: 1.3)
            box(8.8, 8.8, 4.7, 4.7, r: 1.3)

        case .comment:
            path.move(to: pt(3.8, 3.0))
            path.addLine(to: pt(12.2, 3.0))
            path.addQuadCurve(to: pt(13.5, 4.3), control: pt(13.5, 3.0))
            path.addLine(to: pt(13.5, 9.7))
            path.addQuadCurve(to: pt(12.2, 11.0), control: pt(13.5, 11.0))
            path.addLine(to: pt(7.2, 11.0))
            path.addLine(to: pt(4.4, 13.3))
            path.addLine(to: pt(4.6, 11.0))
            path.addLine(to: pt(3.8, 11.0))
            path.addQuadCurve(to: pt(2.5, 9.7), control: pt(2.5, 11.0))
            path.addLine(to: pt(2.5, 4.3))
            path.addQuadCurve(to: pt(3.8, 3.0), control: pt(2.5, 3.0))
            path.closeSubpath()

        case .sticky:
            path.move(to: pt(3.8, 2.5))
            path.addLine(to: pt(12.2, 2.5))
            path.addQuadCurve(to: pt(13.5, 3.8), control: pt(13.5, 2.5))
            path.addLine(to: pt(13.5, 9.7))
            path.addLine(to: pt(9.7, 13.5))
            path.addLine(to: pt(3.8, 13.5))
            path.addQuadCurve(to: pt(2.5, 12.2), control: pt(2.5, 13.5))
            path.addLine(to: pt(2.5, 3.8))
            path.addQuadCurve(to: pt(3.8, 2.5), control: pt(2.5, 2.5))
            path.closeSubpath()
            path.move(to: pt(9.5, 13.3))
            path.addLine(to: pt(9.5, 10.3))
            path.addQuadCurve(to: pt(10.3, 9.5), control: pt(9.5, 9.5))
            path.addLine(to: pt(13.3, 9.5))

        case .section:
            // 四角圆润分区取景框 + 左上角分区标题短条
            line([pt(2.4, 5.8), pt(2.4, 3.7)])
            path.addQuadCurve(to: pt(3.7, 2.4), control: pt(2.4, 2.4))
            path.addLine(to: pt(5.8, 2.4))

            line([pt(10.2, 2.4), pt(12.3, 2.4)])
            path.addQuadCurve(to: pt(13.6, 3.7), control: pt(13.6, 2.4))
            path.addLine(to: pt(13.6, 5.8))

            line([pt(13.6, 10.2), pt(13.6, 12.3)])
            path.addQuadCurve(to: pt(12.3, 13.6), control: pt(13.6, 13.6))
            path.addLine(to: pt(10.2, 13.6))

            line([pt(5.8, 13.6), pt(3.7, 13.6)])
            path.addQuadCurve(to: pt(2.4, 12.3), control: pt(2.4, 13.6))
            path.addLine(to: pt(2.4, 10.2))

            box(4.8, 4.9, 4.6, 1.9, r: 0.8)

        case .lane:
            // 水平泳道：外框 + 左侧标题列 + 三条水平泳道线
            box(2.0, 2.6, 12.0, 10.8, r: 2.0)
            line([pt(5.3, 2.8), pt(5.3, 13.2)])
            line([pt(2.2, 6.2), pt(13.8, 6.2)])
            line([pt(2.2, 9.8), pt(13.8, 9.8)])

        case .laneVertical:
            // 垂直泳道：外框 + 顶部标题栏 + 三条垂直泳道线
            box(2.0, 2.6, 12.0, 10.8, r: 2.0)
            line([pt(2.2, 5.8), pt(13.8, 5.8)])
            line([pt(6.0, 2.8), pt(6.0, 13.2)])
            line([pt(10.0, 2.8), pt(10.0, 13.2)])

        case .arrow:
            // 白板节点连线：左下锚点圆 + 干脆斜连线 + 精致箭头
            circle(3.8, 12.2, 1.45)
            line([pt(4.9, 11.1), pt(12.3, 3.7)])
            line([pt(8.4, 3.7), pt(12.3, 3.7), pt(12.3, 7.6)])

        case .rectShape:
            box(2.4, 3.6, 11.2, 8.8, r: 2.0)
        }
        return path
    }

    func draw(in context: CGContext, bounds: CGRect, color: CGColor) {
        let size = min(bounds.width, bounds.height)
        context.saveGState()
        context.translateBy(x: bounds.midX - size / 2, y: bounds.midY - size / 2)
        context.scaleBy(x: size / 16, y: size / 16)
        context.addPath(path)
        if isFilled {
            context.setFillColor(color)
            context.fillPath()
        } else {
            context.setStrokeColor(color)
            context.setLineWidth(strokeWeight)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.strokePath()
        }
        context.restoreGState()
    }

    /// SwiftUI 图标渲染：标准图标采用光学对齐的 SF Symbols，领域专属图标（思维导图、拖拽手柄）使用无损定制矢量。
    @MainActor @ViewBuilder func icon(_ size: CGFloat = 15, weight: Font.Weight = .medium) -> some View {
        if let symbolName {
            Image(systemName: symbolName)
                .font(.system(size: max(9, size * 0.88), weight: weight))
                .imageScale(.medium)
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        } else {
            let shape = WorkspaceGlyphShape(glyph: self)
            Group {
                if isFilled {
                    shape.fill(style: FillStyle(eoFill: false, antialiased: true))
                } else {
                    shape.stroke(style: StrokeStyle(lineWidth: strokeWeight * (size / 16), lineCap: .round, lineJoin: .round))
                }
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
        }
    }

    @MainActor @ViewBuilder func menuIcon(_ size: CGFloat = 15, ink: SkinColor = Theme.colors.ink2) -> some View {
        if let symbolName {
            Image(systemName: symbolName)
                .font(.system(size: max(9, size * 0.88), weight: .medium))
                .foregroundStyle(ink.color)
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        } else {
            WorkspaceMenuGlyph(glyph: self, size: size, ink: ink)
        }
    }
}

private struct WorkspaceGlyphShape: Shape {
    let glyph: WorkspaceGlyph

    func path(in rect: CGRect) -> Path {
        let size = min(rect.width, rect.height)
        let scale = size / 16
        var transform = CGAffineTransform(translationX: rect.midX - size / 2, y: rect.midY - size / 2)
            .scaledBy(x: scale, y: scale)
        guard let scaled = glyph.path.copy(using: &transform) else { return Path() }
        return Path(scaled)
    }
}

private struct WorkspaceMenuGlyph: View {
    @Environment(\.colorScheme) private var scheme
    let glyph: WorkspaceGlyph
    let size: CGFloat
    let ink: SkinColor

    var body: some View {
        var color = NSColor.labelColor.cgColor
        let appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        appearance?.performAsCurrentDrawingAppearance { color = ink.nsColor().cgColor }
        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { [color] rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            glyph.draw(in: context, bounds: rect, color: color)
            return true
        }
        return Image(nsImage: image)
            .renderingMode(.original)
            .accessibilityHidden(true)
    }
}

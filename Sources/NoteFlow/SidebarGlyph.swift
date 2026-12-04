import SwiftUI

/// 左侧边栏专属 Quiet-Line 16×16 线性图标系（统一 1.45pt 圆头圆角光学线宽，仅作用于左侧导航栏）。
enum SidebarGlyph {
    case notes, todo, calendar, sidebar
    case page, pageActive, folder, tag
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
        case .page, .folder, .tag: 1.4
        default: 1.45
        }
    }

    var tintedFillOpacity: Double {
        switch self {
        case .sidebar: 0.16
        case .pageActive: 0.13
        default: 0
        }
    }

    var tintedFillPath: Path? {
        switch self {
        case .sidebar:
            return Path(roundedRect: CGRect(x: 2.75, y: 3.5, width: 3.5, height: 9.0),
                        cornerSize: CGSize(width: 1.2, height: 1.2), style: .continuous)
        case .pageActive:
            return Self.pageOutlinePath()
        default:
            return nil
        }
    }

    var solidFillPath: Path? {
        switch self {
        case .calendar:
            return Path(ellipseIn: CGRect(x: 5.75 - 0.85, y: 9.9 - 0.85, width: 1.7, height: 1.7))
        case .tag:
            return Path(ellipseIn: CGRect(x: 5.6 - 0.85, y: 5.6 - 0.85, width: 1.7, height: 1.7))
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
            // 极简 45° 斜切圆角吊牌（中心圆孔由 solidFillPath 绘制）
            let p1 = CGPoint(x: 2.75, y: 2.75)
            let p2 = CGPoint(x: 7.95, y: 2.75)
            let p3 = CGPoint(x: 13.65, y: 8.45)
            let p4 = CGPoint(x: 8.45, y: 13.65)
            let p5 = CGPoint(x: 2.75, y: 7.95)
            path.move(to: CGPoint(x: 2.75, y: 5.2))
            path.addArc(tangent1End: p1, tangent2End: p2, radius: 1.3)
            path.addArc(tangent1End: p2, tangent2End: p3, radius: 1.35)
            path.addArc(tangent1End: p3, tangent2End: p4, radius: 1.45)
            path.addArc(tangent1End: p4, tangent2End: p5, radius: 1.45)
            path.addArc(tangent1End: p5, tangent2End: p1, radius: 1.35)
            path.closeSubpath()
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

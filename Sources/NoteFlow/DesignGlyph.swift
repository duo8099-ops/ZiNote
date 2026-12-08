import SwiftUI

/// 全应用 Quiet-Line 16×16 矢量图标系（严格对应 design/zinote-design-master/index.html 最终定稿）。
enum DesignGlyph {
    // Settings sidebar (6)
    case setGeneral, setSkins, setShortcuts, setAI, setData, setAbout
    case folder

    // Calendar & Task (13)
    case calSplit, calSwap, calReset, calPrev, calNext, chevronDown, chevronRight
    case ringOpen, ringDone, doc, clock, repeatIcon, inbox, flag, check, closeX, plus, more

    // Todo sidebar (4)
    case tdToday, tdWeek, tdAll, tdList

    // Selection Toolbar (13)
    case tbFont, tbAlignLeft, tbAlignCenter, tbAlignRight
    case tbBold, tbItalic, tbUnderline, tbStrike
    case tbColorA, tbHighlight, tbBrush, tbAI, tbPrompt

    // Context Menus (14)
    case cmNewPage, cmRemovePage, cmNewFolder, cmExpandAll, cmCollapseAll
    case cmWindow, cmSubpage, cmStar, cmStarFill, cmParent, cmArchive, cmUp, cmDown, cmTrash

    // Whiteboard (14)
    case wbMind, wbShapes, wbSticky, wbArrow, wbFrame, wbLane
    case wbBorder, wbComment, wbCopy
    case wbGRounded, wbGRect, wbGEllipse, wbGDiamond, wbGTriangle

    // Code Block (2)
    case cbWrap, cbCode

    @MainActor @ViewBuilder func icon(_ size: CGFloat = 16) -> some View {
        DesignGlyphView(glyph: self, size: size)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

private struct DesignGlyphView: View {
    let glyph: DesignGlyph
    let size: CGFloat

    var body: some View {
        let scale = size / 16
        ZStack {
            if let tinted = glyph.tintedFillPath {
                DesignScaledPath(base: tinted)
                    .fill(style: FillStyle(eoFill: false, antialiased: true))
                    .opacity(glyph.tintedFillOpacity)
            }
            if let solid = glyph.solidFillPath {
                DesignScaledPath(base: solid)
                    .fill(style: FillStyle(eoFill: false, antialiased: true))
            }
            if let stroke = glyph.strokePath {
                DesignScaledPath(base: stroke)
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

private struct DesignScaledPath: Shape {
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

private extension DesignGlyph {
    var strokeWidth: CGFloat {
        switch self {
        case .tbBold: 1.8
        case .check: 1.8
        case .plus: 1.55
        case .calPrev, .calNext, .chevronDown, .chevronRight, .closeX, .tbItalic, .tbColorA, .ringOpen: 1.5
        case .tbAI: 1.35
        case .folder, .doc, .setAI, .tbHighlight, .tbBrush, .tbPrompt,
             .cmNewPage, .cmRemovePage, .cmNewFolder, .cmWindow, .cmSubpage, .cmStar, .cmArchive, .cmTrash,
             .wbMind, .wbShapes, .wbSticky, .wbFrame, .wbLane, .wbComment, .wbCopy,
             .tdToday, .tdWeek, .tdList, .cbWrap: 1.4
        default: 1.45
        }
    }

    var tintedFillOpacity: Double {
        switch self {
        case .wbMind: 0.20
        case .tbAI: 0.18
        case .calSplit, .ringDone: 0.16
        case .tdToday, .tbBrush: 0.14
        case .setSkins, .wbLane: 0.12
        case .wbSticky: 0.11
        case .setShortcuts, .tbHighlight: 0.10
        case .wbShapes: 0.09
        case .cmArchive, .wbGRounded, .wbGRect, .wbGEllipse, .wbGDiamond, .wbGTriangle: 0.08
        case .tdList: 0.06
        default: 0
        }
    }

    var tintedFillPath: Path? {
        switch self {
        case .setSkins:
            return Path(ellipseIn: CGRect(x: 2.35, y: 4.35, width: 7.8, height: 7.8))
        case .setShortcuts:
            return Path(roundedRect: CGRect(x: 2, y: 3.25, width: 12, height: 9.5), cornerRadius: 2.35)
        case .calSplit:
            return Path(roundedRect: CGRect(x: 2.75, y: 9.6, width: 10.5, height: 3.1), cornerRadius: 1)
        case .ringDone:
            return Path(ellipseIn: CGRect(x: 2.6, y: 2.6, width: 10.8, height: 10.8))
        case .tdToday:
            return Path(ellipseIn: CGRect(x: 5.15, y: 5.15, width: 5.7, height: 5.7))
        case .tdList:
            return Path(roundedRect: CGRect(x: 2.5, y: 2.75, width: 11, height: 10.5), cornerRadius: 2.25)
        case .tbHighlight:
            return Path { p in
                p.move(to: CGPoint(x: 9.85, y: 2.6))
                p.addLine(to: CGPoint(x: 13.0, y: 5.75))
                p.addLine(to: CGPoint(x: 7.65, y: 11.1))
                p.addLine(to: CGPoint(x: 4.5, y: 7.95))
                p.closeSubpath()
            }
        case .tbBrush:
            return Path(roundedRect: CGRect(x: 3.5, y: 6.75, width: 9.0, height: 2.2), cornerRadius: 0.85)
        case .tbAI:
            return Self.sparkleMainPath(cx: 7.15, cy: 7.7, rx: 4.85, ry: 5.55)
        case .cmArchive:
            return Path(roundedRect: CGRect(x: 2.25, y: 2.75, width: 11.5, height: 3.1), cornerRadius: 1.1)
        case .wbMind:
            return Path(roundedRect: CGRect(x: 1.65, y: 5.85, width: 4.85, height: 4.3), cornerRadius: 1.6)
        case .wbShapes:
            var p = Path(roundedRect: CGRect(x: 2.25, y: 2.5, width: 7.5, height: 7.5), cornerRadius: 2)
            p.addEllipse(in: CGRect(x: 6.65, y: 6.65, width: 7.2, height: 7.2))
            return p
        case .wbSticky:
            return Self.stickyNotePath()
        case .wbLane:
            return Path(roundedRect: CGRect(x: 2.7, y: 3.2, width: 2.8, height: 9.6), cornerRadius: 1.2)
        case .wbGRounded:
            return Path(roundedRect: CGRect(x: 2.2, y: 3.6, width: 11.6, height: 8.8), cornerRadius: 3.2)
        case .wbGRect:
            return Path(roundedRect: CGRect(x: 2.2, y: 3.6, width: 11.6, height: 8.8), cornerRadius: 1.1)
        case .wbGEllipse:
            return Path(ellipseIn: CGRect(x: 2.2, y: 3.6, width: 11.6, height: 8.8))
        case .wbGDiamond:
            return Self.diamondPath()
        case .wbGTriangle:
            return Self.trianglePath()
        default:
            return nil
        }
    }

    var solidFillPath: Path? {
        switch self {
        case .setAbout:
            return Path(ellipseIn: CGRect(x: 7.15, y: 4.35, width: 1.7, height: 1.7))
        case .more:
            var p = Path()
            for cx in [3.5, 8.0, 12.5] {
                p.addEllipse(in: CGRect(x: cx - 1.08, y: 8 - 1.08, width: 2.16, height: 2.16))
            }
            return p
        case .tdAll:
            var p = Path()
            for cy in [4.35, 8.0, 11.65] {
                p.addEllipse(in: CGRect(x: 2.5, y: cy - 0.85, width: 1.7, height: 1.7))
            }
            return p
        case .cmStarFill:
            return Self.starPath()
        case .wbMind:
            var p = Path()
            for y in [2.65, 7.05, 11.45] {
                p.addRoundedRect(in: CGRect(x: 10.75, y: y, width: 3.7, height: 1.9), cornerSize: CGSize(width: 0.95, height: 0.95))
            }
            return p
        default:
            return nil
        }
    }

    var strokePath: Path? {
        switch self {
        case .more:
            return nil

        // Settings 6
        case .setGeneral:
            return Path { p in
                p.move(to: CGPoint(x: 2.5, y: 5.25)); p.addLine(to: CGPoint(x: 6.75, y: 5.25))
                p.move(to: CGPoint(x: 10.25, y: 5.25)); p.addLine(to: CGPoint(x: 13.5, y: 5.25))
                p.addEllipse(in: CGRect(x: 6.75, y: 3.5, width: 3.5, height: 3.5))
                p.move(to: CGPoint(x: 2.5, y: 10.75)); p.addLine(to: CGPoint(x: 4.75, y: 10.75))
                p.move(to: CGPoint(x: 8.25, y: 10.75)); p.addLine(to: CGPoint(x: 13.5, y: 10.75))
                p.addEllipse(in: CGRect(x: 4.75, y: 9.0, width: 3.5, height: 3.5))
            }
        case .setSkins:
            return Path { p in
                p.addEllipse(in: CGRect(x: 2.35, y: 4.35, width: 7.8, height: 7.8))
                p.addEllipse(in: CGRect(x: 6.45, y: 4.1, width: 7.3, height: 7.3))
            }
        case .setShortcuts:
            return Path { p in
                p.addRoundedRect(in: CGRect(x: 2, y: 3.25, width: 12, height: 9.5), cornerSize: CGSize(width: 2.35, height: 2.35))
                p.move(to: CGPoint(x: 5.25, y: 6.85)); p.addLine(to: CGPoint(x: 6.45, y: 6.85))
                p.move(to: CGPoint(x: 9.55, y: 6.85)); p.addLine(to: CGPoint(x: 10.75, y: 6.85))
                p.move(to: CGPoint(x: 5.5, y: 9.85)); p.addLine(to: CGPoint(x: 10.5, y: 9.85))
            }
        case .setAI:
            var p = Self.sparkleMainPath(cx: 7.35, cy: 7.6, rx: 4.5, ry: 5.1)
            p.move(to: CGPoint(x: 12.45, y: 2.55)); p.addLine(to: CGPoint(x: 12.45, y: 4.65))
            p.move(to: CGPoint(x: 11.4, y: 3.6)); p.addLine(to: CGPoint(x: 13.5, y: 3.6))
            return p
        case .setData:
            return Path { p in
                p.addEllipse(in: CGRect(x: 2.75, y: 2.3, width: 10.5, height: 4.2))
                p.move(to: CGPoint(x: 2.75, y: 4.4))
                p.addLine(to: CGPoint(x: 2.75, y: 11.6))
                p.addCurve(to: CGPoint(x: 13.25, y: 11.6), control1: CGPoint(x: 2.75, y: 14.3), control2: CGPoint(x: 13.25, y: 14.3))
                p.addLine(to: CGPoint(x: 13.25, y: 4.4))
                p.move(to: CGPoint(x: 2.75, y: 8.0))
                p.addCurve(to: CGPoint(x: 13.25, y: 8.0), control1: CGPoint(x: 2.75, y: 10.7), control2: CGPoint(x: 13.25, y: 10.7))
            }
        case .setAbout:
            return Path { p in
                p.addEllipse(in: CGRect(x: 2.5, y: 2.5, width: 11, height: 11))
                p.move(to: CGPoint(x: 8, y: 7.4)); p.addLine(to: CGPoint(x: 8, y: 10.8))
            }
        case .folder:
            return Self.folderPath()

        // Calendar & Task
        case .calSplit:
            return Path { p in
                p.addRoundedRect(in: CGRect(x: 2.25, y: 2.5, width: 11.5, height: 11), cornerSize: CGSize(width: 2.25, height: 2.25))
                p.move(to: CGPoint(x: 2.45, y: 9.5)); p.addLine(to: CGPoint(x: 13.55, y: 9.5))
            }
        case .calSwap:
            return Path { p in
                p.move(to: CGPoint(x: 5.5, y: 12.5)); p.addLine(to: CGPoint(x: 5.5, y: 3.75))
                p.move(to: CGPoint(x: 3.35, y: 5.9)); p.addLine(to: CGPoint(x: 5.5, y: 3.75)); p.addLine(to: CGPoint(x: 7.65, y: 5.9))
                p.move(to: CGPoint(x: 10.5, y: 3.5)); p.addLine(to: CGPoint(x: 10.5, y: 12.25))
                p.move(to: CGPoint(x: 8.35, y: 10.1)); p.addLine(to: CGPoint(x: 10.5, y: 12.25)); p.addLine(to: CGPoint(x: 12.65, y: 10.1))
            }
        case .calReset:
            return Path { p in
                p.addArc(center: CGPoint(x: 8, y: 8), radius: 5.1, startAngle: .degrees(-150), endAngle: .degrees(155), clockwise: false)
                p.move(to: CGPoint(x: 3.25, y: 2.8)); p.addLine(to: CGPoint(x: 3.25, y: 5.8)); p.addLine(to: CGPoint(x: 6.25, y: 5.8))
            }
        case .calPrev:
            return Path { p in
                p.move(to: CGPoint(x: 9.75, y: 4.25)); p.addLine(to: CGPoint(x: 6, y: 8)); p.addLine(to: CGPoint(x: 9.75, y: 11.75))
            }
        case .calNext, .chevronRight:
            return Path { p in
                p.move(to: CGPoint(x: 6.25, y: 4.25)); p.addLine(to: CGPoint(x: 10, y: 8)); p.addLine(to: CGPoint(x: 6.25, y: 11.75))
            }
        case .chevronDown:
            return Path { p in
                p.move(to: CGPoint(x: 4.5, y: 6.25)); p.addLine(to: CGPoint(x: 8, y: 9.75)); p.addLine(to: CGPoint(x: 11.5, y: 6.25))
            }
        case .ringOpen:
            return Path(ellipseIn: CGRect(x: 3, y: 3, width: 10, height: 10))
        case .ringDone:
            return Path { p in
                p.addEllipse(in: CGRect(x: 2.6, y: 2.6, width: 10.8, height: 10.8))
                p.move(to: CGPoint(x: 5.75, y: 8.15)); p.addLine(to: CGPoint(x: 7.3, y: 9.7)); p.addLine(to: CGPoint(x: 10.4, y: 6.4))
            }
        case .doc:
            return Path { p in
                p.move(to: CGPoint(x: 4.5, y: 2.5))
                p.addLine(to: CGPoint(x: 9.25, y: 2.5))
                p.addLine(to: CGPoint(x: 12.5, y: 5.75))
                p.addLine(to: CGPoint(x: 12.5, y: 12.25))
                p.addArc(tangent1End: CGPoint(x: 12.5, y: 13.5), tangent2End: CGPoint(x: 11.25, y: 13.5), radius: 1.25)
                p.addLine(to: CGPoint(x: 4.5, y: 13.5))
                p.addArc(tangent1End: CGPoint(x: 3.25, y: 13.5), tangent2End: CGPoint(x: 3.25, y: 12.25), radius: 1.25)
                p.addLine(to: CGPoint(x: 3.25, y: 3.75))
                p.addArc(tangent1End: CGPoint(x: 3.25, y: 2.5), tangent2End: CGPoint(x: 4.5, y: 2.5), radius: 1.25)
                p.move(to: CGPoint(x: 9.15, y: 2.6))
                p.addLine(to: CGPoint(x: 9.15, y: 5.0))
                p.addArc(tangent1End: CGPoint(x: 9.15, y: 5.75), tangent2End: CGPoint(x: 9.95, y: 5.75), radius: 0.75)
                p.addLine(to: CGPoint(x: 12.35, y: 5.75))
            }
        case .clock:
            return Path { p in
                p.addEllipse(in: CGRect(x: 2.5, y: 2.5, width: 11, height: 11))
                p.move(to: CGPoint(x: 8, y: 5.1)); p.addLine(to: CGPoint(x: 8, y: 8.1)); p.addLine(to: CGPoint(x: 10.05, y: 9.3))
            }
        case .repeatIcon:
            return Path { p in
                p.move(to: CGPoint(x: 11.6, y: 3.25)); p.addLine(to: CGPoint(x: 13.25, y: 4.9)); p.addLine(to: CGPoint(x: 11.6, y: 6.55))
                p.move(to: CGPoint(x: 2.75, y: 7.25)); p.addLine(to: CGPoint(x: 2.75, y: 6.4))
                p.addArc(tangent1End: CGPoint(x: 2.75, y: 4.9), tangent2End: CGPoint(x: 4.25, y: 4.9), radius: 1.5)
                p.addLine(to: CGPoint(x: 13.0, y: 4.9))
                p.move(to: CGPoint(x: 4.4, y: 12.75)); p.addLine(to: CGPoint(x: 2.75, y: 11.1)); p.addLine(to: CGPoint(x: 4.4, y: 9.45))
                p.move(to: CGPoint(x: 13.25, y: 8.75)); p.addLine(to: CGPoint(x: 13.25, y: 9.6))
                p.addArc(tangent1End: CGPoint(x: 13.25, y: 11.1), tangent2End: CGPoint(x: 11.75, y: 11.1), radius: 1.5)
                p.addLine(to: CGPoint(x: 3.0, y: 11.1))
            }
        case .inbox:
            return Path { p in
                p.addRoundedRect(in: CGRect(x: 2.25, y: 2.75, width: 11.5, height: 10.5), cornerSize: CGSize(width: 2.25, height: 2.25))
                p.move(to: CGPoint(x: 2.45, y: 9.25)); p.addLine(to: CGPoint(x: 5.6, y: 9.25))
                p.addLine(to: CGPoint(x: 6.5, y: 10.6)); p.addLine(to: CGPoint(x: 9.5, y: 10.6))
                p.addLine(to: CGPoint(x: 10.4, y: 9.25)); p.addLine(to: CGPoint(x: 13.55, y: 9.25))
            }
        case .flag:
            return Path { p in
                p.move(to: CGPoint(x: 3.75, y: 2.75)); p.addLine(to: CGPoint(x: 3.75, y: 13.25))
                p.move(to: CGPoint(x: 3.75, y: 3.4)); p.addLine(to: CGPoint(x: 11.8, y: 3.4))
                p.addLine(to: CGPoint(x: 10.4, y: 6.4)); p.addLine(to: CGPoint(x: 11.8, y: 9.4))
                p.addLine(to: CGPoint(x: 3.75, y: 9.4))
            }
        case .check:
            return Path { p in
                p.move(to: CGPoint(x: 4, y: 8.2)); p.addLine(to: CGPoint(x: 6.6, y: 10.8)); p.addLine(to: CGPoint(x: 12, y: 5.2))
            }
        case .closeX:
            return Path { p in
                p.move(to: CGPoint(x: 4.5, y: 4.5)); p.addLine(to: CGPoint(x: 11.5, y: 11.5))
                p.move(to: CGPoint(x: 11.5, y: 4.5)); p.addLine(to: CGPoint(x: 4.5, y: 11.5))
            }
        case .plus:
            return Path { p in
                p.move(to: CGPoint(x: 8, y: 3.25)); p.addLine(to: CGPoint(x: 8, y: 12.75))
                p.move(to: CGPoint(x: 3.25, y: 8)); p.addLine(to: CGPoint(x: 12.75, y: 8))
            }

        // Todo sidebar
        case .tdToday:
            return Path { p in
                p.addEllipse(in: CGRect(x: 5.15, y: 5.15, width: 5.7, height: 5.7))
                p.move(to: CGPoint(x: 8, y: 2.1)); p.addLine(to: CGPoint(x: 8, y: 3.35))
                p.move(to: CGPoint(x: 8, y: 12.65)); p.addLine(to: CGPoint(x: 8, y: 13.9))
                p.move(to: CGPoint(x: 2.1, y: 8)); p.addLine(to: CGPoint(x: 3.35, y: 8))
                p.move(to: CGPoint(x: 12.65, y: 8)); p.addLine(to: CGPoint(x: 13.9, y: 8))
                p.move(to: CGPoint(x: 3.85, y: 3.85)); p.addLine(to: CGPoint(x: 4.75, y: 4.75))
                p.move(to: CGPoint(x: 11.25, y: 11.25)); p.addLine(to: CGPoint(x: 12.15, y: 12.15))
                p.move(to: CGPoint(x: 12.15, y: 3.85)); p.addLine(to: CGPoint(x: 11.25, y: 4.75))
                p.move(to: CGPoint(x: 4.75, y: 11.25)); p.addLine(to: CGPoint(x: 3.85, y: 12.15))
            }
        case .tdWeek:
            return Path { p in
                p.addRoundedRect(in: CGRect(x: 2.25, y: 3.25, width: 11.5, height: 10.25), cornerSize: CGSize(width: 2.25, height: 2.25))
                p.move(to: CGPoint(x: 5.5, y: 2)); p.addLine(to: CGPoint(x: 5.5, y: 4.1))
                p.move(to: CGPoint(x: 10.5, y: 2)); p.addLine(to: CGPoint(x: 10.5, y: 4.1))
                p.move(to: CGPoint(x: 2.5, y: 6.8)); p.addLine(to: CGPoint(x: 13.5, y: 6.8))
                p.move(to: CGPoint(x: 5.2, y: 9.8)); p.addLine(to: CGPoint(x: 10.8, y: 9.8))
            }
        case .tdAll:
            return Path { p in
                p.move(to: CGPoint(x: 6.2, y: 4.35)); p.addLine(to: CGPoint(x: 13.4, y: 4.35))
                p.move(to: CGPoint(x: 6.2, y: 8.0)); p.addLine(to: CGPoint(x: 13.4, y: 8.0))
                p.move(to: CGPoint(x: 6.2, y: 11.65)); p.addLine(to: CGPoint(x: 11.4, y: 11.65))
            }
        case .tdList:
            return Path { p in
                p.addRoundedRect(in: CGRect(x: 2.5, y: 2.75, width: 11, height: 10.5), cornerSize: CGSize(width: 2.25, height: 2.25))
                p.move(to: CGPoint(x: 5.4, y: 6.25)); p.addLine(to: CGPoint(x: 10.6, y: 6.25))
                p.move(to: CGPoint(x: 5.4, y: 9.75)); p.addLine(to: CGPoint(x: 8.9, y: 9.75))
            }

        // Selection Toolbar
        case .tbFont:
            return Path { p in
                p.move(to: CGPoint(x: 3.25, y: 4.45)); p.addLine(to: CGPoint(x: 3.25, y: 3.15))
                p.addLine(to: CGPoint(x: 12.75, y: 3.15)); p.addLine(to: CGPoint(x: 12.75, y: 4.45))
                p.move(to: CGPoint(x: 8, y: 3.2)); p.addLine(to: CGPoint(x: 8, y: 12.85))
                p.move(to: CGPoint(x: 5.75, y: 12.85)); p.addLine(to: CGPoint(x: 10.25, y: 12.85))
            }
        case .tbAlignLeft:
            return Path { p in
                p.move(to: CGPoint(x: 2.5, y: 3.6)); p.addLine(to: CGPoint(x: 13.5, y: 3.6))
                p.move(to: CGPoint(x: 2.5, y: 6.55)); p.addLine(to: CGPoint(x: 9.7, y: 6.55))
                p.move(to: CGPoint(x: 2.5, y: 9.5)); p.addLine(to: CGPoint(x: 12.3, y: 9.5))
                p.move(to: CGPoint(x: 2.5, y: 12.45)); p.addLine(to: CGPoint(x: 8.5, y: 12.45))
            }
        case .tbAlignCenter:
            return Path { p in
                p.move(to: CGPoint(x: 2.5, y: 3.6)); p.addLine(to: CGPoint(x: 13.5, y: 3.6))
                p.move(to: CGPoint(x: 4.4, y: 6.55)); p.addLine(to: CGPoint(x: 11.6, y: 6.55))
                p.move(to: CGPoint(x: 3.1, y: 9.5)); p.addLine(to: CGPoint(x: 12.9, y: 9.5))
                p.move(to: CGPoint(x: 5.0, y: 12.45)); p.addLine(to: CGPoint(x: 11.0, y: 12.45))
            }
        case .tbAlignRight:
            return Path { p in
                p.move(to: CGPoint(x: 2.5, y: 3.6)); p.addLine(to: CGPoint(x: 13.5, y: 3.6))
                p.move(to: CGPoint(x: 6.3, y: 6.55)); p.addLine(to: CGPoint(x: 13.5, y: 6.55))
                p.move(to: CGPoint(x: 3.7, y: 9.5)); p.addLine(to: CGPoint(x: 13.5, y: 9.5))
                p.move(to: CGPoint(x: 7.5, y: 12.45)); p.addLine(to: CGPoint(x: 13.5, y: 12.45))
            }
        case .tbBold:
            return Path { p in
                p.move(to: CGPoint(x: 4.6, y: 3.15)); p.addLine(to: CGPoint(x: 8.35, y: 3.15))
                p.addArc(center: CGPoint(x: 8.35, y: 5.5), radius: 2.35, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
                p.addLine(to: CGPoint(x: 4.6, y: 7.85)); p.closeSubpath()
                p.move(to: CGPoint(x: 4.6, y: 7.85)); p.addLine(to: CGPoint(x: 8.9, y: 7.85))
                p.addArc(center: CGPoint(x: 8.9, y: 10.35), radius: 2.5, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
                p.addLine(to: CGPoint(x: 4.6, y: 12.85)); p.closeSubpath()
            }
        case .tbItalic:
            return Path { p in
                p.move(to: CGPoint(x: 6.85, y: 3.15)); p.addLine(to: CGPoint(x: 11.25, y: 3.15))
                p.move(to: CGPoint(x: 4.75, y: 12.85)); p.addLine(to: CGPoint(x: 9.15, y: 12.85))
                p.move(to: CGPoint(x: 9.15, y: 3.15)); p.addLine(to: CGPoint(x: 6.85, y: 12.85))
            }
        case .tbUnderline:
            return Path { p in
                p.move(to: CGPoint(x: 4.65, y: 2.9)); p.addLine(to: CGPoint(x: 4.65, y: 7.4))
                p.addArc(center: CGPoint(x: 8, y: 7.4), radius: 3.35, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: true)
                p.addLine(to: CGPoint(x: 11.35, y: 2.9))
                p.move(to: CGPoint(x: 3.5, y: 13.1)); p.addLine(to: CGPoint(x: 12.5, y: 13.1))
            }
        case .tbStrike:
            return Path { p in
                p.move(to: CGPoint(x: 10.7, y: 5.1))
                p.addCurve(to: CGPoint(x: 8.0, y: 3.1), control1: CGPoint(x: 10.52, y: 3.82), control2: CGPoint(x: 9.5, y: 3.1))
                p.addCurve(to: CGPoint(x: 5.5, y: 4.92), control1: CGPoint(x: 6.52, y: 3.1), control2: CGPoint(x: 5.5, y: 3.82))
                p.addCurve(to: CGPoint(x: 6.55, y: 6.44), control1: CGPoint(x: 5.5, y: 5.6), control2: CGPoint(x: 5.88, y: 6.1))
                p.move(to: CGPoint(x: 5.3, y: 10.9))
                p.addCurve(to: CGPoint(x: 8.05, y: 12.95), control1: CGPoint(x: 5.48, y: 12.18), control2: CGPoint(x: 6.54, y: 12.95))
                p.addCurve(to: CGPoint(x: 10.65, y: 11.0), control1: CGPoint(x: 9.57, y: 12.95), control2: CGPoint(x: 10.65, y: 12.17))
                p.addCurve(to: CGPoint(x: 9.6, y: 9.48), control1: CGPoint(x: 10.65, y: 10.32), control2: CGPoint(x: 10.29, y: 9.82))
                p.move(to: CGPoint(x: 2.65, y: 8.0)); p.addLine(to: CGPoint(x: 13.35, y: 8.0))
            }
        case .tbColorA:
            return Path { p in
                p.move(to: CGPoint(x: 4.2, y: 11.8)); p.addLine(to: CGPoint(x: 8.0, y: 2.8)); p.addLine(to: CGPoint(x: 11.8, y: 11.8))
                p.move(to: CGPoint(x: 5.55, y: 8.95)); p.addLine(to: CGPoint(x: 10.45, y: 8.95))
            }
        case .tbHighlight:
            return Path { p in
                p.move(to: CGPoint(x: 9.85, y: 2.6)); p.addLine(to: CGPoint(x: 13.0, y: 5.75))
                p.addLine(to: CGPoint(x: 7.65, y: 11.1)); p.addLine(to: CGPoint(x: 4.5, y: 7.95)); p.closeSubpath()
                p.move(to: CGPoint(x: 4.5, y: 7.95)); p.addLine(to: CGPoint(x: 3.1, y: 11.4))
                p.addLine(to: CGPoint(x: 3.68, y: 11.98)); p.addLine(to: CGPoint(x: 7.65, y: 11.1))
            }
        case .tbBrush:
            return Path { p in
                p.move(to: CGPoint(x: 6.0, y: 6.75))
                p.addLine(to: CGPoint(x: 6.0, y: 2.9))
                p.addArc(tangent1End: CGPoint(x: 6.0, y: 2.05), tangent2End: CGPoint(x: 6.85, y: 2.05), radius: 0.85)
                p.addLine(to: CGPoint(x: 9.15, y: 2.05))
                p.addArc(tangent1End: CGPoint(x: 10.0, y: 2.05), tangent2End: CGPoint(x: 10.0, y: 2.9), radius: 0.85)
                p.addLine(to: CGPoint(x: 10.0, y: 6.75))
                p.addRoundedRect(in: CGRect(x: 3.5, y: 6.75, width: 9.0, height: 2.2), cornerSize: CGSize(width: 0.85, height: 0.85))
                p.move(to: CGPoint(x: 3.7, y: 8.95))
                p.addLine(to: CGPoint(x: 2.55, y: 13.2))
                p.addArc(tangent1End: CGPoint(x: 2.4, y: 14.0), tangent2End: CGPoint(x: 3.18, y: 14.0), radius: 0.65)
                p.addLine(to: CGPoint(x: 12.82, y: 14.0))
                p.addArc(tangent1End: CGPoint(x: 13.6, y: 14.0), tangent2End: CGPoint(x: 13.45, y: 13.2), radius: 0.65)
                p.addLine(to: CGPoint(x: 12.3, y: 8.95))
                p.move(to: CGPoint(x: 6.2, y: 11.55)); p.addLine(to: CGPoint(x: 6.2, y: 13.9))
                p.move(to: CGPoint(x: 9.8, y: 11.55)); p.addLine(to: CGPoint(x: 9.8, y: 13.9))
            }
        case .tbAI:
            var p = Self.sparkleMainPath(cx: 7.15, cy: 7.7, rx: 4.85, ry: 5.55)
            p.move(to: CGPoint(x: 12.55, y: 2.35)); p.addLine(to: CGPoint(x: 12.55, y: 4.65))
            p.move(to: CGPoint(x: 11.4, y: 3.5)); p.addLine(to: CGPoint(x: 13.7, y: 3.5))
            return p
        case .tbPrompt:
            return Path { p in
                p.move(to: CGPoint(x: 3.15, y: 12.85)); p.addLine(to: CGPoint(x: 5.45, y: 12.3))
                p.addLine(to: CGPoint(x: 12.3, y: 5.45))
                p.addArc(center: CGPoint(x: 11.4, y: 4.55), radius: 1.25, startAngle: .degrees(45), endAngle: .degrees(-135), clockwise: true)
                p.addLine(to: CGPoint(x: 3.7, y: 10.53)); p.closeSubpath()
                p.move(to: CGPoint(x: 9.4, y: 4.8)); p.addLine(to: CGPoint(x: 11.2, y: 6.6))
            }

        // Context Menus
        case .cmNewPage:
            return Path { p in
                p.addRoundedRect(in: CGRect(x: 3.1, y: 2.15, width: 9.8, height: 11.7), cornerSize: CGSize(width: 2.1, height: 2.1))
                p.move(to: CGPoint(x: 8, y: 6.05)); p.addLine(to: CGPoint(x: 8, y: 9.95))
                p.move(to: CGPoint(x: 6.05, y: 8)); p.addLine(to: CGPoint(x: 9.95, y: 8))
            }
        case .cmRemovePage:
            return Path { p in
                p.addRoundedRect(in: CGRect(x: 3.1, y: 2.15, width: 9.8, height: 11.7), cornerSize: CGSize(width: 2.1, height: 2.1))
                p.move(to: CGPoint(x: 5.85, y: 8)); p.addLine(to: CGPoint(x: 10.15, y: 8))
            }
        case .cmNewFolder:
            var p = Self.folderPath()
            p.move(to: CGPoint(x: 8, y: 7.35)); p.addLine(to: CGPoint(x: 8, y: 10.55))
            p.move(to: CGPoint(x: 6.4, y: 8.95)); p.addLine(to: CGPoint(x: 9.6, y: 8.95))
            return p
        case .cmExpandAll:
            return Path { p in
                p.move(to: CGPoint(x: 5, y: 6.35)); p.addLine(to: CGPoint(x: 8, y: 3.35)); p.addLine(to: CGPoint(x: 11, y: 6.35))
                p.move(to: CGPoint(x: 5, y: 9.65)); p.addLine(to: CGPoint(x: 8, y: 12.65)); p.addLine(to: CGPoint(x: 11, y: 9.65))
            }
        case .cmCollapseAll:
            return Path { p in
                p.move(to: CGPoint(x: 5, y: 3.65)); p.addLine(to: CGPoint(x: 8, y: 6.65)); p.addLine(to: CGPoint(x: 11, y: 3.65))
                p.move(to: CGPoint(x: 5, y: 12.35)); p.addLine(to: CGPoint(x: 8, y: 9.35)); p.addLine(to: CGPoint(x: 11, y: 12.35))
            }
        case .cmWindow:
            return Path { p in
                p.move(to: CGPoint(x: 7.5, y: 3.25)); p.addLine(to: CGPoint(x: 4.25, y: 3.25))
                p.addArc(tangent1End: CGPoint(x: 2.4, y: 3.25), tangent2End: CGPoint(x: 2.4, y: 5.1), radius: 1.85)
                p.addLine(to: CGPoint(x: 2.4, y: 11.75))
                p.addArc(tangent1End: CGPoint(x: 2.4, y: 13.6), tangent2End: CGPoint(x: 4.25, y: 13.6), radius: 1.85)
                p.addLine(to: CGPoint(x: 10.9, y: 13.6))
                p.addArc(tangent1End: CGPoint(x: 12.75, y: 13.6), tangent2End: CGPoint(x: 12.75, y: 11.75), radius: 1.85)
                p.addLine(to: CGPoint(x: 12.75, y: 8.5))
                p.move(to: CGPoint(x: 9.6, y: 2.65)); p.addLine(to: CGPoint(x: 13.35, y: 2.65)); p.addLine(to: CGPoint(x: 13.35, y: 6.4))
                p.move(to: CGPoint(x: 13.2, y: 2.8)); p.addLine(to: CGPoint(x: 8.4, y: 7.6))
            }
        case .cmSubpage:
            return Path { p in
                p.move(to: CGPoint(x: 3, y: 2.75)); p.addLine(to: CGPoint(x: 3, y: 7.35))
                p.addArc(tangent1End: CGPoint(x: 3, y: 8.75), tangent2End: CGPoint(x: 4.4, y: 8.75), radius: 1.4)
                p.addLine(to: CGPoint(x: 6.15, y: 8.75))
                p.addRoundedRect(in: CGRect(x: 6.35, y: 5.15, width: 6.9, height: 8.35), cornerSize: CGSize(width: 1.65, height: 1.65))
                p.move(to: CGPoint(x: 9.8, y: 7.8)); p.addLine(to: CGPoint(x: 9.8, y: 10.85))
                p.move(to: CGPoint(x: 8.28, y: 9.32)); p.addLine(to: CGPoint(x: 11.33, y: 9.32))
            }
        case .cmStar, .cmStarFill:
            return Self.starPath()
        case .cmParent:
            return Path { p in
                p.move(to: CGPoint(x: 3.5, y: 12.6)); p.addLine(to: CGPoint(x: 3.5, y: 7.5))
                p.addArc(tangent1End: CGPoint(x: 3.5, y: 5.5), tangent2End: CGPoint(x: 5.5, y: 5.5), radius: 2.0)
                p.addLine(to: CGPoint(x: 12.5, y: 5.5))
                p.move(to: CGPoint(x: 10, y: 3)); p.addLine(to: CGPoint(x: 12.5, y: 5.5)); p.addLine(to: CGPoint(x: 10, y: 8))
            }
        case .cmArchive:
            return Path { p in
                p.addRoundedRect(in: CGRect(x: 2.25, y: 2.75, width: 11.5, height: 3.1), cornerSize: CGSize(width: 1.1, height: 1.1))
                p.move(to: CGPoint(x: 3.4, y: 5.85)); p.addLine(to: CGPoint(x: 3.4, y: 11.95))
                p.addArc(tangent1End: CGPoint(x: 3.4, y: 13.45), tangent2End: CGPoint(x: 4.9, y: 13.45), radius: 1.5)
                p.addLine(to: CGPoint(x: 11.1, y: 13.45))
                p.addArc(tangent1End: CGPoint(x: 12.6, y: 13.45), tangent2End: CGPoint(x: 12.6, y: 11.95), radius: 1.5)
                p.addLine(to: CGPoint(x: 12.6, y: 5.85))
                p.move(to: CGPoint(x: 6.45, y: 8.85)); p.addLine(to: CGPoint(x: 9.55, y: 8.85))
            }
        case .cmUp:
            return Path { p in
                p.move(to: CGPoint(x: 8, y: 12.65)); p.addLine(to: CGPoint(x: 8, y: 3.5))
                p.move(to: CGPoint(x: 4.6, y: 6.85)); p.addLine(to: CGPoint(x: 8, y: 3.45)); p.addLine(to: CGPoint(x: 11.4, y: 6.85))
            }
        case .cmDown:
            return Path { p in
                p.move(to: CGPoint(x: 8, y: 3.35)); p.addLine(to: CGPoint(x: 8, y: 12.5))
                p.move(to: CGPoint(x: 4.6, y: 9.15)); p.addLine(to: CGPoint(x: 8, y: 12.55)); p.addLine(to: CGPoint(x: 11.4, y: 9.15))
            }
        case .cmTrash:
            return Path { p in
                p.move(to: CGPoint(x: 3.25, y: 4.5)); p.addLine(to: CGPoint(x: 12.75, y: 4.5))
                p.move(to: CGPoint(x: 6.15, y: 4.5)); p.addLine(to: CGPoint(x: 6.15, y: 3.45))
                p.addArc(tangent1End: CGPoint(x: 6.15, y: 2.45), tangent2End: CGPoint(x: 7.15, y: 2.45), radius: 1.0)
                p.addLine(to: CGPoint(x: 8.85, y: 2.45))
                p.addArc(tangent1End: CGPoint(x: 9.85, y: 2.45), tangent2End: CGPoint(x: 9.85, y: 3.45), radius: 1.0)
                p.addLine(to: CGPoint(x: 9.85, y: 4.5))
                p.move(to: CGPoint(x: 4.45, y: 4.5)); p.addLine(to: CGPoint(x: 4.97, y: 12.25))
                p.addArc(tangent1End: CGPoint(x: 5.05, y: 13.6), tangent2End: CGPoint(x: 6.42, y: 13.6), radius: 1.45)
                p.addLine(to: CGPoint(x: 9.58, y: 13.6))
                p.addArc(tangent1End: CGPoint(x: 10.95, y: 13.6), tangent2End: CGPoint(x: 11.03, y: 12.25), radius: 1.45)
                p.addLine(to: CGPoint(x: 11.55, y: 4.5))
                p.move(to: CGPoint(x: 6.85, y: 7.2)); p.addLine(to: CGPoint(x: 6.85, y: 10.8))
                p.move(to: CGPoint(x: 9.15, y: 7.2)); p.addLine(to: CGPoint(x: 9.15, y: 10.8))
            }

        // Whiteboard
        case .wbMind:
            return Path { p in
                p.addRoundedRect(in: CGRect(x: 1.65, y: 5.85, width: 4.85, height: 4.3), cornerSize: CGSize(width: 1.6, height: 1.6))
                p.move(to: CGPoint(x: 6.5, y: 8.0))
                p.addCurve(to: CGPoint(x: 10.65, y: 3.6), control1: CGPoint(x: 8.55, y: 8.0), control2: CGPoint(x: 8.5, y: 3.6))
                p.move(to: CGPoint(x: 6.5, y: 8.0)); p.addLine(to: CGPoint(x: 10.65, y: 8.0))
                p.move(to: CGPoint(x: 6.5, y: 8.0))
                p.addCurve(to: CGPoint(x: 10.65, y: 12.4), control1: CGPoint(x: 8.55, y: 8.0), control2: CGPoint(x: 8.5, y: 12.4))
            }
        case .wbShapes:
            return Path { p in
                p.addRoundedRect(in: CGRect(x: 2.25, y: 2.5, width: 7.5, height: 7.5), cornerSize: CGSize(width: 2, height: 2))
                p.addEllipse(in: CGRect(x: 6.65, y: 6.65, width: 7.2, height: 7.2))
            }
        case .wbSticky:
            var p = Self.stickyNotePath()
            p.move(to: CGPoint(x: 9.5, y: 13.35)); p.addLine(to: CGPoint(x: 9.5, y: 10.25))
            p.addArc(tangent1End: CGPoint(x: 9.5, y: 9.5), tangent2End: CGPoint(x: 10.25, y: 9.5), radius: 0.75)
            p.addLine(to: CGPoint(x: 13.35, y: 9.5))
            return p
        case .wbArrow:
            return Path { p in
                p.move(to: CGPoint(x: 3.4, y: 12.6)); p.addLine(to: CGPoint(x: 12.6, y: 3.4))
                p.move(to: CGPoint(x: 7.35, y: 3.4)); p.addLine(to: CGPoint(x: 12.6, y: 3.4)); p.addLine(to: CGPoint(x: 12.6, y: 8.65))
            }
        case .wbFrame:
            return Path { p in
                p.move(to: CGPoint(x: 4.85, y: 2.25)); p.addLine(to: CGPoint(x: 4.85, y: 13.75))
                p.move(to: CGPoint(x: 11.15, y: 2.25)); p.addLine(to: CGPoint(x: 11.15, y: 13.75))
                p.move(to: CGPoint(x: 2.25, y: 4.85)); p.addLine(to: CGPoint(x: 13.75, y: 4.85))
                p.move(to: CGPoint(x: 2.25, y: 11.15)); p.addLine(to: CGPoint(x: 13.75, y: 11.15))
            }
        case .wbLane:
            return Path { p in
                p.addRoundedRect(in: CGRect(x: 2.25, y: 2.75, width: 11.5, height: 10.5), cornerSize: CGSize(width: 2.1, height: 2.1))
                p.move(to: CGPoint(x: 5.75, y: 2.95)); p.addLine(to: CGPoint(x: 5.75, y: 13.05))
                p.move(to: CGPoint(x: 5.85, y: 8.0)); p.addLine(to: CGPoint(x: 13.55, y: 8.0))
            }
        case .wbBorder:
            return Path(roundedRect: CGRect(x: 2.75, y: 2.75, width: 10.5, height: 10.5), cornerRadius: 2.4)
        case .wbComment:
            return Path { p in
                p.move(to: CGPoint(x: 3.75, y: 3.0)); p.addLine(to: CGPoint(x: 12.25, y: 3.0))
                p.addArc(tangent1End: CGPoint(x: 14, y: 3.0), tangent2End: CGPoint(x: 14, y: 4.75), radius: 1.75)
                p.addLine(to: CGPoint(x: 14, y: 10.05))
                p.addArc(tangent1End: CGPoint(x: 14, y: 11.8), tangent2End: CGPoint(x: 12.25, y: 11.8), radius: 1.75)
                p.addLine(to: CGPoint(x: 6.85, y: 11.8)); p.addLine(to: CGPoint(x: 3.6, y: 13.75))
                p.addLine(to: CGPoint(x: 3.6, y: 11.8))
                p.addArc(tangent1End: CGPoint(x: 2.0, y: 11.8), tangent2End: CGPoint(x: 2.0, y: 10.3), radius: 1.5)
                p.addLine(to: CGPoint(x: 2.0, y: 4.75))
                p.addArc(tangent1End: CGPoint(x: 2.0, y: 3.0), tangent2End: CGPoint(x: 3.75, y: 3.0), radius: 1.75)
                p.closeSubpath()
            }
        case .wbCopy:
            return Path { p in
                p.addRoundedRect(in: CGRect(x: 5.5, y: 5.5, width: 7.75, height: 7.75), cornerSize: CGSize(width: 1.8, height: 1.8))
                p.move(to: CGPoint(x: 10.5, y: 5.5)); p.addLine(to: CGPoint(x: 10.5, y: 4.25))
                p.addArc(tangent1End: CGPoint(x: 10.5, y: 2.75), tangent2End: CGPoint(x: 9.0, y: 2.75), radius: 1.5)
                p.addLine(to: CGPoint(x: 4.25, y: 2.75))
                p.addArc(tangent1End: CGPoint(x: 2.75, y: 2.75), tangent2End: CGPoint(x: 2.75, y: 4.25), radius: 1.5)
                p.addLine(to: CGPoint(x: 2.75, y: 9.0))
                p.addArc(tangent1End: CGPoint(x: 2.75, y: 10.5), tangent2End: CGPoint(x: 4.25, y: 10.5), radius: 1.5)
                p.addLine(to: CGPoint(x: 5.5, y: 10.5))
            }
        case .wbGRounded:
            return Path(roundedRect: CGRect(x: 2.2, y: 3.6, width: 11.6, height: 8.8), cornerRadius: 3.2)
        case .wbGRect:
            return Path(roundedRect: CGRect(x: 2.2, y: 3.6, width: 11.6, height: 8.8), cornerRadius: 1.1)
        case .wbGEllipse:
            return Path(ellipseIn: CGRect(x: 2.2, y: 3.6, width: 11.6, height: 8.8))
        case .wbGDiamond:
            return Self.diamondPath()
        case .wbGTriangle:
            return Self.trianglePath()

        // Code Block
        case .cbWrap:
            return Path { p in
                p.move(to: CGPoint(x: 2.5, y: 4.0)); p.addLine(to: CGPoint(x: 13.5, y: 4.0))
                p.move(to: CGPoint(x: 2.5, y: 8.0)); p.addLine(to: CGPoint(x: 10.85, y: 8.0))
                p.addArc(center: CGPoint(x: 10.85, y: 10.15), radius: 2.15, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
                p.addLine(to: CGPoint(x: 8.35, y: 12.3))
                p.move(to: CGPoint(x: 9.95, y: 10.75)); p.addLine(to: CGPoint(x: 8.25, y: 12.3)); p.addLine(to: CGPoint(x: 9.95, y: 13.85))
                p.move(to: CGPoint(x: 2.5, y: 12.3)); p.addLine(to: CGPoint(x: 5.75, y: 12.3))
            }
        case .cbCode:
            return Path { p in
                p.move(to: CGPoint(x: 5.65, y: 4.5)); p.addLine(to: CGPoint(x: 2.25, y: 8.0)); p.addLine(to: CGPoint(x: 5.65, y: 11.5))
                p.move(to: CGPoint(x: 10.35, y: 4.5)); p.addLine(to: CGPoint(x: 13.75, y: 8.0)); p.addLine(to: CGPoint(x: 10.35, y: 11.5))
                p.move(to: CGPoint(x: 9.15, y: 3.1)); p.addLine(to: CGPoint(x: 6.85, y: 12.9))
            }
        }
    }

    static func folderPath() -> Path {
        Path { p in
            p.move(to: CGPoint(x: 3.7, y: 3.4))
            p.addLine(to: CGPoint(x: 6.05, y: 3.4))
            p.addLine(to: CGPoint(x: 7.68, y: 5.11))
            p.addLine(to: CGPoint(x: 12.3, y: 5.11))
            p.addArc(tangent1End: CGPoint(x: 13.75, y: 5.11), tangent2End: CGPoint(x: 13.75, y: 6.56), radius: 1.45)
            p.addLine(to: CGPoint(x: 13.75, y: 11.15))
            p.addArc(tangent1End: CGPoint(x: 13.75, y: 12.6), tangent2End: CGPoint(x: 12.3, y: 12.6), radius: 1.45)
            p.addLine(to: CGPoint(x: 3.7, y: 12.6))
            p.addArc(tangent1End: CGPoint(x: 2.25, y: 12.6), tangent2End: CGPoint(x: 2.25, y: 11.15), radius: 1.45)
            p.addLine(to: CGPoint(x: 2.25, y: 4.85))
            p.addArc(tangent1End: CGPoint(x: 2.25, y: 3.4), tangent2End: CGPoint(x: 3.7, y: 3.4), radius: 1.45)
            p.closeSubpath()
        }
    }

    static func sparkleMainPath(cx: CGFloat, cy: CGFloat, rx: CGFloat, ry: CGFloat) -> Path {
        Path { p in
            p.move(to: CGPoint(x: cx, y: cy - ry))
            p.addCurve(to: CGPoint(x: cx + rx, y: cy),
                       control1: CGPoint(x: cx + rx * 0.12, y: cy - ry * 0.35),
                       control2: CGPoint(x: cx + rx * 0.35, y: cy - ry * 0.12))
            p.addCurve(to: CGPoint(x: cx, y: cy + ry),
                       control1: CGPoint(x: cx + rx * 0.35, y: cy + ry * 0.12),
                       control2: CGPoint(x: cx + rx * 0.12, y: cy + ry * 0.35))
            p.addCurve(to: CGPoint(x: cx - rx, y: cy),
                       control1: CGPoint(x: cx - rx * 0.12, y: cy + ry * 0.35),
                       control2: CGPoint(x: cx - rx * 0.35, y: cy + ry * 0.12))
            p.addCurve(to: CGPoint(x: cx, y: cy - ry),
                       control1: CGPoint(x: cx - rx * 0.35, y: cy - ry * 0.12),
                       control2: CGPoint(x: cx - rx * 0.12, y: cy - ry * 0.35))
            p.closeSubpath()
        }
    }

    static func starPath() -> Path {
        Path { p in
            let pts: [CGPoint] = [
                CGPoint(x: 8.0, y: 2.45), CGPoint(x: 9.64, y: 5.76), CGPoint(x: 13.3, y: 6.3),
                CGPoint(x: 10.65, y: 8.88), CGPoint(x: 11.28, y: 12.52), CGPoint(x: 8.0, y: 10.8),
                CGPoint(x: 4.72, y: 12.52), CGPoint(x: 5.35, y: 8.88), CGPoint(x: 2.7, y: 6.3),
                CGPoint(x: 6.36, y: 5.76)
            ]
            p.move(to: pts[0])
            for pt in pts.dropFirst() { p.addLine(to: pt) }
            p.closeSubpath()
        }
    }

    static func stickyNotePath() -> Path {
        Path { p in
            p.move(to: CGPoint(x: 3.25, y: 2.5))
            p.addLine(to: CGPoint(x: 12.75, y: 2.5))
            p.addArc(tangent1End: CGPoint(x: 13.5, y: 2.5), tangent2End: CGPoint(x: 13.5, y: 3.25), radius: 0.75)
            p.addLine(to: CGPoint(x: 13.5, y: 9.65))
            p.addLine(to: CGPoint(x: 9.65, y: 13.5))
            p.addLine(to: CGPoint(x: 3.25, y: 13.5))
            p.addArc(tangent1End: CGPoint(x: 2.5, y: 13.5), tangent2End: CGPoint(x: 2.5, y: 12.75), radius: 0.75)
            p.addLine(to: CGPoint(x: 2.5, y: 3.25))
            p.addArc(tangent1End: CGPoint(x: 2.5, y: 2.5), tangent2End: CGPoint(x: 3.25, y: 2.5), radius: 0.75)
            p.closeSubpath()
        }
    }

    static func diamondPath() -> Path {
        Path { p in
            p.move(to: CGPoint(x: 8, y: 2.4))
            p.addLine(to: CGPoint(x: 13.6, y: 8))
            p.addLine(to: CGPoint(x: 8, y: 13.6))
            p.addLine(to: CGPoint(x: 2.4, y: 8))
            p.closeSubpath()
        }
    }

    static func trianglePath() -> Path {
        Path { p in
            p.move(to: CGPoint(x: 8, y: 2.9))
            p.addLine(to: CGPoint(x: 13.5, y: 12.6))
            p.addLine(to: CGPoint(x: 2.5, y: 12.6))
            p.closeSubpath()
        }
    }
}

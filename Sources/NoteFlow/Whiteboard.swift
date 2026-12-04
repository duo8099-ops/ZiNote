import AppKit
import SwiftUI

struct Whiteboard: Codable, Equatable {
    var elements: [WhiteboardElement] = []
    var settings: Settings?
    var comments: [Comment]?

    struct Comment: Codable, Equatable, Identifiable {
        var id = UUID()
        var element: UUID?
        var text: String
    }

    struct Settings: Codable, Equatable {
        var grid = true
        var quickAdd = true
        var dimensions = true
        var preciseSelection = false
        var theme: Theme = .light

        enum Theme: String, CaseIterable, Codable {
            case light, gray, blue
            var title: String {
                switch self {
                case .light: "白色"
                case .gray: "浅灰"
                case .blue: "浅蓝"
                }
            }
            var background: Color {
                switch self {
                case .light: NoteFlow.Theme.colors.canvas.color
                case .gray: SkinColor("#F2F4F7", "#141822").color
                case .blue: SkinColor("#EFF6FF", "#111A2C").color
                }
            }
            var swatchColor: NSColor {
                switch self {
                case .light: NoteFlow.Theme.colors.canvas.nsColor()
                case .gray: SkinColor("#E5E8EE", "#1F2636").nsColor()
                case .blue: SkinColor("#DBEAFE", "#172554").nsColor()
                }
            }
        }
    }

    var configuration: Settings { settings ?? Settings() }

    var hasMindMap: Bool {
        elements.contains { $0.kind == .mind }
    }

    func mindLevel(of element: WhiteboardElement) -> Int {
        if let explicit = element.mindLevel { return max(0, explicit) }
        guard element.kind == .mind else { return 0 }
        let byID = Dictionary(elements.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var level = 0
        var cursor = element.mindParentID
        var visited: Set<UUID> = [element.id]
        while let parentID = cursor, visited.insert(parentID).inserted, let parent = byID[parentID] {
            level += 1
            cursor = parent.mindParentID
        }
        return level
    }

    func mindRootID(of id: UUID) -> UUID {
        let byID = Dictionary(elements.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var current = id
        var visited: Set<UUID> = [id]
        while let parentID = byID[current]?.mindParentID, visited.insert(parentID).inserted, byID[parentID] != nil {
            current = parentID
        }
        return current
    }

    func mindChildren(of id: UUID) -> [WhiteboardElement] {
        elements.filter { $0.kind == .mind && $0.mindParentID == id }
            .sorted { $0.bounds.midY < $1.bounds.midY }
    }

    func mindDescendants(of id: UUID) -> Set<UUID> {
        var result: Set<UUID> = []
        var stack = mindChildren(of: id).map(\.id)
        while let next = stack.popLast() {
            if result.insert(next).inserted {
                stack.append(contentsOf: mindChildren(of: next).map(\.id))
            }
        }
        return result
    }

    var hiddenMindElementIDs: Set<UUID> {
        var hidden: Set<UUID> = []
        for element in elements where element.kind == .mind && element.mindCollapsed == true {
            hidden.formUnion(mindDescendants(of: element.id))
        }
        guard !hidden.isEmpty else { return hidden }
        for element in elements where element.isLine {
            if let s = element.startAttachment, hidden.contains(s) { hidden.insert(element.id) }
            else if let e = element.endAttachment, hidden.contains(e) { hidden.insert(element.id) }
        }
        return hidden
    }

    func mindSubtreeBounds(of id: UUID, hidden: Set<UUID>? = nil) -> CGRect {
        let excluded = hidden ?? hiddenMindElementIDs
        let descendants = mindDescendants(of: id).subtracting(excluded)
        let ids = descendants.union([id])
        return elements.filter { ids.contains($0.id) }.reduce(CGRect.null) { $0.union($1.visualBounds) }
    }

    mutating func layoutMindMap(rootID: UUID) {
        let hidden = hiddenMindElementIDs
        guard let rootIndex = elements.firstIndex(where: { $0.id == rootID && $0.kind == .mind }) else { return }
        let rootAnchor = CGPoint(x: elements[rootIndex].bounds.minX, y: elements[rootIndex].bounds.midY)

        // Auto-fit node sizes comfortably around text
        let subtreeIDs = mindDescendants(of: rootID).union([rootID])
        for idx in elements.indices where subtreeIDs.contains(elements[idx].id) && elements[idx].kind == .mind {
            let level = mindLevel(of: elements[idx])
            elements[idx].mindLevel = level
            let size = Self.idealMindNodeSize(text: elements[idx].text, level: level, fontSize: elements[idx].fontSize)
            let box = elements[idx].bounds
            elements[idx].resize(to: CGRect(x: box.minX, y: box.midY - size.height / 2, width: size.width, height: size.height))
        }

        let horizontalGap: CGFloat = 56
        let verticalGap: CGFloat = 16
        var heightCache: [UUID: CGFloat] = [:]

        func visibleChildren(_ id: UUID) -> [WhiteboardElement] {
            guard let node = elements.first(where: { $0.id == id }), node.mindCollapsed != true else { return [] }
            return mindChildren(of: id).filter { !hidden.contains($0.id) }
        }

        func subtreeHeight(_ id: UUID) -> CGFloat {
            if let cached = heightCache[id] { return cached }
            guard let node = elements.first(where: { $0.id == id }) else { return 0 }
            let kids = visibleChildren(id)
            let total: CGFloat
            if kids.isEmpty {
                total = node.bounds.height
            } else {
                let kidsHeight = kids.reduce(CGFloat(0)) { $0 + subtreeHeight($1.id) }
                    + CGFloat(max(0, kids.count - 1)) * verticalGap
                total = max(node.bounds.height, kidsHeight)
            }
            heightCache[id] = total
            return total
        }

        func place(_ id: UUID, x: CGFloat, centerY: CGFloat) {
            guard let idx = elements.firstIndex(where: { $0.id == id }) else { return }
            let size = elements[idx].bounds.size
            elements[idx].resize(to: CGRect(x: x, y: centerY - size.height / 2, width: size.width, height: size.height))
            let kids = visibleChildren(id)
            guard !kids.isEmpty else { return }
            let kidsTotal = kids.reduce(CGFloat(0)) { $0 + subtreeHeight($1.id) }
                + CGFloat(max(0, kids.count - 1)) * verticalGap
            var cursorY = centerY - kidsTotal / 2
            let childX = x + size.width + horizontalGap
            for child in kids {
                let h = subtreeHeight(child.id)
                place(child.id, x: childX, centerY: cursorY + h / 2)
                cursorY += h + verticalGap
            }
        }

        _ = subtreeHeight(rootID)
        place(rootID, x: rootAnchor.x, centerY: rootAnchor.y)
    }

    static func idealMindNodeSize(text: String, level: Int, fontSize: CGFloat?) -> CGSize {
        let display = text.isEmpty ? (level == 0 ? "中心主题" : "分支主题") : text
        let pt = fontSize ?? (level == 0 ? 17 : level == 1 ? 14 : 13.5)
        let weight: NSFont.Weight = level == 0 ? .semibold : level == 1 ? .medium : .regular
        let font = NSFont.systemFont(ofSize: pt, weight: weight)
        let measured = (display as NSString).boundingRect(
            with: CGSize(width: 260, height: 140),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font]
        )
        let padX: CGFloat = level == 0 ? 28 : level == 1 ? 22 : 18
        let padY: CGFloat = level == 0 ? 14 : level == 1 ? 10 : 8
        let minW: CGFloat = level == 0 ? 132 : level == 1 ? 82 : 76
        let minH: CGFloat = level == 0 ? 52 : level == 1 ? 38 : 34
        return CGSize(width: max(minW, ceil(measured.width) + padX * 2),
                      height: max(minH, ceil(measured.height) + padY * 2))
    }

    static func starterMindMap(at origin: CGPoint = .zero, ink: WhiteboardElement.Ink = .blue) -> Self {
        var root = WhiteboardElement(kind: .mind, ink: ink, points: [], text: "中心主题")
        root.mindLevel = 0
        root.mindLineStyle = .curve
        root.resize(to: CGRect(origin: origin, size: idealMindNodeSize(text: root.text, level: 0, fontSize: nil)))
        let branches = (1...3).map { index in
            var node = WhiteboardElement(kind: .mind, ink: ink, points: [], text: "分支主题 \(index)")
            node.mindParentID = root.id
            node.mindLevel = 1
            node.resize(to: CGRect(x: origin.x + 210, y: origin.y + CGFloat(index - 2) * 56, width: 108, height: 38))
            return node
        }
        var board = Self()
        board.elements = [root] + branches
        board.layoutMindMap(rootID: root.id)
        return board
    }

    func drawMindMapChrome(in context: GraphicsContext) {
        let hidden = hiddenMindElementIDs
        let visibleElements = elements.filter { !hidden.contains($0.id) }
        let byID = Dictionary(visibleElements.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let colors = Theme.colors

        // 1. 外框（Boundary）
        for element in visibleElements where element.kind == .mind && element.mindBoundary == true {
            let subtree = mindSubtreeBounds(of: element.id, hidden: hidden)
            guard !subtree.isNull else { continue }
            let frameRect = subtree.insetBy(dx: -16, dy: -14)
            let path = Path(roundedRect: frameRect, cornerRadius: 14)
            context.fill(path, with: .color(colors.accentSoft.color.opacity(0.38)))
            context.stroke(path, with: .color(colors.accent.color.opacity(0.62)),
                           style: StrokeStyle(lineWidth: 1.4, lineCap: .round, dash: [6, 4]))
        }

        // 2. XMind 2021 有机分支曲线 / 折线 / 直线
        for child in visibleElements where child.kind == .mind {
            guard let parentID = child.mindParentID, let parent = byID[parentID] else { continue }
            let root = byID[mindRootID(of: child.id)]
            let lineStyle = child.mindLineStyle ?? parent.mindLineStyle ?? root?.mindLineStyle ?? .curve
            let pBox = parent.bounds
            let cBox = child.bounds
            let start = CGPoint(x: pBox.maxX, y: pBox.midY)
            let end = CGPoint(x: cBox.minX, y: cBox.midY)
            let dx = max(12, end.x - start.x)
            let stubX = start.x + min(14, dx * 0.24)
            let path = Path { p in
                p.move(to: start)
                switch lineStyle {
                case .curve:
                    p.addLine(to: CGPoint(x: stubX, y: start.y))
                    let span = max(8, end.x - stubX)
                    p.addCurve(to: end,
                               control1: CGPoint(x: stubX + span * 0.44, y: start.y),
                               control2: CGPoint(x: stubX + span * 0.34, y: end.y))
                case .elbow:
                    let midX = start.x + dx * 0.45
                    p.addLine(to: CGPoint(x: midX, y: start.y))
                    p.addLine(to: CGPoint(x: midX, y: end.y))
                    p.addLine(to: end)
                case .straight:
                    p.addLine(to: end)
                }
            }
            context.stroke(path, with: .color(colors.ink2.color.opacity(0.75)),
                           style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
        }

        // 3. 概要花括号（Summary）
        for element in visibleElements where element.kind == .mind {
            guard let summary = element.mindSummary, !summary.isEmpty else { continue }
            let kids = mindChildren(of: element.id).filter { !hidden.contains($0.id) }
            let targetRect: CGRect
            if kids.isEmpty {
                targetRect = element.bounds
            } else {
                targetRect = kids.reduce(CGRect.null) { $0.union(mindSubtreeBounds(of: $1.id, hidden: hidden)) }
            }
            guard !targetRect.isNull else { continue }
            let bx = targetRect.maxX + 14
            let top = targetRect.minY + 4
            let bottom = targetRect.maxY - 4
            let midY = (top + bottom) / 2
            let w: CGFloat = 12
            let brace = Path { p in
                p.move(to: CGPoint(x: bx, y: top))
                p.addCurve(to: CGPoint(x: bx + w * 0.55, y: top + (midY - top) * 0.45),
                           control1: CGPoint(x: bx + w * 0.55, y: top),
                           control2: CGPoint(x: bx + w * 0.55, y: top + 6))
                p.addCurve(to: CGPoint(x: bx + w, y: midY),
                           control1: CGPoint(x: bx + w * 0.55, y: midY - 4),
                           control2: CGPoint(x: bx + w * 0.85, y: midY))
                p.addCurve(to: CGPoint(x: bx + w * 0.55, y: bottom - (bottom - midY) * 0.45),
                           control1: CGPoint(x: bx + w * 0.85, y: midY),
                           control2: CGPoint(x: bx + w * 0.55, y: midY + 4))
                p.addCurve(to: CGPoint(x: bx, y: bottom),
                           control1: CGPoint(x: bx + w * 0.55, y: bottom - 6),
                           control2: CGPoint(x: bx + w * 0.55, y: bottom))
            }
            context.stroke(brace, with: .color(colors.accent.color.opacity(0.8)),
                           style: StrokeStyle(lineWidth: 1.75, lineCap: .round))
            let label = Text(summary)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(colors.ink.color)
            let resolved = context.resolve(label)
            let measured = resolved.measure(in: CGSize(width: 160, height: 32))
            let pill = CGRect(x: bx + w + 8, y: midY - (measured.height + 12) / 2,
                              width: measured.width + 18, height: measured.height + 12)
            context.fill(Path(roundedRect: pill, cornerRadius: 7), with: .color(colors.raised.color))
            context.stroke(Path(roundedRect: pill, cornerRadius: 7), with: .color(colors.accent.color.opacity(0.45)), lineWidth: 1)
            context.draw(resolved, at: CGPoint(x: pill.midX, y: pill.midY))
        }
    }

    var drawingOrder: [WhiteboardElement] {
        let hidden = hiddenMindElementIDs
        let visible = elements.filter { !hidden.contains($0.id) }
        let byID = Dictionary(visible.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return (visible.filter { $0.kind == .section } + visible.filter { $0.kind != .section }).map {
            $0.resolvingConnections(using: byID)
        }
    }

    var bounds: CGRect {
        drawingOrder.reduce(CGRect.null) { $0.union($1.visualBounds) }
    }

    var documentArtworkBounds: CGRect {
        let visible = drawingOrder
        var area = visible.reduce(CGRect.null) { accumulated, element in
            let bounds = element.visualBounds
            return accumulated.union(element.kind == .text ? bounds.insetBy(dx: -8, dy: -10) : bounds)
        }
        guard !area.isNull else { return area }
        if visible.contains(where: { $0.kind == .mind && $0.mindBoundary == true }) {
            area = area.insetBy(dx: -17, dy: -15)
        }
        if visible.contains(where: { $0.kind == .mind && !($0.mindSummary ?? "").isEmpty }) {
            area.size.width += 214
        }
        if visible.contains(where: { $0.kind == .section && !$0.text.isEmpty }) {
            area = area.union(area.offsetBy(dx: 0, dy: -13))
        }
        return area
    }
}

struct WhiteboardElement: Codable, Equatable, Identifiable {
    enum Kind: String, Codable, CaseIterable {
        case pen, rectangle, ellipse, arrow, text, sticky
        case rounded, diamond, triangle, line, marker, section, image, lane, mind, symbol

        var textEditable: Bool {
            switch self {
            case .pen, .marker, .image, .symbol: false
            default: true
            }
        }

        var usesFormattedText: Bool { self == .text || self == .sticky }

        var canConnect: Bool {
            switch self {
            case .pen, .marker, .line, .arrow, .section: false
            default: true
            }
        }

        var clickSize: CGSize? {
            switch self {
            case .pen, .marker, .line, .arrow: nil
            case .rectangle, .rounded, .mind: CGSize(width: 144, height: 80)
            case .ellipse, .diamond, .triangle: CGSize(width: 104, height: 104)
            case .text: CGSize(width: 280, height: 116)
            case .sticky: CGSize(width: 180, height: 110)
            case .section: CGSize(width: 360, height: 202.5)
            case .lane: CGSize(width: 380, height: 212)
            case .image: CGSize(width: 240, height: 160)
            case .symbol: CGSize(width: 68, height: 68)
            }
        }
    }

    enum Ink: String, CaseIterable, Codable {
        case graphite, blue, green, orange

        var name: String {
            switch self {
            case .graphite: "石墨灰"
            case .blue: "蓝色"
            case .green: "绿色"
            case .orange: "橙色"
            }
        }

        var color: Color { Color(nsColor: nsColor) }

        var nsColor: NSColor {
            switch self {
            case .graphite: SkinColor("#1E293B", "#E2E8F0").nsColor()
            case .blue: SkinColor("#2E5BFF", "#6889FF").nsColor()
            case .green: SkinColor("#059669", "#34D399").nsColor()
            case .orange: SkinColor("#D97706", "#FBBF24").nsColor()
            }
        }
    }

    var id = UUID()
    var kind: Kind
    var ink: Ink
    var points: [CGPoint]
    var text = ""
    var rotation: CGFloat?
    var locked: Bool?
    var group: UUID?
    var startAttachment: UUID?
    var endAttachment: UUID?
    var thickness: CGFloat?
    var dashed: Bool?
    var noBorder: Bool?
    var fillOpacity: Double?
    var image: Data?
    var routed: Bool?
    var vertical: Bool?
    var fontSize: CGFloat?
    var bold: Bool?
    var appearance: Ink?
    var link: String?
    var dotted: Bool?
    var laneLabels: [String]?
    var textAlign: TextAlignment?
    var underline: Bool?
    var strikethrough: Bool?
    var usesPresetTextInk: Bool?
    var overrideRGBA: [Double]?
    var overrideFill: [Double]?
    var flippedHorizontal: Bool?
    var flippedVertical: Bool?
    var curve: Bool?
    var lineControl: CGPoint?
    var startCap: LineCap?
    var endCap: LineCap?
    var mindParentID: UUID?
    var mindLevel: Int?
    var mindCollapsed: Bool?
    var mindLineStyle: MindLineStyle?
    var mindBoundary: Bool?
    var mindSummary: String?

    enum MindLineStyle: String, CaseIterable, Codable {
        case curve, elbow, straight
        var title: String {
            switch self {
            case .curve: "有机曲线"
            case .elbow: "直角折线"
            case .straight: "直线"
            }
        }
    }

    enum LineCap: String, CaseIterable, Codable {
        case none, arrow, dot
        var title: String {
            switch self {
            case .none: "无"
            case .arrow: "箭头"
            case .dot: "圆点"
            }
        }
    }

    var controlPoint: CGPoint? {
        guard isLine, let start = points.first, let end = points.last else { return nil }
        if let lineControl { return lineControl }
        if curve == true {
            return CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2 - 55)
        }
        if routed == true {
            return CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
        }
        return nil
    }

    enum TextAlignment: String, Codable { case leading, center, trailing }

    var lanes: [String] { laneLabels ?? ["阶段 1", "阶段 2", "阶段 3"] }

    private func color(_ components: [Double]?, fallback: Color) -> Color {
        guard let components, components.count == 4,
              components.allSatisfy({ (0...1).contains($0) }) else { return fallback }
        return Color(red: components[0], green: components[1], blue: components[2], opacity: components[3])
    }

    var isStroke: Bool { kind == .pen || kind == .marker }
    var isLine: Bool { kind == .line || kind == .arrow }
    var canResize: Bool { !isStroke && !isLine && locked != true }

    var visualBounds: CGRect {
        guard let rotation, rotation != 0 else { return bounds }
        let width = abs(bounds.width * cos(rotation)) + abs(bounds.height * sin(rotation))
        let height = abs(bounds.width * sin(rotation)) + abs(bounds.height * cos(rotation))
        return CGRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2, width: width, height: height)
    }

    func resolvingConnections(using elements: [UUID: Self]) -> Self {
        guard isLine, let first = points.first, let last = points.last else { return self }
        let from = startAttachment.flatMap { elements[$0]?.visualBounds }
        let to = endAttachment.flatMap { elements[$0]?.visualBounds }
        let start = from.map { Self.boundary(of: $0, towards: to?.center ?? last) } ?? first
        let end = to.map { Self.boundary(of: $0, towards: from?.center ?? first) } ?? last
        var result = self
        if routed == true && curve != true {
            let middle = lineControl?.x ?? (start.x + end.x) / 2
            result.points = [start, CGPoint(x: middle, y: start.y), CGPoint(x: middle, y: end.y), end]
        } else {
            result.points = [start, end]
        }
        return result
    }

    private static func boundary(of rect: CGRect, towards point: CGPoint) -> CGPoint {
        let dx = point.x - rect.midX, dy = point.y - rect.midY
        let factor = max(abs(dx) / max(1, rect.width / 2), abs(dy) / max(1, rect.height / 2))
        guard factor > 0 else { return rect.center }
        return CGPoint(x: rect.midX + dx / factor, y: rect.midY + dy / factor)
    }

    mutating func move(by size: CGSize) {
        points = points.map { CGPoint(x: $0.x + size.width, y: $0.y + size.height) }
        if let lineControl { self.lineControl = CGPoint(x: lineControl.x + size.width, y: lineControl.y + size.height) }
    }

    mutating func resize(to rect: CGRect) {
        points = [rect.origin, CGPoint(x: rect.maxX, y: rect.maxY)]
    }

    var bounds: CGRect {
        guard let origin = points.first else { return .zero }
        if kind == .text {
            let footprint = points.reduce(CGRect(origin: origin, size: .zero)) {
                $0.union(CGRect(origin: $1, size: .zero))
            }
            let width = max(200, points.count > 1 ? footprint.width : 280)
            let style = WhiteboardTextStyle(element: self)
            let fittingHeight = style.requiredHeight(for: text, width: width - 2 * Self.textCardHorizontalInset, editing: true)
            return CGRect(origin: footprint.origin, size: CGSize(
                width: width, height: max(104, footprint.height, fittingHeight + 2 * Self.textCardVerticalInset)
            ))
        }
        if points.count > 1 && !isLine && !isStroke {
            return points.reduce(CGRect(origin: origin, size: .zero)) {
                $0.union(CGRect(origin: $1, size: .zero))
            }
        }
        switch kind {
        case .sticky:
            return CGRect(origin: origin, size: CGSize(width: 180, height: 110))
        default:
            return renderedPoints.reduce(CGRect(origin: origin, size: .zero)) {
                $0.union(CGRect(origin: $1, size: .zero))
            }
        }
    }

    private var renderedPoints: [CGPoint] {
        guard curve == true, isLine, let first = points.first, let last = points.last, let controlPoint else { return points }
        return (0...24).map { index in
            let t = CGFloat(index) / 24
            let a = (1 - t) * (1 - t), b = 2 * t * (1 - t), c = t * t
            return CGPoint(x: a * first.x + b * controlPoint.x + c * last.x,
                           y: a * first.y + b * controlPoint.y + c * last.y)
        }
    }

    func contains(_ point: CGPoint, tolerance: CGFloat, precise: Bool = false) -> Bool {
        let angle = -(rotation ?? 0)
        let x = point.x - bounds.midX, y = point.y - bounds.midY
        let point = CGPoint(x: bounds.midX + x * cos(angle) - y * sin(angle),
                            y: bounds.midY + x * sin(angle) + y * cos(angle))
        guard bounds.insetBy(dx: -tolerance, dy: -tolerance).contains(point) else { return false }
        if !isStroke && !isLine {
            return !precise || flippedShapePath?.contains(point) != false
        }
        let visible = renderedPoints
        return zip(visible, visible.dropFirst()).contains { start, end in
            let dx = end.x - start.x
            let dy = end.y - start.y
            let lengthSquared = dx * dx + dy * dy
            guard lengthSquared > 0 else { return hypot(point.x - start.x, point.y - start.y) <= tolerance }
            let progress = ((point.x - start.x) * dx + (point.y - start.y) * dy) / lengthSquared
            let t = min(1, max(0, progress))
            return hypot(point.x - start.x - dx * t, point.y - start.y - dy * t) <= tolerance
        }
    }

    private var shapePath: Path? {
        let box = bounds
        switch kind {
        case .rectangle, .lane: return Path(roundedRect: box, cornerRadius: 4)
        case .ellipse: return Path(ellipseIn: box)
        case .rounded: return Path(roundedRect: box, cornerRadius: 11)
        case .mind: return Path(roundedRect: box, cornerRadius: (mindLevel ?? (mindParentID == nil ? 0 : 1)) == 0 ? 10 : 8)
        case .sticky: return Path(roundedRect: box, cornerRadius: 8)
        case .section: return Path(roundedRect: box, cornerRadius: 14)
        case .diamond, .triangle:
            return Path { path in
                path.move(to: CGPoint(x: box.midX, y: box.minY))
                path.addLine(to: CGPoint(x: box.maxX, y: kind == .diamond ? box.midY : box.maxY))
                if kind == .diamond { path.addLine(to: CGPoint(x: box.midX, y: box.maxY)) }
                path.addLine(to: CGPoint(x: box.minX, y: kind == .diamond ? box.midY : box.maxY))
                path.closeSubpath()
            }
        default: return nil
        }
    }

    private var flippedShapePath: Path? {
        guard let shapePath else { return nil }
        let x: CGFloat = flippedHorizontal == true ? -1 : 1
        let y: CGFloat = flippedVertical == true ? -1 : 1
        return shapePath.applying(CGAffineTransform(a: x, b: 0, c: 0, d: y,
                                                   tx: bounds.midX * (1 - x), ty: bounds.midY * (1 - y)))
    }

    private func drawCap(_ cap: LineCap, at point: CGPoint, from neighbor: CGPoint, in context: GraphicsContext, color: Color) {
        switch cap {
        case .none: break
        case .dot:
            let box = CGRect(x: point.x - 3.5, y: point.y - 3.5, width: 7, height: 7)
            context.fill(Path(ellipseIn: box), with: .color(color))
        case .arrow:
            let angle = atan2(point.y - neighbor.y, point.x - neighbor.x)
            let length = min(14, hypot(point.x - neighbor.x, point.y - neighbor.y) / 2)
            let path = Path { path in
                for side in [-0.48, 0.48] {
                    path.move(to: point)
                    path.addLine(to: CGPoint(x: point.x - length * cos(angle + side),
                                              y: point.y - length * sin(angle + side)))
                }
            }
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: thickness ?? 2.2, lineCap: .round))
        }
    }

    mutating func applyStyle(of other: Self) {
        ink = other.ink
        usesPresetTextInk = other.usesPresetTextInk
        appearance = other.appearance
        overrideRGBA = other.overrideRGBA
        overrideFill = other.overrideFill
        thickness = other.thickness
        fillOpacity = other.fillOpacity
        dashed = other.dashed
        dotted = other.dotted
        noBorder = other.noBorder
        fontSize = other.fontSize
        bold = other.bold
        underline = other.underline
        strikethrough = other.strikethrough
        textAlign = other.textAlign
    }

    var centersCanvasText: Bool {
        [.rectangle, .rounded, .ellipse, .diamond, .triangle, .mind].contains(kind)
    }

    var canvasTextAlignment: TextAlignment {
        textAlign ?? (centersCanvasText ? .center : .leading)
    }

    private static let textCardHorizontalInset: CGFloat = 16
    private static let textCardVerticalInset: CGFloat = 13

    var canvasTextArea: CGRect {
        let box = bounds
        if kind == .text {
            return box.insetBy(dx: Self.textCardHorizontalInset, dy: Self.textCardVerticalInset)
        }
        if kind == .mind {
            return box.insetBy(dx: (mindLevel ?? (mindParentID == nil ? 0 : 1)) == 0 ? 12 : 10, dy: 4)
        }
        if isLine { return CGRect(x: box.midX - 100, y: box.midY - 30, width: 200, height: 28) }
        if kind == .lane { return CGRect(x: box.minX + 8, y: box.minY + 5, width: max(1, box.width - 16), height: 24) }
        if [.diamond, .triangle, .ellipse].contains(kind) {
            return box.insetBy(dx: box.width * 0.22, dy: box.height * 0.22)
        }
        let dx = min(6, box.width * 0.25)
        let dy = min(4, box.height * 0.25)
        return box.insetBy(dx: dx, dy: dy)
    }

    func canvasTextColor(in colorScheme: ColorScheme = .light) -> Color {
        if kind == .sticky { return .black }
        if kind == .text {
            if colorScheme == .dark {
                if link != nil { return Theme.colors.accent.color }
                let usesDefaultInk = ink == .graphite || (ink == .blue && usesPresetTextInk != true)
                return color(overrideRGBA, fallback: usesDefaultInk ? Theme.colors.ink.color : ink.color)
            }
            if link != nil { return Color(red: 0.15, green: 0.33, blue: 0.81) }
            let bodyInk = Theme.colors.ink
            let defaultInk = SkinColor(bodyInk.light, bodyInk.light).color
            let paperInk: Color = switch ink {
            case .graphite: defaultInk
            case .blue: usesPresetTextInk == true ? Color(red: 0.15, green: 0.25, blue: 0.47) : defaultInk
            case .green: Color(red: 0.08, green: 0.36, blue: 0.27)
            case .orange: Color(red: 0.47, green: 0.25, blue: 0.09)
            }
            return color(overrideRGBA, fallback: paperInk)
        }
        if kind != .mind {
            return link == nil ? color(overrideRGBA, fallback: ink.color) : .blue
        }
        let level = mindLevel ?? (mindParentID == nil ? 0 : 1)
        let colors = Theme.colors
        if level != 0 { return link == nil ? colors.ink.color : colors.accent.color }
        guard overrideFill != nil || appearance != nil else { return colors.accentInk }
        return (fillOpacity ?? 1) >= 0.7 ? Self.contrastInk(for: overrideFill, fallbackInk: appearance) : colors.ink.color
    }

    func draw(in context: GraphicsContext, selected: Bool, collapsedChildCount: Int = 0,
              hidesText: Bool = false, colorScheme: ColorScheme) {
        var context = context
        let box = bounds
        if let rotation, rotation != 0 {
            context.translateBy(x: box.midX, y: box.midY)
            context.rotate(by: .radians(rotation))
            context.translateBy(x: -box.midX, y: -box.midY)
        }
        if kind == .mind {
            var node = self
            if hidesText { node.text = "" }
            node.drawMindNode(in: context, box: box, selected: selected, collapsedChildCount: collapsedChildCount)
            return
        }
        if kind == .text {
            let paper = Path(roundedRect: box, cornerRadius: 12)
            if colorScheme == .light {
                context.drawLayer { layer in
                    layer.addFilter(.shadow(color: Color.black.opacity(0.18), radius: 7, x: 0, y: 3))
                    layer.fill(paper, with: .color(.white))
                }
            }
            if selected || colorScheme == .light {
                context.stroke(paper, with: .color(selected ? Theme.colors.accent.color : Color.black.opacity(0.13)),
                               lineWidth: selected ? 1.5 : 1)
            }
        }
        let inkColor = color(overrideRGBA, fallback: ink.color)
        let width = thickness ?? (kind == .marker ? 13 : 2.2)
        let stroke = StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: dotted == true ? [1, 4] : dashed == true ? [7, 5] : [])
        if let path = flippedShapePath {
            let fill = color(overrideFill, fallback: appearance?.color ??
                (kind == .sticky ? Color(red: 1, green: 0.95, blue: 0.70) : inkColor))
            let stickyOpacity = colorScheme == .dark ? 0.64 : 0.82
            context.fill(path, with: .color(fill.opacity(fillOpacity ?? (kind == .sticky ? stickyOpacity : 0.09))))
            if noBorder != true {
                context.stroke(path, with: .color(inkColor.opacity(kind == .section || kind == .sticky ? 0.46 : 1)), style: stroke)
            }
            if kind == .lane, !lanes.isEmpty {
                let count = CGFloat(lanes.count)
                for (index, name) in lanes.enumerated() {
                    let portion = CGFloat(index) / count
                    let start = vertical == true ? CGPoint(x: box.minX + box.width * portion, y: box.minY)
                        : CGPoint(x: box.minX, y: box.minY + box.height * portion)
                    let end = vertical == true ? CGPoint(x: start.x, y: box.maxY) : CGPoint(x: box.maxX, y: start.y)
                    if index > 0 { context.stroke(Path { $0.move(to: start); $0.addLine(to: end) }, with: .color(inkColor), lineWidth: 1) }
                    let label = Text(name).font(.system(size: 12, weight: .medium)).foregroundStyle(inkColor)
                    context.draw(label, at: CGPoint(x: start.x + 8, y: start.y + (index == 0 ? 23 : 6)), anchor: .topLeading)
                }
            }
        } else if isStroke || isLine {
            guard let start = points.first, let end = points.last else { return }
            let path = Path { path in
                if curve == true, isLine, let controlPoint {
                    path.move(to: start)
                    path.addQuadCurve(to: end, control: controlPoint)
                } else {
                    path.addLines(points)
                }
            }
            context.stroke(path, with: .color(inkColor.opacity(kind == .marker ? 0.36 : 1)), style: stroke)
            if isLine {
                let before = curve == true ? controlPoint : points.dropLast().last
                let after = curve == true ? controlPoint : points.dropFirst().first
                if let before { drawCap(endCap ?? (kind == .arrow ? .arrow : .none), at: end, from: before, in: context, color: inkColor) }
                if let after { drawCap(startCap ?? .none, at: start, from: after, in: context, color: inkColor) }
            }
        } else if kind == .image, let image, let source = NSImage(data: image) {
            context.draw(Image(nsImage: source), in: box)
        } else if kind == .symbol {
            if text.hasPrefix("symbol:") {
                context.draw(Image(systemName: String(text.dropFirst(7))).resizable(), in: box.insetBy(dx: 14, dy: 14))
            } else {
                context.draw(Text(text).font(.system(size: min(box.width, box.height) * 0.70)), at: box.center)
            }
        }

        if kind.textEditable, !text.isEmpty, !hidesText {
            if kind == .section {
                let badge = Text(text)
                    .font(.system(size: fontSize ?? 12, weight: .semibold))
                    .foregroundStyle(Color.white)
                let resolved = context.resolve(badge)
                let measured = resolved.measure(in: CGSize(width: max(80, box.width - 32), height: 28))
                let pillRect = CGRect(x: box.minX + 12, y: box.minY - 13,
                                      width: measured.width + 20, height: 26)
                context.fill(Path(roundedRect: pillRect, cornerRadius: 7), with: .color(inkColor))
                context.draw(resolved, at: CGPoint(x: pillRect.midX, y: pillRect.midY))
            } else if kind.usesFormattedText {
                let area = canvasTextArea
                let formatted = WhiteboardTextStyle(element: self, colorScheme: colorScheme).format(text)
                context.withCGContext { graphics in
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current = NSGraphicsContext(cgContext: graphics, flipped: true)
                    graphics.saveGState()
                    graphics.clip(to: area)
                    formatted.draw(with: area, options: [.usesLineFragmentOrigin, .usesFontLeading])
                    graphics.restoreGState()
                    NSGraphicsContext.restoreGraphicsState()
                }
            } else {
                let textArea = canvasTextArea
                let label = Text(text)
                    .font(.system(size: fontSize ?? 16, weight: bold == true ? .semibold : .regular))
                    .underline(underline == true || link != nil)
                    .strikethrough(strikethrough == true)
                    .foregroundStyle(canvasTextColor())
                let resolved = context.resolve(label)
                let measure = resolved.measure(in: textArea.size)
                let x: CGFloat
                switch canvasTextAlignment {
                case .leading: x = textArea.minX
                case .center: x = textArea.midX - measure.width / 2
                case .trailing: x = textArea.maxX - measure.width
                }
                let y = centersCanvasText ? textArea.midY - min(textArea.height, measure.height) / 2 : textArea.minY
                context.draw(resolved, in: CGRect(x: x, y: y, width: min(textArea.width, max(1, measure.width)),
                                                  height: max(1, textArea.maxY - y)))
            }
        }
        if selected, kind != .text {
            context.stroke(Path(roundedRect: box.insetBy(dx: -2, dy: -2), cornerRadius: kind == .section ? 16 : 11),
                           with: .color(Theme.colors.accent.color), lineWidth: 1.6)
        }
    }

    private func drawMindNode(in context: GraphicsContext, box: CGRect, selected: Bool, collapsedChildCount: Int) {
        let colors = Theme.colors
        let level = mindLevel ?? (mindParentID == nil ? 0 : 1)
        let radius: CGFloat = level == 0 ? 10 : 8
        let shape = Path(roundedRect: box, cornerRadius: radius)

        let hasCustomFill = overrideFill != nil || appearance != nil
        let fillColor: Color
        let borderColor: Color?
        let borderWidth: CGFloat

        if hasCustomFill {
            let custom = color(overrideFill, fallback: appearance?.color ?? colors.accent.color)
            fillColor = custom.opacity(fillOpacity ?? (level == 0 ? 1.0 : 0.16))
            borderColor = noBorder == true ? nil : custom.opacity(level == 0 ? 0.0 : 0.45)
            borderWidth = thickness ?? 1.2
        } else {
            switch level {
            case 0:
                fillColor = colors.accent.color
                borderColor = nil
                borderWidth = 0
            case 1:
                fillColor = colors.raised.color
                borderColor = noBorder == true ? nil : colors.hairline.color
                borderWidth = thickness ?? 1.0
            default:
                fillColor = colors.canvas.color
                borderColor = noBorder == true ? nil : colors.separatorStrong.color.opacity(0.75)
                borderWidth = thickness ?? 1.1
            }
        }

        context.fill(shape, with: .color(fillColor))
        if let borderColor, borderWidth > 0 {
            let strokeStyle = StrokeStyle(
                lineWidth: borderWidth,
                lineCap: .round,
                lineJoin: .round,
                dash: dotted == true ? [1, 4] : dashed == true ? [6, 4] : []
            )
            context.stroke(shape, with: .color(borderColor), style: strokeStyle)
        }

        if !text.isEmpty {
            let defaultFontSize: CGFloat = level == 0 ? 17 : level == 1 ? 14 : 13.5
            let weight: Font.Weight = bold == true ? .bold : level == 0 ? .semibold : level == 1 ? .medium : .regular
            let textArea = canvasTextArea
            let label = Text(text)
                .font(.system(size: fontSize ?? defaultFontSize, weight: weight))
                .underline(underline == true || link != nil)
                .strikethrough(strikethrough == true)
                .foregroundStyle(canvasTextColor())
            let resolved = context.resolve(label)
            let measured = resolved.measure(in: textArea.size)
            let x: CGFloat
            switch canvasTextAlignment {
            case .leading: x = textArea.minX
            case .center: x = textArea.midX - measured.width / 2
            case .trailing: x = textArea.maxX - measured.width
            }
            let y = textArea.midY - min(textArea.height, measured.height) / 2
            context.draw(resolved, in: CGRect(x: x, y: y, width: min(textArea.width, max(1, measured.width)),
                                              height: max(1, textArea.maxY - y)))
        }

        // XMind 2021 风格双层选中聚焦环
        if selected {
            let outerRect = box.insetBy(dx: -3.5, dy: -3.5)
            context.stroke(Path(roundedRect: outerRect, cornerRadius: radius + 3),
                           with: .color(colors.accent.color), lineWidth: 2.0)
        }

        // 折叠分支子节点数量徽章
        if mindCollapsed == true && collapsedChildCount > 0 {
            let badgeRadius: CGFloat = 9
            let badgeCenter = CGPoint(x: box.maxX + 12, y: box.midY)
            let badgeRect = CGRect(x: badgeCenter.x - badgeRadius, y: badgeCenter.y - badgeRadius,
                                   width: badgeRadius * 2, height: badgeRadius * 2)
            let badgePath = Path(ellipseIn: badgeRect)
            context.fill(badgePath, with: .color(colors.accentSoft.color))
            context.stroke(badgePath, with: .color(colors.accent.color), lineWidth: 1.2)
            let countText = Text("\(collapsedChildCount)")
                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                .foregroundStyle(colors.accent.color)
            context.draw(countText, at: badgeCenter)
        }
    }

    private static func contrastInk(for rgba: [Double]?, fallbackInk: Ink?) -> Color {
        if let rgba, rgba.count >= 3 {
            func channel(_ c: Double) -> Double {
                c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
            }
            let lum = 0.2126 * channel(rgba[0]) + 0.7152 * channel(rgba[1]) + 0.0722 * channel(rgba[2])
            let whiteRatio = 1.05 / (lum + 0.05)
            let darkRatio = (lum + 0.05) / 0.05
            return whiteRatio >= darkRatio ? .white : Color(red: 20.0 / 255.0, green: 23.0 / 255.0, blue: 31.0 / 255.0)
        }
        if fallbackInk == .orange {
            return Color(red: 20.0 / 255.0, green: 23.0 / 255.0, blue: 31.0 / 255.0)
        }
        return .white
    }
}

extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
}


struct WhiteboardArtwork: View {
    let board: Whiteboard
    var transparent = false
    var documentScale: CGFloat?
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var skins = SkinStore.shared

    var body: some View {
        let _ = skins.current.id
        Canvas { context, size in
            if !transparent && board.configuration.grid {
                let gap: CGFloat = 18
                let dots = Path { path in
                    for x in stride(from: gap / 2, to: size.width, by: gap) {
                        for y in stride(from: gap / 2, to: size.height, by: gap) {
                            path.addEllipse(in: CGRect(x: x, y: y, width: 1.3, height: 1.3))
                        }
                    }
                }
                context.fill(dots, with: .color(Theme.colors.separatorStrong.color.opacity(0.6)))
            }
            let content = documentScale == nil ? board.bounds : board.documentArtworkBounds
            guard !content.isNull, size.width > 40, size.height > 40 else { return }
            let zoom = documentScale ?? min(2, (size.width - 40) / max(1, content.width), (size.height - 40) / max(1, content.height))
            var drawing = context
            if documentScale != nil {
                drawing.translateBy(x: 8 - content.minX * zoom, y: 8 - content.minY * zoom)
            } else {
                drawing.translateBy(x: size.width / 2 - content.midX * zoom, y: size.height / 2 - content.midY * zoom)
            }
            drawing.scaleBy(x: zoom, y: zoom)
            board.drawMindMapChrome(in: drawing)
            for element in board.drawingOrder {
                let collapsedCount = element.mindCollapsed == true ? board.mindDescendants(of: element.id).count : 0
                element.draw(in: drawing, selected: false, collapsedChildCount: collapsedCount, colorScheme: colorScheme)
            }
        }
        .background(transparent ? Color.clear : board.configuration.theme.background)
    }
}

extension Whiteboard {
    @MainActor func previewPNG(scale: CGFloat = 1, transparent: Bool = false) -> Data? {
        let renderer = ImageRenderer(content: WhiteboardArtwork(board: self, transparent: transparent).frame(width: 800, height: 400))
        renderer.scale = scale
        guard let image = renderer.cgImage else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }
}

struct WhiteboardPreviewSettings: Codable, Equatable {
    enum Mode: String, CaseIterable, Codable {
        case embedded, overview

        var title: String {
            switch self {
            case .embedded: "嵌入展示"
            case .overview: "全景展示"
            }
        }

        var icon: String {
            switch self {
            case .embedded: "rectangle.inset.filled"
            case .overview: "arrow.up.left.and.arrow.down.right"
            }
        }
    }

    var mode: Mode = .embedded
    var zoom = 100

    var zoomSteps: [Int] {
        mode == .overview ? [25, 50, 75, 100] : [25, 50, 75, 100, 125, 150, 200]
    }
}

struct WhiteboardBlock: View {
    let board: Whiteboard
    let preview: WhiteboardPreviewSettings
    let availableWidth: CGFloat
    let edit: () -> Void
    let updatePreview: (WhiteboardPreviewSettings) -> Void
    let remove: () -> Void
    @State private var confirmsRemoval = false
    @State private var showsOptions = false
    @State private var isPreviewHovered = false

    private var showsControls: Bool { isPreviewHovered || showsOptions }

    private var smallerZoom: Int? { preview.zoomSteps.last(where: { $0 < preview.zoom }) }
    private var largerZoom: Int? { preview.zoomSteps.first(where: { $0 > preview.zoom }) }

    var body: some View {
        let bounds = board.documentArtworkBounds
        let scale = previewScale(for: bounds)
        let emptyShape = RoundedRectangle(cornerRadius: SkinMetrics.Radius.md, style: .continuous)
        Group {
            if bounds.isNull {
                Button(action: edit) {
                    ZStack {
                        emptyShape
                            .fill(Theme.colors.raised.color.opacity(isPreviewHovered ? 0.65 : 0.42))
                        emptyShape
                            .strokeBorder(isPreviewHovered ? Theme.colors.separatorStrong.color : Theme.colors.hairline.color,
                                          lineWidth: 1)
                        WorkspaceGlyph.board.icon(20, weight: .regular)
                            .foregroundStyle(Theme.colors.ink3.color.opacity(isPreviewHovered ? 0.72 : 0.45))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 88)
                    .contentShape(emptyShape)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("编辑空白白板")
            } else {
                let artworkWidth = max(42, ceil(bounds.width * scale) + 16)
                let artworkHeight = max(42, ceil(bounds.height * scale) + 16)
                ScrollView(.horizontal) {
                    Button(action: edit) {
                        WhiteboardArtwork(board: board, transparent: true, documentScale: scale)
                            .frame(width: artworkWidth, height: artworkHeight)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("白板预览")
                    .accessibilityAction(named: "编辑白板", edit)
                }
                .frame(height: artworkHeight)
                .accessibilityValue(preview.mode.title)
            }
        }
        .overlay(alignment: .topTrailing) {
            controls(scale: scale, hasArtwork: !bounds.isNull)
                .padding(8)
                .opacity(showsControls ? 1 : 0)
                .allowsHitTesting(showsControls)
                .accessibilityHidden(!showsControls)
        }
        .padding(.horizontal, SkinMetrics.editorTextInset)
        .contentShape(Rectangle())
        .onHover { isPreviewHovered = $0 }
        .animation(.easeOut(duration: 0.14), value: isPreviewHovered)
        .confirmationDialog("删除此白板？", isPresented: $confirmsRemoval) {
            Button("删除白板", role: .destructive, action: remove)
        }
    }

    private func previewScale(for bounds: CGRect) -> CGFloat {
        let zoom = CGFloat(preview.zoom) / 100
        guard preview.mode == .overview, !bounds.isNull else { return zoom }
        let widthLimit = max(1, floor(availableWidth) - 16)
        let heightLimit: CGFloat = 480 - 16
        return zoom * min(1, widthLimit / max(1, bounds.width), heightLimit / max(1, bounds.height))
    }

    private func controls(scale: CGFloat, hasArtwork: Bool) -> some View {
        let colors = Theme.colors
        let controlShape = RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous)
        return HStack(spacing: 7) {
            if hasArtwork {
                HStack(spacing: 2) {
                    zoomButton("缩小白板预览", icon: "minus", target: smallerZoom)
                    Button {
                        changeZoom(100)
                    } label: {
                        Text(Double(scale), format: .percent.precision(.fractionLength(0...1)))
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(colors.ink.color)
                            .frame(minWidth: 36, minHeight: 26)
                            .contentShape(controlShape)
                    }
                    .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: SkinMetrics.Radius.xs, style: .continuous))))
                    .disabled(preview.zoom == 100)
                    .help("重置白板预览比例")
                    .accessibilityLabel("重置白板预览比例")
                    .accessibilityValue(Text(Double(scale), format: .percent.precision(.fractionLength(0...1))))
                    zoomButton("放大白板预览", icon: "plus", target: largerZoom)
                }
                .padding(.horizontal, 2)
                .background(colors.raised.color, in: controlShape)
                .overlay { controlShape.strokeBorder(colors.hairline.color).allowsHitTesting(false) }
            }
            Button(action: edit) {
                Label("编辑白板", systemImage: "pencil")
            }
            .buttonStyle(PrismButtonStyle(prominent: true, height: 28, horizontalPadding: 10, fontSize: 11.5))
            Button { showsOptions.toggle() } label: {
                WorkspaceGlyph.more.icon(15)
            }
            .buttonStyle(PrismIconButtonStyle(size: 28, active: true, bordered: true))
            .popover(isPresented: $showsOptions, arrowEdge: .bottom) {
                previewOptions(hasArtwork: hasArtwork)
            }
            .help("白板展示选项")
            .accessibilityLabel("白板选项")
        }
    }

    private func previewOptions(hasArtwork: Bool) -> some View {
        VStack(spacing: 2) {
            ForEach(WhiteboardPreviewSettings.Mode.allCases, id: \.self) { mode in
                optionButton(mode.title, icon: mode.icon, checked: preview.mode == mode) {
                    if mode != preview.mode { updatePreview(WhiteboardPreviewSettings(mode: mode)) }
                }
                .disabled(!hasArtwork)
            }
            Divider().padding(.vertical, 3)
            optionButton("复制白板", icon: "doc.on.doc") { board.copyDocumentBlock() }
            optionButton("复制为图片", icon: "photo.on.rectangle") { board.copyImage() }
            Divider().padding(.vertical, 3)
            optionButton("删除白板", icon: "trash", destructive: true) { confirmsRemoval = true }
        }
        .padding(6)
        .frame(width: 166)
    }

    private func optionButton(_ title: String, icon: String, checked: Bool = false,
                              destructive: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            showsOptions = false
            action()
        } label: {
            HStack(spacing: 7) {
                Image(systemName: icon).frame(width: 16)
                Text(title)
                Spacer()
                if checked {
                    Image(systemName: "checkmark").foregroundStyle(Theme.colors.accent.color)
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(destructive ? Color.red : Theme.colors.ink.color)
            .padding(.horizontal, 7)
            .frame(height: 26)
            .contentShape(Rectangle())
        }
        .buttonStyle(SkinActionStyle())
        .accessibilityAddTraits(checked ? .isSelected : [])
    }

    private func zoomButton(_ title: String, icon: String, target: Int?) -> some View {
        Button {
            if let target { changeZoom(target) }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(target == nil ? Theme.colors.ink3.color : Theme.colors.ink.color)
                .frame(width: 24, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: SkinMetrics.Radius.xs, style: .continuous))))
        .disabled(target == nil)
        .accessibilityLabel(title)
        .help(title)
    }

    private func changeZoom(_ zoom: Int) {
        updatePreview(WhiteboardPreviewSettings(mode: preview.mode, zoom: zoom))
    }
}

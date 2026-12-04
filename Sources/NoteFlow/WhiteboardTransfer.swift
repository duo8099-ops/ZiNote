import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension Whiteboard {
    static let documentClipboardType = NSPasteboard.PasteboardType("com.noteflow.whiteboard-block")

    @MainActor func copyDocumentBlock(to pasteboard: NSPasteboard = .general) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        pasteboard.clearContents()
        pasteboard.setData(data, forType: Self.documentClipboardType)
        if let png = previewPNG() { pasteboard.setData(png, forType: .png) }
    }

    @MainActor func copyImage() {
        guard let data = previewPNG(scale: 2) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(data, forType: .png)
    }

    @MainActor func exportPicture(pdf: Bool, scale: CGFloat, transparent: Bool) throws {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [pdf ? .pdf : .png]
        panel.nameFieldStringValue = pdf ? "白板.pdf" : "白板.png"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if !pdf {
            guard let data = previewPNG(scale: scale, transparent: transparent) else {
                throw StorageLocationError("无法生成白板图片。")
            }
            try data.write(to: url, options: .atomic)
            return
        }
        try picturePDF(transparent: transparent).write(to: url, options: .atomic)
    }

    @MainActor func picturePDF(transparent: Bool) throws -> Data {
        let renderer = ImageRenderer(content: WhiteboardArtwork(board: self, transparent: transparent)
            .frame(width: 800, height: 400))
        let buffer = NSMutableData()
        guard let consumer = CGDataConsumer(data: buffer) else { throw StorageLocationError("无法生成白板 PDF。") }
        var rendered = false
        renderer.render { size, draw in
            var box = CGRect(origin: .zero, size: size)
            guard let context = CGContext(consumer: consumer, mediaBox: &box, nil) else { return }
            context.beginPDFPage(nil)
            draw(context)
            context.endPDFPage()
            context.closePDF()
            rendered = true
        }
        guard rendered else { throw StorageLocationError("无法生成白板 PDF。") }
        return buffer as Data
    }

    enum Template: String, CaseIterable, Identifiable {
        case flow, mind, lanes, retro
        var id: Self { self }
        var name: String {
            switch self {
            case .flow: "流程图"
            case .mind: "思维导图"
            case .lanes: "泳道图"
            case .retro: "项目复盘"
            }
        }

        var board: Whiteboard {
            func node(_ text: String, _ kind: WhiteboardElement.Kind, _ x: CGFloat, _ y: CGFloat,
                      _ width: CGFloat, _ height: CGFloat, _ ink: WhiteboardElement.Ink = .blue) -> WhiteboardElement {
                WhiteboardElement(kind: kind, ink: ink,
                    points: [CGPoint(x: x, y: y), CGPoint(x: x + width, y: y + height)], text: text)
            }
            func arrow(_ a: WhiteboardElement, _ b: WhiteboardElement) -> WhiteboardElement {
                WhiteboardElement(kind: .arrow, ink: .graphite, points: [a.bounds.center, b.bounds.center],
                                  startAttachment: a.id, endAttachment: b.id)
            }
            let elements: [WhiteboardElement]
            switch self {
            case .flow:
                let start = node("开始", .rounded, 0, 50, 110, 48)
                let step = node("处理", .rectangle, 160, 45, 110, 58)
                let decision = node("检查", .diamond, 320, 15, 116, 116, .orange)
                let end = node("完成", .rounded, 490, 50, 110, 48, .green)
                elements = [arrow(start, step), arrow(step, decision), arrow(decision, end), start, step, decision, end]
            case .mind:
                var main = node("中心主题", .mind, 0, 80, 140, 52)
                main.mindLevel = 0
                main.mindLineStyle = .curve
                let titles = ["分支主题 1", "分支主题 2", "分支主题 3"]
                let branches: [WhiteboardElement] = titles.enumerated().map { idx, title in
                    var branch = node(title, .mind, 200, CGFloat(idx) * 60, 108, 38)
                    branch.mindParentID = main.id
                    branch.mindLevel = 1
                    return branch
                }
                var mindBoard = Whiteboard(elements: [main] + branches)
                mindBoard.layoutMindMap(rootID: main.id)
                return mindBoard
            case .lanes:
                let lane = node("流程泳道", .lane, 0, 0, 535, 315)
                let first = node("提出需求", .rounded, 65, 37, 135, 45)
                let second = node("处理需求", .rounded, 230, 135, 135, 45)
                let third = node("验收", .rounded, 380, 236, 115, 45)
                elements = [lane, arrow(first, second), arrow(second, third), first, second, third]
            case .retro:
                elements = ["做得好", "待改进", "下一步"].enumerated().flatMap { index, title in
                    let x = CGFloat(index) * 218
                    return [node(title, .section, x, 0, 200, 224),
                            node("", .sticky, x + 20, 42, 160, 96, [.green, .orange, .blue][index])]
                }
            }
            return Whiteboard(elements: elements)
        }
    }
}

extension Whiteboard {
    static func importDrawIO(_ data: Data) throws -> Whiteboard {
        let document = try XMLDocument(data: data, options: [.nodeLoadExternalEntitiesNever])
        let diagrams = try document.nodes(forXPath: "/mxfile/diagram").compactMap { $0 as? XMLElement }
        if diagrams.isEmpty {
            let cells = try document.nodes(forXPath: "//mxGraphModel/root/mxCell").compactMap { $0 as? XMLElement }
            return try drawIOBoard(cells)
        }
        var all: [WhiteboardElement] = []
        var x: CGFloat = 0
        for page in diagrams {
            var cells = try page.nodes(forXPath: "./mxGraphModel/root/mxCell").compactMap { $0 as? XMLElement }
            if cells.isEmpty, let encoded = page.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
               let compressed = Data(base64Encoded: encoded),
               let bytes = try? (compressed as NSData).decompressed(using: .zlib),
               let decoded = String(data: bytes as Data, encoding: .utf8)?.removingPercentEncoding,
               let xml = decoded.data(using: .utf8) {
                let graph = try XMLDocument(data: xml, options: [.nodeLoadExternalEntitiesNever])
                cells = try graph.nodes(forXPath: "//mxGraphModel/root/mxCell").compactMap { $0 as? XMLElement }
            }
            guard let board = try? drawIOBoard(cells) else { continue }
            if diagrams.count == 1 { return board }
            let box = board.bounds
            let gap: CGFloat = 34
            let offset = CGSize(width: x + gap - box.minX, height: gap + 18 - box.minY)
            let name = page.attribute(forName: "name")?.stringValue ?? "页面 \(all.count + 1)"
            var section = WhiteboardElement(kind: .section, ink: .graphite, points: [], text: name)
            section.resize(to: CGRect(x: x, y: 0, width: box.width + gap * 2, height: box.height + gap * 2 + 18))
            all.append(section)
            all += board.elements.map { element in
                var item = element
                item.move(by: offset)
                return item
            }
            x += section.bounds.width + 84
        }
        guard !all.isEmpty else { throw StorageLocationError("文件中未找到可导入的 draw.io 图形或连线。") }
        return Whiteboard(elements: all)
    }

    private static func drawIOBoard(_ cells: [XMLElement]) throws -> Whiteboard {
        func attr(_ key: String, _ element: XMLElement) -> String? { element.attribute(forName: key)?.stringValue }
        func label(_ cell: XMLElement) -> String {
            (attr("value", cell) ?? "").replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        }
        func number(_ key: String, _ element: XMLElement) -> CGFloat? {
            guard let value = attr(key, element).flatMap(Double.init), value.isFinite, abs(value) < 1_000_000 else { return nil }
            return CGFloat(value)
        }
        var items: [WhiteboardElement] = []
        var nodes: [String: WhiteboardElement] = [:]
        var byCell: [String: XMLElement] = [:]
        for cell in cells { if let id = attr("id", cell) { byCell[id] = cell } }
        func offset(_ cell: XMLElement) -> CGPoint {
            var next = attr("parent", cell)
            var visited = Set<String>()
            var point = CGPoint.zero
            while let id = next, visited.insert(id).inserted, let parent = byCell[id] {
                if let geometry = parent.elements(forName: "mxGeometry").first {
                    point.x += number("x", geometry) ?? 0
                    point.y += number("y", geometry) ?? 0
                }
                next = attr("parent", parent)
            }
            return point
        }
        for cell in cells where attr("vertex", cell) == "1" {
            guard let id = attr("id", cell), let box = cell.elements(forName: "mxGeometry").first,
                  let width = number("width", box), let height = number("height", box), width > 0, height > 0 else { continue }
            let style = attr("style", cell) ?? ""
            let kind: WhiteboardElement.Kind = if style.contains("ellipse") { .ellipse }
                else if style.contains("rhombus") { .diamond }
                else if style.contains("triangle") { .triangle }
                else if style.contains("swimlane") { .lane }
                else if style.contains("rounded=1") { .rounded }
                else if style.hasPrefix("text;") { .text }
                else { .rectangle }
            let shift = offset(cell)
            var shape = WhiteboardElement(kind: kind, ink: .blue, points: [], text: label(cell))
            shape.resize(to: CGRect(x: (number("x", box) ?? 0) + shift.x, y: (number("y", box) ?? 0) + shift.y,
                                    width: width, height: height))
            nodes[id] = shape
            items.append(shape)
        }
        for cell in cells where attr("edge", cell) == "1" {
            let box = cell.elements(forName: "mxGeometry").first
            let from = attr("source", cell).flatMap { nodes[$0] }
            let to = attr("target", cell).flatMap { nodes[$0] }
            let shift = offset(cell)
            func endpoint(_ name: String) -> CGPoint? {
                guard let point = box?.elements(forName: "mxPoint").first(where: { attr("as", $0) == name }),
                      let x = number("x", point), let y = number("y", point) else { return nil }
                return CGPoint(x: x + shift.x, y: y + shift.y)
            }
            guard let start = from?.bounds.center ?? endpoint("sourcePoint"),
                  let end = to?.bounds.center ?? endpoint("targetPoint") else { continue }
            let style = attr("style", cell) ?? ""
            items.append(WhiteboardElement(kind: style.contains("endArrow=none") ? .line : .arrow,
                                          ink: .graphite, points: [start, end], text: label(cell),
                                          startAttachment: from?.id, endAttachment: to?.id,
                                          dashed: style.contains("dashed=1"), routed: style.contains("orthogonalEdgeStyle")))
        }
        guard !items.isEmpty else { throw StorageLocationError("文件中未找到可导入的 draw.io 图形或连线。") }
        return Whiteboard(elements: items)
    }

    static func importPlantUML(_ source: String) throws -> Whiteboard {
        var items: [WhiteboardElement] = []
        var actions: [WhiteboardElement] = []
        for line in source.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let title: String
            if trimmed == "start" { title = "开始" }
            else if trimmed == "stop" || trimmed == "end" { title = "结束" }
            else if trimmed.hasPrefix(":"), trimmed.hasSuffix(";"), trimmed.count > 2 {
                title = String(trimmed.dropFirst().dropLast())
            } else if trimmed.isEmpty || trimmed.hasPrefix("'") ||
                        trimmed.hasPrefix("@startuml") || trimmed == "@enduml" { continue }
            else { throw StorageLocationError("无法转换 PlantUML 指令「\(trimmed)」。当前支持顺序活动图。") }
            var node = WhiteboardElement(kind: trimmed.hasPrefix(":") ? .rectangle : .rounded,
                                        ink: .blue, points: [], text: title)
            node.resize(to: CGRect(x: 0, y: CGFloat(actions.count) * 100, width: 200, height: 62))
            if let previous = actions.last {
                items.append(WhiteboardElement(kind: .arrow, ink: .graphite, points: [previous.bounds.center, node.bounds.center],
                                               startAttachment: previous.id, endAttachment: node.id))
            }
            actions.append(node)
        }
        guard !actions.isEmpty else { throw StorageLocationError("请输入 PlantUML 活动图，例如 start、:处理;、stop。") }
        return Whiteboard(elements: items + actions)
    }
}

extension Whiteboard {
    static func importMermaid(_ source: String) throws -> Whiteboard {
        let content = source.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("%%") }
        guard let header = content.first, header.hasPrefix("flowchart ") || header.hasPrefix("graph ") else {
            throw StorageLocationError("支持以 flowchart 或 graph 开头的 Mermaid 流程图。")
        }
        let direction = header.split(whereSeparator: \.isWhitespace).last?.uppercased() ?? "TD"
        guard ["TD", "TB", "BT", "LR", "RL"].contains(direction) else {
            throw StorageLocationError("无法识别 Mermaid 的布局方向。")
        }
        let nodePattern = try NSRegularExpression(pattern: #"^([\p{L}\p{N}_-]+)\s*(?:\[([^\]]*)\]|\(([^)]*)\)|\{([^}]*)\})?$"#)
        let edgePattern = try NSRegularExpression(pattern: #"^(.*?)\s*(-->|---)\s*(?:\|([^|]*)\|\s*)?(.*?)$"#)
        var ordered: [String] = []
        var nodes: [String: WhiteboardElement] = [:]
        var edges: [(String, String, WhiteboardElement.Kind, String)] = []
        func node(_ expression: String) throws -> String {
            let text = expression.trimmingCharacters(in: .whitespacesAndNewlines)
            let raw = text as NSString
            guard let match = nodePattern.firstMatch(in: text, range: NSRange(location: 0, length: raw.length)) else {
                throw StorageLocationError("无法识别的 Mermaid 节点「\(text)」。")
            }
            let key = raw.substring(with: match.range(at: 1))
            let labeled = (2...4).first { match.range(at: $0).location != NSNotFound }
            if nodes[key] == nil { ordered.append(key) }
            if nodes[key] == nil || labeled != nil {
                let kind: WhiteboardElement.Kind = labeled == 4 ? .diamond : labeled == 3 ? .rounded : .rectangle
                let title = labeled.map { raw.substring(with: match.range(at: $0)) } ?? key
                nodes[key] = WhiteboardElement(id: nodes[key]?.id ?? UUID(), kind: kind, ink: .blue,
                                               points: [], text: title.trimmingCharacters(in: CharacterSet(charactersIn: "\"")))
            }
            return key
        }
        for line in content.dropFirst() {
            let clean = String(line.last == ";" ? line.dropLast() : Substring(line))
            let raw = clean as NSString
            if let match = edgePattern.firstMatch(in: clean, range: NSRange(location: 0, length: raw.length)) {
                let from = try node(raw.substring(with: match.range(at: 1)))
                let to = try node(raw.substring(with: match.range(at: 4)))
                let edge = raw.substring(with: match.range(at: 2))
                let label = match.range(at: 3).location == NSNotFound ? "" : raw.substring(with: match.range(at: 3))
                edges.append((from, to, edge == "-->" ? .arrow : .line, label))
            } else {
                _ = try node(clean)
            }
        }
        guard !ordered.isEmpty else { throw StorageLocationError("流程图中没有可转换的节点。") }
        // Bound depth for cyclic graphs by expanding only previously discovered nodes.
        let targets = Set(edges.map { $0.1 })
        var levels: [String: Int] = [:]
        for root in ordered.filter({ !targets.contains($0) }) + ordered where levels[root] == nil {
            var queue = [root]
            levels[root] = 0
            var cursor = 0
            while cursor < queue.count {
                let current = queue[cursor]
                cursor += 1
                for edge in edges where edge.0 == current && levels[edge.1] == nil {
                    levels[edge.1] = (levels[current] ?? 0) + 1
                    queue.append(edge.1)
                }
            }
        }
        let horizontal = ["LR", "RL"].contains(direction)
        let reversing: CGFloat = ["RL", "BT"].contains(direction) ? -1 : 1
        var countPerLevel: [Int: Int] = [:]
        for key in ordered {
            let level = levels[key] ?? 0
            let row = countPerLevel[level, default: 0]
            countPerLevel[level] = row + 1
            let main = CGFloat(level) * reversing * (horizontal ? 240 : 145)
            let cross = CGFloat(row) * (horizontal ? 110 : 210)
            nodes[key]?.resize(to: CGRect(x: horizontal ? main : cross, y: horizontal ? cross : main, width: 142, height: 66))
        }
        let lines = edges.compactMap { from, to, kind, label -> WhiteboardElement? in
            guard let start = nodes[from], let end = nodes[to] else { return nil }
            return WhiteboardElement(kind: kind, ink: .graphite, points: [start.bounds.center, end.bounds.center],
                                     text: label, startAttachment: start.id, endAttachment: end.id)
        }
        return Whiteboard(elements: lines + ordered.compactMap { nodes[$0] })
    }
}

import AppKit
import libxml2

/// Translates browser clipboard fragments to the same document structure used by Markdown notes.
struct ClipboardHTML {
    private typealias Node = UnsafeMutablePointer<xmlNode>
    private let image: ([String], String?) -> String

    static func markdown(from html: String, image: @escaping ([String], String?) -> String) -> String? {
        let options = HTML_PARSE_RECOVER.rawValue | HTML_PARSE_NOERROR.rawValue
            | HTML_PARSE_NOWARNING.rawValue | HTML_PARSE_NONET.rawValue
        let document = html.withCString {
            htmlReadMemory($0, Int32(html.utf8.count), nil, "UTF-8", Int32(options))
        }
        guard let document else { return nil }
        defer { xmlFreeDoc(document) }
        guard let root = xmlDocGetRootElement(document) else { return nil }
        let markdown = ClipboardHTML(image: image).render(root, depth: 0)
        let result = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        return result.isEmpty ? nil : result
    }

    private func name(_ node: Node) -> String {
        node.pointee.name.map { String(cString: $0) } ?? ""
    }

    private func attribute(_ key: String, _ node: Node) -> String? {
        let value = key.withCString { xmlGetProp(node, UnsafeRawPointer($0).assumingMemoryBound(to: UInt8.self)) }
        guard let value else { return nil }
        defer { xmlFree(value) }
        return String(cString: value)
    }

    private func children(_ node: Node) -> [Node] {
        var result: [Node] = []
        var child = node.pointee.children
        while let current = child {
            result.append(current)
            child = current.pointee.next
        }
        return result
    }

    private func skipped(_ node: Node) -> Bool {
        ["head", "script", "style", "button", "svg", "iframe", "object", "noscript", "template"].contains(name(node))
            || attribute("aria-hidden", node) == "true" || attribute("hidden", node) != nil
            || attribute("role", node) == "button"
    }

    private func render(_ node: Node, depth: Int, preservesLineBreaks: Bool = false) -> String {
        guard depth < 96 else { return "" }
        if node.pointee.type == XML_TEXT_NODE || node.pointee.type == XML_CDATA_SECTION_NODE {
            let text = node.pointee.content.map { String(cString: $0) } ?? ""
            if preservesLineBreaks {
                return escaped(text.replacingOccurrences(of: "\r\n", with: "\n"))
                    .replacingOccurrences(of: #"[\r\n\u2028\u2029]"#, with: "<br>", options: .regularExpression)
            }
            return escaped(text.replacingOccurrences(of: #"[\t\r\n\f ]+"#, with: " ", options: .regularExpression))
        }
        guard node.pointee.type == XML_ELEMENT_NODE, !skipped(node) else { return "" }
        let tag = name(node)
        switch tag {
        case "img":
            let sources = ["data-src", "src", "data-original"].compactMap { attribute($0, node) }
            let sets = ["srcset", "data-srcset"].compactMap { attribute($0, node) }
                .flatMap { $0.split(separator: ",").reversed().compactMap { $0.split(whereSeparator: \.isWhitespace).first.map(String.init) } }
            return image(sources + sets, attribute("alt", node))
        case "br": return "<br>"
        case "hr": return "\n\n---\n\n"
        case "ul", "ol": return "\n\n" + list(node, indent: 0, depth: depth + 1) + "\n\n"
        case "table": return table(node, depth: depth + 1)
        case "pre":
            let code = children(node).first { name($0) == "code" }
            let value = rawText(code ?? node, depth: depth + 1)
            let language = code.flatMap { attribute("class", $0) }?.split(whereSeparator: \.isWhitespace)
                .first { $0.hasPrefix("language-") }.map { String($0.dropFirst(9)) } ?? ""
            let fence = String(repeating: "`", count: max(3, backticks(in: value) + 1))
            return "\n\n\(fence)\(language)\n\(value)\(value.hasSuffix("\n") ? "" : "\n")\(fence)\n\n"
        case "code", "kbd":
            let value = rawText(node, depth: depth + 1)
            let fence = String(repeating: "`", count: backticks(in: value) + 1)
            let pad = value.hasPrefix("`") || value.hasSuffix("`") ? " " : ""
            return fence + pad + value + pad + fence
        default: break
        }
        var content = ""
        let whiteSpace = attribute("style", node)?.lowercased().split(separator: ";")
            .compactMap { declaration -> String? in
                let pair = declaration.split(separator: ":", maxSplits: 1)
                guard pair.count == 2, pair[0].trimmingCharacters(in: .whitespacesAndNewlines) == "white-space" else { return nil }
                return pair[1].trimmingCharacters(in: .whitespacesAndNewlines)
            }.last
        let childPreservesLineBreaks = whiteSpace.map {
            ["pre", "pre-wrap", "pre-line", "break-spaces"].contains($0)
        } ?? preservesLineBreaks
        for child in children(node) {
            let part = render(child, depth: depth + 1, preservesLineBreaks: childPreservesLineBreaks)
            if content.hasSuffix("\n"), part == " " { continue }
            if content.hasSuffix("\n\n"), part.hasPrefix("\n\n") {
                content += part.dropFirst(2)
            } else {
                content += part
            }
        }
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if tag.first == "h", tag.count == 2, let level = tag.last?.wholeNumberValue, (1...6).contains(level) {
            var title = trimmed
            // AppKit can express a heading's default weight as a bold wrapper.
            if title.count > 4, title.hasPrefix("**"), title.hasSuffix("**") {
                let inner = title.dropFirst(2).dropLast(2)
                if inner.range(of: #"(?<!\\)\*\*"#, options: .regularExpression) == nil {
                    title = String(inner)
                }
            }
            return "\n\n" + String(repeating: "#", count: level) + " " + title + "\n\n"
        }
        switch tag {
        case "p", "div", "section", "article", "header", "main", "figure", "figcaption":
            return trimmed.isEmpty ? "" : "\n\n" + trimmed + "\n\n"
        case "blockquote":
            return "\n\n" + trimmed.split(separator: "\n", omittingEmptySubsequences: false).map { "> " + $0 }.joined(separator: "\n") + "\n\n"
        case "strong", "b": return styled(content, marker: "**")
        case "em", "i": return styled(content, marker: "*")
        case "del", "s", "strike": return styled(content, marker: "~~")
        case "span":
            let style = attribute("style", node)?.lowercased().replacingOccurrences(of: " ", with: "") ?? ""
            var formatted = content
            if style.contains("font-weight:bold") || style.range(of: #"font-weight:[6-9]00"#, options: .regularExpression) != nil {
                formatted = styled(formatted, marker: "**")
            }
            if style.contains("font-style:italic") { formatted = styled(formatted, marker: "*") }
            if style.contains("line-through") { formatted = styled(formatted, marker: "~~") }
            return formatted
        case "a":
            guard let raw = attribute("href", node), let url = URL(string: raw),
                  ["https", "http", "mailto", "sandbox"].contains(url.scheme?.lowercased() ?? ""),
                  url.user == nil, url.password == nil, !trimmed.isEmpty,
                  !trimmed.hasPrefix("NFIMG") else { return content }
            let destination = url.absoluteString.replacingOccurrences(of: "(", with: "%28").replacingOccurrences(of: ")", with: "%29")
            return "[\(trimmed)](\(destination))"
        default: return content
        }
    }

    private func list(_ node: Node, indent: Int, depth: Int) -> String {
        guard depth < 96 else { return "" }
        let ordered = name(node) == "ol"
        let start = min(999_900_000, max(0, attribute("start", node).flatMap(Int.init) ?? 1))
        let padding = String(repeating: " ", count: indent)
        return children(node).filter { name($0) == "li" && !skipped($0) }.enumerated().map { index, item in
            let parts = children(item)
            let nested = parts.filter { ["ul", "ol"].contains(name($0)) }
            let checkbox = parts.first { name($0) == "input" && attribute("type", $0) == "checkbox" }
            let task = checkbox.map { attribute("checked", $0) == nil ? "[ ] " : "[x] " } ?? ""
            let text = parts.filter { !["ul", "ol"].contains(name($0)) }
                .map { render($0, depth: depth + 1) }.joined()
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: #"\s*\n\s*"#, with: " ", options: .regularExpression)
            let marker = ordered ? "\(start + index). " : "- "
            let sublists = nested.map { list($0, indent: indent + 2, depth: depth + 1) }
            return ([padding + marker + task + text] + sublists).joined(separator: "\n")
        }.joined(separator: "\n")
    }

    private func table(_ node: Node, depth: Int) -> String {
        let rows = children(node).flatMap { child -> [Node] in
            if name(child) == "tr" { return [child] }
            guard ["thead", "tbody", "tfoot"].contains(name(child)) else { return [] }
            return children(child).filter { name($0) == "tr" }
        }.map { children($0).filter { ["td", "th"].contains(name($0)) } }.filter { !$0.isEmpty }
        guard let header = rows.first, let width = rows.map(\.count).max(), width <= 100 else { return "" }
        func row(_ cells: [String]) -> String {
            "| " + (cells + Array(repeating: "", count: width - cells.count)).joined(separator: " | ") + " |"
        }
        let alignments = (0..<width).map { column -> String in
            guard column < header.count else { return "---" }
            let cell = header[column]
            let style = attribute("style", cell)?.lowercased().replacingOccurrences(of: " ", with: "") ?? ""
            let align = attribute("align", cell)?.lowercased()
            if align == "center" || style.contains("text-align:center") { return ":---:" }
            if align == "right" || style.contains("text-align:right") { return "---:" }
            return "---"
        }
        let content = rows.map { cells in
            row(cells.map {
                render($0, depth: depth).trimmingCharacters(in: .whitespacesAndNewlines)
                    .replacingOccurrences(of: #"\s*\n\s*"#, with: " ", options: .regularExpression)
            })
        }
        return "\n\n" + ([content[0], row(alignments)] + content.dropFirst()).joined(separator: "\n") + "\n\n"
    }

    private func rawText(_ node: Node, depth: Int) -> String {
        guard depth < 96 else { return "" }
        if node.pointee.type == XML_TEXT_NODE || node.pointee.type == XML_CDATA_SECTION_NODE {
            return node.pointee.content.map { String(cString: $0) } ?? ""
        }
        guard node.pointee.type == XML_ELEMENT_NODE, !skipped(node) else { return "" }
        if name(node) == "br" { return "\n" }
        return children(node).map { rawText($0, depth: depth + 1) }.joined()
    }

    private func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: #"([\\`*_{}\[\]<>()#+!|>~])"#, with: #"\\$1"#, options: .regularExpression)
    }

    private func styled(_ content: String, marker: String) -> String {
        let value = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, let range = content.range(of: value) else { return content }
        return String(content[..<range.lowerBound]) + marker + value + marker + content[range.upperBound...]
    }

    private func backticks(in text: String) -> Int {
        text.split(whereSeparator: { $0 != "`" }).map(\.count).max() ?? 0
    }
}

@MainActor enum PageCopyHTML {
    struct Content {
        let html: String
        let text: String
    }

    static func render(_ note: Note, skin: Skin, face: EditorTypeface, appearance: NSAppearance,
                       pageWidth: CGFloat) -> Content {
        var styles = ""
        var text = [note.name]
        let rows = (note.rows ?? []).map { row in
            if let code = row.codeBlock {
                text.append(code.text)
                return "<pre style=\"white-space:pre-wrap;\"><code>\(escape(code.text))</code></pre>"
            }
            if let board = row.whiteboard {
                text.append("白板")
                guard let png = board.previewPNG() else { return "<p>白板</p>" }
                return "<p><img alt=\"白板\" style=\"max-width:100%;height:auto;\" src=\"data:image/png;base64,\(png.base64EncodedString())\"></p>"
            }
            let multi = row.cells.count > 1
            let spacing: CGFloat = 0
            let padding: CGFloat = 20
            let available = pageWidth - 2 * skin.metrics.pageInset - CGFloat(row.cells.count - 1) * spacing
            let contentWidth = max(20, available / CGFloat(max(1, row.cells.count)) - (multi ? 2 * padding : 0))
            let columns = row.cells.enumerated().map { index, cell in
                let source = PageTextView.styledCopy(cell.attributed, skin: skin, face: face)
                let fragment = fragment(source, width: contentWidth, styleIndex: "n" + UUID().uuidString.replacingOccurrences(of: "-", with: ""))
                styles += fragment.css
                let plain = PageHeading.clipboardText(source.string, headings: PageHeading.read(source))
                text.append(plain.replacingOccurrences(of: MarkdownTable.emptyCell, with: ""))
                guard multi else { return fragment.body }
                let base = "flex:1 1 0;min-width:0;box-sizing:border-box;padding:\(padding)px;"
                let decoration = index == 0
                    ? ""
                    : "border-left:\(skin.metrics.hairlineWidth)px solid \(css(skin.colors.hairline, appearance));"
                return "<div style=\"\(base + decoration)\">\(fragment.body)</div>"
            }
            return multi ? "<section style=\"display:flex;gap:\(spacing)px;margin-bottom:28px;\">\(columns.joined())</section>" : columns.joined()
        }
        let title = "<div style=\"font-size:\(skin.type.titleSize)px;font-weight:\(skin.type.titleWeight == .medium ? 500 : 600);margin-bottom:18px;\">\(escape(note.name))</div>"
        let html = """
            <!doctype html><html><head><meta charset="utf-8"><style>\(styles)</style></head>
            <body><article style="max-width:\(pageWidth)px;color:\(css(skin.colors.ink, appearance));background-color:\(css(skin.colors.canvas, appearance));">\(title)\(rows.joined())</article></body></html>
            """
        return Content(html: html, text: text.joined(separator: "\n").trimmingCharacters(in: .newlines))
    }

    private static func fragment(_ source: NSAttributedString, width: CGFloat,
                                 styleIndex: String) -> (css: String, body: String) {
        let draft = NSMutableAttributedString(attributedString: source)
        var images: [(NSRange, String, String)] = []
        let full = NSRange(location: 0, length: draft.length)
        source.enumerateAttribute(.attachment, in: full) { value, range, _ in
            guard let attachment = value as? NSTextAttachment else { return }
            let marker = "nfImage" + UUID().uuidString.replacingOccurrences(of: "-", with: "")
            if let image = ArticlePaste.image(of: attachment), let tiff = image.tiffRepresentation,
               let bitmap = NSBitmapImageRep(data: tiff), let png = bitmap.representation(using: .png, properties: [:]) {
                let size = max(1, min(width, image.size.width))
                images.append((range, marker, "<img alt=\"图片\" style=\"max-width:100%;height:auto;\" width=\"\(Int(size))\" src=\"data:image/png;base64,\(png.base64EncodedString())\">"))
            } else {
                images.append((range, marker, "图片"))
            }
        }
        for (range, marker, _) in images.reversed() {
            draft.replaceCharacters(in: range, with: NSAttributedString(string: marker))
        }
        let data = try? draft.data(from: NSRange(location: 0, length: draft.length),
                                   documentAttributes: [.documentType: NSAttributedString.DocumentType.html,
                                                        .characterEncoding: String.Encoding.utf8.rawValue])
        guard let data, let raw = String(data: data, encoding: .utf8),
              let bodyStart = raw.range(of: "<body[^>]*>", options: .regularExpression),
              let bodyEnd = raw.range(of: "</body>", options: .backwards) else {
            return ("", "<div style=\"white-space:pre-wrap;\">\(escape(source.string))</div>")
        }
        let regex = #"\b([ps]\d+)\b"#
        var body = String(raw[bodyStart.upperBound..<bodyEnd.lowerBound])
            .replacingOccurrences(of: #"class="([ps]\d+)""#, with: "class=\"\(styleIndex)$1\"", options: .regularExpression)
            .replacingOccurrences(of: MarkdownTable.emptyCell, with: "")
        for (_, marker, html) in images { body = body.replacingOccurrences(of: marker, with: html) }
        let styleStart = raw.range(of: "<style[^>]*>", options: .regularExpression)
        let styleEnd = raw.range(of: "</style>")
        let css = if let styleStart, let styleEnd {
            String(raw[styleStart.upperBound..<styleEnd.lowerBound])
                .replacingOccurrences(of: regex, with: "\(styleIndex)$1", options: .regularExpression)
        } else { "" }
        return (css, body)
    }

    private static func css(_ color: SkinColor, _ appearance: NSAppearance, opacity: Double = 1) -> String {
        let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let hex = dark ? color.dark : color.light
        let alpha = opacity * (dark ? color.darkOpacity ?? 1 : color.lightOpacity ?? 1)
        return alpha == 1 ? hex : "\(hex)\(String(format: "%02X", Int((alpha * 255).rounded())))"
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}

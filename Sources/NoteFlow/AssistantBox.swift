import AppKit

enum AssistantReplyFormat: String, CaseIterable {
    case quote, dividers, highlight

    static let attribute = NSAttributedString.Key("NoteFlowAssistantReplyFormat")
    static let closingMarker = "<!-- noteflow:end-ai-reply -->"

    var openingMarker: String { "<!-- noteflow:ai-reply-\(rawValue) -->" }

    var title: String {
        switch self {
        case .quote: "引用"
        case .dividers: "上下分割线"
        case .highlight: "高亮"
        }
    }

    private var symbol: String {
        switch self {
        case .quote: "quote.opening"
        case .dividers: "line.3.horizontal"
        case .highlight: "highlighter"
        }
    }

    static func insertionMenu(_ insert: @escaping @MainActor (Self) -> Void) -> [PrismMenuEntry] {
        [.header("插入问答格式")] + allCases.map { format in
            .item(title: format.title, symbol: format.symbol) { insert(format) }
        }
    }

    func wrapMarkdown(_ body: String) -> String {
        switch self {
        case .quote: body.components(separatedBy: "\n").map { "> " + $0 }.joined(separator: "\n")
        case .dividers: "---\n\n" + body + "\n\n---"
        case .highlight: body
        }
    }

    func unwrapMarkdown(_ lines: ArraySlice<String>) -> String {
        switch self {
        case .quote:
            return lines.map { line in
                if line == ">" { return "" }
                return line.hasPrefix("> ") ? String(line.dropFirst(2)) : line
            }.joined(separator: "\n")
        case .dividers:
            if lines.count >= 4, lines.first == "---", lines.last == "---",
               lines.dropFirst().first == "", lines.dropLast().last == "" {
                return lines.dropFirst(2).dropLast(2).joined(separator: "\n")
            }
            return lines.joined(separator: "\n")
        case .highlight:
            return lines.joined(separator: "\n")
        }
    }
}

enum AssistantBox: String, CaseIterable {
    case question, answer, provider

    static let attribute = NSAttributedString.Key("NoteFlowAssistantBox")
    var openingMarker: String { "<!-- noteflow:ai-\(rawValue) -->" }
    static let closingMarker = "<!-- noteflow:end-ai -->"

    static var providerStyle: [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.firstLineHeadIndent = 7
        paragraph.headIndent = 7
        paragraph.paragraphSpacingBefore = 1
        paragraph.paragraphSpacing = 6
        return [.font: NSFont.systemFont(ofSize: 10.5, weight: .semibold),
                .foregroundColor: Theme.colors.accent.nsColor(),
                .paragraphStyle: paragraph,
                attribute: Self.provider.rawValue]
    }

    static func conversation(question: String, answer: NSAttributedString, model: String,
                             format: AssistantReplyFormat) -> NSAttributedString {
        let question = question.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let body = Block.body.attributes
        let output = NSMutableAttributedString(string: question.isEmpty ? "" : question + "\n", attributes: body)
        let label = model.isEmpty ? "AI" : model
        output.append(NSAttributedString(string: label, attributes: providerStyle))
        output.append(NSAttributedString(string: "\n", attributes: body))
        output.append(answer)
        while output.string.last == "\n" {
            output.deleteCharacters(in: NSRange(location: output.length - 1, length: 1))
        }
        // AppKit needs the last table cell's newline to belong to the table.
        let lastStyle = output.attributes(at: output.length - 1, effectiveRange: nil)
        if let paragraph = lastStyle[.paragraphStyle] as? NSParagraphStyle, !paragraph.textBlocks.isEmpty {
            output.append(NSAttributedString(string: "\n", attributes: lastStyle))
        }
        output.addAttribute(AssistantReplyFormat.attribute, value: format.rawValue,
                            range: NSRange(location: 0, length: output.length))
        return output
    }
}

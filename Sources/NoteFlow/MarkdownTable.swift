import AppKit

struct MarkdownTable {
    static let emptyCell = "\u{200B}"
    let rows: [[String]]
    let alignments: [NSTextAlignment]
    let lineCount: Int

    static func parse(_ lines: [String], at start: Int) -> Self? {
        guard start + 1 < lines.count, let headings = cells(lines[start]), let markers = cells(lines[start + 1]),
              !headings.isEmpty, headings.count == markers.count else { return nil }
        var alignments: [NSTextAlignment] = []
        for marker in markers {
            guard marker.range(of: #"^:?-+:?$"#, options: .regularExpression) != nil else { return nil }
            alignments.append(marker.hasSuffix(":") ? (marker.hasPrefix(":") ? .center : .right) : .left)
        }
        var rows = [headings]
        var end = start + 2
        while end < lines.count, let row = cells(lines[end]) {
            let normalized = row + Array(repeating: "", count: max(0, headings.count - row.count))
            rows.append(Array(normalized.prefix(headings.count)))
            end += 1
        }
        return Self(rows: rows, alignments: alignments, lineCount: end - start)
    }

    private static func cells(_ line: String) -> [String]? {
        let text = line.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        var columns: [String] = []
        var current = ""
        var escaped = false
        for character in text {
            if escaped {
                if character == "|" { current.removeLast() }
                current.append(character)
                escaped = false
            } else if character == "\\" {
                current.append(character)
                escaped = true
            } else if character == "|" {
                columns.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(character)
            }
        }
        guard !columns.isEmpty else { return nil }
        if text.hasPrefix("|") { columns.removeFirst() }
        if !current.isEmpty || !text.hasSuffix("|") { columns.append(current.trimmingCharacters(in: .whitespaces)) }
        return columns
    }

    static func encode(_ text: NSAttributedString, from offset: Int,
                       cellMarkup: (String, [NSAttributedString.Key: Any], Bool) -> String) -> (markdown: String, end: Int)? {
        let source = text.string as NSString
        func style(at index: Int) -> NSParagraphStyle? {
            text.attribute(.paragraphStyle, at: index, effectiveRange: nil) as? NSParagraphStyle
        }
        guard let first = style(at: offset)?.textBlocks.first as? NSTextTableBlock else { return nil }
        let table = first.table
        let columnCount = table.numberOfColumns
        guard (1...100).contains(columnCount) else { return nil }
        var rows: [Int: [String]] = [:]
        var separators = Array(repeating: "---", count: columnCount)
        var next = offset
        while next < text.length, let paragraphStyle = style(at: next),
              let cell = paragraphStyle.textBlocks.first as? NSTextTableBlock, cell.table === table {
            let paragraph = source.paragraphRange(for: NSRange(location: next, length: 0))
            let hasNewline = source.character(at: NSMaxRange(paragraph) - 1) == 10
            let content = NSRange(location: next, length: paragraph.length - (hasNewline ? 1 : 0))
            if (0..<columnCount).contains(cell.startingColumn) {
                let column = cell.startingColumn
                var row = rows[cell.startingRow] ?? Array(repeating: "", count: columnCount)
                var markup = ""
                text.enumerateAttributes(in: content) { attributes, range, _ in
                    let value = source.substring(with: range).replacingOccurrences(of: "\u{200B}", with: "")
                    markup += cellMarkup(value, attributes, cell.startingRow == first.startingRow)
                }
                if !row[column].isEmpty, !markup.isEmpty { row[column] += "<br>" }
                row[column] += markup
                rows[cell.startingRow] = row
                if cell.startingRow == first.startingRow {
                    switch paragraphStyle.alignment {
                    case .center: separators[column] = ":---:"
                    case .right: separators[column] = "---:"
                    default: break
                    }
                }
            }
            next = NSMaxRange(paragraph)
        }
        let data = rows.keys.sorted().compactMap { rows[$0] }
        guard let header = data.first else { return nil }
        func row(_ cells: [String]) -> String { "| " + cells.joined(separator: " | ") + " |" }
        let lines = [row(header), row(separators)] + data.dropFirst().map(row)
        let ending = source.character(at: next - 1) == 10 ? "\n" : ""
        return (lines.joined(separator: "\n") + ending, next)
    }

    func attributed(bodyStyle: [NSAttributedString.Key: Any],
                    decode: (String, [NSAttributedString.Key: Any]) -> NSAttributedString) -> NSAttributedString {
        Self.attributed(rowCount: rows.count, alignments: alignments, bodyStyle: bodyStyle) { row, column, style in
            decode(rows[row][column], style)
        }
    }

    static func attributed(rowCount: Int, alignments: [NSTextAlignment],
                           bodyStyle: [NSAttributedString.Key: Any],
                           content: (Int, Int, [NSAttributedString.Key: Any]) -> NSAttributedString) -> NSAttributedString {
        let table = NSTextTable()
        table.numberOfColumns = alignments.count
        table.layoutAlgorithm = .fixedLayoutAlgorithm
        table.collapsesBorders = true
        let result = NSMutableAttributedString()
        for rowIndex in 0..<rowCount {
            for columnIndex in alignments.indices {
                let block = NSTextTableBlock(table: table, startingRow: rowIndex, rowSpan: 1, startingColumn: columnIndex, columnSpan: 1)
                block.setContentWidth(100 / CGFloat(alignments.count), type: .percentageValueType)
                block.setWidth(8, type: .absoluteValueType, for: .padding)
                block.setWidth(1, type: .absoluteValueType, for: .border)
                block.setBorderColor(Theme.colors.hairline.nsColor())
                if rowIndex == 0 { block.backgroundColor = Theme.colors.raised.nsColor() }
                let paragraph = NSMutableParagraphStyle()
                paragraph.textBlocks = [block]
                paragraph.alignment = alignments[columnIndex]
                var style = bodyStyle
                style[.paragraphStyle] = paragraph
                if rowIndex == 0, let font = style[.font] as? NSFont {
                    style[.font] = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
                }
                let cell = content(rowIndex, columnIndex, style)
                result.append(cell.length > 0 ? cell : NSAttributedString(string: emptyCell, attributes: style))
                if rowIndex != rowCount - 1 || columnIndex != alignments.count - 1 {
                    result.append(NSAttributedString(string: "\n", attributes: style))
                }
            }
        }
        return result
    }
}

extension NSAttributedString.Key {
    static let markdownCodeLanguage = Self("NoteFlowMarkdownCodeLanguage")
    static let markdownFootnoteReference = Self("NoteFlowMarkdownFootnoteReference")
    static let markdownFootnoteDefinition = Self("NoteFlowMarkdownFootnoteDefinition")
    static let markdownBodyStyle = Self("NoteFlowMarkdownBodyStyle")
}

struct MarkdownSemanticRun: Codable, Equatable {
    let range: NSRange
    let codeLanguage: String?
    let footnoteReference: String?
    let footnoteDefinition: String?
    let headingLevel: Int?
    let assistantBox: String?
    let assistantReplyFormat: String?
    let bodyStyle: Bool?

    init?(attributes: [NSAttributedString.Key: Any], range: NSRange) {
        self.range = range
        assistantBox = attributes[AssistantBox.attribute] as? String
        assistantReplyFormat = attributes[AssistantReplyFormat.attribute] as? String
        codeLanguage = attributes[.markdownCodeLanguage] as? String
        footnoteReference = attributes[.markdownFootnoteReference] as? String
        footnoteDefinition = attributes[.markdownFootnoteDefinition] as? String
        bodyStyle = attributes[.markdownBodyStyle] as? Bool
        let level = (attributes[.paragraphStyle] as? NSParagraphStyle)?.headerLevel ?? 0
        headingLevel = (1...6).contains(level) ? level : nil
        if codeLanguage == nil && footnoteReference == nil && footnoteDefinition == nil
            && headingLevel == nil && assistantBox == nil && assistantReplyFormat == nil && bodyStyle == nil { return nil }
    }

    func restore(in text: NSMutableAttributedString) {
        guard range.location >= 0, range.length > 0, range.location <= text.length,
              range.length <= text.length - range.location else { return }
        if assistantBox == AssistantBox.provider.rawValue {
            text.addAttributes(AssistantBox.providerStyle, range: range)
        } else if let assistantBox {
            text.addAttribute(AssistantBox.attribute, value: assistantBox, range: range)
        }
        if let assistantReplyFormat {
            text.addAttribute(AssistantReplyFormat.attribute, value: assistantReplyFormat, range: range)
        }
        if let codeLanguage { text.addAttribute(.markdownCodeLanguage, value: codeLanguage, range: range) }
        if let footnoteReference { text.addAttribute(.markdownFootnoteReference, value: footnoteReference, range: range) }
        if let footnoteDefinition { text.addAttribute(.markdownFootnoteDefinition, value: footnoteDefinition, range: range) }
        if bodyStyle == true { text.addAttribute(.markdownBodyStyle, value: true, range: range) }
        if let headingLevel, (1...6).contains(headingLevel) {
            var paragraphs: [(NSRange, NSMutableParagraphStyle)] = []
            text.enumerateAttribute(.paragraphStyle, in: range) { value, span, _ in
                let style = (value as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle ?? NSMutableParagraphStyle()
                style.headerLevel = headingLevel
                paragraphs.append((span, style))
            }
            for (span, style) in paragraphs { text.addAttribute(.paragraphStyle, value: style, range: span) }
        }
    }
}

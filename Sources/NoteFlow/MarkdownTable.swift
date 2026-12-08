import AppKit

struct MarkdownTable {
    static let emptyCell = "\u{200B}"
    let rows: [[String]]
    let alignments: [NSTextAlignment]
    let lineCount: Int

    // AppKit keeps mutable row geometry on the table itself. A layout probe
    // must not share that geometry with the editor's live layout manager.
    static func isolateLayout(in text: NSMutableAttributedString) {
        var tables: [ObjectIdentifier: NSTextTable] = [:]
        var cells: [ObjectIdentifier: NSTextTableBlock] = [:]
        var styles: [(NSRange, NSParagraphStyle)] = []
        text.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            guard let paragraph = value as? NSParagraphStyle,
                  paragraph.textBlocks.contains(where: { $0 is NSTextTableBlock }),
                  let style = paragraph.mutableCopy() as? NSMutableParagraphStyle else { return }
            style.textBlocks = paragraph.textBlocks.map { block in
                guard let cell = block as? NSTextTableBlock else { return block }
                let cellID = ObjectIdentifier(cell)
                if let existing = cells[cellID] { return existing }
                let tableID = ObjectIdentifier(cell.table)
                let table = tables[tableID] ?? {
                    let copy = NSTextTable()
                    copy.numberOfColumns = cell.table.numberOfColumns
                    copy.layoutAlgorithm = cell.table.layoutAlgorithm
                    copy.collapsesBorders = cell.table.collapsesBorders
                    copy.hidesEmptyCells = cell.table.hidesEmptyCells
                    copyGeometry(from: cell.table, to: copy)
                    tables[tableID] = copy
                    return copy
                }()
                let copy = NSTextTableBlock(table: table, startingRow: cell.startingRow, rowSpan: cell.rowSpan,
                                            startingColumn: cell.startingColumn, columnSpan: cell.columnSpan)
                copyGeometry(from: cell, to: copy)
                cells[cellID] = copy
                return copy
            }
            styles.append((range, style))
        }
        for (range, style) in styles { text.addAttribute(.paragraphStyle, value: style, range: range) }
    }

    private static func copyGeometry(from source: NSTextBlock, to target: NSTextBlock) {
        target.verticalAlignment = source.verticalAlignment
        target.backgroundColor = source.backgroundColor
        for dimension: NSTextBlock.Dimension in [.width, .minimumWidth, .maximumWidth, .height, .minimumHeight, .maximumHeight] {
            target.setValue(source.value(for: dimension), type: source.valueType(for: dimension), for: dimension)
        }
        for edge: NSRectEdge in [.minX, .maxX, .minY, .maxY] {
            target.setBorderColor(source.borderColor(for: edge), for: edge)
            for layer: NSTextBlock.Layer in [.padding, .border, .margin] {
                target.setWidth(source.width(for: layer, edge: edge), type: source.widthValueType(for: layer, edge: edge),
                                for: layer, edge: edge)
            }
        }
    }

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
        Self.attributed(rowCount: rows.count, alignments: alignments, bodyStyle: bodyStyle, cellTexts: rows) { row, column, style in
            decode(rows[row][column], style)
        }
    }

    static func attributed(rowCount: Int, alignments: [NSTextAlignment],
                           bodyStyle: [NSAttributedString.Key: Any],
                           cellTexts: [[String]]? = nil,
                           content: (Int, Int, [NSAttributedString.Key: Any]) -> NSAttributedString) -> NSAttributedString {
        let columnCount = max(1, alignments.count)
        let widths = columnPercentages(for: cellTexts ?? [], columnCount: columnCount)
        let table = NSTextTable()
        table.numberOfColumns = columnCount
        table.layoutAlgorithm = .fixedLayoutAlgorithm
        table.collapsesBorders = true
        table.setContentWidth(100, type: .percentageValueType)

        let horizontalPadding: CGFloat = columnCount >= 4 ? 6 : 8
        let verticalPadding: CGFloat = 6
        let result = NSMutableAttributedString()
        for rowIndex in 0..<rowCount {
            for columnIndex in alignments.indices {
                let block = NSTextTableBlock(table: table, startingRow: rowIndex, rowSpan: 1, startingColumn: columnIndex, columnSpan: 1)
                block.setValue(widths[columnIndex], type: .percentageValueType, for: .width)
                block.setWidth(horizontalPadding, type: .absoluteValueType, for: .padding, edge: .minX)
                block.setWidth(horizontalPadding, type: .absoluteValueType, for: .padding, edge: .maxX)
                block.setWidth(verticalPadding, type: .absoluteValueType, for: .padding, edge: .minY)
                block.setWidth(verticalPadding, type: .absoluteValueType, for: .padding, edge: .maxY)
                block.setWidth(1, type: .absoluteValueType, for: .border)
                block.setBorderColor(Theme.colors.hairline.nsColor())
                if rowIndex == 0 { block.backgroundColor = Theme.colors.raised.nsColor() }
                let paragraph = NSMutableParagraphStyle()
                paragraph.textBlocks = [block]
                paragraph.alignment = alignments[columnIndex]
                paragraph.lineSpacing = 2.5
                var style = bodyStyle
                style[.paragraphStyle] = paragraph
                if let font = style[.font] as? NSFont {
                    let tableSize = max(13, font.pointSize - 1.5)
                    let sized = NSFontManager.shared.convert(font, toSize: tableSize)
                    style[.font] = rowIndex == 0 ? NSFontManager.shared.convert(sized, toHaveTrait: .boldFontMask) : sized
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

    private static func visualWidth(of text: String) -> CGFloat {
        let stripped = text
            .replacingOccurrences(of: "`", with: "")
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "__", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var total: CGFloat = 0
        for scalar in stripped.unicodeScalars {
            total += scalar.value >= 0x2E80 ? 1.75 : 1.0
        }
        return total
    }

    private static func columnPercentages(for rows: [[String]], columnCount: Int) -> [CGFloat] {
        guard columnCount > 1 else { return [100] }
        guard !rows.isEmpty else {
            return Array(repeating: 100 / CGFloat(columnCount), count: columnCount)
        }
        var scores: [CGFloat] = []
        var hasContent = false
        for column in 0..<columnCount {
            let headerWidth = rows.first.flatMap { column < $0.count ? visualWidth(of: $0[column]) : 0 } ?? 0
            let bodyWidths = rows.dropFirst().map { column < $0.count ? visualWidth(of: $0[column]) : 0 }.sorted()
            let bodyRepresentative: CGFloat
            if bodyWidths.isEmpty {
                bodyRepresentative = headerWidth
            } else {
                let p85 = bodyWidths[min(bodyWidths.count - 1, Int(Double(bodyWidths.count - 1) * 0.85))]
                let average = bodyWidths.reduce(0, +) / CGFloat(bodyWidths.count)
                bodyRepresentative = max(p85, average)
            }
            let representative = max(headerWidth, bodyRepresentative)
            if representative > 0 { hasContent = true }
            scores.append(representative > 0 ? pow(representative + 2, 0.68) : 1)
        }
        guard hasContent else {
            return Array(repeating: 100 / CGFloat(columnCount), count: columnCount)
        }
        let total = scores.reduce(0, +)
        guard total > 0 else {
            return Array(repeating: 100 / CGFloat(columnCount), count: columnCount)
        }

        var percentages = scores.map { ($0 / total) * 100 }
        let minPct: CGFloat = min(100 / CGFloat(columnCount), max(12.5, 62 / CGFloat(columnCount)))
        let maxPct: CGFloat = columnCount == 2 ? 76 : max(38, 100 - minPct * CGFloat(columnCount - 1))

        for _ in 0..<6 {
            var clamped = false
            var fixed = Set<Int>()
            for index in percentages.indices {
                if percentages[index] < minPct {
                    percentages[index] = minPct
                    fixed.insert(index)
                    clamped = true
                } else if percentages[index] > maxPct {
                    percentages[index] = maxPct
                    fixed.insert(index)
                    clamped = true
                }
            }
            let diff = 100 - percentages.reduce(0, +)
            if abs(diff) < 0.01 { break }
            let free = percentages.indices.filter { !fixed.contains($0) }
            guard !free.isEmpty else { break }
            let freeSum = free.reduce(0) { $0 + percentages[$1] }
            for index in free {
                percentages[index] += diff * (freeSum > 0 ? percentages[index] / freeSum : 1 / CGFloat(free.count))
            }
            if !clamped { break }
        }
        let finalSum = percentages.reduce(0, +)
        return finalSum > 0 ? percentages.map { $0 * 100 / finalSum } : Array(repeating: 100 / CGFloat(columnCount), count: columnCount)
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
    let imageSource: URL?
    let imageAlternative: String?

    init?(attributes: [NSAttributedString.Key: Any], range: NSRange) {
        self.range = range
        assistantBox = attributes[AssistantBox.attribute] as? String
        assistantReplyFormat = attributes[AssistantReplyFormat.attribute] as? String
        codeLanguage = attributes[.markdownCodeLanguage] as? String
        footnoteReference = attributes[.markdownFootnoteReference] as? String
        footnoteDefinition = attributes[.markdownFootnoteDefinition] as? String
        bodyStyle = attributes[.markdownBodyStyle] as? Bool
        imageSource = attributes[ArticlePaste.imageSource] as? URL
        imageAlternative = attributes[.markdownImageAlternative] as? String
        let level = (attributes[.paragraphStyle] as? NSParagraphStyle)?.headerLevel ?? 0
        headingLevel = (1...6).contains(level) ? level : nil
        if codeLanguage == nil && footnoteReference == nil && footnoteDefinition == nil
            && headingLevel == nil && assistantBox == nil && assistantReplyFormat == nil && bodyStyle == nil
            && imageSource == nil && imageAlternative == nil { return nil }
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
        if let imageSource { text.addAttribute(ArticlePaste.imageSource, value: imageSource, range: range) }
        if let imageAlternative { text.addAttribute(.markdownImageAlternative, value: imageAlternative, range: range) }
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

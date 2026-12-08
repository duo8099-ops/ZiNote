import AppKit

private struct EditorTable {
    struct Cell {
        let row: Int
        let column: Int
        let paragraph: NSRange
        let content: NSRange
    }

    let range: NSRange
    let endsWithNewline: Bool
    let selected: Cell
    let cells: [Cell]
    var values: [[NSAttributedString]]
    var alignments: [NSTextAlignment]
}

@MainActor extension PageTextView {
    func tableBlock(at index: Int) -> NSTextTableBlock? {
        guard let storage = textStorage, index >= 0, index <= storage.length, storage.length > 0 else { return nil }
        let source = storage.string as NSString
        if index == storage.length && source.character(at: index - 1) == 10 { return nil }
        let style = storage.attribute(.paragraphStyle, at: min(index, storage.length - 1), effectiveRange: nil)
        return (style as? NSParagraphStyle)?.textBlocks.first as? NSTextTableBlock
    }

    func trackTableRowResize(at point: NSPoint) -> Bool {
        guard isEditable, let window, let manager = layoutManager, let container = textContainer,
              manager.numberOfGlyphs > 0 else { return false }
        let origin = textContainerOrigin
        let glyph = manager.glyphIndex(for: NSPoint(x: point.x - origin.x, y: point.y - origin.y), in: container)
        guard glyph < manager.numberOfGlyphs,
              let guides = computeTableGuides(at: point, cellLocation: manager.characterIndexForGlyph(at: glyph)),
              let cell = guides.resizeCellIndex, abs(point.y - guides.rowGuideY) <= 3,
              (guides.tableRect.minX...guides.tableRect.maxX).contains(point.x) else { return false }

        // Track the horizontal border separately from NSTextView's selection
        // drag. Commit once on mouse-up so intermediate sizes never move the caret.
        defer { paragraphDropY = nil; needsDisplay = true }
        while let event = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let delta = convert(event.locationInWindow, from: nil).y - point.y
            if event.type == .leftMouseUp {
                if abs(delta) >= 2 { resizeTableRow(at: cell, by: delta) }
                break
            }
            paragraphDropY = guides.rowGuideY + delta
            needsDisplay = true
        }
        return true
    }

    func resizeTableRow(at location: Int, by delta: CGFloat) {
        guard let storage = textStorage, let table = editableTable(at: location) else { return }
        let resized = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: table.range))
        MarkdownTable.isolateLayout(in: resized)
        var updated = Set<ObjectIdentifier>()
        resized.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: resized.length)) { value, _, _ in
            guard let cell = (value as? NSParagraphStyle)?.textBlocks.first as? NSTextTableBlock,
                  cell.startingRow == table.selected.row, updated.insert(ObjectIdentifier(cell)).inserted else { return }
            let padding = cell.width(for: .padding, edge: .maxY)
            cell.setWidth(max(0, padding + delta), type: .absoluteValueType, for: .padding, edge: .maxY)
        }
        replace(table.range, with: resized, tableCaret: location)
    }

    func insertTable(replacing range: NSRange, rows: Int = 2, columns: Int = 3) {
        guard isEditable, (1...TableSize.rowLimit).contains(rows), (1...TableSize.columnLimit).contains(columns),
              let storage = textStorage, NSMaxRange(range) <= storage.length, tableBlock(at: range.location) == nil else { return }
        let source = storage.string as NSString
        let body = typeface?.apply(to: Block.body.attributes) ?? Block.body.attributes
        let table = MarkdownTable.attributed(rowCount: rows, alignments: Array(repeating: .left, count: columns), bodyStyle: body) { _, _, _ in
            NSAttributedString()
        }
        let result = NSMutableAttributedString()
        if range.location > 0, source.character(at: range.location - 1) != 10 {
            let preceding = storage.attributes(at: range.location - 1, effectiveRange: nil)
            result.append(NSAttributedString(string: "\n", attributes: preceding))
        }
        let firstCell = range.location + result.length
        result.append(table)
        result.append(NSAttributedString(string: "\n", attributes: table.attributes(at: table.length - 1, effectiveRange: nil)))
        let end = NSMaxRange(range)
        let consumesNewline = end < source.length && source.character(at: end) == 10
        replace(NSRange(location: range.location, length: range.length + (consumesNewline ? 1 : 0)), with: result)
        window?.makeFirstResponder(self)
        positionInCell(firstCell)
    }

    func protectsTableBoundary(deletingForward: Bool) -> Bool {
        let selection = selectedRange()
        let caret = selection.location
        let source = string as NSString
        let deleted = deletingForward ? caret : caret - 1
        guard selection.length == 0, (0..<source.length).contains(deleted) else { return false }
        if source.character(at: deleted) == 10 {
            return tableBlock(at: deleted) != nil || tableBlock(at: deleted + 1) != nil
        }
        if tableBlock(at: caret) != nil, source.character(at: deleted) == 0x200B {
            let paragraph = source.paragraphRange(for: NSRange(location: deleted, length: 0))
            return paragraph.length == 1
                || (paragraph.length == 2 && source.character(at: NSMaxRange(paragraph) - 1) == 10)
        }
        return false
    }

    func moveBetweenTableCells(forward: Bool, appendRow: Bool) -> Bool {
        guard isEditable, !hasMarkedText(), let table = editableTable(at: selectedRange().location),
              let index = table.cells.firstIndex(where: { $0.paragraph == table.selected.paragraph }) else { return false }
        let next = index + (forward ? 1 : -1)
        if table.cells.indices.contains(next) {
            positionInCell(table.cells[next].content.location)
        } else if forward && appendRow {
            var expanded = table
            expanded.values.append(emptyTableRow(columns: table.alignments.count))
            replaceTable(expanded, focusRow: expanded.values.count - 1, column: 0)
        } else if forward {
            writeBelow(table)
        } else if table.range.location > 0 {
            setSelectedRange(NSRange(location: table.range.location - 1, length: 0))
            useTypingAttributes(Block.body.attributes)
        }
        return true
    }

    private func editableTable(at index: Int) -> EditorTable? {
        guard let storage = textStorage, let block = tableBlock(at: index) else { return nil }
        let source = storage.string as NSString
        let selectedParagraph = source.paragraphRange(for: NSRange(location: min(index, storage.length - 1), length: 0))
        var start = selectedParagraph.location
        while start > 0 {
            let previous = source.paragraphRange(for: NSRange(location: start - 1, length: 0))
            guard tableBlock(at: previous.location)?.table === block.table else { break }
            start = previous.location
        }

        let columns = block.table.numberOfColumns
        guard (1...100).contains(columns) else { return nil }
        var cells: [EditorTable.Cell] = []
        var values: [[NSAttributedString]] = []
        var alignments = Array(repeating: NSTextAlignment.left, count: columns)
        var offset = start
        while offset < storage.length, let cell = tableBlock(at: offset), cell.table === block.table {
            let paragraph = source.paragraphRange(for: NSRange(location: offset, length: 0))
            let end = NSMaxRange(paragraph)
            let content = NSRange(location: offset, length: end - offset - (source.character(at: end - 1) == 10 ? 1 : 0))
            let row = cell.startingRow
            let column = cell.startingColumn
            guard row >= 0, row <= cells.count, (0..<columns).contains(column) else { return nil }
            while values.count <= row { values.append(emptyTableRow(columns: columns)) }

            let fragment = storage.attributedSubstring(from: content)
            if fragment.string != MarkdownTable.emptyCell {
                if values[row][column].length > 0 {
                    let joined = NSMutableAttributedString(attributedString: values[row][column])
                    joined.append(NSAttributedString(string: "\u{2028}"))
                    joined.append(fragment)
                    values[row][column] = joined
                } else {
                    values[row][column] = fragment
                }
            }
            if row == 0, let style = storage.attribute(.paragraphStyle, at: offset, effectiveRange: nil) as? NSParagraphStyle {
                alignments[column] = style.alignment
            }
            if cells.last?.row != row || cells.last?.column != column {
                cells.append(.init(row: row, column: column, paragraph: paragraph, content: content))
            }
            offset = end
        }
        guard let selected = cells.first(where: { $0.row == block.startingRow && $0.column == block.startingColumn }) else { return nil }
        return EditorTable(range: NSRange(location: start, length: offset - start),
                           endsWithNewline: source.character(at: offset - 1) == 10,
                           selected: selected, cells: cells, values: values, alignments: alignments)
    }

    private func emptyTableRow(columns: Int) -> [NSAttributedString] {
        Array(repeating: NSAttributedString(), count: columns)
    }

    private func replaceTable(_ table: EditorTable, focusRow: Int, column: Int) {
        let body = typeface?.apply(to: Block.body.attributes) ?? Block.body.attributes
        let cellTexts = table.values.map { $0.map(\.string) }
        let result = NSMutableAttributedString(attributedString: MarkdownTable.attributed(
            rowCount: table.values.count, alignments: table.alignments, bodyStyle: body, cellTexts: cellTexts
        ) { row, column, style in
            let original = table.values[row][column]
            if original.length == 0 { return NSAttributedString() }
            let content = NSMutableAttributedString(attributedString: original)
            let full = NSRange(location: 0, length: content.length)
            for key in [NSAttributedString.Key.font, .foregroundColor] {
                if original.attribute(key, at: 0, effectiveRange: nil) == nil, let value = style[key] {
                    content.addAttribute(key, value: value, range: full)
                }
            }
            if let paragraph = style[.paragraphStyle], content.length > 0 {
                content.addAttribute(.paragraphStyle, value: paragraph, range: full)
            }
            return content
        })
        if table.endsWithNewline {
            result.append(NSAttributedString(string: "\n", attributes: result.attributes(at: result.length - 1, effectiveRange: nil)))
        }
        let fullRange = NSRange(location: 0, length: result.length)
        var target: Int?
        result.enumerateAttribute(.paragraphStyle, in: fullRange) { value, range, stop in
            guard let block = (value as? NSParagraphStyle)?.textBlocks.first as? NSTextTableBlock,
                  block.startingRow == focusRow, block.startingColumn == column else { return }
            let skip = (result.string as NSString).character(at: range.location) == 0x200B ? 1 : 0
            target = table.range.location + range.location + skip
            stop.pointee = true
        }
        guard let target else { return }
        replace(table.range, with: result, tableCaret: target)
        window?.makeFirstResponder(self)
        if let storage = textStorage, storage.length > 0 {
            useTypingAttributes(storage.attributes(at: min(target, storage.length - 1), effectiveRange: nil))
        }
    }

    private func positionInCell(_ start: Int) {
        guard let storage = textStorage, start < storage.length else { return }
        let source = storage.string as NSString
        let skip = source.character(at: start) == 0x200B ? 1 : 0
        setSelectedRange(NSRange(location: start + skip, length: 0))
        useTypingAttributes(storage.attributes(at: start, effectiveRange: nil))
        scrollRangeToVisible(selectedRange())
    }

    private func writeBelow(_ table: EditorTable) {
        var end = NSMaxRange(table.range)
        if !table.endsWithNewline, let storage = textStorage {
            let style = storage.attributes(at: end - 1, effectiveRange: nil)
            replace(NSRange(location: end, length: 0), with: NSAttributedString(string: "\n", attributes: style))
            end += 1
        }
        setSelectedRange(NSRange(location: end, length: 0))
        useTypingAttributes(Block.body.attributes)
        scrollRangeToVisible(selectedRange())
    }

    enum TableCommand: Int {
        case rowAbove, rowBelow, columnLeft, columnRight, deleteRow, deleteColumn
        case alignLeft, alignCenter, alignRight, below, deleteTable
        case moveRowUp, moveRowDown, moveColumnLeft, moveColumnRight, clearRow, clearColumn
    }

    enum TableAxis { case row, column }

    func handleTableShortcut(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .option, .shift, .control]) == [.option, .shift],
              tableBlock(at: selectedRange().location) != nil else { return false }
        switch event.keyCode {
        case 126: executeTableCommand(.rowAbove)
        case 125: executeTableCommand(.rowBelow)
        case 123: executeTableCommand(.columnLeft)
        case 124: executeTableCommand(.columnRight)
        default: return false
        }
        return true
    }

    func copiedTableGrid(from attributed: NSAttributedString) -> [[NSAttributedString]]? {
        guard attributed.length > 0 else { return nil }
        let source = attributed.string as NSString
        var firstTable: NSTextTable?
        var cellMap: [Int: [Int: NSMutableAttributedString]] = [:]
        var minRow = Int.max, maxRow = Int.min
        var minCol = Int.max, maxCol = Int.min
        var distinctCells = 0

        var offset = 0
        while offset < attributed.length {
            let paragraph = source.paragraphRange(for: NSRange(location: offset, length: 0))
            let style = attributed.attribute(.paragraphStyle, at: offset, effectiveRange: nil) as? NSParagraphStyle
            if let block = style?.textBlocks.first as? NSTextTableBlock {
                if firstTable == nil { firstTable = block.table }
                if block.table === firstTable {
                    let end = NSMaxRange(paragraph)
                    let trim = (end > offset && source.character(at: end - 1) == 10) ? 1 : 0
                    let contentRange = NSRange(location: offset, length: end - offset - trim)
                    let row = block.startingRow
                    let col = block.startingColumn
                    if cellMap[row]?[col] == nil { distinctCells += 1 }
                    minRow = min(minRow, row)
                    maxRow = max(maxRow, row)
                    minCol = min(minCol, col)
                    maxCol = max(maxCol, col)

                    let piece = strippingTableBlocks(from: attributed.attributedSubstring(from: contentRange))
                    if piece.string != MarkdownTable.emptyCell {
                        if let existing = cellMap[row]?[col] {
                            if existing.length > 0 && piece.length > 0 {
                                existing.append(NSAttributedString(string: "\u{2028}"))
                            }
                            existing.append(piece)
                        } else {
                            cellMap[row, default: [:]][col] = NSMutableAttributedString(attributedString: piece)
                        }
                    } else if cellMap[row]?[col] == nil {
                        cellMap[row, default: [:]][col] = NSMutableAttributedString()
                    }
                }
            }
            offset = NSMaxRange(paragraph)
        }

        guard distinctCells > 1, minRow <= maxRow, minCol <= maxCol else { return nil }
        let rowCount = maxRow - minRow + 1
        let colCount = maxCol - minCol + 1
        guard rowCount <= 2_000, colCount <= 100 else { return nil }
        var grid = Array(repeating: Array(repeating: NSAttributedString(), count: colCount), count: rowCount)
        for r in minRow...maxRow {
            for c in minCol...maxCol {
                if let cell = cellMap[r]?[c] {
                    grid[r - minRow][c - minCol] = cell
                }
            }
        }
        return grid
    }

    func copiedTableTSV(from attributed: NSAttributedString) -> String? {
        guard let grid = copiedTableGrid(from: attributed) else { return nil }
        return grid.map { row in
            row.map { cell in
                cell.string
                    .replacingOccurrences(of: MarkdownTable.emptyCell, with: "")
                    .replacingOccurrences(of: "\u{2028}", with: " ")
                    .replacingOccurrences(of: "\n", with: " ")
                    .replacingOccurrences(of: "\t", with: " ")
            }.joined(separator: "\t")
        }.joined(separator: "\n")
    }

    func strippingTableBlocks(from attributed: NSAttributedString) -> NSAttributedString {
        guard attributed.length > 0 else { return attributed }
        let copy = NSMutableAttributedString(attributedString: attributed)
        let full = NSRange(location: 0, length: copy.length)
        attributed.enumerateAttribute(.paragraphStyle, in: full) { value, range, _ in
            guard let style = value as? NSParagraphStyle, !style.textBlocks.isEmpty,
                  let cleaned = style.mutableCopy() as? NSMutableParagraphStyle else { return }
            cleaned.textBlocks = []
            copy.addAttribute(.paragraphStyle, value: cleaned, range: range)
        }
        return copy
    }

    func pasteIntoTable(from board: NSPasteboard) -> Bool {
        guard let table = editableTable(at: selectedRange().location) else { return false }

        // 1. Rich table blocks from RTFD / RTF (e.g. copied row/range from ZiNote or native macOS apps).
        for (pbType, docType) in [
            (NSPasteboard.PasteboardType.rtfd, NSAttributedString.DocumentType.rtfd),
            (NSPasteboard.PasteboardType.rtf, NSAttributedString.DocumentType.rtf)
        ] {
            if let data = board.data(forType: pbType),
               let decoded = try? NSAttributedString(data: data, options: [.documentType: docType], documentAttributes: nil),
               let grid = copiedTableGrid(from: decoded) {
                return applyTableGrid(grid, to: table)
            }
        }

        // 2. Rich HTML / Markdown table (e.g. copied from browser, Feishu, Notion, ChatGPT).
        let preparedArticle = ArticlePaste.prepare(from: board)
        if let article = preparedArticle, let grid = copiedTableGrid(from: article.text) {
            return applyTableGrid(grid, to: table)
        }

        // 3. Plain-text TSV (e.g. copied from Excel / Numbers / TSV).
        if let text = board.string(forType: .string), pasteTableGrid(text) {
            return true
        }

        // 4. Single-cell or non-table paste inside a table cell: strip any nested textBlocks
        //    and convert hard newlines to soft line breaks so cell boundaries stay intact.
        let rawContent: NSAttributedString?
        if let article = preparedArticle {
            rawContent = article.text
        } else if let text = board.string(forType: .string) {
            rawContent = NSAttributedString(string: text)
        } else {
            rawContent = nil
        }
        guard let rawContent, let storage = textStorage else { return false }

        let target = selectedRange()
        let sanitized = sanitizedForTableCell(rawContent, at: target.location)
        let cellContent = table.selected.content
        let source = storage.string as NSString
        let effectiveRange: NSRange
        if target.length == 0,
           cellContent.length == 1,
           source.character(at: cellContent.location) == 0x200B {
            effectiveRange = cellContent
        } else {
            effectiveRange = target
        }
        replace(effectiveRange, with: sanitized)
        return true
    }

    private func applyTableGrid(_ grid: [[NSAttributedString]], to table: EditorTable) -> Bool {
        let row = table.selected.row
        let column = table.selected.column
        let maxGridCols = grid.map(\.count).max() ?? 0
        let columnCount = max(table.alignments.count, column + maxGridCols)
        guard !grid.isEmpty, maxGridCols > 0, columnCount <= 100, row + grid.count <= 2_000 else { return false }

        var changed = table
        let addedColumns = columnCount - table.alignments.count
        if addedColumns > 0 {
            changed.alignments += Array(repeating: .left, count: addedColumns)
            for index in changed.values.indices {
                changed.values[index] += emptyTableRow(columns: addedColumns)
            }
        }
        while changed.values.count < row + grid.count {
            changed.values.append(emptyTableRow(columns: columnCount))
        }
        for (rowOffset, values) in grid.enumerated() {
            for (columnOffset, value) in values.enumerated() {
                let cleaned = NSMutableAttributedString(attributedString: strippingTableBlocks(from: value))
                typeface?.apply(to: cleaned)
                changed.values[row + rowOffset][column + columnOffset] = cleaned
            }
        }
        replaceTable(changed, focusRow: row, column: column)
        return true
    }

    private func sanitizedForTableCell(_ content: NSAttributedString, at location: Int) -> NSAttributedString {
        guard let storage = textStorage, storage.length > 0 else { return content }
        let safeIndex = min(max(0, location), storage.length - 1)
        let cellAttributes = storage.attributes(at: safeIndex, effectiveRange: nil)
        let mutable = NSMutableAttributedString(attributedString: strippingTableBlocks(from: content))
        let ns = mutable.string as NSString
        var search = NSRange(location: 0, length: ns.length)
        while search.length > 0 {
            let found = (mutable.string as NSString).rangeOfCharacter(from: .newlines, options: [], range: search)
            guard found.location != NSNotFound else { break }
            let replacement = (found.location == 0 || NSMaxRange(found) == mutable.length) ? "" : "\u{2028}"
            mutable.replaceCharacters(in: found, with: replacement)
            let nextStart = found.location + (replacement as NSString).length
            search = NSRange(location: nextStart, length: mutable.length - nextStart)
        }
        let full = NSRange(location: 0, length: mutable.length)
        if full.length > 0 {
            if let cellParagraph = cellAttributes[.paragraphStyle] {
                mutable.addAttribute(.paragraphStyle, value: cellParagraph, range: full)
            }
            for key in [NSAttributedString.Key.font, .foregroundColor] {
                if let fallback = cellAttributes[key] {
                    mutable.enumerateAttribute(key, in: full) { value, range, _ in
                        if value == nil { mutable.addAttribute(key, value: fallback, range: range) }
                    }
                }
            }
            typeface?.apply(to: mutable)
        }
        return mutable
    }

    func pasteTableGrid(_ text: String) -> Bool {
        guard let table = editableTable(at: selectedRange().location),
              text.contains("\t"), text.utf8.count <= 1_000_000 else { return false }
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var lines = normalized.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        let grid = lines.map { $0.components(separatedBy: "\t").map { NSAttributedString(string: $0) } }
        return applyTableGrid(grid, to: table)
    }

    func appendTableMenu(to menu: NSMenu, at index: Int) {
        guard let submenu = tableMenu(at: index) else { return }
        let item = NSMenuItem(title: "表格", action: nil, keyEquivalent: "")
        item.image = PrismMenuBuilder.symbolImage("tablecells")
        item.submenu = submenu
        menu.addItem(item)
    }

    func showTableAxisMenu(_ axis: TableAxis, for control: LineControl) {
        let hovered = control.line.paragraph.location
        let index = axis == .column ? tableColumnTarget(at: hovered) : hovered
        guard let window else { return }
        let x: CGFloat = axis == .row ? -38 : -20
        let localPoint = NSPoint(x: x, y: control.centerY + 14)
        let screenPoint = window.convertPoint(toScreen: convert(localPoint, to: nil))
        showTableAxisMenu(axis, at: index, screenPoint: screenPoint)
    }

    func showTableAxisMenu(_ axis: TableAxis, at index: Int, screenPoint: CGPoint) {
        guard let window, let entries = tablePrismMenuEntries(at: index, axis: axis), !entries.isEmpty else { return }
        session?.closeCommands()
        PrismMenuController.shared.show(entries: entries, atScreenPoint: screenPoint, in: window)
    }

    func tablePrismEntries(at index: Int, axis: TableAxis) -> [PrismMenuEntry] {
        tablePrismMenuEntries(at: index, axis: axis) ?? []
    }

    private func tablePrismMenuEntries(at index: Int, axis: TableAxis) -> [PrismMenuEntry]? {
        guard isEditable, let table = editableTable(at: index) else { return nil }
        func item(_ title: String, _ command: TableCommand, symbol: String? = nil, designGlyph: DesignGlyph? = nil,
                  enabled: Bool = true, destructive: Bool = false) -> PrismMenuEntry {
            .item(title: title, symbol: symbol, designGlyph: designGlyph, destructive: destructive, enabled: enabled) { [weak self] in
                self?.executeTableCommand(command, at: index)
            }
        }
        if axis == .row {
            return [
                item("在上方插入行", .rowAbove, symbol: "arrow.up.to.line"),
                item("在下方插入行", .rowBelow, symbol: "arrow.down.to.line"),
                .divider,
                item("上移当前行", .moveRowUp, designGlyph: .cmUp, enabled: table.selected.row > 1),
                item("下移当前行", .moveRowDown, designGlyph: .cmDown,
                     enabled: table.selected.row > 0 && table.selected.row + 1 < table.values.count),
                item("清空当前行", .clearRow, symbol: "eraser"),
                item("删除当前行", .deleteRow, designGlyph: .cmTrash, enabled: table.values.count > 1, destructive: true)
            ]
        }
        return [
            item("在左侧插入列", .columnLeft, symbol: "arrow.left.to.line", enabled: table.alignments.count < 100),
            item("在右侧插入列", .columnRight, symbol: "arrow.right.to.line", enabled: table.alignments.count < 100),
            .divider,
            item("左移当前列", .moveColumnLeft, symbol: "arrow.left", enabled: table.selected.column > 0),
            item("右移当前列", .moveColumnRight, symbol: "arrow.right",
                 enabled: table.selected.column + 1 < table.alignments.count),
            item("清空当前列", .clearColumn, symbol: "eraser"),
            item("删除当前列", .deleteColumn, designGlyph: .cmTrash, enabled: table.alignments.count > 1, destructive: true),
            .divider,
            item("当前列左对齐", .alignLeft, designGlyph: .tbAlignLeft),
            item("当前列居中", .alignCenter, designGlyph: .tbAlignCenter),
            item("当前列右对齐", .alignRight, designGlyph: .tbAlignRight)
        ]
    }

    func tableColumnTarget(at hovered: Int) -> Int {
        let caret = selectedRange().location
        guard let table = tableBlock(at: hovered)?.table, window?.firstResponder === self,
              tableBlock(at: caret)?.table === table else { return hovered }
        return caret
    }

    private func tableMenu(at index: Int, axis: TableAxis? = nil) -> NSMenu? {
        guard isEditable, let table = editableTable(at: index) else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ command: TableCommand, symbol: String, enabled: Bool = true, destructive: Bool = false) {
            let item = NSMenuItem(title: title, action: #selector(runTableCommand(_:)), keyEquivalent: "")
            item.target = self
            item.tag = command.rawValue
            item.representedObject = NSNumber(value: index)
            item.isEnabled = enabled
            item.image = PrismMenuBuilder.symbolImage(symbol, color: destructive && enabled ? .systemRed : nil)
            if destructive && enabled {
                item.attributedTitle = NSAttributedString(
                    string: title,
                    attributes: [.font: NSFont.menuFont(ofSize: 0), .foregroundColor: NSColor.systemRed]
                )
            }
            menu.addItem(item)
        }
        if axis != .column {
            add("在上方插入行", .rowAbove, symbol: "arrow.up.to.line")
            add("在下方插入行", .rowBelow, symbol: "arrow.down.to.line")
        }
        if axis != .row {
            add("在左侧插入列", .columnLeft, symbol: "arrow.left.to.line", enabled: table.alignments.count < 100)
            add("在右侧插入列", .columnRight, symbol: "arrow.right.to.line", enabled: table.alignments.count < 100)
        }
        menu.addItem(.separator())
        if axis != .column {
            add("上移当前行", .moveRowUp, symbol: "arrow.up", enabled: table.selected.row > 1)
            add("下移当前行", .moveRowDown, symbol: "arrow.down", enabled: table.selected.row > 0 && table.selected.row + 1 < table.values.count)
            add("清空当前行", .clearRow, symbol: "eraser")
            add("删除当前行", .deleteRow, symbol: "trash", enabled: table.values.count > 1, destructive: true)
        }
        if axis != .row {
            if axis == nil { menu.addItem(.separator()) }
            add("左移当前列", .moveColumnLeft, symbol: "arrow.left", enabled: table.selected.column > 0)
            add("右移当前列", .moveColumnRight, symbol: "arrow.right", enabled: table.selected.column + 1 < table.alignments.count)
            add("清空当前列", .clearColumn, symbol: "eraser")
            add("删除当前列", .deleteColumn, symbol: "trash", enabled: table.alignments.count > 1, destructive: true)
            menu.addItem(.separator())
            add("当前列左对齐", .alignLeft, symbol: "text.alignleft")
            add("当前列居中", .alignCenter, symbol: "text.aligncenter")
            add("当前列右对齐", .alignRight, symbol: "text.alignright")
        }
        if axis == nil {
            menu.addItem(.separator())
            add("在表格下方继续写", .below, symbol: "return")
            add("删除表格", .deleteTable, symbol: "trash", destructive: true)
        }
        return menu
    }

    @objc private func runTableCommand(_ sender: NSMenuItem) {
        guard let index = (sender.representedObject as? NSNumber)?.intValue,
              let command = TableCommand(rawValue: sender.tag) else { return }
        executeTableCommand(command, at: index)
    }

    func executeTableCommand(_ command: TableCommand, at index: Int? = nil) {
        guard isEditable, var table = editableTable(at: index ?? selectedRange().location) else { return }
        var row = table.selected.row
        var column = table.selected.column
        switch command {
        case .rowAbove, .rowBelow:
            if command == .rowBelow { row += 1 }
            table.values.insert(emptyTableRow(columns: table.alignments.count), at: row)
        case .columnLeft, .columnRight:
            guard table.alignments.count < 100 else { return }
            if command == .columnRight { column += 1 }
            table.alignments.insert(.left, at: column)
            for index in table.values.indices { table.values[index].insert(NSAttributedString(), at: column) }
        case .deleteRow:
            guard table.values.count > 1 else { return }
            table.values.remove(at: row)
            row = min(row, table.values.count - 1)
        case .deleteColumn:
            guard table.alignments.count > 1 else { return }
            table.alignments.remove(at: column)
            for index in table.values.indices { table.values[index].remove(at: column) }
            column = min(column, table.alignments.count - 1)
        case .alignLeft: table.alignments[column] = .left
        case .alignCenter: table.alignments[column] = .center
        case .alignRight: table.alignments[column] = .right
        case .clearRow:
            table.values[row] = emptyTableRow(columns: table.alignments.count)
        case .clearColumn:
            for index in table.values.indices { table.values[index][column] = NSAttributedString() }
        case .moveRowUp, .moveRowDown:
            let newRow = row + (command == .moveRowUp ? -1 : 1)
            guard row > 0, newRow > 0, table.values.indices.contains(newRow) else { return }
            table.values.swapAt(row, newRow)
            row = newRow
        case .moveColumnLeft, .moveColumnRight:
            let newColumn = column + (command == .moveColumnLeft ? -1 : 1)
            guard table.alignments.indices.contains(newColumn) else { return }
            table.alignments.swapAt(column, newColumn)
            for index in table.values.indices { table.values[index].swapAt(column, newColumn) }
            column = newColumn
        case .below:
            writeBelow(table)
            return
        case .deleteTable:
            replace(table.range, with: "", attributes: Block.body.attributes)
            return
        }
        replaceTable(table, focusRow: row, column: column)
    }
}

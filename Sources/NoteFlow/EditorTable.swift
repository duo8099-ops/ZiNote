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
        let result = NSMutableAttributedString(attributedString: MarkdownTable.attributed(
            rowCount: table.values.count, alignments: table.alignments, bodyStyle: body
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
        replace(table.range, with: result)
        window?.makeFirstResponder(self)
        if let updated = editableTable(at: table.range.location),
           let cell = updated.cells.first(where: { $0.row == focusRow && $0.column == column }) {
            positionInCell(cell.content.location)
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

    func pasteTableGrid(_ text: String) -> Bool {
        guard let table = editableTable(at: selectedRange().location),
              text.contains("\t"), text.utf8.count <= 1_000_000 else { return false }
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var lines = normalized.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        let grid = lines.map { $0.components(separatedBy: "\t") }
        let row = table.selected.row
        let column = table.selected.column
        let columnCount = max(table.alignments.count, column + (grid.map(\.count).max() ?? 0))
        guard !grid.isEmpty, columnCount <= 100, row + grid.count <= 2_000 else { return false }

        var changed = table
        let addedColumns = columnCount - table.alignments.count
        changed.alignments += Array(repeating: .left, count: addedColumns)
        for index in changed.values.indices { changed.values[index] += emptyTableRow(columns: addedColumns) }
        while changed.values.count < row + grid.count { changed.values.append(emptyTableRow(columns: columnCount)) }
        for (rowOffset, values) in grid.enumerated() {
            for (columnOffset, value) in values.enumerated() {
                changed.values[row + rowOffset][column + columnOffset] = NSAttributedString(string: value)
            }
        }
        replaceTable(changed, focusRow: row, column: column)
        return true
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
        guard let menu = tableMenu(at: index, axis: axis) else { return }
        session?.closeCommands()
        let x: CGFloat = axis == .row ? -38 : -20
        menu.popUp(positioning: nil, at: NSPoint(x: x, y: control.centerY + 10), in: self)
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

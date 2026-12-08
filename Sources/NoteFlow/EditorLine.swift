import SwiftUI
import AppKit

struct EditorLine: Equatable {
    let paragraph: NSRange
    let content: NSRange
    let action: Action

    var isEmpty: Bool { content.length == 0 && content.location == paragraph.location }
}

struct LineControl: Equatable {
    let line: EditorLine
    let centerY: CGFloat
}

enum TableGuideAxis: Equatable {
    case row
    case column
}

struct TableHoverGuides: Equatable {
    let cellIndex: Int
    let tableRect: CGRect
    let rowIndex: Int
    let columnIndex: Int
    let rowGuideY: CGFloat
    let resizeCellIndex: Int?
    let insertRowAbove: Bool
    let columnGuideX: CGFloat
    let columnGuideAtTop: Bool
    let insertColumnLeft: Bool
    let canAddColumn: Bool

    private var isCornerCollision: Bool {
        guard canAddColumn else { return false }
        let nearLeftEdge = abs(columnGuideX - tableRect.minX) < 12
        let colEdgeY = columnGuideAtTop ? tableRect.minY : tableRect.maxY
        let nearSameVerticalEdge = abs(rowGuideY - colEdgeY) < 12
        return nearLeftEdge && nearSameVerticalEdge
    }

    var rowHandlePoint: CGPoint {
        let baseX = tableRect.minX - 16
        let baseY = rowGuideY
        if isCornerCollision {
            let yShift: CGFloat = columnGuideAtTop ? 6 : -6
            return CGPoint(x: baseX, y: baseY + yShift)
        }
        return CGPoint(x: baseX, y: baseY)
    }

    var columnHandlePoint: CGPoint {
        let baseX = columnGuideX
        let baseY = columnGuideAtTop ? max(14, tableRect.minY - 16) : tableRect.maxY + 16
        if isCornerCollision {
            return CGPoint(x: baseX + 10, y: baseY)
        }
        return CGPoint(x: baseX, y: baseY)
    }

    func hoveredAxis(at point: CGPoint) -> TableGuideAxis? {
        let rowDist = hypot(point.x - rowHandlePoint.x, point.y - rowHandlePoint.y)
        let colDist = canAddColumn ? hypot(point.x - columnHandlePoint.x, point.y - columnHandlePoint.y) : .infinity
        let hitRadius: CGFloat = 15
        if rowDist <= hitRadius || colDist <= hitRadius {
            return rowDist <= colDist ? .row : .column
        }
        return nil
    }

    /// 鼠标移向行/列 `+` 按钮（含按钮周围热区与表格边缘过渡走廊）时锁定当前引导，避免按钮跳走或被表格下方段落清空。
    func containsApproachPoint(_ point: CGPoint) -> Bool {
        let row = rowHandlePoint
        if hypot(point.x - row.x, point.y - row.y) <= 22 { return true }
        if point.x >= row.x - 16 && point.x <= tableRect.minX + 6 && abs(point.y - row.y) <= 18 {
            return true
        }
        if canAddColumn {
            let col = columnHandlePoint
            if hypot(point.x - col.x, point.y - col.y) <= 22 { return true }
            if columnGuideAtTop {
                if abs(point.x - col.x) <= 18 && point.y >= col.y - 16 && point.y <= tableRect.minY + 6 {
                    return true
                }
            } else {
                if abs(point.x - col.x) <= 18 && point.y >= tableRect.maxY - 6 && point.y <= col.y + 16 {
                    return true
                }
            }
        }
        return false
    }
}

extension PageTextView {
    func line(at location: Int) -> EditorLine? {
        guard let storage = textStorage, location >= 0, location <= storage.length else { return nil }
        let source = storage.string as NSString
        var start = 0, end = 0, contentsEnd = 0
        source.getParagraphStart(&start, end: &end, contentsEnd: &contentsEnd,
                                 for: NSRange(location: location, length: 0))
        let paragraph = NSRange(location: start, length: end - start)
        let text = source.substring(with: NSRange(location: start, length: contentsEnd - start))
        let attributes = start < storage.length ? storage.attributes(at: start, effectiveRange: nil) : typingAttributes
        let action: Action
        let prefixLength: Int
        if text.hasPrefix(Self.calloutPrefix) {
            action = .highlight
            prefixLength = (Self.calloutPrefix as NSString).length
        } else if let prefix = [Block.task.prefix, "☑ ", Block.bullet.prefix, Block.quote.prefix]
            .first(where: { text.hasPrefix($0) }) {
            action = .block(prefix == Block.bullet.prefix ? .bullet : prefix == Block.quote.prefix ? .quote : .task)
            prefixLength = (prefix as NSString).length
        } else if let prefix = NumberedListPrefix.parse(text) {
            action = .block(.number)
            prefixLength = prefix.text.utf16.count
        } else {
            prefixLength = 0
            switch PageHeading.level(for: attributes) {
            case 1: action = .block(.h1)
            case 2: action = .block(.h2)
            case 3: action = .block(.h3)
            default:
                if text == Block.divider.prefix { action = .block(.divider) }
                else if (attributes[.font] as? NSFont)?.isFixedPitch == true { action = .block(.code) }
                else { action = .block(.body) }
            }
        }
        return EditorLine(paragraph: paragraph, content: NSRange(location: start + prefixLength,
                          length: contentsEnd - start - prefixLength), action: action)
    }

    func suppressLineControlWhileTyping() {
        lineControlSuppressed = hoveredLineStart != nil
        if session?.lineControl != nil { session?.lineControl = nil }
        if session?.tableGuides != nil { session?.tableGuides = nil }
        if session?.hoveredTableAxis != nil { session?.hoveredTableAxis = nil }
        session?.tableGuideHovered = false
    }

    func updateLineControl(at point: NSPoint?) {
        guard let session else { return }
        if point == nil && session.tableGuideHovered {
            return
        }
        if let point, let currentGuides = session.tableGuides {
            let directAxis = currentGuides.hoveredAxis(at: point)
            if session.hoveredTableAxis != directAxis {
                session.hoveredTableAxis = directAxis
            }
            if directAxis != nil {
                NSCursor.pointingHand.set()
            }
            if directAxis != nil || session.tableGuideHovered || currentGuides.containsApproachPoint(point) {
                if session.lineControl != nil { session.lineControl = nil }
                return
            }
        } else if session.hoveredTableAxis != nil {
            session.hoveredTableAxis = nil
        }
        let line = point.flatMap(lineUnderPointer)
        let start = line?.paragraph.location
        if start != hoveredLineStart {
            hoveredLineStart = start
            lineControlSuppressed = false
        }
        guard let point, let line, let window, !lineControlSuppressed else {
            if session.lineControl != nil { session.lineControl = nil }
            if session.tableGuides != nil { session.tableGuides = nil }
            return
        }
        if tableBlock(at: line.paragraph.location) != nil {
            if session.lineControl != nil { session.lineControl = nil }
            let nextGuides = computeTableGuides(at: point, cellLocation: line.paragraph.location)
            if session.tableGuides != nextGuides { session.tableGuides = nextGuides }
            return
        }
        if session.tableGuides != nil { session.tableGuides = nil }
        let caret = firstRect(forCharacterRange: NSRange(location: line.paragraph.location, length: 0), actualRange: nil)
        let rect = convert(window.convertFromScreen(caret), from: nil)
        let next = LineControl(line: line, centerY: rect.midY)
        if session.lineControl != next { session.lineControl = next }
    }

    func computeTableGuides(at point: NSPoint, cellLocation: Int) -> TableHoverGuides? {
        guard isEditable, let storage = textStorage, let manager = layoutManager, let container = textContainer,
              let hoveredBlock = tableBlock(at: cellLocation) else { return nil }
        let table = hoveredBlock.table
        let columns = table.numberOfColumns
        guard (1...100).contains(columns) else { return nil }
        let source = storage.string as NSString
        let origin = textContainerOrigin
        manager.ensureLayout(for: container)

        var start = source.paragraphRange(for: NSRange(location: min(cellLocation, max(0, storage.length - 1)), length: 0)).location
        while start > 0 {
            let prev = source.paragraphRange(for: NSRange(location: start - 1, length: 0))
            guard tableBlock(at: prev.location)?.table === table else { break }
            start = prev.location
        }

        var rowMinY: [Int: CGFloat] = [:]
        var rowMaxY: [Int: CGFloat] = [:]
        var colMinX: [Int: CGFloat] = [:]
        var colMaxX: [Int: CGFloat] = [:]
        var cellLocations: [Int: [Int: Int]] = [:]

        var offset = start
        while offset < storage.length, let block = tableBlock(at: offset), block.table === table {
            let para = source.paragraphRange(for: NSRange(location: offset, length: 0))
            let r = block.startingRow
            let c = block.startingColumn
            if cellLocations[r]?[c] == nil {
                cellLocations[r, default: [:]][c] = offset
            }
            let glyphRange = manager.glyphRange(forCharacterRange: para, actualCharacterRange: nil)
            if glyphRange.length > 0 {
                var contentRect = CGRect.null
                manager.enumerateLineFragments(forGlyphRange: glyphRange) { rect, _, _, _, _ in
                    contentRect = contentRect.isNull ? rect : contentRect.union(rect)
                }
                if !contentRect.isNull {
                    // Read-only border box derived from laid-out line fragments + cell padding/border.
                    // Never call table.boundsRect(for:) here because AppKit mutates NSTextTable's cached row heights.
                    let padL = block.width(for: .padding, edge: .minX)
                    let padR = block.width(for: .padding, edge: .maxX)
                    let padT = block.width(for: .padding, edge: .minY)
                    let padB = block.width(for: .padding, edge: .maxY)
                    let bdrL = block.width(for: .border, edge: .minX) * 0.5
                    let bdrR = block.width(for: .border, edge: .maxX) * 0.5
                    let bdrT = block.width(for: .border, edge: .minY) * 0.5
                    let bdrB = block.width(for: .border, edge: .maxY) * 0.5
                    let left = contentRect.minX - padL - bdrL + origin.x
                    let right = contentRect.maxX + padR + bdrR + origin.x
                    let top = contentRect.minY - padT - bdrT + origin.y
                    let bottom = contentRect.maxY + padB + bdrB + origin.y
                    rowMinY[r] = min(rowMinY[r] ?? top, top)
                    rowMaxY[r] = max(rowMaxY[r] ?? bottom, bottom)
                    colMinX[c] = min(colMinX[c] ?? left, left)
                    colMaxX[c] = max(colMaxX[c] ?? right, right)
                }
            }
            offset = NSMaxRange(para)
        }

        guard let minX = colMinX.values.min(), let maxX = colMaxX.values.max(),
              let minY = rowMinY.values.min(), let maxY = rowMaxY.values.max() else { return nil }
        let tableRect = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        guard tableRect.insetBy(dx: -24, dy: -22).contains(point) else { return nil }

        let rowIndex = rowMinY.keys.first { r in
            guard let top = rowMinY[r], let bottom = rowMaxY[r] else { return false }
            return point.y >= top && point.y <= bottom
        } ?? rowMinY.keys.min { r1, r2 in
            let d1 = min(abs(point.y - (rowMinY[r1] ?? 0)), abs(point.y - (rowMaxY[r1] ?? 0)))
            let d2 = min(abs(point.y - (rowMinY[r2] ?? 0)), abs(point.y - (rowMaxY[r2] ?? 0)))
            return d1 < d2
        } ?? hoveredBlock.startingRow
        let colIndex = colMinX.keys.first { c in
            guard let left = colMinX[c], let right = colMaxX[c] else { return false }
            return point.x >= left && point.x <= right
        } ?? colMinX.keys.min { c1, c2 in
            let d1 = min(abs(point.x - (colMinX[c1] ?? 0)), abs(point.x - (colMaxX[c1] ?? 0)))
            let d2 = min(abs(point.x - (colMinX[c2] ?? 0)), abs(point.x - (colMaxX[c2] ?? 0)))
            return d1 < d2
        } ?? hoveredBlock.startingColumn

        guard let rTop = rowMinY[rowIndex], let rBottom = rowMaxY[rowIndex],
              let cLeft = colMinX[colIndex], let cRight = colMaxX[colIndex] else { return nil }

        let insertRowAbove = point.y < (rTop + rBottom) / 2
        let rowGuideY: CGFloat
        if insertRowAbove {
            if let prevBottom = rowMaxY[rowIndex - 1] {
                rowGuideY = (prevBottom + rTop) / 2
            } else {
                rowGuideY = rTop
            }
        } else {
            if let nextTop = rowMinY[rowIndex + 1] {
                rowGuideY = (rBottom + nextTop) / 2
            } else {
                rowGuideY = rBottom
            }
        }
        let insertColumnLeft = point.x < (cLeft + cRight) / 2
        let columnGuideX: CGFloat
        if insertColumnLeft {
            if let prevRight = colMaxX[colIndex - 1] {
                columnGuideX = (prevRight + cLeft) / 2
            } else {
                columnGuideX = cLeft
            }
        } else {
            if let nextLeft = colMinX[colIndex + 1] {
                columnGuideX = (cRight + nextLeft) / 2
            } else {
                columnGuideX = cRight
            }
        }
        let columnGuideAtTop = point.y < tableRect.midY
        let targetCell = cellLocations[rowIndex]?[colIndex] ?? cellLocation

        return TableHoverGuides(
            cellIndex: targetCell,
            tableRect: tableRect,
            rowIndex: rowIndex,
            columnIndex: colIndex,
            rowGuideY: rowGuideY,
            resizeCellIndex: cellLocations[insertRowAbove ? rowIndex - 1 : rowIndex]?[colIndex],
            insertRowAbove: insertRowAbove,
            columnGuideX: columnGuideX,
            columnGuideAtTop: columnGuideAtTop,
            insertColumnLeft: insertColumnLeft,
            canAddColumn: columns < 100
        )
    }

    private func lineUnderPointer(_ point: NSPoint) -> EditorLine? {
        guard let window, let layoutManager, let container = textContainer else { return nil }
        layoutManager.ensureLayout(for: container)
        let origin = textContainerOrigin
        let position = NSPoint(x: max(0, point.x - origin.x), y: point.y - origin.y)
        if string.isEmpty || layoutManager.extraLineFragmentTextContainer === container {
            let end = (string as NSString).length
            let screen = firstRect(forCharacterRange: NSRange(location: end, length: 0), actualRange: nil)
            let caret = convert(window.convertFromScreen(screen), from: nil)
            if (caret.minY..<caret.maxY).contains(point.y) { return line(at: end) }
        }
        guard layoutManager.numberOfGlyphs > 0 else { return nil }
        let glyph = layoutManager.glyphIndex(for: position, in: container)
        guard glyph < layoutManager.numberOfGlyphs else { return nil }
        let charIndex = layoutManager.characterIndexForGlyph(at: glyph)
        let fragment = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        if (fragment.minY..<fragment.maxY).contains(position.y) {
            return line(at: charIndex)
        }
        if tableBlock(at: charIndex) != nil {
            return line(at: charIndex)
        }
        return nil
    }

    func openLineMenu(at location: Int? = nil) {
        guard let line = line(at: location ?? selectedRange().location), let session else { return }
        let caret = NSRange(location: line.paragraph.location, length: 0)
        window?.makeFirstResponder(self)
        if location != nil { setSelectedRange(caret) }
        session.showCommands(caret, marker: "/", query: "", caret: caret.location, line: line)
    }

    func convertLine(_ line: EditorLine, to block: Block, callout: Bool = false) {
        guard let storage = textStorage, NSMaxRange(line.paragraph) <= storage.length else { return }
        let target = typeface?.apply(to: block.attributes) ?? block.attributes
        let source = (storage.string as NSString).substring(with: line.paragraph)
        let numbered = NumberedListPrefix.parse(source)
        let prefix: String
        switch block {
        case .task:
            prefix = (numbered?.numberText ?? "") + (numbered?.task ?? TaskCheckbox.parse(source) ?? .unchecked).text
        case .number:
            prefix = (numbered?.numberText ?? block.prefix) + ((numbered?.task ?? TaskCheckbox.parse(source))?.text ?? "")
        default:
            prefix = callout ? Self.calloutPrefix : block.prefix
        }
        let converted = NSMutableAttributedString(string: prefix, attributes: target)
        let content = storage.attributedSubstring(from: line.content)
        let font = target[.font] as? NSFont ?? .systemFont(ofSize: 16)
        let fontManager = NSFontManager.shared
        content.enumerateAttributes(in: NSRange(location: 0, length: content.length)) { previous, range, _ in
            var attributes = previous
            attributes[.paragraphStyle] = target[.paragraphStyle]
            let oldFont = previous[.font] as? NSFont
            let base = previous[.explicitEditorTypeface] != nil && block != .code ? oldFont ?? font : font
            var updated = fontManager.convert(base, toSize: font.pointSize)
            if let oldFont {
                let traits = fontManager.traits(of: oldFont)
                if traits.contains(.italicFontMask) { updated = fontManager.convert(updated, toHaveTrait: .italicFontMask) }
                let wasHeading = [.block(.h1), .block(.h2), .block(.h3)].contains(line.action)
                if !wasHeading && traits.contains(.boldFontMask) { updated = fontManager.convert(updated, toHaveTrait: .boldFontMask) }
            }
            attributes[.font] = updated
            if block == .code { attributes[.explicitEditorTypeface] = nil }
            converted.append(NSAttributedString(string: (content.string as NSString).substring(with: range), attributes: attributes))
        }
        let terminator = NSRange(location: NSMaxRange(line.content), length: NSMaxRange(line.paragraph) - NSMaxRange(line.content))
        converted.append(NSAttributedString(string: (storage.string as NSString).substring(with: terminator), attributes: target))
        replace(line.paragraph, with: converted)
        setSelectedRange(NSRange(location: line.paragraph.location + (prefix as NSString).length, length: 0))
        useTypingAttributes(target)
    }

    func updateParagraphDrop(event: NSEvent, source: EditorLine) {
        guard let window else { return }
        if event.type == .leftMouseDragged { autoscroll(with: event) }
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.insetBy(dx: -40, dy: 0).contains(point) else { clearParagraphDrop(); return }
        let index = characterIndexForInsertion(at: point)
        guard let line = line(at: index) else { clearParagraphDrop(); return }
        func caretRect(_ offset: Int) -> NSRect {
            let screen = firstRect(forCharacterRange: NSRange(location: offset, length: 0), actualRange: nil)
            return convert(window.convertFromScreen(screen), from: nil)
        }
        let start = caretRect(line.paragraph.location)
        let end = caretRect(NSMaxRange(line.content))
        let after = point.y > (start.minY + end.maxY) / 2
        let destination = after ? NSMaxRange(line.paragraph) : line.paragraph.location
        guard destination < source.paragraph.location || destination > NSMaxRange(source.paragraph) else {
            clearParagraphDrop()
            return
        }
        let y = after ? end.maxY + 2 : start.minY - 2
        if paragraphDropIndex != destination || paragraphDropY != y {
            paragraphDropIndex = destination
            paragraphDropY = y
            needsDisplay = true
        }
    }

    func clearParagraphDrop() {
        if paragraphDropY != nil { needsDisplay = true }
        paragraphDropIndex = nil
        paragraphDropY = nil
    }

    @discardableResult func moveLine(_ line: EditorLine, to destination: Int) -> Bool {
        guard let storage = textStorage, destination <= storage.length, destination >= 0,
              NSMaxRange(line.paragraph) <= storage.length else { return false }
        let from = line.paragraph.location
        let end = NSMaxRange(line.paragraph)
        guard destination < from || destination > end else { return false }

        let wholeLine = storage.attributedSubstring(from: line.paragraph)
        let textLength = NSMaxRange(line.content) - from
        let contents = wholeLine.attributedSubstring(from: NSRange(location: 0, length: textLength))
        let terminator = wholeLine.attributedSubstring(from: NSRange(location: textLength, length: wholeLine.length - textLength))
        let replacement = NSMutableAttributedString()
        let movedStart: Int
        let range: NSRange
        if destination < from {
            range = NSRange(location: destination, length: end - destination)
            let adjacent = storage.attributedSubstring(from: NSRange(location: destination, length: from - destination))
            if terminator.length > 0 {
                replacement.append(wholeLine)
                replacement.append(adjacent)
            } else {
                let last = self.line(at: from - 1)
                guard let last else { return false }
                let separatorStart = NSMaxRange(last.content) - destination
                let separator = adjacent.attributedSubstring(from: NSRange(location: separatorStart,
                                                              length: adjacent.length - separatorStart))
                replacement.append(contents)
                replacement.append(separator)
                replacement.append(adjacent.attributedSubstring(from: NSRange(location: 0, length: separatorStart)))
            }
            movedStart = destination
        } else {
            range = NSRange(location: from, length: destination - from)
            let adjacent = storage.attributedSubstring(from: NSRange(location: end, length: destination - end))
            replacement.append(adjacent)
            let hasTerminator = destination < storage.length || (storage.string as NSString).rangeOfCharacter(
                from: .newlines, options: .backwards, range: NSRange(location: destination - 1, length: 1)).location != NSNotFound
            if hasTerminator {
                movedStart = from + adjacent.length
                replacement.append(wholeLine)
            } else {
                replacement.append(terminator)
                movedStart = from + adjacent.length + terminator.length
                replacement.append(contents)
            }
        }
        window?.makeFirstResponder(self)
        replace(range, with: replacement)
        setSelectedRange(NSRange(location: movedStart + line.content.location - from, length: 0))
        return true
    }
}

struct LineGutter: View {
    @ObservedObject private var shortcuts = ShortcutSettings.shared
    let control: LineControl
    let editor: PageTextView
    @State private var hovered: WorkspaceGlyph?

    var body: some View {
        if editor.tableBlock(at: control.line.paragraph.location) != nil {
            EmptyView()
        } else if control.line.isEmpty {
            Button { editor.openLineMenu(at: control.line.paragraph.location) } label: {
                WorkspaceGlyph.plus.icon(14)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .modifier(GutterHover(glyph: .plus, hovered: $hovered))
            .help(shortcuts.hint("插入内容", for: .editor(.paragraphMenu)))
            .accessibilityLabel("插入内容")
        } else {
            ParagraphGrip(control: control, editor: editor)
                .frame(width: 20, height: 20)
        }
    }
}

struct TableBorderGuideLinesOverlay: View {
    let guides: TableHoverGuides
    let hoveredAxis: TableGuideAxis?
    let gutterWidth: CGFloat
    @ObservedObject private var skins = SkinStore.shared

    var body: some View {
        let colors = skins.current.colors
        ZStack(alignment: .topLeading) {
            if hoveredAxis == .row {
                Rectangle()
                    .fill(colors.accent.color)
                    .frame(width: max(0, guides.tableRect.width), height: 2)
                    .offset(x: gutterWidth + guides.tableRect.minX, y: guides.rowGuideY - 1)
            }
            if hoveredAxis == .column && guides.canAddColumn {
                Rectangle()
                    .fill(colors.accent.color)
                    .frame(width: 2, height: max(0, guides.tableRect.height))
                    .offset(x: gutterWidth + guides.columnGuideX - 1, y: guides.tableRect.minY)
            }
        }
        .allowsHitTesting(false)
    }
}

struct TableGuideRowHandleOverlay: View {
    let guides: TableHoverGuides
    let hoveredAxis: TableGuideAxis?
    let editor: PageTextView
    let gutterWidth: CGFloat
    @ObservedObject private var skins = SkinStore.shared

    private let hitSize: CGFloat = 28

    var body: some View {
        let rowPoint = guides.rowHandlePoint
        TableGuideHandleButton(
            colors: skins.current.colors,
            externallyHovered: hoveredAxis == .row,
            helpText: guides.insertRowAbove ? "在此处上方插入行（右键更多行操作）" : "在此处下方插入行（右键更多行操作）",
            accessibilityLabel: guides.insertRowAbove ? "在上方插入行" : "在下方插入行",
            onHoverChanged: { hovering in
                editor.session?.tableGuideHovered = hovering
                if hovering {
                    editor.session?.hoveredTableAxis = .row
                } else if editor.session?.hoveredTableAxis == .row {
                    editor.session?.hoveredTableAxis = nil
                }
            },
            onAction: {
                editor.session?.hoveredTableAxis = nil
                editor.session?.tableGuideHovered = false
                editor.session?.tableGuides = nil
                editor.executeTableCommand(guides.insertRowAbove ? .rowAbove : .rowBelow, at: guides.cellIndex)
            },
            menuEntries: { editor.tablePrismEntries(at: guides.cellIndex, axis: .row) }
        )
        .frame(width: hitSize, height: hitSize)
        .offset(x: gutterWidth + rowPoint.x - hitSize / 2,
                y: rowPoint.y - hitSize / 2)
        .onDisappear {
            if editor.session?.hoveredTableAxis == .row {
                editor.session?.hoveredTableAxis = nil
            }
            editor.session?.tableGuideHovered = false
        }
    }
}

struct TableGuideColumnHandleOverlay: View {
    let guides: TableHoverGuides
    let hoveredAxis: TableGuideAxis?
    let editor: PageTextView
    let gutterWidth: CGFloat
    @ObservedObject private var skins = SkinStore.shared

    private let hitSize: CGFloat = 28

    var body: some View {
        let colPoint = guides.columnHandlePoint
        TableGuideHandleButton(
            colors: skins.current.colors,
            externallyHovered: hoveredAxis == .column,
            helpText: guides.insertColumnLeft ? "在此处左侧插入列（右键更多列操作）" : "在此处右侧插入列（右键更多列操作）",
            accessibilityLabel: guides.insertColumnLeft ? "在左侧插入列" : "在右侧插入列",
            onHoverChanged: { hovering in
                editor.session?.tableGuideHovered = hovering
                if hovering {
                    editor.session?.hoveredTableAxis = .column
                } else if editor.session?.hoveredTableAxis == .column {
                    editor.session?.hoveredTableAxis = nil
                }
            },
            onAction: {
                editor.session?.hoveredTableAxis = nil
                editor.session?.tableGuideHovered = false
                editor.session?.tableGuides = nil
                editor.executeTableCommand(guides.insertColumnLeft ? .columnLeft : .columnRight, at: guides.cellIndex)
            },
            menuEntries: { editor.tablePrismEntries(at: guides.cellIndex, axis: .column) }
        )
        .frame(width: hitSize, height: hitSize)
        .offset(x: gutterWidth + colPoint.x - hitSize / 2,
                y: colPoint.y - hitSize / 2)
        .onDisappear {
            if editor.session?.hoveredTableAxis == .column {
                editor.session?.hoveredTableAxis = nil
            }
            editor.session?.tableGuideHovered = false
        }
    }
}

private struct TableGuideHandleButton: NSViewRepresentable {
    let colors: SkinColors
    let externallyHovered: Bool
    let helpText: String
    let accessibilityLabel: String
    let onHoverChanged: (Bool) -> Void
    let onAction: () -> Void
    let menuEntries: @MainActor () -> [PrismMenuEntry]

    func makeNSView(context: Context) -> TableGuideHandleNSView {
        TableGuideHandleNSView(frame: NSRect(x: 0, y: 0, width: 28, height: 28))
    }

    func updateNSView(_ view: TableGuideHandleNSView, context: Context) {
        view.colors = colors
        view.externallyHovered = externallyHovered
        view.toolTip = helpText
        view.onHoverChanged = onHoverChanged
        view.onAction = onAction
        view.menuEntries = menuEntries
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.button)
        view.setAccessibilityLabel(accessibilityLabel)
        view.needsDisplay = true
    }
}

private final class TableGuideHandleNSView: NSView {
    var colors: SkinColors = SkinStore.shared.current.colors
    var externallyHovered = false {
        didSet {
            guard externallyHovered != oldValue else { return }
            needsDisplay = true
        }
    }
    var onHoverChanged: ((Bool) -> Void)?
    var onAction: (() -> Void)?
    var menuEntries: (@MainActor () -> [PrismMenuEntry])?

    private var trackingArea: NSTrackingArea?
    private var hovered = false {
        didSet {
            guard hovered != oldValue else { return }
            needsDisplay = true
            onHoverChanged?(hovered)
        }
    }
    private var pressed = false {
        didSet {
            guard pressed != oldValue else { return }
            needsDisplay = true
        }
    }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
        syncHoverFromWindow()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            hovered = false
            pressed = false
        } else {
            window?.invalidateCursorRects(for: self)
            syncHoverFromWindow()
        }
    }

    private func syncHoverFromWindow() {
        guard let window else { hovered = false; return }
        let local = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        hovered = bounds.contains(local)
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        NSCursor.pointingHand.set()
    }

    override func mouseMoved(with event: NSEvent) {
        hovered = true
        NSCursor.pointingHand.set()
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        pressed = false
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            presentMenu(for: event)
            return
        }
        pressed = true
        var inside = true
        while let next = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let local = convert(next.locationInWindow, from: nil)
            inside = bounds.insetBy(dx: -4, dy: -4).contains(local)
            pressed = inside
            if next.type == .leftMouseUp { break }
        }
        pressed = false
        if inside {
            hovered = false
            onAction?()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        presentMenu(for: event)
    }

    private func presentMenu(for event: NSEvent) {
        guard let window, let menuEntries else { return }
        let screenPoint = window.convertPoint(toScreen: event.locationInWindow)
        Task { @MainActor in
            PrismMenuController.shared.show(entries: menuEntries(), atScreenPoint: screenPoint, in: window)
        }
    }

    override func accessibilityPerformPress() -> Bool {
        hovered = false
        onAction?()
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        let active = hovered || externallyHovered || pressed
        let diameter: CGFloat = pressed ? 21 : (active ? 23 : 22)
        let circleRect = CGRect(
            x: (bounds.width - diameter) / 2,
            y: (bounds.height - diameter) / 2,
            width: diameter,
            height: diameter
        )

        let shadowColor = colors.ink.nsColor().withAlphaComponent(active ? 0.22 : 0.14).cgColor
        ctx.setShadow(offset: CGSize(width: 0, height: -1), blur: active ? 4 : 3, color: shadowColor)
        let fillColor = active ? colors.accent.nsColor().cgColor : colors.canvas.nsColor().cgColor
        ctx.setFillColor(fillColor)
        ctx.fillEllipse(in: circleRect)
        ctx.setShadow(offset: .zero, blur: 0, color: nil)

        let strokeColor = active
            ? colors.accent.nsColor().cgColor
            : colors.separatorStrong.nsColor().cgColor
        ctx.setStrokeColor(strokeColor)
        ctx.setLineWidth(1.1)
        ctx.strokeEllipse(in: circleRect.insetBy(dx: 0.55, dy: 0.55))

        let glyphHalf: CGFloat = active ? 5.25 : 4.75
        let cx = bounds.midX
        let cy = bounds.midY
        ctx.setStrokeColor((active ? colors.accentInkNSColor : colors.ink2.nsColor()).cgColor)
        ctx.setLineWidth(active ? 1.85 : 1.6)
        ctx.setLineCap(.round)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: cx - glyphHalf, y: cy))
        ctx.addLine(to: CGPoint(x: cx + glyphHalf, y: cy))
        ctx.move(to: CGPoint(x: cx, y: cy - glyphHalf))
        ctx.addLine(to: CGPoint(x: cx, y: cy + glyphHalf))
        ctx.strokePath()
        ctx.restoreGState()
    }
}

private struct GutterHover: ViewModifier {
    let glyph: WorkspaceGlyph
    @Binding var hovered: WorkspaceGlyph?

    func body(content: Content) -> some View {
        let active = hovered == glyph
        content
            .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: 4)), hovered: active))
            .foregroundStyle(active ? Theme.colors.ink.color : Theme.colors.ink2.color)
            .onHover { inside in
                if inside { hovered = glyph }
                else if active { hovered = nil }
            }
    }
}

private struct ParagraphGrip: NSViewRepresentable {
    @ObservedObject private var shortcuts = ShortcutSettings.shared
    let control: LineControl
    let editor: PageTextView

    func makeNSView(context: Context) -> ParagraphGripView { ParagraphGripView(frame: .zero) }

    func updateNSView(_ view: ParagraphGripView, context: Context) {
        view.editor = editor
        view.line = control.line
        let menu = shortcuts.hint("点击打开菜单", for: .editor(.paragraphMenu))
        view.toolTip = "\(control.line.action.title) · \(menu)，拖动移动段落"
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.button)
        view.setAccessibilityLabel("段落菜单与拖动手柄")
        view.needsDisplay = true
    }
}

final class ParagraphGripView: NSView {
    weak var editor: PageTextView?
    var line: EditorLine?
    private var hoverArea: NSTrackingArea?
    private var hovered = false

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) { hovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovered = false; needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        if hovered {
            Theme.colors.ink.nsColor().withAlphaComponent(Theme.metrics.stateHover).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 4, yRadius: 4).fill()
        }
        let ink = hovered ? Theme.colors.ink : Theme.colors.ink2
        WorkspaceGlyph.grip.draw(in: context, bounds: bounds.insetBy(dx: 3, dy: 3), color: ink.nsColor().cgColor)
    }

    override func accessibilityPerformPress() -> Bool {
        guard let editor, let line else { return false }
        editor.openLineMenu(at: line.paragraph.location)
        return true
    }

    override func mouseDown(with event: NSEvent) {
        guard let editor, let line, let window else { return }
        var dragging = false
        defer {
            editor.clearParagraphDrop()
            editor.displayIfNeeded()
        }
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp, .keyDown]) {
            if next.type == .keyDown {
                if next.keyCode == 53 { return }
                continue
            }
            let dx = next.locationInWindow.x - event.locationInWindow.x
            let dy = next.locationInWindow.y - event.locationInWindow.y
            if !dragging, hypot(dx, dy) >= 4 {
                dragging = true
                editor.session?.closeCommands()
            }
            if dragging {
                editor.updateParagraphDrop(event: next, source: line)
                editor.displayIfNeeded()
            }
            if next.type == .leftMouseUp {
                if dragging {
                    if let destination = editor.paragraphDropIndex { editor.moveLine(line, to: destination) }
                } else {
                    editor.openLineMenu(at: line.paragraph.location)
                }
                return
            }
        }
    }
}

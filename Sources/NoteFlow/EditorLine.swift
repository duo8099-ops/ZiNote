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
    }

    func updateLineControl(at point: NSPoint?) {
        guard let session else { return }
        if let point, point.x < 0, let control = session.lineControl,
           abs(point.y - control.centerY) <= 10,
           tableBlock(at: control.line.paragraph.location) != nil {
            return
        }
        let line = point.flatMap(lineUnderPointer)
        let start = line?.paragraph.location
        if start != hoveredLineStart {
            hoveredLineStart = start
            lineControlSuppressed = false
        }
        guard let line, let window, !lineControlSuppressed else {
            if session.lineControl != nil { session.lineControl = nil }
            return
        }
        let caret = firstRect(forCharacterRange: NSRange(location: line.paragraph.location, length: 0), actualRange: nil)
        let rect = convert(window.convertFromScreen(caret), from: nil)
        let next = LineControl(line: line, centerY: rect.midY)
        if session.lineControl != next { session.lineControl = next }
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
        let fragment = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        guard (fragment.minY..<fragment.maxY).contains(position.y) else { return nil }
        return line(at: layoutManager.characterIndexForGlyph(at: glyph))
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
        if let block = editor.tableBlock(at: control.line.paragraph.location) {
            let columnTarget = editor.tableColumnTarget(at: control.line.paragraph.location)
            let column = editor.tableBlock(at: columnTarget)?.startingColumn ?? block.startingColumn
            HStack(spacing: 0) {
                tableHandle(.row, glyph: .row, title: "第 \(block.startingRow + 1) 行操作")
                tableHandle(.column, glyph: .column, title: "第 \(column + 1) 列操作")
            }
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

    private func tableHandle(_ axis: PageTextView.TableAxis, glyph: WorkspaceGlyph, title: String) -> some View {
        Button { editor.showTableAxisMenu(axis, for: control) } label: {
            glyph.icon(14)
                .frame(width: 18, height: 20)
                .contentShape(Rectangle())
        }
        .modifier(GutterHover(glyph: glyph, hovered: $hovered))
        .help(title)
        .accessibilityLabel(title)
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

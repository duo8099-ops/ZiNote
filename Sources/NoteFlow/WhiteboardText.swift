import AppKit
import SwiftUI

enum WhiteboardTextShortcut {
    static func spelling(_ text: String) -> String {
        Block.shortcutSpelling(text)
            .replacingOccurrences(of: "【", with: "[")
            .replacingOccurrences(of: "】", with: "]")
            .replacingOccurrences(of: #"^([0-9]+)[。、]"#, with: "$1.", options: .regularExpression)
    }

    static func replacement(for shortcut: String) -> String? {
        let number = NumberedListPrefix.parse(shortcut)?.numberText ?? ""
        var suffix = shortcut.dropFirst(number.count)
        if suffix.hasPrefix("- ") || suffix.hasPrefix("• ") { suffix = suffix.dropFirst(2) }
        switch suffix.lowercased() {
        case "[] ", "[ ] ": return number + TaskCheckbox.unchecked.text
        case "[x] ": return number + TaskCheckbox.checked.text
        default: break
        }
        if ["- ", "* ", "+ "].contains(shortcut) { return "• " }
        if ["# ", "## ", "### "].contains(shortcut) || shortcut == number { return shortcut }
        return nil
    }
}

struct WhiteboardTextStyle: Equatable {
    let size: CGFloat
    let bold: Bool
    let alignment: NSTextAlignment
    let color: NSColor
    let underlined: Bool
    let struckThrough: Bool

    init(element: WhiteboardElement, zoom: CGFloat = 1, colorScheme: ColorScheme = .light) {
        size = max(1, (element.fontSize ?? 16) * zoom)
        bold = element.bold == true
        alignment = switch element.canvasTextAlignment {
        case .leading: .left
        case .center: .center
        case .trailing: .right
        }
        color = NSColor(element.canvasTextColor(in: colorScheme))
        underlined = element.underline == true || element.link != nil
        struckThrough = element.strikethrough == true
    }

    var bodyAttributes: [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.lineSpacing = size * 0.15
        return [
            .font: NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular),
            .paragraphStyle: paragraph,
            .foregroundColor: color,
            .underlineStyle: underlined ? NSUnderlineStyle.single.rawValue : 0,
            .strikethroughStyle: struckThrough ? NSUnderlineStyle.single.rawValue : 0
        ]
    }

    func format(_ value: String, editing: Bool = false) -> NSAttributedString {
        let attributes = bodyAttributes
        let result = NSMutableAttributedString(string: value, attributes: attributes)
        let source = value as NSString
        let full = NSRange(location: 0, length: source.length)
        var hiddenPrefixes: [NSRange] = []
        source.enumerateSubstrings(in: full, options: .byParagraphs) { line, content, paragraph, _ in
            guard let line else { return }
            let shortcut = WhiteboardTextShortcut.spelling(line)
            let level = shortcut.prefix { $0 == "#" }.count
            guard (1...3).contains(level), shortcut.dropFirst(level).hasPrefix(" ") else { return }
            let scale: CGFloat = switch level { case 1: 1.55; case 2: 1.32; default: 1.15 }
            result.addAttribute(.font, value: NSFont.systemFont(ofSize: size * scale, weight: .bold), range: paragraph)
            hiddenPrefixes.append(NSRange(location: content.location, length: level + 1))
        }
        for prefix in hiddenPrefixes.reversed() {
            if editing {
                result.addAttributes([.font: NSFont.systemFont(ofSize: 1), .foregroundColor: NSColor.clear,
                                      .underlineStyle: 0, .strikethroughStyle: 0], range: prefix)
            } else {
                result.deleteCharacters(in: prefix)
            }
        }
        return result
    }

    func requiredHeight(for value: String, width: CGFloat, editing: Bool = false) -> CGFloat {
        let sample = value.isEmpty || value.hasSuffix("\n") ? value + " " : value
        let text = format(sample, editing: editing)
        let rect = text.boundingRect(with: CGSize(width: max(1, width), height: .greatestFiniteMagnitude),
                                     options: [.usesLineFragmentOrigin, .usesFontLeading])
        return ceil(rect.height) + size * 0.2
    }
}

struct WhiteboardTextInput: NSViewRepresentable {
    let value: String
    let style: WhiteboardTextStyle
    var scrolls = false
    let change: (String) -> Void
    let finish: () -> Void
    var onTab: (() -> Void)?

    func makeNSView(context: Context) -> NSScrollView {
        let view = TextView()
        view.isRichText = false
        view.drawsBackground = false
        view.allowsUndo = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.textContainer?.heightTracksTextView = false
        view.setAccessibilityLabel("白板文字")
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]
        view.textContainer?.containerSize = NSSize(width: 1, height: CGFloat.greatestFiniteMagnitude)
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = scrolls
        scrollView.scrollerStyle = .overlay
        scrollView.autohidesScrollers = true
        scrollView.documentView = view
        return scrollView
    }

    func updateNSView(_ container: NSScrollView, context: Context) {
        guard let view = container.documentView as? TextView else { return }
        view.onChange = change
        view.finish = finish
        view.onTab = onTab
        if view.style != style || view.string != value {
            view.style = style
            if view.string != value { view.string = value }
            view.refreshStyle()
        }
    }

    final class TextView: NSTextView {
        var style: WhiteboardTextStyle?
        var onChange: ((String) -> Void)?
        var finish: (() -> Void)?
        var onTab: (() -> Void)?

        override func insertTab(_ sender: Any?) {
            if !hasMarkedText(), let onTab { onTab() }
            else { super.insertTab(sender) }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, let window else { return }
                window.makeFirstResponder(self)
            }
        }

        override func didChangeText() {
            super.didChangeText()
            if !hasMarkedText() { refreshStyle() }
            onChange?(string)
        }

        func refreshStyle() {
            guard let style, let storage = textStorage, !hasMarkedText() else { return }
            let formatted = style.format(string, editing: true)
            storage.beginEditing()
            let full = NSRange(location: 0, length: formatted.length)
            formatted.enumerateAttributes(in: full) { attributes, range, _ in
                storage.setAttributes(attributes, range: range)
            }
            storage.endEditing()
            insertionPointColor = style.color
            typingAttributes = style.bodyAttributes
        }

        override func cancelOperation(_ sender: Any?) {
            if hasMarkedText() { super.cancelOperation(sender) }
            else { finish?() }
        }

        override func insertText(_ insertString: Any, replacementRange: NSRange) {
            let input = (insertString as? String) ?? (insertString as? NSAttributedString)?.string
            if !hasMarkedText(), let input, input == " " || input == "　", selectedRange().length == 0 {
                let selection = replacementRange.location == NSNotFound ? selectedRange() : replacementRange
                let prefix = linePrefix(at: selection.location)
                let shortcut = WhiteboardTextShortcut.spelling(prefix.value + input)
                if let replacement = WhiteboardTextShortcut.replacement(for: shortcut), replacement != prefix.value + input {
                    replace(prefix.range, with: replacement)
                    return
                }
            }
            super.insertText(insertString, replacementRange: replacementRange)
        }

        override func insertNewline(_ sender: Any?) {
            guard !hasMarkedText() else { super.insertNewline(sender); return }
            let selection = selectedRange()
            let line = linePrefix(at: selection.location)
            let text = WhiteboardTextShortcut.spelling(line.value)
            let numbered = NumberedListPrefix.parse(text)
            let task = numbered?.task ?? TaskCheckbox.parse(text)
            let currentPrefix = numbered?.text ?? task?.text ?? (text.hasPrefix("• ") ? "• " : "")
            if !currentPrefix.isEmpty && text == currentPrefix {
                let content = (string as NSString).lineRange(for: NSRange(location: line.range.location, length: 0))
                let tail = (string as NSString).substring(with: NSRange(location: selection.location,
                                                                         length: NSMaxRange(content) - selection.location))
                if tail.trimmingCharacters(in: .newlines).isEmpty {
                    replace(line.range, with: "")
                    return
                }
            }
            var next = task == nil ? currentPrefix : TaskCheckbox.unchecked.text
            if let numbered, let number = Int(numbered.digits), number < Int.max {
                next = "\(number + 1). " + (task == nil ? "" : TaskCheckbox.unchecked.text)
            }
            replace(selection, with: "\n" + next)
        }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 1, let manager = layoutManager, let container = textContainer,
               manager.numberOfGlyphs > 0 {
                let point = convert(event.locationInWindow, from: nil)
                let origin = textContainerOrigin
                let local = CGPoint(x: point.x - origin.x, y: point.y - origin.y)
                let glyph = manager.glyphIndex(for: local, in: container)
                if glyph < manager.numberOfGlyphs {
                    let source = string as NSString
                    let index = manager.characterIndexForGlyph(at: glyph)
                    let line = source.lineRange(for: NSRange(location: index, length: 0))
                    let value = source.substring(with: line)
                    let numbered = NumberedListPrefix.parse(value)
                    if let task = numbered?.task ?? TaskCheckbox.parse(value),
                       index == line.location + (numbered?.taskOffset ?? 0),
                       manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container).contains(local) {
                        replace(NSRange(location: index, length: 1),
                                with: (task == .checked ? TaskCheckbox.unchecked : .checked).rawValue)
                        return
                    }
                }
            }
            super.mouseDown(with: event)
        }

        private func linePrefix(at caret: Int) -> (range: NSRange, value: String) {
            let source = string as NSString
            let start = source.lineRange(for: NSRange(location: caret, length: 0)).location
            let range = NSRange(location: start, length: caret - start)
            return (range, source.substring(with: range))
        }

        private func replace(_ range: NSRange, with value: String) {
            guard shouldChangeText(in: range, replacementString: value) else { return }
            textStorage?.replaceCharacters(in: range, with: value)
            setSelectedRange(NSRange(location: range.location + value.utf16.count, length: 0))
            didChangeText()
        }

    }
}

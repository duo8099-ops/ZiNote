import AppKit
import Combine

enum ParagraphAlignment: CaseIterable, Identifiable {
    case left, center, right, justified

    var id: Self { self }

    var value: NSTextAlignment {
        switch self {
        case .left: .left
        case .center: .center
        case .right: .right
        case .justified: .justified
        }
    }

    var title: String {
        switch self {
        case .left: "左对齐"
        case .center: "居中对齐"
        case .right: "右对齐"
        case .justified: "两端对齐"
        }
    }

    var icon: String {
        switch self {
        case .left: "text.alignleft"
        case .center: "text.aligncenter"
        case .right: "text.alignright"
        case .justified: "text.justify"
        }
    }
}

@MainActor final class SelectionFormatBrush: ObservableObject {
    @Published private(set) var isActive = false
    private weak var source: PageTextView?
    private var sourceRange: NSRange?
    private var sample: [NSAttributedString.Key: Any] = [:]

    private static let keys: [NSAttributedString.Key] = [
        .font, .explicitEditorTypeface, .underlineStyle, .underlineColor,
        .strikethroughStyle, .strikethroughColor, .foregroundColor, .backgroundColor,
        TextColorTarget.foreground.paletteAttribute, TextColorTarget.background.paletteAttribute
    ]

    func pickUp(from editor: PageTextView) {
        guard let attributes = editor.selectedTextAttributes() else { return }
        sample = attributes.filter { Self.keys.contains($0.key) }
        source = editor
        sourceRange = editor.selectedRange()
        isActive = true
        editor.hideSelectionToolbar()
    }

    func apply(to editor: PageTextView) {
        let target = editor.selectedRange()
        guard isActive, editor.selectedTextAttributes() != nil,
              editor !== source || sourceRange != target else { return }
        let applied = editor.updateSelectionFormatting { attributes in
            let isCode = attributes[.markdownCodeLanguage] != nil || (attributes[.font] as? NSFont)?.isFixedPitch == true
            let paragraph = attributes[.paragraphStyle] as? NSParagraphStyle
            if let level = PageHeading.level(for: attributes) {
                if paragraph?.headerLevel != level {
                    let style = (paragraph?.mutableCopy() as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
                    style.headerLevel = level
                    attributes[.paragraphStyle] = style
                }
            } else {
                attributes[.markdownBodyStyle] = true
            }
            for key in Self.keys {
                if isCode, key == .font || key == .explicitEditorTypeface { continue }
                attributes[key] = sample[key]
            }
        }
        if applied { cancel() }
    }

    func cancel() {
        isActive = false
        source = nil
        sourceRange = nil
        sample = [:]
    }
}

@MainActor extension PageTextView {
    func selectedTextAttributes() -> [NSAttributedString.Key: Any]? {
        let range = selectedRange()
        guard isEditable, !hasMarkedText(), range.length > 0,
              let storage = textStorage, NSMaxRange(range) <= storage.length else { return nil }
        let source = storage.string as NSString
        var sample: [NSAttributedString.Key: Any]?
        storage.enumerateAttributes(in: range) { attributes, run, stop in
            guard attributes[.attachment] == nil,
                  !source.substring(with: run).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            sample = attributes
            stop.pointee = true
        }
        return sample
    }

    func alignableParagraphs(in selection: NSRange) -> [NSRange] {
        guard let storage = textStorage, selection.length > 0,
              NSMaxRange(selection) <= storage.length else { return [] }
        let source = storage.string as NSString
        let last = NSMaxRange(selection) - 1
        var offset = selection.location
        var paragraphs: [NSRange] = []
        while offset <= last {
            let paragraph = source.paragraphRange(for: NSRange(location: offset, length: 1))
            if tableBlock(at: paragraph.location) == nil { paragraphs.append(paragraph) }
            offset = NSMaxRange(paragraph)
        }
        return paragraphs
    }

    func selectedParagraphAlignment(in paragraphs: [NSRange]) -> ParagraphAlignment? {
        guard let storage = textStorage else { return nil }
        let values = Set(paragraphs.map { range -> NSTextAlignment in
            let style = storage.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle
            let alignment = style?.alignment ?? .natural
            return alignment == .natural && style?.baseWritingDirection != .rightToLeft ? .left : alignment
        })
        guard values.count == 1, let value = values.first else { return nil }
        return ParagraphAlignment.allCases.first { $0.value == value }
    }

    func setSelectedParagraphAlignment(_ alignment: ParagraphAlignment) {
        guard let storage = textStorage else { return }
        let paragraphs = alignableParagraphs(in: selectedRange())
        let changes: [(NSRange, NSParagraphStyle)] = paragraphs.compactMap { range in
            let style = storage.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle
            guard (style?.alignment ?? .natural) != alignment.value else { return nil }
            let updated = (style?.mutableCopy() as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
            updated.alignment = alignment.value
            return (range, updated)
        }
        guard !changes.isEmpty, isEditable, !hasMarkedText(),
              shouldChangeText(inRanges: changes.map { NSValue(range: $0.0) }, replacementStrings: nil) else { return }
        storage.beginEditing()
        for (range, style) in changes {
            storage.addAttribute(.paragraphStyle, value: style, range: range)
        }
        storage.endEditing()
        didChangeText()
    }
}

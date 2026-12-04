import AppKit

struct NumberedListPrefix {
    let digits: String
    let task: TaskCheckbox?
    let isTaskFirst: Bool

    var numberText: String { digits + ". " }
    var taskOffset: Int { isTaskFirst ? 0 : numberText.utf16.count }
    var text: String {
        let checkbox = task?.text ?? ""
        return isTaskFirst ? checkbox + numberText : numberText + checkbox
    }

    static func parse(_ line: String) -> Self? {
        let leadingTask = TaskCheckbox.parse(line)
        let numbered = line.dropFirst(leadingTask?.text.count ?? 0)
        guard let range = numbered.range(of: #"^[0-9]+\. "#, options: .regularExpression) else { return nil }
        let task = leadingTask ?? TaskCheckbox.parse(numbered[range.upperBound...])
        return Self(digits: String(numbered[range].dropLast(2)), task: task, isTaskFirst: leadingTask != nil)
    }

    static func taskFirst(in document: NSAttributedString) -> NSAttributedString {
        guard document.string.contains("☐") || document.string.contains("☑") else { return document }
        let source = document.string as NSString
        let full = NSRange(location: 0, length: source.length)
        var updated: NSMutableAttributedString?
        source.enumerateSubstrings(in: full, options: .byParagraphs) { line, range, _, _ in
            guard let line, let number = parse(line), let task = number.task, !number.isTaskFirst,
                  (document.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle)?
                    .textBlocks.isEmpty != false,
                  document.attribute(.markdownCodeLanguage, at: range.location, effectiveRange: nil) == nil
            else { return }
            let numberRange = NSRange(location: range.location, length: number.taskOffset)
            let taskRange = NSRange(location: NSMaxRange(numberRange), length: task.text.utf16.count)
            let prefix = NSMutableAttributedString(attributedString: document.attributedSubstring(from: taskRange))
            prefix.append(document.attributedSubstring(from: numberRange))
            if updated == nil { updated = NSMutableAttributedString(attributedString: document) }
            updated?.replaceCharacters(in: NSUnionRange(numberRange, taskRange), with: prefix)
        }
        return updated ?? document
    }
}

enum TaskCheckbox: String {
    case unchecked = "☐"
    case checked = "☑"

    var text: String { rawValue + " " }
    var markdown: String { self == .checked ? "[x] " : "[ ] " }

    static func parse<S: StringProtocol>(_ line: S) -> Self? {
        if line.hasPrefix(Self.unchecked.text) { return .unchecked }
        if line.hasPrefix(Self.checked.text) { return .checked }
        return nil
    }

    static func shortcutPrefix(in line: String) -> (checkbox: Self, remainder: Substring)? {
        if let checkbox = parse(line) {
            return (checkbox, line.dropFirst(checkbox.text.count).drop(while: { $0 == " " }))
        }
        guard let range = line.range(of: #"^\[(?:[ xX])?\] *"#, options: .regularExpression) else { return nil }
        return (line[range].lowercased().hasPrefix("[x]") ? .checked : .unchecked, line[range.upperBound...])
    }

    static func markdownPrefix(in line: String) -> (checkbox: Self, range: Range<String.Index>)? {
        guard let range = line.range(of: #"^\[[ xX]\](?:[ \t]+|$)"#, options: .regularExpression) else { return nil }
        return (line[range].hasPrefix("[ ]") ? .unchecked : .checked, range)
    }
}

struct DocumentChecklistItem {
    let title: String
    let isCompleted: Bool

    static func selected(in source: NSString, range: NSRange,
                         isHidden: (Int) -> Bool = { _ in false }) -> [Self] {
        guard range.location < source.length, range.length > 0,
              range.length <= source.length - range.location else { return [] }
        let end = NSMaxRange(range)
        var cursor = range.location
        var items: [Self] = []
        while cursor < end {
            var start = 0, next = 0, contentsEnd = 0
            source.getParagraphStart(&start, end: &next, contentsEnd: &contentsEnd,
                                     for: NSRange(location: cursor, length: 0))
            guard next > cursor else { break }
            if !isHidden(start) {
                let line = source.substring(with: NSRange(location: start, length: contentsEnd - start))
                if let item = parse(line) { items.append(item) }
            }
            cursor = next
        }
        return items
    }

    private static func parse(_ line: String) -> Self? {
        let text = line.trimmingCharacters(in: .whitespaces)
        let numbered = NumberedListPrefix.parse(text)
        let checkbox: TaskCheckbox
        let body: String
        if let native = numbered?.task ?? TaskCheckbox.parse(text) {
            checkbox = native
            body = String(text.dropFirst(numbered?.text.count ?? native.text.count))
        } else {
            let marker = text.range(of: #"^(?:[-+*]|[0-9]+[.)])[ \t]+"#, options: .regularExpression)
            let markdown = marker.map { String(text[$0.upperBound...]) } ?? text
            guard let prefix = TaskCheckbox.markdownPrefix(in: markdown) else { return nil }
            checkbox = prefix.checkbox
            body = String(markdown[prefix.range.upperBound...])
        }
        let title = body.replacingOccurrences(of: "\u{FFFC}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? nil : Self(title: title, isCompleted: checkbox == .checked)
    }
}

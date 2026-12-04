import AppKit

struct PageHeading: Identifiable, Hashable {
    var id: Int { range.location }
    let title: String
    let range: NSRange
    let level: Int
    let paragraphEnd: Int

    static func read(_ text: NSAttributedString) -> [Self] {
        let source = text.string as NSString
        var headings: [Self] = []
        source.enumerateSubstrings(in: NSRange(location: 0, length: source.length), options: .byParagraphs) { value, range, enclosing, _ in
            guard let title = value?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !title.isEmpty, !title.contains("\u{FFFC}"),
                  let level = level(for: text.attributes(at: range.location, effectiveRange: nil)) else { return }
            headings.append(Self(title: title, range: range, level: level, paragraphEnd: NSMaxRange(enclosing)))
        }
        return headings
    }

    static func clipboardText(_ text: String, headings: [Self]) -> String {
        let result = NSMutableString(string: text)
        for heading in headings.reversed() {
            result.insert(String(repeating: "#", count: heading.level) + " ", at: heading.range.location)
        }
        return result as String
    }

    static func level(for attributes: [NSAttributedString.Key: Any]) -> Int? {
        if let paragraph = attributes[.paragraphStyle] as? NSParagraphStyle, (1...6).contains(paragraph.headerLevel) {
            return paragraph.headerLevel
        }
        guard attributes[.markdownBodyStyle] == nil,
              let font = attributes[.font] as? NSFont, !font.isFixedPitch,
              NSFontManager.shared.weight(of: font) >= 6 else { return nil }
        switch font.pointSize {
        case 30: return 1
        case 24: return 2
        case 19: return 3
        default: return nil
        }
    }
}

struct OutlineEntry: Identifiable, Hashable {
    let cell: UUID
    let heading: PageHeading

    var id: String { "\(cell.uuidString)-\(heading.range.location)" }
    var title: String { heading.title }
    var level: Int { heading.level }
    var range: NSRange { heading.range }
}

struct HeadingPosition: Equatable {
    let top: CGFloat
    let firstLineCenter: CGFloat
    let hoverRows: ClosedRange<CGFloat>
}

struct HeadingFoldControl: Identifiable {
    let heading: PageHeading
    let centerY: CGFloat
    let hoverRows: ClosedRange<CGFloat>
    let collapsed: Bool

    var id: Int { heading.id }
}

struct HeadingFoldLayout {
    private(set) var ranges: [UUID: [NSRange]] = [:]
    private(set) var hiddenRows: Set<UUID> = []

    init(rows: [PageRow], headings: [UUID: [PageHeading]], collapsed: Set<OutlineEntry>) {
        guard !collapsed.isEmpty else { return }
        var activeLevel: Int?
        for row in rows {
            if row.whiteboard != nil || row.codeBlock != nil {
                if activeLevel != nil { hiddenRows.insert(row.id) }
                continue
            }

            var visibleCells = 0
            for cell in row.cells {
                let length = (cell.content as NSString).length
                var hiddenStart: Int? = activeLevel == nil ? nil : 0
                var foldHeadingEnd: Int?
                var hidden: [NSRange] = []
                for heading in headings[cell.id] ?? [] {
                    if let level = activeLevel {
                        guard heading.level <= level else { continue }
                        if let start = hiddenStart, start < heading.range.location {
                            hidden.append(NSRange(location: start, length: heading.range.location - start))
                        }
                        activeLevel = nil
                        hiddenStart = nil
                        foldHeadingEnd = nil
                    }
                    if collapsed.contains(OutlineEntry(cell: cell.id, heading: heading)) {
                        activeLevel = heading.level
                        hiddenStart = heading.paragraphEnd
                        foldHeadingEnd = NSMaxRange(heading.range)
                    }
                }

                if let start = foldHeadingEnd ?? hiddenStart, start < length {
                    hidden.append(NSRange(location: start, length: length - start))
                }
                if !hidden.isEmpty { ranges[cell.id] = hidden }
                let entirelyHidden = (hiddenStart == 0 && length == 0)
                    || (hidden.first == NSRange(location: 0, length: length))
                if !entirelyHidden { visibleCells += 1 }
            }
            if !row.cells.isEmpty, visibleCells == 0 { hiddenRows.insert(row.id) }
        }
    }

    func hides(_ entry: OutlineEntry) -> Bool {
        hides(entry.range.location, in: entry.cell)
    }

    func hides(_ index: Int, in cell: UUID) -> Bool {
        ranges[cell]?.contains { NSLocationInRange(index, $0) } == true
    }
}

struct EditorRequest: Identifiable, Equatable {
    enum Action: Equatable { case ask, focusStart, focus, jump(NSRange) }
    let id = UUID()
    let cell: UUID
    let action: Action
}

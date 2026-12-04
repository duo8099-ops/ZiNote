import SwiftUI
import AppKit

struct NoteSearchSheet: View {
    let notes: [Note]
    let recent: [UUID]
    let location: (Note) -> String
    var title = "搜索标题、标签或正文"
    var titleOnly = false
    let close: (() -> Void)?
    let availableSize: CGSize?
    let open: (NoteSearch.Result) -> Void
    @ObservedObject private var skins = SkinStore.shared
    @Environment(\.dismiss) private var dismiss
    @FocusState private var searchFocused: Bool
    @State private var query = ""
    @State private var selectedID: UUID?
    @State private var hoveredID: UUID?

    init(notes: [Note], recent: [UUID], location: @escaping (Note) -> String,
         title: String = "搜索标题、标签或正文", titleOnly: Bool = false, initialQuery: String = "", close: (() -> Void)? = nil, availableSize: CGSize? = nil,
         open: @escaping (NoteSearch.Result) -> Void) {
        self.notes = notes
        self.recent = recent
        self.location = location
        self.title = title
        self.titleOnly = titleOnly
        self.close = close
        self.availableSize = availableSize
        self.open = open
        _query = State(initialValue: initialQuery)
    }

    var body: some View {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let notesByID = Dictionary(uniqueKeysWithValues: notes.map { ($0.id, $0) })
        let results = keyword.isEmpty
            ? recent.compactMap { notesByID[$0] }.map { NoteSearch.Result(id: $0.id, title: $0.name, excerpt: nil, jump: nil) }
            : NoteSearch.find(keyword, in: notes, titleOnly: titleOnly)
        let selected = results.first { $0.id == selectedID } ?? results.first
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                WorkspaceGlyph.search.icon(16).foregroundStyle(Theme.colors.accent.color)
                TextField(title, text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.colors.ink.color)
                    .focused($searchFocused)
                    .onSubmit { if let selected, !Self.isComposing { open(selected) } }
                    .onKeyPress(keys: [.upArrow, .downArrow]) { key in
                        guard let index = results.firstIndex(where: { $0.id == selected?.id }),
                              !Self.isComposing else { return .ignored }
                        let next = index + (key.key == .downArrow ? 1 : -1)
                        if results.indices.contains(next) { selectedID = results[next].id }
                        return .handled
                    }
                if !query.isEmpty {
                    Button {
                        query = ""
                        searchFocused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.colors.ink3.color)
                    .accessibilityLabel("清除搜索关键词")
                }
                Button("关闭搜索", action: closeSearch)
                    .hidden()
                    .frame(width: 0, height: 0)
                    .buttonStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.colors.ink3.color)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 16)
            .frame(height: 50)
            Theme.colors.hairline.color.frame(height: 1)
            if results.isEmpty {
                ContentUnavailableView(
                    keyword.isEmpty ? (titleOnly ? "没有可用的父页面" : "输入关键词搜索笔记") : "没有找到匹配的笔记",
                    systemImage: "magnifyingglass"
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(results.enumerated()), id: \.element.id) { index, result in
                                let colors = skins.current.colors
                                let active = selected?.id == result.id
                                let hovered = hoveredID == result.id
                                let textColor = active ? colors.accentInk : colors.ink.color
                                let secondaryColor = active ? colors.accentInk.opacity(0.82) : colors.ink3.color
                                let excerptColor = active ? colors.accentInk.opacity(0.9) : colors.ink2.color
                                Button { open(result) } label: {
                                    HStack(alignment: .top, spacing: 10) {
                                        WorkspaceGlyph.page.icon(14.5)
                                            .foregroundStyle(active ? colors.accentInk : colors.ink3.color)
                                            .padding(.top, 2)
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(NoteSearch.highlighted(result.title, matching: keyword, active: active))
                                                .font(.system(size: 13.5, weight: .semibold))
                                                .foregroundStyle(textColor)
                                                .lineLimit(1)
                                            if let note = notesByID[result.id] {
                                                HStack(spacing: 6) {
                                                    Text(location(note))
                                                        .font(.system(size: 11))
                                                        .foregroundStyle(secondaryColor)
                                                        .lineLimit(1)
                                                    if !titleOnly, let tags = note.tags, !tags.isEmpty {
                                                        Text(tags.joined(separator: " · "))
                                                            .font(.system(size: 10.5))
                                                            .foregroundStyle(secondaryColor)
                                                            .lineLimit(1)
                                                    }
                                                }
                                            }
                                            if let excerpt = result.excerpt {
                                                Text(NoteSearch.highlighted(excerpt, matching: keyword, active: active))
                                                    .font(.system(size: 12))
                                                    .foregroundStyle(excerptColor)
                                                    .lineLimit(1)
                                            }
                                        }
                                        Spacer(minLength: 0)
                                        if index < 9 {
                                            Text("⌘ \(index + 1)")
                                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                                .foregroundStyle(active ? colors.accentInk : colors.ink3.color)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 3)
                                                .background(active ? colors.accentInk.opacity(0.16) : colors.raised.color,
                                                            in: RoundedRectangle(cornerRadius: SkinMetrics.Radius.xs, style: .continuous))
                                                .overlay {
                                                    RoundedRectangle(cornerRadius: SkinMetrics.Radius.xs, style: .continuous)
                                                        .strokeBorder(active ? colors.accentInk.opacity(0.24) : colors.hairline.color)
                                                }
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.vertical, 7)
                                    .frame(minHeight: 48)
                                    .padding(.horizontal, 10)
                                    .contentShape(RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .keyboardShortcut(index < 9 ? KeyboardShortcut(KeyEquivalent(Character(String(index + 1)))) : nil)
                                .background(
                                    active ? colors.accent.color : (hovered ? colors.raised.color : .clear),
                                    in: RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous)
                                )
                                .onHover { inside in
                                    if inside { hoveredID = result.id }
                                    else if hoveredID == result.id { hoveredID = nil }
                                }
                                .accessibilityAddTraits(active ? .isSelected : [])
                                .id(result.id)
                            }
                        }
                        .padding(8)
                    }
                    .onChange(of: selected?.id) { _, id in
                        if let id { proxy.scrollTo(id) }
                    }
                }
            }
            Theme.colors.hairline.color.frame(height: 1)
            HStack(spacing: 16) {
                shortcut("↑ ↓", "选择")
                shortcut("↩", "打开")
                Spacer()
                if !titleOnly { shortcut("⌘ K", "搜索") }
                shortcut("esc", "关闭")
            }
            .font(.system(size: 10.5))
            .foregroundStyle(Theme.colors.ink3.color)
            .padding(.horizontal, 16)
            .frame(height: 36)
            .background(Theme.colors.raised.color.opacity(0.6))
        }
        .frame(width: min(560, availableSize?.width ?? 560), height: min(416, availableSize?.height ?? 416))
        .workspaceModalSurface(radius: 15)
        .onExitCommand(perform: closeSearch)
        .defaultFocus($searchFocused, true)
        .onAppear { searchFocused = true }
        .onChange(of: query) { selectedID = nil }
    }

    private func closeSearch() {
        if let close { close() } else { dismiss() }
    }

    private func shortcut(_ key: String, _ title: String) -> some View {
        HStack(spacing: 5) {
            Text(key)
                .font(.system(size: 10, design: .monospaced))
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .background(Theme.colors.canvas.color, in: RoundedRectangle(cornerRadius: 4))
                .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.colors.hairline.color) }
            Text(title)
        }
    }

    private static var isComposing: Bool {
        (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() == true
    }
}

enum NoteSearch {
    struct Result: Identifiable {
        let id: UUID
        let title: String
        let excerpt: String?
        let jump: EditorRequest?
    }

    private static let matchOptions: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]

    static func matches(_ keyword: String, in text: String) -> Bool {
        text.range(of: keyword, options: matchOptions) != nil
    }

    static func highlighted(_ text: String, matching keyword: String, active: Bool) -> AttributedString {
        guard !keyword.isEmpty, let match = text.range(of: keyword, options: matchOptions) else {
            return AttributedString(text)
        }
        var result = AttributedString(text[..<match.lowerBound])
        var hit = AttributedString(text[match])
        hit.inlinePresentationIntent = .stronglyEmphasized
        if active {
            hit.backgroundColor = Color.white.opacity(0.24)
            hit.foregroundColor = Color.white
        } else {
            hit.backgroundColor = Theme.colors.accentSoft.color
            hit.foregroundColor = Theme.colors.accent.color
        }
        result += hit
        result += AttributedString(text[match.upperBound...])
        return result
    }

    static func find(_ keyword: String, in notes: [Note], titleOnly: Bool = false) -> [Result] {
        guard !keyword.isEmpty else { return [] }
        var titleMatches: [Result] = []
        var tagMatches: [Result] = []
        var bodyMatches: [Result] = []
        for note in notes {
            let matchesTitle = matches(keyword, in: note.name)
            if titleOnly {
                if matchesTitle { titleMatches.append(Result(id: note.id, title: note.name, excerpt: nil, jump: nil)) }
                continue
            }
            let cells = note.rows?.lazy.flatMap(\.cells)
            let match = cells?.compactMap { cell in
                snippet(in: cell.content, matching: keyword).map { (cell.id, $0) }
            }.first
            let codeMatch = note.rows?.lazy.compactMap { row in
                row.codeBlock.flatMap { snippet(in: $0.text, matching: keyword)?.text }
            }.first
            let excerpt = match?.1.text ?? codeMatch ?? (note.rows == nil ? snippet(in: note.content, matching: keyword)?.text : nil)
            let jump = match.map { EditorRequest(cell: $0.0, action: .jump($0.1.range)) }
            let result = Result(id: note.id, title: note.name, excerpt: excerpt, jump: jump)
            if matchesTitle {
                titleMatches.append(result)
            } else if note.tags?.contains(where: { matches(keyword, in: $0) }) == true {
                tagMatches.append(result)
            } else if excerpt != nil {
                bodyMatches.append(result)
            }
        }
        return titleMatches + tagMatches + bodyMatches
    }

    private static func snippet(in text: String, matching keyword: String) -> (text: String, range: NSRange)? {
        guard let match = text.range(of: keyword, options: matchOptions) else { return nil }
        let start = text.index(match.lowerBound, offsetBy: -24, limitedBy: text.startIndex) ?? text.startIndex
        let end = text.index(match.upperBound, offsetBy: 72, limitedBy: text.endIndex) ?? text.endIndex
        func singleLine(_ slice: Substring) -> String {
            slice.map { $0.isWhitespace ? " " : String($0) }.joined()
        }
        let line = (start > text.startIndex ? "…" : "") + singleLine(text[start..<end]) + (end < text.endIndex ? "…" : "")
        return (line, NSRange(match, in: text))
    }
}

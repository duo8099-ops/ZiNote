import SwiftUI
import AppKit

enum Block: CaseIterable {
    case body, h1, h2, h3, bullet, number, task, quote, code, divider

    var name: String {
        switch self {
        case .body: "正文"
        case .h1: "一级标题"
        case .h2: "二级标题"
        case .h3: "三级标题"
        case .bullet: "项目列表"
        case .number: "编号列表"
        case .task: "待办事项"
        case .quote: "引用"
        case .code: "代码块"
        case .divider: "分隔线"
        }
    }

    var hint: String {
        switch self {
        case .body: "/text"
        case .h1: "# + 空格"
        case .h2: "## + 空格"
        case .h3: "### + 空格"
        case .bullet: "- + 空格"
        case .number: "1. + 空格"
        case .task: "[] + 空格"
        case .quote: "> + 空格"
        case .code: "``` + 空格"
        case .divider: "---"
        }
    }

    var keyword: String {
        switch self {
        case .body: "text"
        case .h1: "h1 heading 1"
        case .h2: "h2 heading 2"
        case .h3: "h3 heading 3"
        case .bullet: "bullet list"
        case .number: "number list"
        case .task: "todo task"
        case .quote: "quote"
        case .code: "code daima dmk 代码块"
        case .divider: "divider"
        }
    }

    var icon: String {
        switch self {
        case .body: "text.alignleft"
        case .h1: "1.circle"
        case .h2: "2.circle"
        case .h3: "3.circle"
        case .bullet: "list.bullet"
        case .number: "list.number"
        case .task: "checkmark.square"
        case .quote: "quote.opening"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .divider: "minus"
        }
    }

    var prefix: String {
        switch self {
        case .bullet: "• "
        case .number: "1. "
        case .task: "☐ "
        case .quote: "│ "
        case .divider: "────────────────────"
        default: ""
        }
    }

    var attributes: [NSAttributedString.Key: Any] {
        let type = Theme.type
        let font: NSFont
        switch self {
        case .h1: font = .systemFont(ofSize: type.h1, weight: type.headingWeight.fontWeight)
        case .h2: font = .systemFont(ofSize: type.h2, weight: type.headingWeight.fontWeight)
        case .h3: font = .systemFont(ofSize: type.h3, weight: type.headingWeight.fontWeight)
        case .code: font = .monospacedSystemFont(ofSize: type.body, weight: .regular)
        default: font = .systemFont(ofSize: type.body)
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = type.lineSpacing
        paragraph.paragraphSpacing = 10
        switch self {
        case .h1: paragraph.headerLevel = 1
        case .h2: paragraph.headerLevel = 2
        case .h3: paragraph.headerLevel = 3
        default: break
        }
        return [.font: font, .paragraphStyle: paragraph, .foregroundColor: Theme.colors.ink.nsColor()]
    }

    static let shortcuts: [String: Block] = [
        "#": .h1, "##": .h2, "###": .h3, "-": .bullet, "*": .bullet, "+": .bullet,
        "1.": .number, "[]": .task, "[ ]": .task, "- [ ]": .task, ">": .quote,
        "\"": .quote, "```": .code, "---": .divider
    ]

    // Fold the shortcut syntax only. Each converted scalar occupies one UTF-16 code unit.
    static func shortcutSpelling(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { scalar in
            switch scalar.value {
            case 0x3000: return Unicode.Scalar(0x20)!
            case 0xFF01...0xFF5E: return Unicode.Scalar(scalar.value - 0xFEE0)!
            default: return scalar
            }
        }))
    }
}

enum PageLink {
    static let marker = "↳"

    static func label(for title: String) -> String {
        let line = title.split(whereSeparator: \.isNewline).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        return "\(marker) \(line.isEmpty ? "子页面" : line)"
    }

    static func destination(_ value: Any?) -> UUID? {
        let url = (value as? URL) ?? (value as? String).flatMap(URL.init(string:))
        guard let url, url.scheme == "noteflow-page" else { return nil }
        return UUID(uuidString: url.lastPathComponent)
    }
}

enum Action: Equatable {
    case block(Block), ask, improve, page, highlight, table, whiteboard, mindMap, columnPicker, columns(Int)

    var title: String {
        switch self {
        case .block(let block): block.name
        case .ask: "向 AI 提问"
        case .improve: "用 AI 优化"
        case .page: "子页面"
        case .highlight: "高亮块"
        case .table: "表格"
        case .whiteboard: "白板"
        case .mindMap: "思维导图"
        case .columnPicker: "分栏"
        case .columns(let count): "\(count) 栏"
        }
    }

    @MainActor @ViewBuilder var commandIcon: some View {
        switch self {
        case .block(.body): WorkspaceGlyph.text.icon()
        case .block(let block): Image(systemName: block.icon)
        case .ask, .improve: WorkspaceGlyph.ai.icon()
        case .page: WorkspaceGlyph.page.icon()
        case .highlight: Image(systemName: "highlighter")
        case .table: WorkspaceGlyph.table.icon()
        case .whiteboard: WorkspaceGlyph.board.icon()
        case .mindMap: WorkspaceGlyph.mindMap.icon()
        case .columnPicker, .columns: WorkspaceGlyph.panel.icon()
        }
    }

    var hint: String {
        switch self {
        case .block(let block): block.hint
        case .ask: "/AI · @ · $"
        case .improve: "选中文字"
        case .page: "/page"
        case .highlight: "/highlight"
        case .table: "/table"
        case .whiteboard: "/hb · /board"
        case .mindMap: "/mind · /脑图"
        case .columnPicker: "/columns"
        case .columns: ""
        }
    }

    var keywords: String {
        switch self {
        case .block(let block):
            switch block {
            case .h1: "heading h1 1 biaoti bt yjbt yijibiaoti 标题"
            case .h2: "heading h2 2 biaoti bt ejbt erjibiaoti 标题"
            case .h3: "heading h3 3 biaoti bt sjbt sanjibiaoti 标题"
            default: block.keyword
            }
        case .ask: "ai ask chat"
        case .improve: "ai improve"
        case .page: "page subpage ym zy"
        case .highlight: "highlight callout gh gaoliang gl glk"
        case .table: "table grid bg biaoge biao"
        case .whiteboard: "board whiteboard huaban baiban hb bb 画板 白板"
        case .mindMap: "mind mindmap naotu siweidaotu 脑图 思维导图 思维脑图"
        case .columnPicker: "columns column fenlan fl lan 2lan 3lan 4lan 2col 3col 4col 分栏 2栏 3栏 4栏"
        case .columns: ""
        }
    }

    func matches(_ query: String) -> Bool {
        let key = query.lowercased().replacingOccurrences(of: " ", with: "")
        let latin = title.applyingTransform(.mandarinToLatin, reverse: false)?
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil) ?? ""
        let syllables = latin.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        let fields = [title, keywords, hint, syllables.joined(), String(syllables.compactMap(\.first))]
        return key.isEmpty || fields.contains { $0.localizedCaseInsensitiveContains(key) }
    }
}

@MainActor final class EditorSession: ObservableObject {
    enum Panel: Equatable { case ask, improve }

    enum ContextScope: String, CaseIterable, Identifiable {
        case none, selection, paragraph, page
        var id: String { rawValue }
        var title: String {
            switch self {
            case .none: "不引用正文"
            case .selection: "选中文字"
            case .paragraph: "当前段落"
            case .page: "整页"
            }
        }
    }

    struct Turn: Identifiable, Equatable {
        let id = UUID()
        let question: String
        let answer: String
        let model: String
    }

    enum FailureKind { case unauthorized, quota, rateLimited, timeout, network, other }
    struct Draft: Identifiable {
        let id: UUID
        let kind: Panel
        var target: NSRange
        var modified: Bool
        let original: String
        var prompt: String
        var submittedPrompt: String
        var responseModel: String = ""
        var result: String
        var error: String
        var busy: Bool
        var stopped = false
        var scope: ContextScope = .paragraph
        var contextText = ""
        var contextLabel = ""
        var turns: [Turn] = []
        var requestDestination: URL?

        var title: String {
            let candidates = kind == .improve ? [original] : [prompt, submittedPrompt, contextText]
            let text = candidates.lazy.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty }
            return text.map { String($0.prefix(60)) } ?? "未填写的问题"
        }
    }

    @Published private(set) var commandsOpen = false
    let selectionAssistant = SelectionAssistant()
    @Published private(set) var waiting: [Draft] = []
    @Published var panel: Panel?
    @Published var actions: [Action] = []
    @Published var index = 0
    @Published var prompt = ""
    @Published var original = ""
    @Published var result = "" {
        didSet { renderedResult = MarkdownNote.renderAssistant(result) }
    }
    private(set) var renderedResult = NSAttributedString()
    @Published private(set) var responseModel = ""
    private var requestDestination: URL?
    @Published var error = ""
    @Published var busy = false
    @Published private(set) var targetModified = false
    var onShowAssistant: (() -> Void)?
    var previewFont: NSFont {
        let bodySize = (Block.body.attributes[.font] as? NSFont)?.pointSize ?? 16
        return (view?.typeface ?? .pingFang).font(size: bodySize)
    }
    weak var commandOverlay: CommandPaletteOverlay?

    weak var view: PageTextView?
    var insertColumns: ((Int, PageText, PageText) -> Void)?
    var insertWhiteboard: ((Whiteboard, PageText, PageText) -> Void)?
    var insertCodeBlock: ((CodeBlock, PageText, PageText) -> Void)?
    var createPage: (() -> UUID?)?
    var permitsColumns = true
    @Published private(set) var submittedPrompt = ""
    var trigger: NSRange?
    private(set) var virtualCommandQuery: String?
    private var lineCommand: EditorLine?
    private var commandCaret = 0
    private var commandQuery = ""
    private var columnParentActions: [Action]?
    var isChoosingColumns: Bool { columnParentActions != nil }
    var isParagraphMenu: Bool { lineCommand?.isEmpty == false }
    @Published var lineControl: LineControl?
    @Published var tableGuides: TableHoverGuides?
    @Published var hoveredTableAxis: TableGuideAxis?
    var tableGuideHovered = false
    @Published var tableInsertion: TableInsertionRequest?
    private var target: NSRange?
    @Published private(set) var activeID: UUID?
    private var tasks: [UUID: Task<Void, Never>] = [:]

    // 引用范围：回答前让用户看见「这次带上了什么」。
    @Published private(set) var scope: ContextScope = .paragraph
    @Published private(set) var contextText = ""
    @Published private(set) var contextLabel = ""
    @Published private(set) var turns: [Turn] = []
    @Published private(set) var stopped = false
    var hasSelection: Bool { (view?.selectedRange().length ?? 0) > 0 }
    /// 这次请求到底有没有带上正文。空页面、空段落时为 false。
    var hasContext: Bool { !contextText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var failureKind: FailureKind {
        let text = error
        if text.contains("401") || text.contains("API Key") { return .unauthorized }
        if text.contains("402") || text.contains("余额") { return .quota }
        if text.contains("429") || text.contains("频繁") { return .rateLimited }
        if text.contains("超时") || text.lowercased().contains("timed out") || text.lowercased().contains("timeout") { return .timeout }
        if text.contains("网络") || text.contains("连接") || text.lowercased().contains("offline") { return .network }
        return .other
    }

    func showCommands(_ range: NSRange, marker: Character, query: String, caret: Int, line: EditorLine? = nil) {
        let hasSelection = range.length == 0 && (view?.selectedRange().length ?? 0) > 0
        let canImprove = hasSelection || (line?.content.length ?? 0) > 0
        let aiActions: [Action] = canImprove ? [.ask, .improve] : [.ask]
        let aiAlias = ["a", "ai"].contains(query.lowercased())
        view?.hideSelectionToolbar()
        let candidates: [Action]
        if let line, !line.isEmpty, !aiAlias {
            candidates = [.ask] + Block.allCases.filter { $0 != .divider }.map { .block($0) } + [.highlight, .improve]
        } else if marker == "/", !hasSelection, !aiAlias {
            let whiteboard: [Action] = permitsColumns && line == nil ? [.whiteboard, .mindMap] : []
            let columns: [Action] = permitsColumns ? [.columnPicker] : []
            candidates = [.ask] + Block.allCases.map { .block($0) } + [.page, .highlight, .table] + whiteboard + columns
        } else {
            candidates = marker == "/" ? aiActions : (hasSelection ? [.improve, .ask] : aiActions)
        }
        lineCommand = line
        virtualCommandQuery = marker == "/" && (hasSelection || line != nil) ? query : nil
        let filtered = marker == "/" && aiAlias ? candidates : candidates.filter { $0.matches(query) }
        trigger = range
        commandCaret = caret
        commandQuery = query
        columnParentActions = nil
        if !commandsOpen || actions != filtered { actions = filtered; index = 0 }
        if !commandsOpen { commandsOpen = true }
        positionCommands()
    }

    private func positionCommands() {
        guard let view, let owner = view.window else { return }
        let range = NSRange(location: commandCaret, length: 0)
        let caretRect = view.firstRect(forCharacterRange: range, actualRange: nil)
        commandOverlay?.show(session: self, owner: owner, caret: caretRect)
    }

    @discardableResult
    func returnFromColumns() -> Bool {
        guard let parent = columnParentActions else { return false }
        columnParentActions = nil
        actions = parent
        index = parent.firstIndex(of: .columnPicker) ?? 0
        positionCommands()
        return true
    }

    func closeCommands() {
        guard commandsOpen else { return }
        commandOverlay?.hide(for: self)
        commandsOpen = false
        trigger = nil
        virtualCommandQuery = nil
        lineCommand = nil
        columnParentActions = nil
    }

    func updateVirtualQuery(_ query: String) {
        guard let trigger else { return }
        showCommands(trigger, marker: "/", query: query, caret: trigger.location, line: lineCommand)
    }

    func choose(_ action: Action) {
        guard let view else { return }
        if action == .columnPicker {
            guard permitsColumns else { return }
            columnParentActions = actions
            actions = (2...4).map(Action.columns)
            let preferred = ["2lan": 0, "3lan": 1, "4lan": 2, "2col": 0, "3col": 1, "4col": 2]
            index = preferred[commandQuery.lowercased()] ?? 0
            positionCommands()
            return
        }
        let range = trigger ?? view.selectedRange()
        let hasTrigger = trigger != nil
        let line = lineCommand
        closeCommands()
        if let line, !line.isEmpty {
            switch action {
            case .block(let block):
                if block == .code, insertCode(replacing: line.paragraph, content: line.content) { return }
                view.convertLine(line, to: block)
                return
            case .highlight:
                view.convertLine(line, to: .body, callout: true)
                return
            case .improve:
                view.startSelectionAI(.polish, at: line.content, sendImmediately: true)
                return
            default: break
            }
        }
        switch action {
        case .block(let block):
            view.apply(block, removing: range)
        case .page:
            guard let id = createPage?() else { return }
            var attributes = Block.body.attributes
            attributes[.link] = URL(string: "noteflow-page://page/\(id.uuidString)")
            let source = view.string as NSString
            let content = NSMutableAttributedString()
            if range.location > 0, source.character(at: range.location - 1) != 10 {
                content.append(NSAttributedString(string: "\n", attributes: Block.body.attributes))
            }
            content.append(NSAttributedString(string: PageLink.label(for: ""), attributes: attributes))
            if NSMaxRange(range) >= source.length || source.character(at: NSMaxRange(range)) != 10 {
                content.append(NSAttributedString(string: "\n", attributes: Block.body.attributes))
            }
            view.replace(range, with: content)
            view.useTypingAttributes(Block.body.attributes)
        case .highlight:
            view.insertCallout(replacing: range)
        case .table:
            guard view.tableBlock(at: range.location) == nil else { return }
            tableInsertion = TableInsertionRequest(range: range)
        case .columnPicker:
            return
        case .columns(let count):
            guard permitsColumns, (2...4).contains(count), let storage = view.textStorage else { return }
            let (left, right) = splitText(storage, removing: range)
            insertColumns?(count, left, right)
        case .whiteboard:
            _ = insertBoard(Whiteboard(), replacing: range)
        case .mindMap:
            _ = insertBoard(.starterMindMap(), replacing: range)
        case .ask:
            if hasTrigger && range.length > 0 { view.replace(range, with: "", attributes: view.typingAttributes) }
            if view.selectedRange().length > 0 {
                view.startSelectionAI(.ask, at: view.selectedRange(), sendImmediately: false)
            } else {
                askAtCaret()
            }
        case .improve:
            view.startSelectionImprovement()
        }
    }

    func insertBoard(_ board: Whiteboard, replacing range: NSRange) -> Bool {
        guard let view, view.isEditable, permitsColumns, let insertWhiteboard, let storage = view.textStorage,
              NSMaxRange(range) <= storage.length, view.tableBlock(at: range.location) == nil else { return false }
        closeCommands()
        let (left, right) = splitText(storage, removing: range)
        insertWhiteboard(board, left, right)
        return true
    }

    func insertCode(replacing range: NSRange, content: NSRange? = nil) -> Bool {
        guard let view, view.isEditable, permitsColumns, let insertCodeBlock, let storage = view.textStorage,
              NSMaxRange(range) <= storage.length, view.tableBlock(at: range.location) == nil else { return false }
        closeCommands()
        let source = storage.string as NSString
        let leftEnd = range.location > 0 && source.character(at: range.location - 1) == 10
            ? range.location - 1 : range.location
        let code = CodeBlock(text: content.map { source.substring(with: $0) } ?? "")
        let right = splitText(storage, removing: range).1
        let left = PageText(storage.attributedSubstring(from: NSRange(location: 0, length: leftEnd)))
        insertCodeBlock(code, left, right)
        return true
    }

    private func splitText(_ storage: NSAttributedString, removing range: NSRange) -> (PageText, PageText) {
        let source = storage.string as NSString
        let left = storage.attributedSubstring(from: NSRange(location: 0, length: range.location))
        var rightStart = NSMaxRange(range)
        if rightStart < NSMaxRange(source.paragraphRange(for: range)), source.character(at: rightStart) == 10 {
            rightStart += 1
        }
        let right = storage.attributedSubstring(from: NSRange(location: rightStart, length: storage.length - rightStart))
        return (PageText(left), PageText(right))
    }

    func askAtCaret(useContext: Bool = true) {
        guard let view else { return }
        selectionAssistant.close(restoreFocus: false)
        let string = view.string as NSString
        let paragraph = string.paragraphRange(for: view.selectedRange())
        var end = NSMaxRange(paragraph)
        if end > paragraph.location, string.character(at: end - 1) == 10 { end -= 1 }
        begin(.ask, at: NSRange(location: end, length: 0), useContext: useContext)
    }

    func startStandaloneChat() {
        show(Draft(id: UUID(), kind: .ask, target: NSRange(location: 0, length: 0), modified: false, original: "",
                   prompt: "", submittedPrompt: "", result: "", error: "", busy: false, scope: .none))
    }

    /// 打开面板时确定引用范围：有选中就引用选中，没有就引用当前段落。
    func refreshContext(for kind: Panel) {
        guard let view else { contextText = ""; contextLabel = ""; return }
        if kind == .improve {
            scope = .selection
            contextText = ""
            contextLabel = "选中 \(max(1, view.selectedRange().length)) 字"
            return
        }
        scope = view.selectedRange().length > 0 ? .selection : .paragraph
        applyScope(scope)
    }

    func setScope(_ next: ContextScope) {
        guard panel == .ask else { return }
        if next == .selection, !hasSelection { return }
        scope = next
        applyScope(next)
    }

    private func applyScope(_ next: ContextScope) {
        guard let view else { return }
        let string = view.string as NSString
        let selection = view.selectedRange()
        switch next {
        case .none:
            contextText = ""
            contextLabel = ""
        case .selection:
            let text = selection.length > 0 ? string.substring(with: selection) : ""
            contextText = text
            contextLabel = text.isEmpty ? "选中文字" : "选中 \(text.count) 字"
        case .paragraph:
            let range = string.paragraphRange(for: selection)
            let text = string.substring(with: range).trimmingCharacters(in: .newlines)
            contextText = String(text.prefix(1200))
            contextLabel = "当前段落"
        case .page:
            let full = view.string
            contextText = String(full.prefix(8000))
            contextLabel = "整页 \(full.count) 字"
        }
    }

    func stop() {
        guard let id = activeID, busy else { return }
        tasks.removeValue(forKey: id)?.cancel()
        busy = false
        stopped = true
    }

    func begin(_ kind: Panel, at range: NSRange, useContext: Bool = true) {
        guard let view, NSMaxRange(range) <= (view.string as NSString).length else { return }
        view.hideSelectionToolbar()
        closeCommands()
        parkActive()
        let source = kind == .improve ? (view.string as NSString).substring(with: range) : ""
        if useContext { refreshContext(for: kind) }
        else {
            scope = .none
            applyScope(.none)
        }
        show(Draft(id: UUID(), kind: kind, target: range, modified: false, original: source,
                   prompt: "", submittedPrompt: "", result: "", error: "", busy: false,
                   scope: scope, contextText: contextText, contextLabel: contextLabel))
    }

    func activate(_ id: UUID) {
        guard let index = waiting.firstIndex(where: { $0.id == id }) else { return }
        let selected = waiting.remove(at: index)
        parkActive()
        show(selected)
    }

    private func parkActive() {
        guard let id = activeID, let kind = panel, let target else { return }
        waiting.append(Draft(id: id, kind: kind, target: target, modified: targetModified, original: original,
                             prompt: prompt, submittedPrompt: submittedPrompt, responseModel: responseModel,
                             result: result, error: error, busy: busy, stopped: stopped,
                             scope: scope, contextText: contextText, contextLabel: contextLabel, turns: turns,
                             requestDestination: requestDestination))
    }

    private func show(_ draft: Draft) {
        activeID = draft.id
        target = draft.target
        original = draft.original
        prompt = draft.prompt
        result = draft.result
        error = draft.error
        submittedPrompt = draft.submittedPrompt
        responseModel = draft.responseModel
        targetModified = draft.modified
        busy = draft.busy
        panel = draft.kind
        stopped = draft.stopped
        scope = draft.scope
        contextText = draft.contextText
        contextLabel = draft.contextLabel
        turns = draft.turns
        requestDestination = draft.requestDestination
        onShowAssistant?()
    }

    func generate(reusingInput: Bool = false) {
        let improve = panel == .improve
        let source = improve ? original : (reusingInput ? submittedPrompt : prompt)
        let input = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let id = activeID, !input.isEmpty, !busy else { return }
        let settings = AIModelSettings.current()
        let destination = try? settings.endpoint().baseURL
        let sameDestination = destination == requestDestination
        if !sameDestination { turns.removeAll() }
        // 服务地址改变时，新请求不携带上一个服务的聊天记录。
        if sameDestination, !reusingInput, !improve, !submittedPrompt.isEmpty, !result.isEmpty {
            turns.append(Turn(question: submittedPrompt, answer: result, model: responseModel))
            if turns.count > 6 { turns.removeFirst(turns.count - 6) }
        }
        if !improve { prompt = "" }
        let context = improve ? "" : contextText
        let history = improve ? [] : turns.map { AIClient.Exchange(question: $0.question, answer: $0.answer) }
        requestDestination = destination
        busy = true
        stopped = false
        error = ""
        result = ""
        submittedPrompt = improve ? "" : input
        responseModel = ""
        tasks[id] = Task {
            do {
                let endpoint = try settings.endpoint()
                let key = try endpoint.requestKey()
                let response = try await AIClient.generate(input, context: context, improve: improve,
                                                           endpoint: endpoint, key: key, history: history)
                guard !Task.isCancelled else { return }
                complete(id: id, result: response.content, model: response.model, error: "")
            } catch {
                guard !Task.isCancelled else { return }
                complete(id: id, result: "", model: "", error: error.localizedDescription)
            }
        }
    }

    private func complete(id: UUID, result: String, model: String, error: String) {
        tasks[id] = nil
        if activeID == id {
            self.responseModel = model
            self.result = result
            self.error = error
            busy = false
            // Don't shift the caret or steal focus from the editor or the command menu.
        } else if let index = waiting.firstIndex(where: { $0.id == id }) {
            waiting[index].responseModel = model
            waiting[index].result = result
            waiting[index].error = error
            waiting[index].busy = false
        }
    }

    func editPrompt() {
        guard target != nil, !busy else { return }
        if panel == .ask, prompt.isEmpty { prompt = submittedPrompt }
        result = ""
        error = ""
        submittedPrompt = ""
        stopped = false
    }

    // Track invisible draft anchors through real editor changes. No draft text is stored or saved.
    func trackEdit(_ edited: NSRange, change: Int, currentLength: Int) {
        selectionAssistant.trackEdit(edited, change: change)
        guard target != nil || !waiting.isEmpty else { return }
        func adjusted(_ range: NSRange, kind: Panel) -> (NSRange, Bool) {
            let oldEnd = NSMaxRange(edited) - change
            // When a question is at the caret, the new paragraph belongs below its preview.
            if kind == .ask, edited.location == range.location, oldEnd == range.location {
                return (range, false)
            }
            if oldEnd <= range.location {
                let start = min(currentLength, max(0, range.location + change))
                return (NSRange(location: start, length: min(range.length, currentLength - start)), false)
            }
            if edited.location < NSMaxRange(range) {
                let start = min(currentLength, min(edited.location, range.location))
                return (NSRange(location: start, length: 0), kind == .improve)
            }
            return (range, false)
        }
        if let target, let panel {
            let (next, modified) = adjusted(target, kind: panel)
            self.target = next
            if modified { targetModified = true }
        }
        for index in waiting.indices {
            let (next, modified) = adjusted(waiting[index].target, kind: waiting[index].kind)
            if next != waiting[index].target { waiting[index].target = next }
            if modified { waiting[index].modified = true }
        }
    }

    func accept(insertBelow: Bool = false, replyFormat: AssistantReplyFormat = .quote) {
        guard let view, let target, !result.isEmpty, !busy else { return }
        let isRewrite = panel == .improve
        if isRewrite && targetModified && !insertBelow { return }
        closeActive(restoreFocus: true)
        let source = view.string as NSString
        var destination = target
        if !isRewrite || insertBelow {
            let paragraph = source.paragraphRange(for: target)
            var offset = NSMaxRange(paragraph)
            if offset > 0, source.character(at: offset - 1) == 10 { offset -= 1 }
            destination = NSRange(location: offset, length: 0)
        }
        let replaceOriginal = isRewrite && !insertBelow
        let attributes = replaceOriginal
            ? view.textStorage?.attributes(at: destination.location, effectiveRange: nil) ?? Block.body.attributes
            : Block.body.attributes
        let needsBreak = !replaceOriginal && destination.location > 0 && source.character(at: destination.location - 1) != 10
        let output = NSMutableAttributedString(string: needsBreak ? "\n" : "", attributes: Block.body.attributes)
        if isRewrite {
            output.append(replaceOriginal ? MarkdownNote.renderAssistant(result, bodyStyle: attributes) : renderedResult)
        } else {
            output.append(AssistantBox.conversation(question: submittedPrompt, answer: renderedResult,
                                                    model: responseModel, format: replyFormat))
            if destination.location == source.length {
                output.append(NSAttributedString(string: "\n", attributes: Block.body.attributes))
            }
        }
        view.typeface?.apply(to: output)
        view.replace(destination, with: output)
        view.useTypingAttributes(attributes)
        restoreLastWaiting()
    }

    func copyAnswer() {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(renderedResult.string, forType: .string)
        if let richText = renderedResult.rtf(from: NSRange(location: 0, length: renderedResult.length), documentAttributes: [:]) {
            board.setData(richText, forType: .rtf)
        }
    }

    private func restoreLastWaiting() {
        if let draft = waiting.popLast() { show(draft) }
    }

    func dismiss(restoreFocus: Bool = true) {
        closeActive(restoreFocus: restoreFocus)
        restoreLastWaiting()
    }

    func deactivate() {
        selectionAssistant.close(restoreFocus: false)
        for task in tasks.values { task.cancel() }
        waiting = []
        closeActive(restoreFocus: false)
        tasks.removeAll()
    }

    private func closeActive(restoreFocus: Bool) {
        closeCommands()
        if let activeID { tasks.removeValue(forKey: activeID)?.cancel() }
        activeID = nil
        busy = false
        stopped = false
        panel = nil
        target = nil
        turns = []
        contextText = ""
        contextLabel = ""
        if restoreFocus, let view { view.window?.makeFirstResponder(view) }
    }
}

@MainActor final class PageTextView: NSTextView {
    weak var session: EditorSession?
    private let pageUndo = UndoManager()
    private let selectionToolbar = SelectionToolbar()
    weak var formatBrush: SelectionFormatBrush?
    private var brushKeyboardRange: NSRange?
    var hoveredLineStart: Int?
    var lineControlSuppressed = false

    func scheduleSelectionToolbar() { selectionToolbar.schedule(for: self) }
    func hideSelectionToolbar() { selectionToolbar.hide() }
    private var programmaticEdit = false
    private(set) var keepsTableViewport = false
    var openPage: ((UUID) -> Void)?
    var showImage: ((NSImage) -> Void)?
    var layoutChanged: (() -> Void)?
    var pasteStatus: ((String) -> Void)?
    var createPlannerTasks: (([DocumentChecklistItem]) -> Void)?
    var didFocus: (() -> Void)?
    var didBlur: (() -> Void)?
    var tableContextChanged: ((PageTextView, NSTextTableBlock?) -> Void)?
    var onPointerDown: (() -> Void)?
    var onBodyClick: (() -> Void)?
    var contentVersion = 0
    var imageLayoutVersion = -1
    var imageLayoutWidth: CGFloat = 0
    private(set) var typeface: EditorTypeface?
    var appliedSkin: Skin?
    var fillsBlankSpace = false
    var backspaceFromEmptyBody: ((NSWindow) -> Bool)?
    var columnRowID: UUID?
    var paragraphDropIndex: Int?
    var paragraphDropY: CGFloat?
    var reportHeadings: (([PageHeading], [Int: HeadingPosition]) -> Void)?
    var revealHeadingFolds: (() -> Void)?

    func applyHeadingFolds(_ ranges: [NSRange]) {
        guard let manager = layoutManager as? EditorLayoutManager, manager.foldedRanges != ranges else { return }
        let selection = selectedRange()
        manager.applyHeadingFolds(ranges)
        if let first = ranges.first(where: {
            NSLocationInRange(selection.location, $0) || NSIntersectionRange(selection, $0).length > 0
        }), let storage = textStorage, storage.length > 0 {
            if first.location > 0 {
                let before = min(storage.length - 1, first.location - 1)
                let paragraph = (storage.string as NSString).paragraphRange(for: NSRange(location: before, length: 0))
                setSelectedRange(NSRange(location: paragraph.location, length: 0))
            } else if NSMaxRange(first) < storage.length {
                setSelectedRange(NSRange(location: NSMaxRange(first), length: 0))
            } else if window?.firstResponder === self {
                window?.makeFirstResponder(nil)
            }
        }
        needsDisplay = true
    }

    private func revealBeforeEditing(_ ranges: [NSRange]) -> Bool {
        guard let manager = layoutManager as? EditorLayoutManager,
              ranges.contains(where: manager.intersectsFold) else { return false }
        revealHeadingFolds?()
        applyHeadingFolds([])
        return true
    }

    override func shouldChangeText(in affectedCharRange: NSRange, replacementString: String?) -> Bool {
        guard !revealBeforeEditing([affectedCharRange]) else { return false }
        return super.shouldChangeText(in: affectedCharRange, replacementString: replacementString)
    }

    override func shouldChangeText(inRanges affectedRanges: [NSValue], replacementStrings: [String]?) -> Bool {
        guard !revealBeforeEditing(affectedRanges.map(\.rangeValue)) else { return false }
        return super.shouldChangeText(inRanges: affectedRanges, replacementStrings: replacementStrings)
    }
    var pageWordCount: (() -> Int)?
    override var undoManager: UndoManager? { isEditable ? pageUndo : nil }

    /// Paragraph offsets feed the outline panel; positions are view-local and need a finished layout pass.
    func reportHeadingLayout() {
        guard let closure = reportHeadings else { return }
        guard let storage = textStorage, let manager = layoutManager, let container = textContainer else {
            closure([], [:]); return
        }
        let headings = PageHeading.read(storage)
        guard !headings.isEmpty else { closure([], [:]); return }
        manager.ensureLayout(for: container)
        var positions: [Int: HeadingPosition] = [:]
        for heading in headings where (manager as? EditorLayoutManager)?.hidesCharacter(at: heading.range.location) != true {
            let glyphs = manager.glyphRange(forCharacterRange: heading.range, actualCharacterRange: nil)
            guard glyphs.length > 0 else { continue }
            let bounds = manager.boundingRect(forGlyphRange: glyphs, in: container)
            let firstLine = manager.lineFragmentUsedRect(forGlyphAt: glyphs.location, effectiveRange: nil)
            let origin = textContainerOrigin.y
            let hoverTop = min(bounds.minY, firstLine.midY - 10) + origin
            let hoverBottom = max(bounds.maxY, firstLine.midY + 10) + origin
            positions[heading.range.location] = HeadingPosition(top: bounds.minY + origin,
                                                               firstLineCenter: firstLine.midY + origin,
                                                               hoverRows: hoverTop...hoverBottom)
        }
        closure(headings, positions)
    }

    func updateTypeface(_ choice: EditorTypeface) {
        guard typeface != choice else { return }
        let current = typeface == nil ? Block.body.attributes : typingAttributes
        typeface = choice
        if let textStorage { choice.apply(to: textStorage) }
        (layoutManager as? EditorLayoutManager)?.refreshQuotes()
        typingAttributes = choice.apply(to: current)
        needsDisplay = true
    }

    func useTypingAttributes(_ attributes: [NSAttributedString.Key: Any]) {
        typingAttributes = typeface?.apply(to: attributes) ?? attributes
    }

    func measureHeight(at width: CGFloat) -> CGFloat {
        guard let textStorage else { return 34 }
        let available = max(20, width - 2 * textContainerInset.width)
        if textStorage.length == 0 { return 34 }
        if let container = textContainer, container.containerSize.width == available, let manager = layoutManager {
            manager.ensureLayout(for: container)
            let bottom = max(manager.usedRect(for: container).maxY, manager.extraLineFragmentRect.maxY)
            return max(34, ceil(bottom + 2 * textContainerInset.height + 10))
        }
        let measured = ArticlePaste.measuringCopy(textStorage, width: available)
        let storage = NSTextStorage(attributedString: measured)
        let manager = EditorLayoutManager()
        let container = NSTextContainer(containerSize: NSSize(width: available, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        manager.refreshQuotes()
        manager.applyHeadingFolds((layoutManager as? EditorLayoutManager)?.foldedRanges ?? [])
        manager.ensureLayout(for: container)
        let bottom = max(manager.usedRect(for: container).maxY, manager.extraLineFragmentRect.maxY)
        return max(34, ceil(bottom + 2 * textContainerInset.height + 10))
    }

    func insertionCaretRect() -> NSRect? {
        let selection = selectedRange()
        guard selection.length == 0, let storage = textStorage,
              selection.location <= storage.length, let manager = layoutManager,
              let container = textContainer else { return nil }
        manager.ensureLayout(for: container)

        let line: NSRect
        if selection.location == storage.length, manager.extraLineFragmentTextContainer === container,
           manager.extraLineFragmentRect.height > 0 {
            line = manager.extraLineFragmentRect
        } else if storage.length > 0 {
            let index = min(selection.location, storage.length - 1)
            let glyph = manager.glyphIndexForCharacter(at: index)
            guard glyph < manager.numberOfGlyphs else { return nil }
            line = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        } else {
            return nil
        }
        guard line.height > 0 else { return nil }
        return NSRect(x: textContainerOrigin.x, y: textContainerOrigin.y + line.minY,
                      width: 1, height: line.height)
    }

    func scrollInsertionCaretIntoView() {
        guard window?.firstResponder === self, let scrollView = enclosingScrollView else { return }
        scrollView.layoutSubtreeIfNeeded()
        guard let localCaret = insertionCaretRect() else { return }
        let clip = scrollView.contentView
        let caret = convert(localCaret, to: clip)
        var target = clip.bounds
        let margin: CGFloat = min(12, max(0, (target.height - caret.height) / 2))
        if caret.maxY > target.maxY - margin {
            target.origin.y = caret.maxY + margin - target.height
        } else if caret.minY < target.minY + margin {
            target.origin.y = caret.minY - margin
        } else {
            return
        }
        let origin = clip.constrainBoundsRect(target).origin
        guard origin != clip.bounds.origin else { return }
        clip.scroll(to: origin)
        scrollView.reflectScrolledClipView(clip)
    }

    func layoutText(at width: CGFloat) {
        let available = max(20, width - 2 * textContainerInset.width)
        if textContainer?.containerSize.width != available {
            textContainer?.containerSize = NSSize(width: available, height: CGFloat.greatestFiniteMagnitude)
        }
        ArticlePaste.fitImages(in: self, width: available)
    }

    override func setFrameSize(_ newSize: NSSize) {
        let oldSize = frame.size
        if oldSize.width != newSize.width {
            layoutText(at: newSize.width)
        }
        super.setFrameSize(newSize)
        if oldSize != newSize {
            needsDisplay = true
        }
        if oldSize.width != newSize.width {
            DispatchQueue.main.async { [weak self] in
                self?.reportHeadingLayout()
            }
        }
    }

    func replace(_ range: NSRange, with value: String, attributes: [NSAttributedString.Key: Any]) {
        guard let storage = textStorage, NSMaxRange(range) <= storage.length else { return }
        if range.length == 0 && value.isEmpty { useTypingAttributes(attributes); return }
        let style = typeface?.apply(to: attributes) ?? attributes
        replace(range, with: NSAttributedString(string: value, attributes: style))
        typingAttributes = style
    }

    func replace(_ range: NSRange, with replacement: NSAttributedString,
                 tableCaret: Int? = nil) {
        guard let storage = textStorage, NSMaxRange(range) <= storage.length,
              shouldChangeText(in: range, replacementString: replacement.string) else { return }
        programmaticEdit = true
        keepsTableViewport = tableCaret != nil
        defer {
            keepsTableViewport = false
            programmaticEdit = false
        }
        storage.replaceCharacters(in: range, with: replacement)
        setSelectedRange(NSRange(location: tableCaret ?? range.location + replacement.length, length: 0))
        didChangeText()
    }

    func apply(_ block: Block, removing range: NSRange, prefix customPrefix: String? = nil) {
        let prefix = customPrefix ?? block.prefix
        let source = string as NSString
        if block == .code, session?.insertCode(replacing: range) == true { return }
        let paragraph = source.paragraphRange(for: range)
        if range.location == paragraph.location {
            let end = NSMaxRange(paragraph)
            let endOfText = end > paragraph.location && source.character(at: end - 1) == 10 ? end - 1 : end
            let tail = source.substring(with: NSRange(location: NSMaxRange(range), length: endOfText - NSMaxRange(range)))
            replace(NSRange(location: paragraph.location, length: endOfText - paragraph.location),
                    with: prefix + tail, attributes: block.attributes)
            setSelectedRange(NSRange(location: paragraph.location + prefix.utf16.count, length: 0))
        } else {
            replace(range, with: "\n" + prefix, attributes: block.attributes)
        }
        useTypingAttributes(block == .divider ? Block.body.attributes : block.attributes)
        if block == .divider { replace(selectedRange(), with: "\n", attributes: Block.body.attributes) }
        window?.makeFirstResponder(self)
    }

    nonisolated static let calloutPrefix = "◆ "

    func insertCallout(replacing range: NSRange) {
        let text = string as NSString
        let paragraph = text.paragraphRange(for: range)
        let lead = range.location == paragraph.location ? "" : "\n"
        let suffix = NSMaxRange(range) < text.length && text.character(at: NSMaxRange(range)) != 10 ? "\n" : ""
        replace(range, with: lead + Self.calloutPrefix + suffix, attributes: Block.body.attributes)
        let offset = range.location + ((lead + Self.calloutPrefix) as NSString).length
        setSelectedRange(NSRange(location: offset, length: 0))
        window?.makeFirstResponder(self)
    }

    override func deleteBackward(_ sender: Any?) {
        if protectsTableBoundary(deletingForward: false) { return }
        let selection = selectedRange()
        if isEditable, !hasMarkedText(), selection == NSRange(location: 0, length: 0),
           string.isEmpty, let window, backspaceFromEmptyBody?(window) == true { return }
        if selection.length == 0, let storage = textStorage {
            let source = storage.string as NSString
            let paragraph = source.paragraphRange(for: selection)
            let text = source.substring(with: paragraph)
            // Also recover older notes containing a lone quote marker.
            for prefix in [Block.quote.prefix, Self.calloutPrefix, "│"] where text.hasPrefix(prefix) {
                let length = (prefix as NSString).length
                guard selection.location > paragraph.location,
                      selection.location <= paragraph.location + length else { continue }
                let suffix = NSRange(location: paragraph.location + length, length: paragraph.length - length)
                let body = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: suffix))
                if let style = Block.body.attributes[.paragraphStyle], body.length > 0 {
                    body.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: body.length))
                }
                replace(paragraph, with: body)
                setSelectedRange(NSRange(location: paragraph.location, length: 0))
                useTypingAttributes(Block.body.attributes)
                return
            }
        }
        super.deleteBackward(sender)
    }

    override func deleteForward(_ sender: Any?) {
        if protectsTableBoundary(deletingForward: true) { return }
        super.deleteForward(sender)
    }

    /// ⌘A 分两步：先选中光标所在段落，整段已选中时再按一次才选中整篇。
    override func selectAll(_ sender: Any?) {
        let source = string as NSString
        guard source.length > 0 else { return super.selectAll(sender) }
        let selection = selectedRange()
        guard selection != NSRange(location: 0, length: source.length) else {
            return super.selectAll(sender)
        }
        var paragraph = source.paragraphRange(for: selection)
        if paragraph.length > 0, source.character(at: NSMaxRange(paragraph) - 1) == 10 {
            paragraph.length -= 1
        }
        guard paragraph.length > 0 else { return super.selectAll(sender) }
        if selection == paragraph {
            super.selectAll(sender)
        } else {
            setSelectedRange(paragraph)
            scrollRangeToVisible(paragraph)
        }
    }

    /// 右键菜单的「全选」直接选中整篇，与 ⌘A 的第二步一致。
    @objc func selectEntireDocument(_ sender: Any?) {
        super.selectAll(sender)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self, let shortcut = EditorShortcut.matching(event), shortcut.run(in: self) {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if !hasMarkedText(), formatBrush?.isActive == true, event.keyCode == 53 {
            brushKeyboardRange = nil
            formatBrush?.cancel()
            scheduleSelectionToolbar()
            return
        }
        let previousSelection = selectedRange()
        defer {
            if formatBrush?.isActive == true, event.modifierFlags.contains(.shift),
               selectedRange() != previousSelection {
                brushKeyboardRange = selectedRange()
            }
        }
        if let shortcut = EditorShortcut.matching(event), shortcut.run(in: self) { return }
        if !hasMarkedText(), session?.commandsOpen != true, handleTableShortcut(event) { return }
        guard !hasMarkedText(), let session else { super.keyDown(with: event); return }
        if session.commandsOpen {
            if let query = session.virtualCommandQuery, event.keyCode == 51 {
                if query.isEmpty { session.closeCommands() }
                else { session.updateVirtualQuery(String(query.dropLast())) }
                return
            }
            switch event.keyCode {
            case 125: session.index = min(session.index + 1, max(0, session.actions.count - 1)); return
            case 126: session.index = max(0, session.index - 1); return
            case 36, 76, 48: if session.actions.indices.contains(session.index) { session.choose(session.actions[session.index]); return }
            case 53:
                if !session.returnFromColumns() { session.closeCommands() }
                return
            case 123 where session.returnFromColumns(): return
            case 124 where session.actions.indices.contains(session.index) && session.actions[session.index] == .columnPicker:
                session.choose(.columnPicker)
                return
            default:
                let modifiers = event.modifierFlags.intersection([.command, .option, .control])
                if modifiers.isEmpty, let key = event.characters,
                   Block.shortcutSpelling(key).range(of: #"^[a-zA-Z0-9]$"#, options: .regularExpression) != nil {
                    if let query = session.virtualCommandQuery {
                        session.updateVirtualQuery(query + Block.shortcutSpelling(key))
                    } else {
                        insertText(key, replacementRange: selectedRange())
                        refreshCommands()
                    }
                    return
                }
            }
        }
        let modifiers = event.modifierFlags.intersection([.command, .control, .option])
        let selected = selectedRange()
        if modifiers.isEmpty, event.keyCode == 36 || event.keyCode == 76,
           moveBetweenTableCells(forward: true, appendRow: false) { return }
        let source = string as NSString
        if modifiers.isEmpty, selected.length > 0, let character = event.characters.map(Block.shortcutSpelling)?.first,
           ["/", "@", "$"].contains(character) {
            session.showCommands(NSRange(location: NSMaxRange(selected), length: 0),
                                 marker: character, query: "", caret: NSMaxRange(selected))
            return
        }
        if modifiers.isEmpty, selected.length == 0 {
            if let marker = event.characters, ["/", "@", "$"].contains(Block.shortcutSpelling(marker)) {
                insertText(marker, replacementRange: selected)
                refreshCommands()
                return
            }
            let paragraph = source.paragraphRange(for: selected)
            let before = source.substring(with: NSRange(location: paragraph.location, length: selected.location - paragraph.location))
            if event.keyCode == 36 || event.keyCode == 76 {
                insertNextLine(before: before, paragraph: paragraph, caret: selected)
                return
            }
        }
        super.keyDown(with: event)
        if event.characters?.count == 1 { formatInline() }
        refreshCommands()
    }

    override func insertText(_ insertString: Any, replacementRange: NSRange) {
        let composing = hasMarkedText()
        let inserted = (insertString as? NSAttributedString)?.string ?? (insertString as? String)
        let target = replacementRange.location == NSNotFound ? selectedRange() : replacementRange
        if isEditable, !composing, !programmaticEdit, target.length == 0, tableBlock(at: target.location) == nil,
           let inserted, inserted.count <= 6 {
            let source = string as NSString
            let start = source.paragraphRange(for: target).location
            let prefix = NSRange(location: start, length: target.location - start)
            if applyBlockShortcut(before: source.substring(with: prefix), inserting: inserted, replacing: prefix) { return }
        }
        super.insertText(insertString, replacementRange: replacementRange)
        // Input methods can commit text without going through the normal key handling.
        if composing, !hasMarkedText(), tableBlock(at: selectedRange().location) == nil,
           let inserted, inserted.count <= 6, !inserted.isEmpty {
            let source = string as NSString
            let selection = selectedRange()
            let start = source.paragraphRange(for: selection).location
            let insertedStart = selection.location - inserted.utf16.count
            if selection.length == 0, insertedStart >= start {
                let before = source.substring(with: NSRange(location: start, length: insertedStart - start))
                _ = applyBlockShortcut(before: before, inserting: inserted,
                                       replacing: NSRange(location: start, length: selection.location - start))
            }
            refreshCommands()
        }
    }

    private func applyBlockShortcut(before: String, inserting text: String, replacing range: NSRange) -> Bool {
        let shortcut = Block.shortcutSpelling(before + text)
            .replacingOccurrences(of: "【", with: "[")
            .replacingOccurrences(of: "】", with: "]")
            .replacingOccurrences(of: #"^((?:\[(?:[ xX])?\] +|[☐☑] )?[0-9]+)[。、](?= )"#,
                                  with: "$1.", options: .regularExpression)
        if shortcut == "---" {
            apply(.divider, removing: range)
            return true
        }
        guard shortcut.last == " " else { return false }
        if let task = TaskCheckbox.shortcutPrefix(in: shortcut),
           let number = NumberedListPrefix.parse(String(task.remainder)), task.remainder == number.numberText {
            replace(range, with: task.checkbox.text + number.numberText, attributes: Block.task.attributes)
            return true
        }
        if let number = NumberedListPrefix.parse(shortcut), number.task == nil {
            let suffix = String(shortcut.dropFirst(number.numberText.count))
            if suffix.isEmpty {
                apply(.number, removing: range, prefix: number.numberText)
                return true
            }
            if suffix == "[] " || suffix == "[ ] " || suffix.lowercased() == "[x] " {
                let checkbox: TaskCheckbox = suffix.lowercased() == "[x] " ? .checked : .unchecked
                apply(.task, removing: range, prefix: checkbox.text + number.numberText)
                return true
            }
        }
        guard let block = Block.shortcuts[String(shortcut.dropLast())] else { return false }
        apply(block, removing: range)
        return true
    }

    override func insertBacktab(_ sender: Any?) {
        if moveBetweenTableCells(forward: false, appendRow: false) { return }
        super.insertBacktab(sender)
    }

    override func insertTab(_ sender: Any?) {
        if moveBetweenTableCells(forward: true, appendRow: true) { return }
        let selection = selectedRange()
        guard isEditable, !hasMarkedText(), let storage = textStorage,
              let line = line(at: selection.location), line.action == .block(.body),
              NSMaxRange(selection) <= NSMaxRange(line.content) else {
            super.insertTab(sender)
            return
        }
        let start = line.content.location
        let style = start < storage.length ? storage.attributes(at: start, effectiveRange: nil) : typingAttributes
        if let paragraph = style[.paragraphStyle] as? NSParagraphStyle, !paragraph.textBlocks.isEmpty {
            super.insertTab(sender)
            return
        }
        let current = storage.attributedSubstring(from: line.content).string
        let leading = current.prefix { $0 == " " || $0 == "\t" || $0 == "\u{3000}" }
        let indent = "\u{3000}\u{3000}"
        guard leading != indent else { return }
        let removed = leading.utf16.count
        let typingStyle = typingAttributes
        let indentation = NSRange(location: start, length: removed)
        var indentationStyle = Block.body.attributes
        indentationStyle[.paragraphStyle] = style[.paragraphStyle] ?? indentationStyle[.paragraphStyle]
        indentationStyle[.font] = style[.font] ?? indentationStyle[.font]
        replace(indentation, with: indent, attributes: indentationStyle)
        let delta = indent.utf16.count - removed
        let indentationEnd = start + indent.utf16.count
        let selectionStart = max(indentationEnd, selection.location + delta)
        let selectionEnd = max(indentationEnd, NSMaxRange(selection) + delta)
        setSelectedRange(NSRange(location: selectionStart, length: selectionEnd - selectionStart))
        typingAttributes = typingStyle
    }

    private func insertNextLine(before: String, paragraph: NSRange, caret: NSRange) {
        let numbered = NumberedListPrefix.parse(before)
        let task = numbered?.task ?? TaskCheckbox.parse(before)
        let currentPrefix = numbered?.text ?? task?.text ??
            [Block.bullet.prefix, Block.quote.prefix, Self.calloutPrefix].first { before.hasPrefix($0) } ?? ""
        if before == currentPrefix && !currentPrefix.isEmpty {
            if currentPrefix == Block.quote.prefix || currentPrefix == Self.calloutPrefix { deleteBackward(nil) }
            else { replace(NSRange(location: paragraph.location, length: caret.location - paragraph.location), with: "", attributes: Block.body.attributes) }
            return
        }
        var prefix = currentPrefix
        if let numbered, let number = Int(numbered.digits), number < Int.max {
            prefix = (task == nil ? "" : TaskCheckbox.unchecked.text) + "\(number + 1). "
        } else if task != nil {
            prefix = TaskCheckbox.unchecked.text
        }
        var style = Block.body.attributes
        if !before.isEmpty, let color = typingAttributes[.backgroundColor] as? NSColor,
           EditorLayoutManager.isHighlight(color) {
            style[.backgroundColor] = color
        }
        replace(caret, with: "\n" + prefix, attributes: style)
    }

    func toggleHighlight() {
        let range = selectedRange()
        let current = (range.length == 0 ? typingAttributes[.backgroundColor]
            : textStorage?.attribute(.backgroundColor, at: range.location, effectiveRange: nil)) as? NSColor
        let remove = current.map(EditorLayoutManager.isHighlight) ?? false
        if range.length == 0 {
            let paragraph = (string as NSString).paragraphRange(for: range)
            if !(string as NSString).substring(with: paragraph).hasPrefix(Self.calloutPrefix) {
                insertCallout(replacing: range)
            }
            return
        }
        updateSelectionFormatting { attributes in
            attributes[TextColorTarget.background.paletteAttribute] = nil
            attributes[.backgroundColor] = remove ? nil : EditorLayoutManager.highlightColor
        }
    }

    func setSelectionColor(_ color: EditorColor?, target: TextColorTarget) {
        updateSelectionFormatting { target.apply(color, to: &$0) }
    }

    func toggleFont(_ trait: NSFontTraitMask) {
        let range = selectedRange()
        let manager = NSFontManager.shared
        if range.length == 0 {
            let font = typingAttributes[.font] as? NSFont ?? .systemFont(ofSize: 16)
            typingAttributes[.font] = fontByToggling(trait, on: font, with: manager)
            return
        }
        let remove = selectionHasAttribute(.font) { value in
            (value as? NSFont).map { manager.traits(of: $0).contains(trait) } ?? false
        }
        updateSelectionFormatting { attributes in
            let font = attributes[.font] as? NSFont ?? .systemFont(ofSize: 16)
            guard manager.traits(of: font).contains(trait) == remove else { return }
            attributes[.font] = fontByToggling(trait, on: font, with: manager)
        }
    }

    func setSelectionFontSize(_ size: CGFloat) {
        updateSelectionFormatting { attributes in
            let font = attributes[.font] as? NSFont ?? .systemFont(ofSize: 16)
            attributes[.font] = NSFontManager.shared.convert(font, toSize: size)
        }
    }

    func adjustSelectionFontSize(by delta: CGFloat) {
        updateSelectionFormatting { attributes in
            let font = attributes[.font] as? NSFont ?? .systemFont(ofSize: 16)
            let size = delta > 0 ? max(font.pointSize, min(96, font.pointSize + delta))
                : min(font.pointSize, max(8, font.pointSize + delta))
            attributes[.font] = NSFontManager.shared.convert(font, toSize: size)
        }
    }

    func setSelectionTypeface(_ face: EditorTypeface?) {
        let chosen = face ?? typeface ?? .pingFang
        updateSelectionFormatting { attributes in
            let font = attributes[.font] as? NSFont ?? .systemFont(ofSize: 16)
            attributes[.font] = chosen.replacingFamily(of: font)
            attributes[.explicitEditorTypeface] = face == nil ? nil : true
        }
    }

    func toggleSelectionUnderline() {
        if selectedRange().length == 0 {
            let current = typingAttributes[.underlineStyle] as? Int ?? 0
            typingAttributes[.underlineStyle] = current == 0 ? NSUnderlineStyle.single.rawValue : nil
            return
        }
        let remove = selectionHasAttribute(.underlineStyle) { ($0 as? Int ?? 0) != 0 }
        updateSelectionFormatting { attributes in
            attributes[.underlineStyle] = remove ? nil : NSUnderlineStyle.single.rawValue
        }
    }

    private func selectionHasAttribute(_ key: NSAttributedString.Key, matching: (Any?) -> Bool) -> Bool {
        let range = selectedRange()
        guard let storage = textStorage, range.length > 0 else { return false }
        var matches = true
        storage.enumerateAttribute(key, in: range) { value, _, stop in
            if !matching(value) { matches = false; stop.pointee = true }
        }
        return matches
    }

    @discardableResult func updateSelectionFormatting(_ update: (inout [NSAttributedString.Key: Any]) -> Void) -> Bool {
        let range = selectedRange()
        guard let storage = textStorage, range.length > 0, isEditable,
              shouldChangeText(in: range, replacementString: nil) else { return false }
        let original = storage.attributedSubstring(from: range)
        storage.beginEditing()
        original.enumerateAttributes(in: NSRange(location: 0, length: original.length)) { current, run, _ in
            guard current[.attachment] == nil else { return }
            var attributes = current
            update(&attributes)
            storage.setAttributes(attributes, range: NSRange(location: range.location + run.location, length: run.length))
        }
        storage.endEditing()
        didChangeText()
        return true
    }

    private func fontByToggling(_ trait: NSFontTraitMask, on font: NSFont, with manager: NSFontManager) -> NSFont {
        if manager.traits(of: font).contains(trait) {
            return manager.convert(font, toNotHaveTrait: trait)
        }
        let changed = manager.convert(font, toHaveTrait: trait)
        if trait == .italicFontMask, !manager.traits(of: changed).contains(trait) {
            let weight: NSFont.Weight = manager.traits(of: font).contains(.boldFontMask) ? .bold : .regular
            return manager.convert(.systemFont(ofSize: font.pointSize, weight: weight), toHaveTrait: trait)
        }
        return changed
    }

    private func formatInline() {
        guard !programmaticEdit, !hasMarkedText(), selectedRange().length == 0 else { return }
        let caret = selectedRange().location
        let source = string as NSString
        let start = source.paragraphRange(for: selectedRange()).location
        let before = source.substring(with: NSRange(location: start, length: caret - start))
        let patterns = [#"\*\*([^*\n]+)\*\*$"#, #"(?<!\*)\*([^*\n]+)\*$"#, #"(?<!`)`([^`\n]+)`$"#, #"~~([^~\n]+)~~$"#, #"\[([^\]\n]+)\]\((https?://[^\s)]+)\)$"#]
        for (index, pattern) in patterns.enumerated() {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: before, range: NSRange(location: 0, length: (before as NSString).length)) else { continue }
            var attributes = typingAttributes
            let font = attributes[.font] as? NSFont ?? .systemFont(ofSize: 16)
            switch index {
            case 0: attributes[.font] = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
            case 1: attributes[.font] = fontByToggling(.italicFontMask, on: font, with: .shared)
            case 2: attributes[.font] = NSFont.monospacedSystemFont(ofSize: font.pointSize, weight: .regular)
            case 3: attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            default:
                guard let url = URL(string: (before as NSString).substring(with: match.range(at: 2))) else { return }
                attributes[.link] = url
            }
            let original = typingAttributes
            replace(NSRange(location: start + match.range.location, length: match.range.length),
                    with: (before as NSString).substring(with: match.range(at: 1)), attributes: attributes)
            typingAttributes = original
            return
        }
    }

    private func refreshCommands() {
        guard let session, !hasMarkedText(), selectedRange().length == 0 else { return }
        let caret = selectedRange().location
        if tableBlock(at: caret) != nil {
            session.closeCommands()
            return
        }
        let source = string as NSString
        let paragraph = source.paragraphRange(for: selectedRange())
        let before = Block.shortcutSpelling(source.substring(with: NSRange(location: paragraph.location, length: caret - paragraph.location)))
        guard let regex = try? NSRegularExpression(pattern: #"(?<!\S)([/@$])([^\s/@$]{0,24})$"#),
              let match = regex.firstMatch(in: before, range: NSRange(location: 0, length: (before as NSString).length)),
              let marker = (before as NSString).substring(with: match.range(at: 1)).first else {
            session.closeCommands()
            return
        }
        session.showCommands(NSRange(location: paragraph.location + match.range.location, length: match.range.length),
                             marker: marker, query: (before as NSString).substring(with: match.range(at: 2)), caret: caret)
    }

    override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        if !event.modifierFlags.contains(.shift), let range = brushKeyboardRange {
            brushKeyboardRange = nil
            if range == selectedRange() {
                formatBrush?.apply(to: self)
                scheduleSelectionToolbar()
            }
        }
    }

    override func becomeFirstResponder() -> Bool {
        let focused = super.becomeFirstResponder()
        if focused {
            didFocus?()
            reportTableContext()
        }
        return focused
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned {
            brushKeyboardRange = nil
            didBlur?()
            reportTableContext()
        }
        return resigned
    }

    func reportTableContext() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let block = self.window?.firstResponder === self ? self.tableBlock(at: self.selectedRange().location) : nil
            self.tableContextChanged?(self, block)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        super.draw(dirtyRect)
        NSGraphicsContext.restoreGraphicsState()
        (layoutManager as? EditorLayoutManager)?.drawAssistantQuoteBars(in: dirtyRect, origin: textContainerOrigin)
        if window?.firstResponder === self, selectedImageAttachment != nil,
           let manager = layoutManager, let container = textContainer {
            let glyph = manager.glyphIndexForCharacter(at: selectedRange().location)
            let rect = imageGlyphRect(glyph, layout: manager, container: container)
            if !rect.isEmpty, rect.intersects(dirtyRect) {
                NSColor.controlAccentColor.setStroke()
                let border = NSBezierPath(rect: rect.insetBy(dx: 1, dy: 1))
                border.lineWidth = 2
                border.stroke()
            }
        }
        if let y = paragraphDropY {
            NSColor.controlAccentColor.setFill()
            NSRect(x: textContainerOrigin.x, y: y - 1, width: max(0, bounds.width - 4), height: 2).fill()
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        if fillsBlankSpace, isEditable { return true }
        return super.acceptsFirstMouse(for: event)
    }

    override func mouseDown(with event: NSEvent) {
        onPointerDown?()
        defer { onBodyClick?() }
        session?.closeCommands()
        if formatBrush?.isActive == true {
            brushKeyboardRange = nil
            super.mouseDown(with: event)
            formatBrush?.apply(to: self)
            scheduleSelectionToolbar()
            return
        }
        let singleClick = event.clickCount == 1
            && event.modifierFlags.intersection([.shift, .control, .option, .command]).isEmpty
        let point = convert(event.locationInWindow, from: nil)
        defer {
            scheduleSelectionToolbar()
            if singleClick { updateLineControl(at: point) }
        }
        if singleClick, trackTableRowResize(at: point) { return }
        if singleClick || event.clickCount == 2,
           let index = imageIndex(at: point) {
            if singleClick {
                window?.makeFirstResponder(self)
                setSelectedRange(NSRange(location: index, length: 1))
                return
            }
            if let attachment = imageAttachment(at: index), let image = ArticlePaste.image(of: attachment) {
                showImage?(image)
                return
            }
        }
        if singleClick, isEditable, let storage = textStorage, let container = textContainer,
           let manager = layoutManager as? EditorLayoutManager,
           let (checkbox, task) = manager.taskMarker(
               at: CGPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y), in: container
           ) {
            let next: TaskCheckbox = task == .checked ? .unchecked : .checked
            replace(checkbox, with: next.rawValue, attributes: storage.attributes(at: checkbox.location, effectiveRange: nil))
            return
        }
        if singleClick, beginWritingInBlankSpace(at: point) { return }
        if string.isEmpty, event.clickCount == 1 {
            window?.makeFirstResponder(self)
            setSelectedRange(NSRange(location: 0, length: 0))
            return
        }
        super.mouseDown(with: event)
    }

    func placeCaretInBlankBody(at point: NSPoint) {
        let location = convert(point, from: nil)
        if beginWritingInBlankSpace(at: location) { return }
        window?.makeFirstResponder(self)
        setSelectedRange(NSRange(location: characterIndexForInsertion(at: location), length: 0))
    }

    private func beginWritingInBlankSpace(at point: NSPoint) -> Bool {
        guard fillsBlankSpace, isEditable, let storage = textStorage,
              let manager = layoutManager, let container = textContainer else { return false }
        manager.ensureLayout(for: container)
        if columnRowID != nil {
            guard storage.length == 0 || point.y >= textContainerOrigin.y + manager.usedRect(for: container).maxY else {
                return false
            }
            return beginWritingInColumn(at: point, storage: storage, container: container)
        }
        let firstBlankLine: CGFloat
        if storage.length == 0 {
            firstBlankLine = textContainerOrigin.y + bodyLineStep
        } else if manager.extraLineFragmentTextContainer === container {
            firstBlankLine = textContainerOrigin.y + manager.extraLineFragmentRect.minY + bodyLineStep
        } else {
            let glyph = manager.glyphIndexForCharacter(at: storage.length - 1)
            let line = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let paragraph = storage.attribute(.paragraphStyle, at: storage.length - 1, effectiveRange: nil) as? NSParagraphStyle
            firstBlankLine = textContainerOrigin.y + line.maxY + (paragraph?.paragraphSpacing ?? 0) / 2
        }
        return fillBlankLines(at: point.y, startingAt: firstBlankLine, from: storage.length)
    }

    func textBaseline(near y: CGFloat) -> CGFloat? {
        guard let storage = textStorage, storage.length > 0, let manager = layoutManager,
              let container = textContainer else { return nil }
        manager.ensureLayout(for: container)
        let source = storage.string as NSString
        var nearest: CGFloat?
        manager.enumerateLineFragments(forGlyphRange: manager.glyphRange(for: container)) { line, _, _, glyphs, _ in
            guard line.height > 0, glyphs.length > 0 else { return }
            let characters = manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
            let content = source.substring(with: characters)
            guard content.rangeOfCharacter(from: .whitespacesAndNewlines.inverted) != nil else { return }
            let baseline = self.textContainerOrigin.y + line.minY + manager.location(forGlyphAt: glyphs.location).y
            if nearest.map({ abs(baseline - y) < abs($0 - y) }) ?? true { nearest = baseline }
        }
        return nearest
    }

    private func beginWritingInColumn(at point: NSPoint, storage: NSTextStorage, container: NSTextContainer) -> Bool {
        let body = Block.body.attributes
        let style = typeface?.apply(to: body) ?? body
        let probe = NSTextStorage(attributedString: storage)
        MarkdownTable.isolateLayout(in: probe)
        probe.append(NSAttributedString(string: "\n中\n中", attributes: style))
        let manager = EditorLayoutManager()
        let measuring = NSTextContainer(containerSize: container.containerSize)
        measuring.lineFragmentPadding = container.lineFragmentPadding
        probe.addLayoutManager(manager)
        manager.addTextContainer(measuring)
        manager.refreshQuotes()
        manager.applyHeadingFolds((layoutManager as? EditorLayoutManager)?.foldedRanges ?? [])
        manager.ensureLayout(for: measuring)
        func baseline(at index: Int) -> CGFloat {
            let glyph = manager.glyphIndexForCharacter(at: index)
            let line = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            return textContainerOrigin.y + line.minY + manager.location(forGlyphAt: glyph).y
        }
        let first = baseline(at: storage.length + 1)
        let step = baseline(at: storage.length + 3) - first
        guard step > 0, point.y >= first - step / 2 else { return false }
        let neighbor = NativeEditor.neighboringColumnBaseline(near: point, in: self)
        let target = neighbor.flatMap { abs($0 - point.y) <= step / 2 ? $0 : nil } ?? point.y
        let distance = max(0, target - first)
        let count = Int(floor((distance + 0.01) / step)) + 1
        let remainder = max(0, distance - CGFloat(count - 1) * step)
        guard window?.makeFirstResponder(self) == true else { return false }
        let breaks = NSMutableAttributedString(string: String(repeating: "\n", count: count), attributes: style)
        if remainder > 0.01, count > 1 || storage.length == 0 || storage.string.hasSuffix("\n"),
           let paragraph = (style[.paragraphStyle] as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle {
            // Use the last empty paragraph for the residual offset without moving existing text.
            paragraph.paragraphSpacing += remainder
            breaks.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: count - 1, length: 1))
        }
        replace(NSRange(location: storage.length, length: 0), with: breaks)
        useTypingAttributes(body)
        return true
    }

    private var bodyLineStep: CGFloat {
        let body = Block.body.attributes
        let style = typeface?.apply(to: body) ?? body
        let font = style[.font] as? NSFont ?? .systemFont(ofSize: 16)
        let paragraph = style[.paragraphStyle] as? NSParagraphStyle ?? .default
        let lineHeight = layoutManager?.defaultLineHeight(for: font) ?? 20
        return max(1, ceil(lineHeight + paragraph.lineSpacing + paragraph.paragraphSpacing))
    }

    fileprivate func fillBlankLines(at y: CGFloat, startingAt firstLine: CGFloat, from end: Int,
                                    minimumBreaks: Int = 0) -> Bool {
        let count = max(minimumBreaks, Int(floor((y - firstLine) / bodyLineStep)) + 1)
        guard count > 0, window?.makeFirstResponder(self) == true else { return false }
        replace(NSRange(location: end, length: 0),
                with: String(repeating: "\n", count: count), attributes: Block.body.attributes)
        return true
    }

    private func imageAttachment(at index: Int) -> NSTextAttachment? {
        guard let storage = textStorage, index < storage.length,
              let attachment = storage.attribute(.attachment, at: index, effectiveRange: nil) as? NSTextAttachment,
              (attachment.attachmentCell as? NSTextAttachmentCell)?.image != nil else { return nil }
        return attachment
    }

    var selectedImageAttachment: NSTextAttachment? {
        let selection = selectedRange()
        guard selection.length == 1 else { return nil }
        return imageAttachment(at: selection.location)
    }

    private func imageGlyphRect(_ glyph: Int, layout: NSLayoutManager, container: NSTextContainer) -> NSRect {
        layout.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
            .offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
    }

    private func imageIndex(at point: NSPoint) -> Int? {
        guard textStorage?.length ?? 0 > 0, let manager = layoutManager, let container = textContainer else { return nil }
        let origin = textContainerOrigin
        let location = NSPoint(x: point.x - origin.x, y: point.y - origin.y)
        let glyph = manager.glyphIndex(for: location, in: container)
        guard glyph < manager.numberOfGlyphs else { return nil }
        let index = manager.characterIndexForGlyph(at: glyph)
        guard imageAttachment(at: index) != nil,
              imageGlyphRect(glyph, layout: manager, container: container).contains(point) else { return nil }
        return index
    }

    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] {
        let types = super.writablePasteboardTypes
        if selectedImageAttachment != nil {
            let imageTypes: [NSPasteboard.PasteboardType] = [.png, .tiff, .rtfd]
            return imageTypes + types.filter { !imageTypes.contains($0) }
        }
        let selection = selectedRange()
        guard !types.contains(.html), let storage = textStorage,
              selection.length > 0, NSMaxRange(selection) <= storage.length,
              !clipboardHeadings(in: storage.attributedSubstring(from: selection), selection: selection).isEmpty else {
            return types
        }
        return types + [.html]
    }

    private func clipboardHeadings(in text: NSAttributedString, selection: NSRange) -> [PageHeading] {
        let source = string as NSString
        var start = 0
        var contentsEnd = 0
        source.getParagraphStart(&start, end: nil, contentsEnd: nil,
                                 for: NSRange(location: selection.location, length: 0))
        source.getParagraphStart(nil, end: nil, contentsEnd: &contentsEnd,
                                 for: NSRange(location: NSMaxRange(selection) - 1, length: 0))
        return PageHeading.read(text).filter { heading in
            (heading.range.location > 0 || selection.location == start)
                && (NSMaxRange(heading.range) < text.length || NSMaxRange(selection) >= contentsEnd)
        }
    }

    override func writeSelection(to board: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        // NSTextView can request the legacy names even when the reader uses modern pasteboard types.
        let format: NSPasteboard.PasteboardType
        switch type.rawValue {
        case "NSStringPboardType": format = .string
        case "NeXT Rich Text Format v1.0 pasteboard type": format = .rtf
        case "NeXT RTFD pasteboard type": format = .rtfd
        case "NSTIFFPboardType": format = .tiff
        default: format = type
        }
        if format == .png || format == .tiff,
           let attachment = selectedImageAttachment, let image = ArticlePaste.image(of: attachment) {
            let data: Data?
            if format == .png {
                let bitmap = image.representations.compactMap { $0 as? NSBitmapImageRep }.first
                    ?? image.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0) }
                data = bitmap?.representation(using: .png, properties: [:])
            } else {
                data = image.tiffRepresentation
            }
            guard let data else { return false }
            return board.setData(data, forType: type)
        }
        let selection = selectedRange()
        guard [.string, .rtf, .rtfd, .html].contains(format), selection.length > 0,
              let storage = textStorage, NSMaxRange(selection) <= storage.length else {
            return super.writeSelection(to: board, type: type)
        }
        let selected = ArticlePaste.snapshot(storage.attributedSubstring(from: selection))
        var range = NSRange(location: 0, length: selected.length)
        let string = selected.string
        if let ending = string.last, ["\n", "\r", "\r\n"].contains(ending),
           string.rangeOfCharacter(from: CharacterSet.newlines.inverted) != nil {
            range.length -= ending.utf16.count
        }
        if format == .string {
            if let tsv = copiedTableTSV(from: selected) {
                return board.setString(tsv, forType: type)
            }
            let plain = (string as NSString).substring(with: range)
            let headings = clipboardHeadings(in: selected, selection: selection)
            let text = PageHeading.clipboardText(plain, headings: headings)
                .replacingOccurrences(of: "\u{2028}", with: "\n")
            return board.setString(text, forType: type)
        }
        let copied = NSMutableAttributedString(attributedString: selected.attributedSubstring(from: range))
        let full = NSRange(location: 0, length: copied.length)
        let isSingleTableCell = copiedTableGrid(from: selected) == nil
        // The editor's line and paragraph spacing is for reading on screen.
        // Copy the text's own breaks without carrying that spacing into other editors.
        // Also strip NSTextTableBlock when copying within a single cell so pasting into prose stays inline.
        selected.enumerateAttribute(.paragraphStyle, in: range) { value, span, _ in
            guard let style = value as? NSParagraphStyle,
                  let compact = style.mutableCopy() as? NSMutableParagraphStyle else { return }
            if style.textBlocks.isEmpty {
                compact.lineSpacing = 0
                compact.paragraphSpacing = 0
                compact.paragraphSpacingBefore = 0
                copied.addAttribute(.paragraphStyle, value: compact, range: span)
            } else if isSingleTableCell {
                compact.textBlocks = []
                compact.lineSpacing = 0
                compact.paragraphSpacing = 0
                compact.paragraphSpacingBefore = 0
                copied.addAttribute(.paragraphStyle, value: compact, range: span)
            }
        }
        if format == .html {
            let headings = clipboardHeadings(in: selected, selection: selection)
            let complete = Set(headings.map(\.id))
            for heading in PageHeading.read(copied) {
                let paragraph = (copied.string as NSString).paragraphRange(for: heading.range)
                let level = complete.contains(heading.id) ? heading.level : 0
                let value = copied.attribute(.paragraphStyle, at: heading.range.location, effectiveRange: nil)
                let style = (value as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle ?? NSMutableParagraphStyle()
                style.headerLevel = level
                copied.addAttribute(.paragraphStyle, value: style, range: paragraph)
            }
            guard let data = try? copied.data(from: full,
                                            documentAttributes: [.documentType: NSAttributedString.DocumentType.html,
                                                                 .characterEncoding: String.Encoding.utf8.rawValue]) else { return false }
            return board.setData(data, forType: type)
        }
        let data = format == .rtfd ? copied.rtfd(from: full, documentAttributes: [:])
            : copied.rtf(from: full, documentAttributes: [:])
        guard let data else { return false }
        return board.setData(data, forType: type)
    }

    override func paste(_ sender: Any?) {
        guard isEditable else { return }
        let board = NSPasteboard.general
        if let data = board.data(forType: Whiteboard.documentClipboardType),
           let canvas = try? JSONDecoder().decode(Whiteboard.self, from: data),
           session?.insertBoard(canvas, replacing: selectedRange()) == true { return }
        if tableBlock(at: selectedRange().location) != nil, pasteIntoTable(from: board) {
            session?.closeCommands()
            return
        }
        if let text = board.string(forType: .string), pasteTableGrid(text) {
            session?.closeCommands()
            return
        }
        if let article = ArticlePaste.prepare(from: board) {
            session?.closeCommands()
            let target = selectedRange()
            let content = NSMutableAttributedString(attributedString: NumberedListPrefix.taskFirst(in: article.text))
            typeface?.apply(to: content)
            replace(target, with: content)
            guard !article.images.isEmpty else { return }
            // State is anchored to unique placeholders inside the inserted text, even if the user keeps typing.
            pasteStatus?("正在导入图片…")
            Task { [weak self] in
                let images = await ArticlePaste.load(article.images)
                guard !Task.isCancelled, let self, let storage = self.textStorage else { return }
                let selection = self.selectedRange()
                var caret = selection
                var failed = 0
                for spec in article.images {
                    let found = (self.string as NSString).range(of: spec.placeholder)
                    guard found.location != NSNotFound else { continue }
                    let replacement: NSAttributedString
                    if let attachment = images[spec.placeholder] {
                        replacement = attachment
                    } else {
                        failed += 1
                        replacement = spec.fallbackText
                    }
                    let style = storage.attributes(at: found.location, effectiveRange: nil)
                    self.replace(found, with: ArticlePaste.inheritingParagraph(from: style, in: replacement))
                    if NSMaxRange(found) <= caret.location { caret.location += replacement.length - found.length }
                    else if NSIntersectionRange(found, caret).length > 0 { caret = self.selectedRange() }
                }
                if NSMaxRange(caret) <= (self.string as NSString).length { self.setSelectedRange(caret) }
                self.pasteStatus?(failed == 0 ? "" : "\(failed) 张图片未能导入。可在原对话中复制图片，再粘贴到这里。")
            }
        } else {
            super.paste(sender)
            refreshCommands()
        }
    }

    override func cancelOperation(_ sender: Any?) {
        if let assistant = session?.selectionAssistant, assistant.isActive { assistant.close() }
        else if let session, session.commandsOpen { session.closeCommands() }
        else if let session, session.panel != nil { session.dismiss() }
        else { super.cancelOperation(sender) }
    }

    override func rightMouseDown(with event: NSEvent) {
        onPointerDown?()
        hideSelectionToolbar()
        let location = convert(event.locationInWindow, from: nil)
        menu(for: event)?.popUp(positioning: nil, at: location, in: self)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        session?.closeCommands()
        let menu = NSMenu()
        let point = convert(event.locationInWindow, from: nil)
        if let index = imageIndex(at: point), !NSLocationInRange(index, selectedRange()) {
            window?.makeFirstResponder(self)
            setSelectedRange(NSRange(location: index, length: 1))
        }
        let hasSelection = selectedRange().length > 0
        func add(_ title: String, _ action: Selector, symbol: String? = nil,
                 key: String = "", modifiers: NSEvent.ModifierFlags = []) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.target = self
            item.keyEquivalentModifierMask = modifiers
            if let symbol { item.image = PrismMenuBuilder.symbolImage(symbol) }
            menu.addItem(item)
        }
        menu.autoenablesItems = false
        if isEditable && selectedImageAttachment == nil {
            let index = characterIndexForInsertion(at: point)
            if tableBlock(at: index) != nil {
                appendTableMenu(to: menu, at: index)
                menu.addItem(.separator())
            }
            if session?.permitsColumns == true, diagramCode(at: index) != nil {
                let item = NSMenuItem(title: "转换为白板", action: #selector(convertDiagramToWhiteboard(_:)), keyEquivalent: "")
                item.target = self
                item.tag = index
                item.image = PrismMenuBuilder.symbolImage("scribble.variable")
                menu.addItem(item)
                menu.addItem(.separator())
            }
        }
        if hasSelection && isEditable && selectedImageAttachment == nil {
            add("用 AI 优化", #selector(improveSelection(_:)), symbol: "sparkles", key: "j", modifiers: [.option, .command])
            let color = textStorage?.attribute(.backgroundColor, at: selectedRange().location, effectiveRange: nil) as? NSColor
            let highlighted = color.map(EditorLayoutManager.isHighlight) ?? false
            add(highlighted ? "取消文字高亮" : "高亮文字", #selector(highlightSelection(_:)), symbol: "highlighter")
            menu.addItem(.separator())
        }
        if isEditable && hasSelection { add("剪切", #selector(cut(_:)), symbol: "scissors", key: "x", modifiers: [.command]) }
        if hasSelection { add("复制", #selector(copy(_:)), symbol: "doc.on.doc", key: "c", modifiers: [.command]) }
        if isEditable && !(NSPasteboard.general.types ?? []).isEmpty {
            add("粘贴", #selector(paste(_:)), symbol: "doc.on.clipboard", key: "v", modifiers: [.command])
            if (NSPasteboard.general.types ?? []).contains(where: { [.rtf, .rtfd, .html].contains($0) }),
               NSPasteboard.general.string(forType: .string) != nil {
                add("粘贴为纯文本", #selector(pasteAsPlainText(_:)), symbol: "doc.plaintext")
            }
        }
        if !string.isEmpty { add("全选", #selector(selectEntireDocument(_:)), symbol: "selection.pin.in.out", key: "a", modifiers: [.command]) }
        if let pageWordCount {
            if menu.items.last?.isSeparatorItem == false { menu.addItem(.separator()) }
            var title = "整页 \(pageWordCount().formatted()) 字"
            if hasSelection, let storage = textStorage,
               NSMaxRange(selectedRange()) <= storage.length {
                let selected = WordCount.count(storage.attributedSubstring(from: selectedRange()).string)
                title += "　选中 \(selected.formatted()) 字"
            }
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        return menu
    }

    private func diagramCode(at index: Int) -> (language: String, range: NSRange)? {
        guard let storage = textStorage, index >= 0, index < storage.length else { return nil }
        var range = NSRange()
        let language = storage.attribute(.markdownCodeLanguage, at: index, longestEffectiveRange: &range,
                                         in: NSRange(location: 0, length: storage.length)) as? String
        guard let language = language?.lowercased(), ["plantuml", "puml", "mermaid"].contains(language) else { return nil }
        return (language, range)
    }

    @objc private func convertDiagramToWhiteboard(_ sender: NSMenuItem) {
        guard let diagram = diagramCode(at: sender.tag), let storage = textStorage else { return }
        let source = (storage.string as NSString).substring(with: diagram.range)
        do {
            let board = diagram.language == "mermaid" ? try Whiteboard.importMermaid(source) : try Whiteboard.importPlantUML(source)
            _ = session?.insertBoard(board, replacing: diagram.range)
        } catch {
            let alert = NSAlert(error: error)
            if let window { alert.beginSheetModal(for: window) }
            else { alert.runModal() }
        }
    }

    @objc private func highlightSelection(_ sender: Any?) { toggleHighlight() }

    @objc private func improveSelection(_ sender: Any?) {
        startSelectionImprovement()
    }

    func startSelectionImprovement() {
        startSelectionAI(.polish, at: selectedRange(), sendImmediately: true)
    }

    func startSelectionAI(_ action: SelectionAIAction, at range: NSRange, sendImmediately: Bool) {
        guard let session else { return }
        session.closeCommands()
        session.selectionAssistant.open(action, range: range, in: self, sendImmediately: sendImmediately)
    }
}


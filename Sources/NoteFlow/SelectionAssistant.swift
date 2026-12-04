import AppKit
import SwiftUI

struct SelectionAIPreset: Hashable {
    let title: String
    let instruction: String

    init(_ title: String, _ instruction: String = "") {
        self.title = title
        self.instruction = instruction
    }
}

enum SelectionAIAction: String, CaseIterable, Identifiable {
    case polish, continuation, expand, shorten, explain, analyze, ask

    var id: Self { self }

    var title: String {
        switch self {
        case .polish: "润色"
        case .continuation: "续写"
        case .expand: "扩写"
        case .shorten: "缩写"
        case .explain: "解释"
        case .analyze: "分析"
        case .ask: "提问"
        }
    }

    var replacesSelection: Bool { self == .polish || self == .expand || self == .shorten }

    var presets: [SelectionAIPreset] {
        switch self {
        case .polish:
            [.init("自然流畅", "调整生硬措辞和语序，保持自然流畅。"),
             .init("正式专业", "使用准确、克制的书面表达，适合正式文档。"),
             .init("口语亲切", "使用自然口语和短句，保持亲切。"),
             .init("简洁利落", "删除赘词和重复表达，保留信息。"),
             .init("生动有感染力", "让节奏和措辞更鲜明，避免夸大或添加事实。")]
        case .continuation:
            [.init("自然衔接"), .init("展开下一点", "从原文的逻辑出发，补写一个新的相关要点。"),
             .init("总结收尾", "补写一段自然的总结或收尾。")]
        case .expand:
            [.init("补充细节"), .init("举例说明", "用明确标为示例的例子帮助理解。"),
             .init("展开论证", "梳理推理过程，逐步展开论证。")]
        case .shorten:
            [.init("精简表述"), .init("压缩一半", "把篇幅缩至原文的一半左右。"),
             .init("一句话", "用一句完整的话概括核心意思。")]
        case .explain:
            [.init("通俗解释"), .init("逐步拆解", "先解释关键词，再分步骤讲清楚。"),
             .init("生活类比", "用一个日常生活类比解释，并说明类比的对应关系。")]
        case .analyze:
            [.init("梳理要点"), .init("比较利弊", "分开整理支持理由、反对理由和成立条件。"),
             .init("检查逻辑与风险", "检查推理跳跃、未经证实的假设和潜在风险。")]
        case .ask:
            []
        }
    }

    var presetLabel: String {
        switch self {
        case .polish: "润色风格"
        case .continuation: "续写方向"
        case .expand: "扩写方式"
        case .shorten: "缩写程度"
        case .explain: "解释方式"
        case .analyze: "分析角度"
        case .ask: ""
        }
    }

    var instruction: String {
        switch self {
        case .polish: "润色选中文字，保留原意、事实与语言。只给出可直接替换的正文。"
        case .continuation: "根据选中文字和它所在段落续写。只输出新的下文，避免重复原文。"
        case .expand: "扩写选中文字，补足解释或细节，避免虚构事实。只给出可直接替换的正文。"
        case .shorten: "压缩选中文字，保留关键事实和结论。只给出可直接替换的正文。"
        case .explain: "用清楚易懂的语言解释选中文字的含义。"
        case .analyze: "分析选中文字的要点、判断依据和待验证的问题。"
        case .ask: "基于选中文字回答本次问题。"
        }
    }
}

@MainActor final class SelectionAssistant: NSObject, ObservableObject, NSPopoverDelegate {
    @Published private(set) var action: SelectionAIAction = .polish
    @Published private(set) var preset: SelectionAIPreset? = SelectionAIAction.polish.presets.first
    @Published private(set) var reference = ""
    @Published var instruction = ""
    @Published private(set) var result = "" {
        didSet {
            renderedResult = result.isEmpty ? NSAttributedString() : MarkdownNote.renderAssistant(result)
            updatePopoverLimits()
        }
    }
    private(set) var renderedResult = NSAttributedString()
    @Published private(set) var error = ""
    @Published private(set) var busy = false
    @Published private(set) var model = ""
    @Published private(set) var anchor: NSRange?
    @Published private(set) var popoverLimits = CGSize(width: 400, height: 190)
    private var submittedQuestion = ""
    private var request: Task<Void, Never>?
    private var popover: NSPopover?
    private weak var editor: PageTextView?
    var previewTypeface: EditorTypeface { editor?.typeface ?? .pingFang }

    var isActive: Bool { editor != nil }
    var canGenerate: Bool { !busy && (action != .ask || !instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }

    func open(_ action: SelectionAIAction, range: NSRange, in editor: PageTextView, sendImmediately: Bool) {
        guard editor.isEditable, !editor.hasMarkedText(), let storage = editor.textStorage,
              range.length > 0, NSMaxRange(range) <= storage.length else { return }
        let source = (storage.string as NSString).substring(with: range)
        guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        close(restoreFocus: false)
        editor.hideSelectionToolbar()
        self.editor = editor
        self.action = action
        preset = action.presets.first
        anchor = range
        reference = source
        instruction = ""
        submittedQuestion = ""
        result = ""
        error = ""
        model = ""
        if sendImmediately, action != .ask { generate() }
        guard let window = editor.window else { return }
        guard let rect = editor.selectionAssistantAnchor(for: range) else {
            close(restoreFocus: false)
            return
        }
        let popup = NSPopover()
        popup.appearance = editor.window?.effectiveAppearance
        popover = popup
        updatePopoverLimits(at: rect)
        popup.animates = false
        popup.behavior = .transient
        popup.delegate = self
        popup.contentViewController = NSHostingController(rootView: SelectionAssistantCard(assistant: self,
                      focusInput: !sendImmediately || action == .ask) { [weak self, weak popup] measured in
            DispatchQueue.main.async {
                guard let self, let popup, self.popover === popup,
                      measured.width == self.popoverLimits.width else { return }
                let size = CGSize(width: measured.width, height: min(self.popoverLimits.height, ceil(measured.height)))
                if popup.contentSize != size { popup.contentSize = size }
            }
        })
        popup.contentSize = NSSize(width: popoverLimits.width, height: min(120, popoverLimits.height))
        popup.show(relativeTo: rect, of: editor, preferredEdge: editor.isFlipped ? .maxY : .minY)
        for name in [NSWindow.didResizeNotification, NSWindow.didMoveNotification, NSWindow.didChangeScreenNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(ownerGeometryChanged), name: name, object: window)
        }
    }

    @objc private func ownerGeometryChanged() {
        DispatchQueue.main.async { [weak self] in self?.updatePopoverLimits() }
    }

    private func updatePopoverLimits(at initialRect: NSRect? = nil) {
        guard let popover, let editor, let window = editor.window else { return }
        let rect = initialRect ?? anchor.flatMap { editor.selectionAssistantAnchor(for: $0) } ?? popover.positioningRect
        let bottom = window.convertToScreen(editor.convert(rect, to: nil)).minY
        let windowSize = window.contentLayoutRect.size
        let display = window.screen?.visibleFrame
        let viewport = CGSize(width: min(windowSize.width, display?.width ?? windowSize.width),
                              height: min(windowSize.height, display?.height ?? windowSize.height))
        let below = display.map { bottom - $0.minY - 20 } ?? viewport.height
        let limits = AssistantReadingLayout.selectionSize(in: viewport, spaceBelow: below, hasAnswer: !result.isEmpty)
        if popoverLimits != limits { popoverLimits = limits }
        if initialRect == nil, popover.isShown, popover.positioningRect != rect { popover.positioningRect = rect }
    }

    func choose(_ action: SelectionAIAction) {
        guard self.action != action else { return }
        if self.action == .ask || action == .ask { instruction = "" }
        self.action = action
        preset = action.presets.first
        clearResult()
    }

    func choosePreset(_ preset: SelectionAIPreset?) {
        guard let preset, self.preset != preset, action.presets.contains(preset) else { return }
        self.preset = preset
        clearResult()
    }

    private func clearResult() {
        stop()
        submittedQuestion = ""
        result = ""
        error = ""
        model = ""
    }

    func generate() {
        guard canGenerate, editor != nil else { return }
        let extra = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        let action = self.action
        submittedQuestion = action == .ask ? extra : ""
        var requirement = action.instruction
        if let preset, !preset.instruction.isEmpty { requirement += "\n" + preset.instruction }
        if !extra.isEmpty { requirement += "\n附加要求：" + extra }
        let selected = reference
        var context = selected
        if action == .continuation, let anchor, let editor {
            let source = editor.string as NSString
            let paragraph = source.paragraphRange(for: NSRange(location: NSMaxRange(anchor) - 1, length: 1))
            let text = source.substring(with: paragraph).trimmingCharacters(in: .newlines)
            if text != selected { context += "\n\n【续写衔接段落】\n" + text }
        }
        let sentContext = context
        let settings = AIModelSettings.current()
        busy = true
        error = ""
        result = ""
        model = ""
        request = Task { [weak self] in
            do {
                let endpoint = try settings.endpoint()
                let key = try endpoint.requestKey()
                let response = try await AIClient.generate(requirement, context: sentContext, improve: false,
                                                           endpoint: endpoint, key: key)
                guard !Task.isCancelled else { return }
                self?.result = response.content
                self?.model = response.model
                self?.busy = false
                self?.request = nil
            } catch {
                guard !Task.isCancelled else { return }
                self?.error = error.localizedDescription
                self?.busy = false
                self?.request = nil
            }
        }
    }

    func stop() {
        request?.cancel()
        request = nil
        busy = false
    }

    func trackEdit(_ range: NSRange, change: Int) {
        guard let anchor else { return }
        let oldEnd = NSMaxRange(range) - change
        if oldEnd <= anchor.location {
            self.anchor = NSRange(location: anchor.location + change, length: anchor.length)
        } else if range.location < NSMaxRange(anchor) {
            self.anchor = nil
        }
    }

    var canWrite: Bool {
        guard !result.isEmpty, !busy, let editor, editor.isEditable, let anchor, let storage = editor.textStorage,
              NSMaxRange(anchor) <= storage.length,
              (storage.string as NSString).substring(with: anchor) == reference else { return false }
        let source = storage.string as NSString
        let paragraphs = source.paragraphRange(for: anchor)
        var safe = true
        storage.enumerateAttributes(in: paragraphs) { attributes, _, stop in
            let style = attributes[.paragraphStyle] as? NSParagraphStyle
            if attributes[AssistantBox.attribute] != nil || attributes[AssistantReplyFormat.attribute] != nil
                || attributes[.attachment] != nil
                || attributes[.markdownCodeLanguage] != nil || style?.textBlocks.isEmpty == false {
                safe = false
                stop.pointee = true
            }
        }
        return safe
    }

    func write(insertBelow: Bool = false, replyFormat: AssistantReplyFormat = .quote) {
        guard canWrite, let editor, let anchor, let storage = editor.textStorage else { return }
        let writesConversation = action == .ask
        let source = storage.string as NSString
        let destination: NSRange
        let output: NSAttributedString
        if action.replacesSelection && !insertBelow {
            destination = anchor
            var attributes = storage.attributes(at: anchor.location, effectiveRange: nil)
            attributes[.link] = nil
            attributes[.markdownFootnoteReference] = nil
            let ending = reference.last?.isNewline == true ? "\n" : ""
            output = NSAttributedString(string: result + ending, attributes: attributes)
        } else {
            let last = NSRange(location: NSMaxRange(anchor) - 1, length: 1)
            var contentEnd = 0
            source.getParagraphStart(nil, end: nil, contentsEnd: &contentEnd, for: last)
            destination = NSRange(location: contentEnd, length: 0)
            let insertion = NSMutableAttributedString(string: "\n", attributes: Block.body.attributes)
            if writesConversation {
                insertion.append(AssistantBox.conversation(question: submittedQuestion, answer: renderedResult,
                                                            model: model, format: replyFormat))
                if contentEnd == source.length {
                    insertion.append(NSAttributedString(string: "\n", attributes: Block.body.attributes))
                }
            } else {
                insertion.append(renderedResult)
            }
            editor.typeface?.apply(to: insertion)
            output = insertion
        }
        close(restoreFocus: true)
        editor.replace(destination, with: output)
        if writesConversation { editor.useTypingAttributes(Block.body.attributes) }
        editor.scrollRangeToVisible(editor.selectedRange())
    }

    func copy() {
        guard !result.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(renderedResult.string, forType: .string)
    }

    func close(restoreFocus: Bool = true) {
        if let popover {
            popover.delegate = nil
            popover.close()
        }
        clear(restoreFocus: restoreFocus)
    }

    func popoverDidClose(_ notification: Notification) {
        guard notification.object as? NSPopover === popover else { return }
        clear(restoreFocus: false)
    }

    private func clear(restoreFocus: Bool) {
        NotificationCenter.default.removeObserver(self)
        stop()
        if restoreFocus, let editor { editor.window?.makeFirstResponder(editor) }
        popover = nil
        anchor = nil
        editor = nil
    }
}

@MainActor private extension PageTextView {
    func selectionAssistantAnchor(for selection: NSRange) -> NSRect? {
        guard let window else { return nil }
        let last = NSRange(location: NSMaxRange(selection) - 1, length: 0)
        let screen = firstRect(forCharacterRange: last, actualRange: nil)
        let local = convert(window.convertFromScreen(screen), from: nil)
        let visible = visibleRect
        guard !visible.isEmpty else { return nil }
        // A long selection may end below the viewport. Anchor at its last visible line.
        let x = min(visible.maxX - 2, max(visible.minX, textContainerOrigin.x + min(195, visible.width / 2)))
        let y = min(max(local.minY, visible.minY), max(visible.minY, visible.maxY - 16))
        return NSRect(x: x, y: y, width: 2, height: min(16, visible.height))
    }
}

struct SelectionAssistantCard: View {
    @ObservedObject var assistant: SelectionAssistant
    @ObservedObject private var skins = SkinStore.shared
    @FocusState private var inputFocused: Bool
    @State private var headerHeight: CGFloat = 30
    @State private var showInstructions = false
    @State private var footerHeight: CGFloat = 23
    @State private var answerHeight: CGFloat = 0
    let focusInput: Bool
    let measured: (CGSize) -> Void

    private var colors: SkinColors { skins.current.colors }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            controls
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { headerHeight = $0 }
            if assistant.busy || !assistant.error.isEmpty || !assistant.result.isEmpty {
                ScrollView {
                    answer
                        .fixedSize(horizontal: false, vertical: true)
                        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { answerHeight = $0 }
                }
                .frame(height: AssistantReadingLayout.readingHeight(content: answerHeight,
                       available: assistant.popoverLimits.height - headerHeight - 36
                           - (assistant.result.isEmpty ? 0 : footerHeight + 10),
                       minimum: assistant.result.isEmpty ? 28 : 54))
            }
            if !assistant.result.isEmpty {
                writeActions
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { footerHeight = $0 }
            }
        }
        .padding(14)
        .frame(width: assistant.popoverLimits.width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGSize.self, of: { $0.size }, action: measured)
        .background(colors.canvas.color, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(colors.separatorStrong.color.opacity(0.8), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .foregroundStyle(colors.ink.color)
        .tint(colors.accent.color)
        .controlSize(.small)
        .onAppear { if focusInput { DispatchQueue.main.async { inputFocused = true } } }
        .onExitCommand { assistant.close() }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                HStack(spacing: 7) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(SkinColors.aiGradient)
                            .frame(width: 20, height: 20)
                        WorkspaceGlyph.ai.icon(11)
                            .foregroundStyle(.white)
                    }
                    Text("AI 预览")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(colors.ink.color)
                }
                Spacer()
                if !assistant.model.isEmpty {
                    Text(assistant.model)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(colors.accent.color)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(colors.accentSoft.color, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                if !assistant.result.isEmpty {
                    Button {
                        showInstructions.toggle()
                    } label: {
                        Text(showInstructions ? "收起" : "追加指令")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(colors.ink2.color)
                            .padding(.horizontal, 7)
                            .frame(height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: 6, style: .continuous))))
                    .help(showInstructions ? "收起追加指令" : "展开追加指令")
                }
                Button { assistant.close() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(colors.ink3.color)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭圈选 AI")
            }
            actionRow
            if !assistant.action.presets.isEmpty {
                Picker(assistant.action.presetLabel, selection: Binding(
                    get: { assistant.preset }, set: { assistant.choosePreset($0) }
                )) {
                    ForEach(assistant.action.presets, id: \.self) { preset in
                        Text(preset.title).tag(Optional(preset))
                    }
                }
                .pickerStyle(.menu)
                .tint(colors.accent.color)
            }
            if assistant.result.isEmpty || showInstructions {
                instructionControls
            }
        }
    }

    private var instructionControls: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(colors.accent.color)
                    .frame(width: 2.5)
                Text(assistant.reference)
                    .font(.system(size: 11.5))
                    .foregroundStyle(colors.ink2.color)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 7)
                    .padding(.horizontal, 9)
            }
            .background(colors.raised.color, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .accessibilityLabel("引用选区：" + assistant.reference)

            HStack(spacing: 8) {
                TextField(assistant.action == .ask ? "针对选中文字提问…" : "追加要求（选填）", text: $assistant.instruction)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundStyle(colors.ink.color)
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(colors.canvas.color, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(inputFocused ? colors.accent.color : colors.separatorStrong.color, lineWidth: 1)
                    }
                    .focused($inputFocused)
                    .onSubmit { assistant.generate() }
                if assistant.busy {
                    Button("停止") { assistant.stop() }
                        .buttonStyle(PrismButtonStyle(prominent: false, height: 32, horizontalPadding: 12, fontSize: 12))
                } else {
                    Button(assistant.result.isEmpty ? "生成" : "重新生成") { assistant.generate() }
                        .buttonStyle(PrismButtonStyle(prominent: true, height: 32, horizontalPadding: 13, fontSize: 12))
                        .disabled(!assistant.canGenerate)
                }
            }
        }
    }

    private var answer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if assistant.busy {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在生成…")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(colors.accent.color)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(colors.raised.color, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            } else if !assistant.error.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(assistant.error)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.red)
                        .textSelection(.enabled)
                    if assistant.error.contains("API Key") || assistant.error.contains("402") {
                        SettingsLink { Text("打开设置") }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            } else {
                let preview = NSMutableAttributedString(attributedString: assistant.renderedResult)
                let _ = preview.addAttribute(.foregroundColor, value: colors.ink.nsColor(),
                                             range: NSRange(location: 0, length: preview.length))
                AssistantAnswerText(text: preview, typeface: assistant.previewTypeface)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(11)
                    .background(colors.accentSoft.color.opacity(0.55),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(colors.accent.color.opacity(0.22), lineWidth: 1)
                            .allowsHitTesting(false)
                    }
            }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var writeActions: some View {
        HStack(spacing: 8) {
            previewAction(writeTitle, primary: true) { assistant.write() }
                .disabled(!assistant.canWrite)
                .opacity(assistant.canWrite ? 1 : 0.45)
            if assistant.action.replacesSelection {
                previewAction("插入下方") { assistant.write(insertBelow: true) }
                    .disabled(!assistant.canWrite)
                    .opacity(assistant.canWrite ? 1 : 0.45)
            }
            Button { assistant.copy() } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(colors.ink2.color)
                    .frame(width: 34, height: 34)
                    .background(colors.canvas.color, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(colors.separatorStrong.color, lineWidth: 1)
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("复制")
            .accessibilityLabel("复制")
            if assistant.action == .ask, assistant.canWrite {
                PrismMenuButton(edge: .top, alignTrailing: true, entries: {
                    AssistantReplyFormat.insertionMenu { assistant.write(replyFormat: $0) }
                }) {
                    WorkspaceGlyph.more.icon(14)
                        .foregroundStyle(colors.ink2.color)
                        .frame(width: 30, height: 34)
                        .contentShape(Rectangle())
                }
                .help("插入问答格式")
                .accessibilityLabel("插入问答格式")
            }
        }
    }

    private func previewAction(_ title: String, primary: Bool = false, action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous)
        return Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 34)
                .foregroundStyle(primary ? colors.accentInk : colors.ink.color)
                .background(primary ? colors.accent.color : colors.canvas.color, in: shape)
                .overlay {
                    if !primary {
                        shape.strokeBorder(colors.separatorStrong.color, lineWidth: 1)
                            .allowsHitTesting(false)
                    }
                }
                .contentShape(shape)
        }
        .buttonStyle(SkinActionStyle(shape: AnyShape(shape)))
    }

    private var writeTitle: String {
        if assistant.action == .ask { return "插入问答" }
        return assistant.action.replacesSelection ? "替换选中" : "插入段落后"
    }

    private var actionRow: some View {
        let shape = RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm - 1, style: .continuous)
        return HStack(spacing: 3) {
            ForEach(SelectionAIAction.allCases) { action in
                let selected = assistant.action == action
                Button {
                    assistant.choose(action)
                } label: {
                    Text(action.title)
                        .font(.system(size: 12, weight: selected ? .semibold : .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity, minHeight: 26)
                        .foregroundStyle(selected ? colors.accentInk : colors.ink2.color)
                        .background(selected ? colors.accent.color : .clear, in: shape)
                        .contentShape(shape)
                }
                .buttonStyle(SkinActionStyle(shape: AnyShape(shape), mutedHover: selected))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(colors.raised.color, in: RoundedRectangle(cornerRadius: SkinMetrics.Radius.md, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: SkinMetrics.Radius.md, style: .continuous)
                .strokeBorder(colors.hairline.color, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("AI 操作")
    }
}

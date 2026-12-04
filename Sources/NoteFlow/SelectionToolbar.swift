import SwiftUI
import AppKit

@MainActor final class SelectionToolbar {
    private var pending: Task<Void, Never>?
    private var popover: NSPopover?
    private var range: NSRange?

    func schedule(for editor: PageTextView) {
        pending?.cancel()
        guard editor.isEditable, editor.selectedRange().length > 0, editor.selectedImageAttachment == nil,
              editor.formatBrush?.isActive != true else {
            hide()
            return
        }
        pending = Task { [weak self, weak editor] in
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled, let self, let editor, NSEvent.pressedMouseButtons == 0 else { return }
            self.show(for: editor)
        }
    }

    func hide() {
        pending?.cancel()
        popover?.close()
        range = nil
    }

    private func show(for editor: PageTextView) {
        guard editor.window?.firstResponder === editor,
              editor.session?.commandsOpen != true, editor.formatBrush?.isActive != true,
              editor.session?.selectionAssistant.isActive != true, !editor.hasMarkedText() else { return }
        let selection = editor.selectedRange()
        guard selection.length > 0 else { return }

        if popover?.isShown == true, range == selection { return }
        guard let anchor = editor.selectionToolbarAnchor(for: selection, visibleIn: editor.visibleRect) else {
            hide()
            return
        }

        let popup = popover ?? NSPopover()
        let bar = SelectionFormatBar(editor: editor, range: selection) { [weak popup] height in
            guard let popup else { return }
            popup.contentSize = NSSize(width: popup.contentSize.width, height: height)
        }
        popup.appearance = editor.window?.effectiveAppearance
        popup.behavior = .semitransient
        popup.animates = false
        popup.contentViewController = NSHostingController(rootView: bar)
        popup.contentSize = NSSize(width: bar.width, height: SelectionFormatBar.collapsedHeight)
        popover = popup
        range = selection
        popup.show(relativeTo: anchor, of: editor, preferredEdge: .minY)
    }
}

@MainActor extension PageTextView {
    func selectedChecklistItems(in range: NSRange) -> [DocumentChecklistItem] {
        let manager = layoutManager as? EditorLayoutManager
        return DocumentChecklistItem.selected(in: string as NSString, range: range) {
            manager?.hidesCharacter(at: $0) == true
        }
    }

    func selectionToolbarAnchor(for selection: NSRange, visibleIn viewport: NSRect) -> NSRect? {
        guard !viewport.isEmpty, let storage = textStorage, selection.length > 0,
              NSMaxRange(selection) <= storage.length, let layout = layoutManager, let container = textContainer else {
            return nil
        }
        layout.ensureLayout(for: container)
        let origin = textContainerOrigin
        let selectedGlyphs = layout.glyphRange(forCharacterRange: selection, actualCharacterRange: nil)
        let visibleGlyphs = layout.glyphRange(forBoundingRect: viewport.offsetBy(dx: -origin.x, dy: -origin.y), in: container)
        let candidates = NSIntersectionRange(selectedGlyphs, visibleGlyphs)
        guard candidates.length > 0 else { return nil }

        let source = storage.string as NSString
        let nonWhitespace = CharacterSet.whitespacesAndNewlines.inverted
        var anchor: NSRect?
        var blankAnchor: NSRect?
        layout.enumerateLineFragments(forGlyphRange: candidates) { lineRect, _, _, lineGlyphs, stop in
            let selectedOnLine = NSIntersectionRange(selectedGlyphs, lineGlyphs)
            let bounds = layout.boundingRect(forGlyphRange: selectedOnLine, in: container)
            let local = NSRect(x: bounds.minX + origin.x, y: lineRect.minY + origin.y,
                               width: max(2, bounds.width), height: lineRect.height)
            let clipped = viewport.intersection(local)
            guard !clipped.isEmpty else { return }
            let characters = NSIntersectionRange(selection, layout.characterRange(forGlyphRange: selectedOnLine,
                                                                                     actualGlyphRange: nil))
            if source.rangeOfCharacter(from: nonWhitespace, range: characters).location != NSNotFound {
                anchor = clipped
                stop.pointee = true
            } else if blankAnchor == nil {
                blankAnchor = clipped
            }
        }
        return anchor ?? blankAnchor
    }
}

struct SelectionFormatBar: View {
    static let collapsedHeight: CGFloat = 42
    private static let aiRowHeight: CGFloat = 40

    @ObservedObject private var skins = SkinStore.shared
    weak var editor: PageTextView?
    let range: NSRange
    private let showsChecklistAction: Bool
    private let resize: (CGFloat) -> Void

    var width: CGFloat { showsChecklistAction ? 548 : 464 }

    @State private var size: CGFloat?
    @State private var bold = false
    @State private var italic = false
    @State private var underlined = false
    @State private var struckThrough = false
    @State private var foreground: EditorColor?
    @State private var background: EditorColor?
    @State private var alignment: ParagraphAlignment?
    @State private var canAlign = false
    @State private var canCopyFormat = false
    @State private var showsAI = false
    @State private var hoveredAI: SelectionAIAction?

    init(editor: PageTextView?, range: NSRange,
         previewBold: Bool = false, previewSize: CGFloat? = nil, previewCanAlign: Bool = false,
         previewCanCopyFormat: Bool = false, resize: @escaping (CGFloat) -> Void = { _ in }) {
        self.editor = editor
        self.range = range
        self.resize = resize
        showsChecklistAction = editor.map {
            $0.createPlannerTasks != nil && !$0.selectedChecklistItems(in: range).isEmpty
        } ?? false
        _bold = State(initialValue: previewBold)
        _size = State(initialValue: previewSize)
        _canAlign = State(initialValue: previewCanAlign)
        _canCopyFormat = State(initialValue: previewCanCopyFormat)
    }

    private var colors: SkinColors { skins.current.colors }

    var body: some View {
        VStack(spacing: 0) {
            basicFormattingRow
            if showsAI {
                colors.hairline.color.frame(height: 1)
                aiQuickRow
            }
        }
        .frame(width: width)
        .background(colors.canvas.color)
        .foregroundStyle(colors.ink.color)
        .tint(colors.accent.color)
        .onAppear { updateState() }
    }

    // MARK: 第一行 · 基础编辑

    private var basicFormattingRow: some View {
        HStack(spacing: 3) {
            fontMenu
            sizeMenu
            alignmentMenu
            verticalDivider
            formatButton("加粗", active: bold, action: { $0.toggleFont(.boldFontMask) }) {
                DesignGlyph.tbBold.icon(15)
            }
            formatButton("斜体", active: italic, action: { $0.toggleFont(.italicFontMask) }) {
                DesignGlyph.tbItalic.icon(15)
            }
            formatButton("下划线", active: underlined, action: { $0.toggleSelectionUnderline() }) {
                DesignGlyph.tbUnderline.icon(15)
            }
            formatButton("删除线", active: struckThrough, action: { editor in
                editor.updateSelectionFormatting { attributes in
                    attributes[.strikethroughStyle] = struckThrough ? nil : NSUnderlineStyle.single.rawValue
                }
            }) {
                DesignGlyph.tbStrike.icon(15)
            }
            colorMenu(.foreground)
            colorMenu(.background)
            verticalDivider
            Button {
                edit { $0.formatBrush?.pickUp(from: $0) }
            } label: {
                DesignGlyph.tbBrush.icon(15)
                    .foregroundStyle(canCopyFormat ? colors.ink.color : colors.ink3.color)
                    .frame(width: 29, height: 29)
                    .contentShape(Rectangle())
            }
            .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))))
            .disabled(!canCopyFormat)
            .help("格式刷")
            .accessibilityLabel("格式刷")

            verticalDivider
            aiToggle
            Spacer(minLength: 0)

            if showsChecklistAction {
                verticalDivider
                Button {
                    edit { editor in
                        let items = editor.selectedChecklistItems(in: range)
                        guard !items.isEmpty, let create = editor.createPlannerTasks else { return }
                        editor.hideSelectionToolbar()
                        create(items)
                    }
                } label: {
                    HStack(spacing: 5) {
                        SidebarGlyph.todo.icon(13.5)
                        Text("转待办")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(colors.ink2.color)
                    .padding(.horizontal, 9)
                    .frame(height: 27)
                    .background(colors.raised.color, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(colors.hairline.color, lineWidth: 1)
                            .allowsHitTesting(false)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: 7, style: .continuous))))
                .accessibilityLabel("转为待办任务")
            }
        }
        .padding(.horizontal, 9)
        .frame(height: Self.collapsedHeight)
        .background(colors.canvas.color)
    }

    private var fontMenu: some View {
        PrismMenuButton(edge: .bottom, entries: {
            var items: [PrismMenuEntry] = [
                .item(title: "跟随默认字体", designGlyph: .calReset) { edit { $0.setSelectionTypeface(nil) } },
                .divider
            ]
            items += EditorTypeface.allCases.map { face in
                .item(title: face.title, designGlyph: .tbFont, enabled: face.isInstalled) {
                    edit { $0.setSelectionTypeface(face) }
                }
            }
            return items
        }) {
            HStack(spacing: 3) {
                DesignGlyph.tbFont.icon(15)
                chevronDown
            }
            .foregroundStyle(colors.ink.color)
            .padding(.horizontal, 6)
            .frame(height: 29)
            .contentShape(Rectangle())
        }
        .fixedSize()
        .help("字体")
        .accessibilityLabel("字体")
    }

    private var sizeMenu: some View {
        PrismMenuButton(edge: .bottom, entries: {
            [12, 14, 16, 18, 20, 24, 28, 32, 36].map { points in
                .item(title: "\(points) 磅",
                      checked: size.map { Int($0.rounded()) == points } ?? false) {
                    edit { $0.setSelectionFontSize(CGFloat(points)) }
                }
            }
        }) {
            HStack(spacing: 3) {
                Text(size.map { "\(Int($0.rounded()))" } ?? "16")
                    .font(.system(size: 12.5, weight: .semibold))
                    .monospacedDigit()
                chevronDown
            }
            .foregroundStyle(colors.ink.color)
            .padding(.horizontal, 6)
            .frame(height: 29)
            .contentShape(Rectangle())
        }
        .fixedSize()
        .help("字号")
        .accessibilityLabel("字号")
    }

    private func alignGlyph(for option: ParagraphAlignment?) -> DesignGlyph {
        switch option {
        case .center: .tbAlignCenter
        case .right: .tbAlignRight
        default: .tbAlignLeft
        }
    }

    private var alignmentMenu: some View {
        PrismMenuButton(edge: .bottom, entries: {
            ParagraphAlignment.allCases.map { option in
                .item(title: option.title, designGlyph: alignGlyph(for: option), checked: alignment == option, enabled: canAlign) {
                    edit { $0.setSelectedParagraphAlignment(option) }
                }
            }
        }) {
            HStack(spacing: 3) {
                alignGlyph(for: alignment).icon(15)
                chevronDown
            }
            .foregroundStyle(canAlign ? colors.ink.color : colors.ink3.color)
            .padding(.horizontal, 6)
            .frame(height: 29)
            .contentShape(Rectangle())
        }
        .fixedSize()
        .accessibilityLabel("段落对齐")
        .help("段落对齐")
        .disabled(!canAlign)
    }

    private func colorMenu(_ target: TextColorTarget) -> some View {
        let isForeground = target == .foreground
        let title = isForeground ? "文字颜色" : "背景高亮"
        let selected = isForeground ? foreground : background
        let swatch = selected.map { Color(nsColor: $0.color(for: target)) }
        let palette = isForeground ? EditorColor.allCases.filter { $0 != .yellow } : EditorColor.allCases
        return PrismMenuButton(edge: .bottom, entries: {
            let reset = PrismMenuEntry.item(
                title: isForeground ? "默认文字颜色" : "无背景颜色",
                designGlyph: .closeX,
                checked: selected == nil
            ) {
                edit { $0.setSelectionColor(nil, target: target) }
            }
            return [reset] + palette.map { color in
                .item(title: isForeground ? color.title : "\(color.title)高亮",
                      swatch: color.color(for: target), checked: color == selected) {
                    edit { $0.setSelectionColor(color, target: target) }
                }
            }
        }) {
            HStack(spacing: 3) {
                if isForeground {
                    VStack(spacing: 1) {
                        DesignGlyph.tbColorA.icon(13)
                        Capsule()
                            .fill(swatch ?? colors.ink.color)
                            .frame(width: 12, height: 2.2)
                    }
                    .foregroundStyle(colors.ink.color)
                    .frame(width: 18, height: 18)
                } else {
                    VStack(spacing: 1) {
                        DesignGlyph.tbHighlight.icon(13)
                        Capsule()
                            .fill(swatch ?? Color(red: 0.96, green: 0.86, blue: 0.41))
                            .frame(width: 12, height: 2.8)
                    }
                    .foregroundStyle(colors.ink.color)
                    .frame(width: 18, height: 18)
                }
                chevronDown
            }
            .padding(.horizontal, 5)
            .frame(height: 29)
            .contentShape(Rectangle())
        }
        .fixedSize()
        .accessibilityLabel(title)
        .help(title)
    }

    // MARK: 第二行 · AI 快速功能（✦ 润色 / 续写 / 扩写 / 缩写 / 解释 / 分析 / 提问 | 追加指令）

    private var aiToggle: some View {
        let shape = RoundedRectangle(cornerRadius: 7.5, style: .continuous)
        return Button {
            showsAI.toggle()
            hoveredAI = nil
            resize(Self.collapsedHeight + (showsAI ? Self.aiRowHeight + 1 : 0))
        } label: {
            DesignGlyph.tbAI.icon(15)
                .foregroundStyle(showsAI ? colors.accentInk : colors.accent.color)
                .frame(width: 29, height: 29)
                .background(showsAI ? colors.accent.color : colors.accentSoft.color, in: shape)
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("AI 功能")
        .accessibilityValue(showsAI ? "已展开" : "已收起")
        .help(showsAI ? "收起 AI 功能" : "展开 AI 功能")
    }

    private var aiQuickRow: some View {
        HStack(spacing: 2) {
            ForEach(SelectionAIAction.allCases) { action in
                let isHovered = hoveredAI == action
                Button {
                    edit { $0.startSelectionAI(action, at: range, sendImmediately: false) }
                } label: {
                    Text(action.title)
                        .font(.system(size: 12, weight: isHovered ? .semibold : .medium))
                        .foregroundStyle(isHovered ? colors.ink.color : colors.ink2.color)
                        .padding(.horizontal, 7.5)
                        .frame(height: 26)
                        .background(isHovered ? colors.canvas.color : .clear,
                                    in: RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { inside in
                    if inside { hoveredAI = action }
                    else if hoveredAI == action { hoveredAI = nil }
                }
            }

            Spacer(minLength: 4)
            verticalDivider

            Button {
                edit { $0.startSelectionAI(.polish, at: range, sendImmediately: false) }
            } label: {
                HStack(spacing: 5) {
                    DesignGlyph.tbPrompt.icon(12.5)
                    Text("追加指令")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(colors.accent.color)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(colors.accentSoft.color, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: 7, style: .continuous))))
            .help("追加 AI 指令")
        }
        .padding(.horizontal, 9)
        .frame(height: Self.aiRowHeight)
        .background(colors.raised.color.opacity(0.85))
    }

    private var chevronDown: some View {
        DesignGlyph.chevronDown.icon(9.5)
            .foregroundStyle(colors.ink3.color)
    }

    private var verticalDivider: some View {
        Rectangle()
            .fill(colors.hairline.color)
            .frame(width: 1, height: 15)
            .padding(.horizontal, 3)
    }

    private func formatButton<Glyph: View>(_ title: String, active: Bool,
                                           action: @escaping (PageTextView) -> Void,
                                           @ViewBuilder glyph: () -> Glyph) -> some View {
        let shape = RoundedRectangle(cornerRadius: 7.5, style: .continuous)
        return Button { edit(action) } label: {
            glyph()
                .foregroundStyle(active ? colors.accent.color : colors.ink.color)
                .frame(width: 29, height: 29)
                .background(active ? colors.accentSoft.color : .clear, in: shape)
                .contentShape(shape)
        }
        .buttonStyle(SkinActionStyle(shape: AnyShape(shape)))
        .accessibilityLabel(title)
        .help(title)
    }

    private func edit(_ action: (PageTextView) -> Void) {
        guard let editor, let storage = editor.textStorage,
              NSMaxRange(range) <= storage.length, editor.selectedRange() == range else { return }
        action(editor)
        updateState()
    }

    private func updateState() {
        guard let editor, let storage = editor.textStorage, NSMaxRange(range) <= storage.length else { return }
        var sizes = Set<CGFloat>()
        var allBold = true
        var allItalic = true
        var allUnderlined = true
        var allStruckThrough: Bool?
        storage.enumerateAttributes(in: range) { attributes, _, _ in
            let font = attributes[.font] as? NSFont ?? .systemFont(ofSize: 16)
            sizes.insert(font.pointSize)
            let traits = NSFontManager.shared.traits(of: font)
            allBold = allBold && traits.contains(.boldFontMask)
            allItalic = allItalic && traits.contains(.italicFontMask)
            allUnderlined = allUnderlined && (attributes[.underlineStyle] as? Int ?? 0) != 0
            if attributes[.attachment] == nil {
                allStruckThrough = (allStruckThrough ?? true) && (attributes[.strikethroughStyle] as? Int ?? 0) != 0
            }
        }
        size = sizes.count == 1 ? sizes.first : nil
        bold = allBold
        italic = allItalic
        underlined = allUnderlined
        struckThrough = allStruckThrough == true
        foreground = selectedColor(.foreground, in: storage)
        background = selectedColor(.background, in: storage)
        let paragraphs = editor.alignableParagraphs(in: range)
        canAlign = !paragraphs.isEmpty
        alignment = editor.selectedParagraphAlignment(in: paragraphs)
        canCopyFormat = editor.formatBrush != nil && editor.selectedTextAttributes() != nil
    }

    private func selectedColor(_ target: TextColorTarget, in storage: NSTextStorage) -> EditorColor? {
        guard let raw = storage.attribute(target.paletteAttribute, at: range.location, effectiveRange: nil) as? String else { return nil }
        return EditorColor(rawValue: raw)
    }
}

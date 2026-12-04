import SwiftUI
import AppKit

struct CodeBlockView: View {
    let code: CodeBlock
    let focusOnMount: Bool
    let didFocus: () -> Void
    let updateText: (String) -> Void
    let updateLanguage: (String) -> Void
    let remove: () -> Void

    @ObservedObject private var skins = SkinStore.shared
    @State private var collapsed = false
    @State private var wraps = false
    @State private var height: CGFloat = 44
    @State private var copied = false
    @State private var hovered = false

    private static let languages = [
        ("", "Plain Text"), ("swift", "Swift"), ("python", "Python"), ("javascript", "JavaScript"),
        ("typescript", "TypeScript"), ("bash", "Shell"), ("sql", "SQL"), ("json", "JSON"),
        ("html", "HTML"), ("css", "CSS"), ("markdown", "Markdown"), ("yaml", "YAML"),
        ("java", "Java"), ("kotlin", "Kotlin"), ("c", "C"), ("cpp", "C++"), ("csharp", "C#"),
        ("go", "Go"), ("rust", "Rust"), ("ruby", "Ruby"), ("php", "PHP")
    ]

    private var languageTitle: String {
        Self.languages.first { $0.0 == code.language }?.1 ?? (code.language.isEmpty ? "Plain Text" : code.language)
    }

    private var collapsedPreview: String {
        code.text
            .components(separatedBy: .newlines)
            .first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty })?
            .trimmingCharacters(in: .whitespaces) ?? ""
    }

    var body: some View {
        let colors = skins.current.colors
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        VStack(spacing: 0) {
            headerBar(colors: colors)
            if !collapsed {
                colors.hairline.color.frame(height: 1)
                CodeTextEditor(text: code.text, wraps: wraps, colors: colors, focusOnMount: focusOnMount,
                               didFocus: didFocus, changed: updateText, measured: { height = $0 })
                    .frame(height: height)
                    .padding(.vertical, 6)
            }
        }
        .frame(maxWidth: .infinity)
        .background(colors.raised.color, in: shape)
        .clipShape(shape)
        .overlay { shape.strokeBorder(colors.hairline.color).allowsHitTesting(false) }
        .onHover { hovered = $0 }
    }

    private func headerBar(colors: SkinColors) -> some View {
        let copyGreen = SkinColor("#1E7E4C", "#6CE0A6").color
        let btnShape = AnyShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        return HStack(spacing: 4) {
            Button { collapsed.toggle() } label: {
                DesignGlyph.chevronDown.icon(13)
                    .rotationEffect(.degrees(collapsed ? -90 : 0))
                    .foregroundStyle(colors.ink3.color)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(SkinActionStyle(shape: btnShape))
            .accessibilityValue(collapsed ? "已折叠" : "已展开")
            .help(collapsed ? "展开代码块" : "折叠代码块")

            PrismMenuButton(edge: .bottom, entries: {
                Self.languages.map { choice in
                    .item(title: choice.1, checked: choice.0 == code.language) {
                        updateLanguage(choice.0)
                    }
                }
            }) {
                HStack(spacing: 4) {
                    Text(languageTitle)
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(colors.ink2.color)
                        .lineLimit(1)
                    DesignGlyph.chevronDown.icon(9.5)
                        .foregroundStyle(colors.ink3.color)
                }
                .padding(.horizontal, 7)
                .frame(height: 24)
                .contentShape(Rectangle())
            }
            .fixedSize()
            .accessibilityLabel("代码语言")
            .accessibilityValue(languageTitle)

            if collapsed && !collapsedPreview.isEmpty {
                Text(collapsedPreview)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(colors.ink3.color)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.leading, 4)
            }

            Spacer(minLength: 8)

            Button { wraps.toggle() } label: {
                DesignGlyph.cbWrap.icon(14)
                    .foregroundStyle(wraps ? colors.accent.color : colors.ink3.color)
                    .frame(width: 24, height: 24)
                    .background(wraps ? colors.accentSoft.color : .clear,
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(SkinActionStyle(shape: btnShape))
            .accessibilityLabel("自动换行")
            .accessibilityValue(wraps ? "已开启" : "已关闭")
            .help(wraps ? "关闭自动换行" : "自动换行")

            Button {
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.setString(code.text, forType: .string)
                copied = true
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(1500))
                    copied = false
                }
            } label: {
                HStack(spacing: 4) {
                    (copied ? DesignGlyph.check : DesignGlyph.wbCopy).icon(13.5)
                    if copied {
                        Text("已复制")
                            .font(.system(size: 11, weight: .medium))
                    }
                }
                .foregroundStyle(copied ? copyGreen : colors.ink3.color)
                .padding(.horizontal, copied ? 7 : 0)
                .frame(minWidth: 24)
                .frame(height: 24)
                .background(copied ? copyGreen.opacity(0.12) : .clear,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(SkinActionStyle(shape: btnShape))
            .accessibilityLabel("复制代码")
            .help("复制代码")

            PrismMenuButton(edge: .bottom, alignTrailing: true, entries: {
                [
                    .item(title: "删除代码块", designGlyph: .cmTrash, destructive: true, action: remove)
                ]
            }) {
                DesignGlyph.more.icon(14)
                    .foregroundStyle(colors.ink3.color)
                    .opacity(hovered ? 1 : 0.45)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("代码块更多操作")
            .help("更多")
        }
        .padding(.horizontal, 9)
        .frame(height: 36)
        .background(collapsed ? Color.clear : colors.ink.color.opacity(0.016))
        .prismContextMenu {
            [.item(title: "删除代码块", designGlyph: .cmTrash, destructive: true, action: remove)]
        }
    }
}

private struct CodeTextEditor: NSViewRepresentable {
    let text: String
    let wraps: Bool
    let colors: SkinColors
    let focusOnMount: Bool
    let didFocus: () -> Void
    let changed: (String) -> Void
    let measured: (CGFloat) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> CodeScrollView {
        let scroll = CodeScrollView()
        let editor = NSTextView(frame: .zero)
        editor.string = text
        editor.isRichText = false
        editor.importsGraphics = false
        editor.drawsBackground = false
        editor.allowsUndo = true
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isContinuousSpellCheckingEnabled = false
        editor.isAutomaticLinkDetectionEnabled = false
        editor.smartInsertDeleteEnabled = false
        editor.isVerticallyResizable = true
        editor.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        editor.textContainerInset = NSSize(width: 4, height: 5)
        editor.textContainer?.widthTracksTextView = true
        editor.setAccessibilityLabel("编辑代码")
        editor.delegate = context.coordinator

        scroll.documentView = editor
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        let ruler = CodeLineNumbers(scrollView: scroll, orientation: .verticalRuler)
        ruler.clientView = editor
        ruler.ruleThickness = 40
        ruler.setLines(text)
        scroll.verticalRulerView = ruler
        scroll.hasVerticalRuler = true
        scroll.rulersVisible = true
        scroll.measured = { [weak coordinator = context.coordinator] height in coordinator?.report(height) }
        return scroll
    }

    func updateNSView(_ scroll: CodeScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        guard let editor = scroll.documentView as? NSTextView else { return }
        if editor.string != text {
            editor.string = text
            (scroll.verticalRulerView as? CodeLineNumbers)?.setLines(text)
        }
        let font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        if editor.font != font { editor.font = font }
        let ink = colors.ink.nsColor()
        if editor.textColor != ink { editor.textColor = ink }
        editor.insertionPointColor = ink
        if let ruler = scroll.verticalRulerView as? CodeLineNumbers {
            ruler.ink = colors.ink3.nsColor()
            ruler.needsDisplay = true
        }
        scroll.setWrapping(wraps)
        scroll.needsLayout = true
        if focusOnMount && !coordinator.requestedFocus {
            coordinator.requestedFocus = true
            DispatchQueue.main.async { [weak editor] in
                guard let editor else { return }
                editor.window?.makeFirstResponder(editor)
            }
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: CodeTextEditor
        var requestedFocus = false
        private var lastHeight: CGFloat?

        init(_ parent: CodeTextEditor) { self.parent = parent }

        func textDidBeginEditing(_ notification: Notification) { parent.didFocus() }

        func textDidChange(_ notification: Notification) {
            guard let editor = notification.object as? NSTextView,
                  let scroll = editor.enclosingScrollView as? CodeScrollView else { return }
            (scroll.verticalRulerView as? CodeLineNumbers)?.setLines(editor.string)
            scroll.needsLayout = true
            parent.changed(editor.string)
        }

        func report(_ height: CGFloat) {
            guard lastHeight != height else { return }
            lastHeight = height
            DispatchQueue.main.async { [weak self] in
                guard let self, self.lastHeight == height else { return }
                self.parent.measured(height)
            }
        }
    }
}

private final class CodeScrollView: NSScrollView {
    var measured: ((CGFloat) -> Void)?
    private var wraps: Bool?

    func setWrapping(_ wraps: Bool) {
        guard self.wraps != wraps, let text = documentView as? NSTextView, let container = text.textContainer else { return }
        self.wraps = wraps
        hasHorizontalScroller = !wraps
        text.isHorizontallyResizable = !wraps
        text.autoresizingMask = wraps ? [.width] : []
        container.widthTracksTextView = wraps
        if wraps {
            text.setFrameSize(NSSize(width: max(1, contentSize.width), height: text.frame.height))
            contentView.scroll(to: NSPoint(x: 0, y: contentView.bounds.origin.y))
        } else {
            container.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        }
    }

    override func layout() {
        super.layout()
        guard let text = documentView as? NSTextView, let container = text.textContainer,
              let layout = text.layoutManager else { return }
        if wraps == true, abs(text.frame.width - contentSize.width) > 0.5 {
            text.setFrameSize(NSSize(width: contentSize.width, height: text.frame.height))
        }
        layout.ensureLayout(for: container)
        let used = layout.usedRect(for: container)
        let bottom = max(used.maxY, layout.extraLineFragmentRect.maxY)
        let textHeight = ceil(bottom + 2 * text.textContainerInset.height)
        let viewport = contentSize
        let width = wraps == true ? viewport.width : max(viewport.width, ceil(used.maxX + 2 * text.textContainerInset.width))
        let size = NSSize(width: max(1, width), height: max(viewport.height, textHeight))
        if text.frame.size != size { text.setFrameSize(size) }
        measured?(min(338, max(38, textHeight)))
        verticalRulerView?.needsDisplay = true
    }
}

private final class CodeLineNumbers: NSRulerView {
    var ink = NSColor.secondaryLabelColor
    private var indices: [Int: Int] = [0: 1]
    private var lastStart = 0
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        drawHashMarksAndLabels(in: dirtyRect)
    }

    func setLines(_ text: String) {
        var offset = 0
        indices = [:]
        for (index, line) in text.components(separatedBy: "\n").enumerated() {
            indices[offset] = index + 1
            lastStart = offset
            offset += line.utf16.count + 1
        }
        needsDisplay = true
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let text = clientView as? NSTextView, let scrollView,
              let layout = text.layoutManager, let container = text.textContainer else { return }
        let origin = text.textContainerOrigin
        let visible = scrollView.documentVisibleRect.offsetBy(dx: -origin.x, dy: -origin.y)
        let glyphs = layout.glyphRange(forBoundingRect: visible, in: container)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular), .foregroundColor: ink
        ]
        func draw(_ number: Int, in line: NSRect) {
            let point = convert(NSPoint(x: 0, y: origin.y + line.midY), from: text)
            let label = "\(number)" as NSString
            let size = label.size(withAttributes: attributes)
            label.draw(at: NSPoint(x: ruleThickness - size.width - 10, y: point.y - size.height / 2), withAttributes: attributes)
        }
        layout.enumerateLineFragments(forGlyphRange: glyphs) { line, _, _, range, _ in
            let character = layout.characterIndexForGlyph(at: range.location)
            if let number = self.indices[character] { draw(number, in: line) }
        }
        if lastStart == text.string.utf16.count, let number = indices[lastStart],
           !layout.extraLineFragmentRect.isEmpty {
            draw(number, in: layout.extraLineFragmentRect)
        }
    }
}

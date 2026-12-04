import SwiftUI

struct NoteTagsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @FocusState private var inputFocused: Bool
    @State private var draft = ""
    @State private var tags: [String]
    let title: String
    let existingTags: [String]
    let availableSize: CGSize?
    let close: (() -> Void)?
    let save: ([String]) -> Void

    init(note: Note, existingTags: [String] = [], availableSize: CGSize? = nil,
         close: (() -> Void)? = nil, save: @escaping ([String]) -> Void) {
        self.availableSize = availableSize
        self.close = close
        title = note.name
        _tags = State(initialValue: NoteTags.normalize(note.tags ?? []))
        self.existingTags = NoteTags.normalize(existingTags)
        self.save = save
    }

    var body: some View {
        let targetHeight: CGFloat = existingTags.isEmpty ? 260 : 348
        VStack(alignment: .leading, spacing: 0) {
            Text("编辑标签")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.colors.ink.color)
            Text(title)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.colors.ink3.color)
                .lineLimit(1)
                .padding(.top, 3)

            Group {
                if tags.isEmpty {
                    Text(existingTags.isEmpty
                         ? "添加标签后，可用全文搜索找到这篇笔记。"
                         : "尚未添加标签，可点选下方已有标签，或输入新标签。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.colors.ink3.color)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                } else {
                    ScrollView {
                        TagWrapLayout(spacing: 6, lineSpacing: 6) {
                            ForEach(tags, id: \.self) { tag in
                                HStack(spacing: 4) {
                                    Text(tag)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(Theme.colors.accent.color)
                                        .lineLimit(1)
                                    Button {
                                        tags.removeAll { NoteTags.key($0) == NoteTags.key(tag) }
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 8.5, weight: .semibold))
                                            .foregroundStyle(Theme.colors.accent.color.opacity(0.8))
                                            .frame(width: 16, height: 16)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: SkinMetrics.Radius.xs, style: .continuous))))
                                    .accessibilityLabel("移除标签 \(tag)")
                                    .help("移除标签")
                                }
                                .padding(.leading, 8)
                                .padding(.trailing, 3)
                                .padding(.vertical, 3)
                                .background(Theme.colors.accentSoft.color, in: RoundedRectangle(cornerRadius: SkinMetrics.Radius.xs, style: .continuous))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 24, maxHeight: 60, alignment: .topLeading)
            .padding(.top, 12)

            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "tag")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.colors.ink3.color)
                    TextField("添加标签", text: $draft,
                              prompt: Text("添加标签").foregroundStyle(Theme.colors.ink3.color))
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.colors.ink.color)
                        .focused($inputFocused)
                        .onSubmit(add)
                }
                .padding(.horizontal, 9)
                .frame(height: 32)
                .background(Theme.colors.raised.color, in: RoundedRectangle(cornerRadius: 8))
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(inputFocused ? Theme.colors.accent.color.opacity(0.55)
                                                   : Theme.colors.hairline.color, lineWidth: 1)
                        .allowsHitTesting(false)
                }
                Button(action: add) {
                    Text("添加")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(draftTag.isEmpty ? Theme.colors.ink3.color : Theme.colors.accent.color)
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .contentShape(RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous))
                }
                .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous))))
                .disabled(draftTag.isEmpty)
                .accessibilityIdentifier("tags-add-button")
            }
            .padding(.top, 10)

            if !existingTags.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("已有标签")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Theme.colors.ink3.color)

                    Group {
                        if filteredExistingTags.isEmpty {
                            Text("无匹配的已有标签，按回车或点「添加」创建")
                                .font(.system(size: 11.5))
                                .foregroundStyle(Theme.colors.ink3.color)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        } else {
                            ScrollView {
                                TagWrapLayout(spacing: 6, lineSpacing: 6) {
                                    ForEach(filteredExistingTags, id: \.self) { tag in
                                        let selected = containsTag(tag)
                                        let chipShape = RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        Button {
                                            toggleExistingTag(tag)
                                        } label: {
                                            HStack(spacing: 4) {
                                                Image(systemName: selected ? "checkmark" : "plus")
                                                    .font(.system(size: 8.5, weight: .semibold))
                                                Text(tag)
                                                    .font(.system(size: 11.5, weight: selected ? .medium : .regular))
                                                    .lineLimit(1)
                                            }
                                            .foregroundStyle(selected ? Theme.colors.accent.color : Theme.colors.ink2.color)
                                            .padding(.horizontal, 8)
                                            .frame(height: 24)
                                            .background(selected ? Theme.colors.accentSoft.color : Theme.colors.raised.color,
                                                        in: chipShape)
                                            .overlay {
                                                chipShape
                                                    .strokeBorder(selected ? Theme.colors.accent.color.opacity(0.32)
                                                                           : Theme.colors.hairline.color, lineWidth: 1)
                                                    .allowsHitTesting(false)
                                            }
                                            .contentShape(chipShape)
                                        }
                                        .buttonStyle(SkinActionStyle(shape: AnyShape(chipShape)))
                                        .accessibilityIdentifier("existing-tag-\(tag)")
                                        .accessibilityLabel(selected ? "已添加标签 \(tag)，点击移除" : "添加已有标签 \(tag)")
                                        .help(selected ? "点击移除标签「\(tag)」" : "点击添加标签「\(tag)」")
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 30, maxHeight: 88, alignment: .topLeading)
                }
                .padding(.top, 12)
            }

            Spacer(minLength: 0)

            HStack(spacing: 10) {
                Spacer(minLength: 0)
                Button(action: closeEditor) {
                    Text("取消")
                        .frame(minWidth: 36)
                }
                .buttonStyle(PrismButtonStyle(prominent: false, height: 30, horizontalPadding: 16, fontSize: 12.5))
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("tags-cancel-button")
                Button {
                    add()
                    save(tags)
                    closeEditor()
                } label: {
                    Text("保存")
                        .frame(minWidth: 36)
                }
                .buttonStyle(PrismButtonStyle(prominent: true, height: 30, horizontalPadding: 16, fontSize: 12.5))
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("tags-save-button")
            }
            .padding(.top, 14)
        }
        .defaultFocus($inputFocused, true)
        .tint(Theme.colors.accent.color)
        .padding(20)
        .frame(width: min(430, availableSize?.width ?? 430),
               height: min(targetHeight, availableSize?.height ?? targetHeight))
        .workspaceModalSurface()
        .onAppear { inputFocused = true }
        .onExitCommand(perform: closeEditor)
    }

    private func closeEditor() {
        if let close { close() } else { dismiss() }
    }

    private var draftTag: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var filteredExistingTags: [String] {
        let query = NoteTags.key(draftTag)
        guard !query.isEmpty else { return existingTags }
        return existingTags.filter { NoteTags.key($0).contains(query) }
    }

    private func containsTag(_ tag: String) -> Bool {
        let target = NoteTags.key(tag)
        return tags.contains { NoteTags.key($0) == target }
    }

    private func toggleExistingTag(_ tag: String) {
        let target = NoteTags.key(tag)
        if containsTag(tag) {
            tags.removeAll { NoteTags.key($0) == target }
        } else {
            tags = NoteTags.normalize(tags + [tag])
            if !draftTag.isEmpty { draft = "" }
        }
    }

    private func add() {
        let candidate = draftTag
        guard !candidate.isEmpty else { return }
        let resolved = existingTags.first { NoteTags.key($0) == NoteTags.key(candidate) } ?? candidate
        tags = NoteTags.normalize(tags + [resolved])
        draft = ""
    }
}

/// 标签 chips 的自动换行布局。
struct TagWrapLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = measure(subview, maxWidth: maxWidth)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: proposal.width ?? max(0, x - spacing), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = measure(subview, maxWidth: bounds.width)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
    private func measure(_ subview: LayoutSubview, maxWidth: CGFloat) -> CGSize {
        let ideal = subview.sizeThatFits(.unspecified)
        guard ideal.width > maxWidth else { return ideal }
        let constrained = subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
        return CGSize(width: min(maxWidth, constrained.width), height: constrained.height)
    }
}

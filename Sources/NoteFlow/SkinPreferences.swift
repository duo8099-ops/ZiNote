import SwiftUI
import AppKit

struct SkinPreferences: View {
    @ObservedObject private var store = SkinStore.shared
    @AppStorage(NoteFlowIcon.storageKey) private var appIcon = NoteFlowIcon.cobalt
    @State private var hoveredSkinID: String?
    @State private var hoveredIcon: NoteFlowIcon?

    private let tileColumns = [
        GridItem(.fixed(120), spacing: 12),
        GridItem(.fixed(120), spacing: 12),
        GridItem(.fixed(120), spacing: 12)
    ]

    var body: some View {
        let colors = store.current.colors
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 10) {
                Text("界面配色")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(colors.ink3.color)
                LazyVGrid(columns: tileColumns, alignment: .leading, spacing: 12) {
                    ForEach(store.skins) { skin in
                        card(skin, selected: store.current.id == skin.id)
                    }
                }
            }

            iconPicker

            if !store.errors.isEmpty {
                DisclosureGroup("\(store.errors.count) 个皮肤文件无法读取") {
                    ForEach(Array(store.errors.enumerated()), id: \.offset) { _, error in
                        Text(error)
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(colors.ink2.color)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tint(colors.accent.color)
    }

    private var iconPicker: some View {
        let colors = store.current.colors
        return VStack(alignment: .leading, spacing: 10) {
            Text("应用图标")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(colors.ink3.color)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: tileColumns, alignment: .leading, spacing: 12) {
                ForEach(NoteFlowIcon.allCases) { choice in
                    iconOption(choice)
                }
            }
        }
    }

    private func iconOption(_ choice: NoteFlowIcon) -> some View {
        let selected = appIcon == choice
        let hovered = hoveredIcon == choice
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        let colors = store.current.colors
        return Button {
            selectIcon(choice)
        } label: {
            VStack(spacing: 9) {
                Image(nsImage: NoteFlowIdentity.image(for: choice))
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityHidden(true)
                Text(choice.title)
                    .font(.system(size: 12, weight: selected ? .semibold : .medium))
                    .foregroundStyle(selected ? colors.ink.color : colors.ink2.color)
            }
            .frame(width: 120)
            .padding(.top, 14)
            .padding(.bottom, 11)
            .background(selected ? colors.canvas.color : colors.raised.color, in: shape)
            .overlay {
                shape.strokeBorder(selected ? colors.accent.color : (hovered ? colors.separatorStrong.color : colors.hairline.color),
                                   lineWidth: 1.5)
            }
            .shadow(color: selected ? colors.accent.color.opacity(0.18) : .clear, radius: 4, y: 0)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { hoveredIcon = choice }
            else if hoveredIcon == choice { hoveredIcon = nil }
        }
        .accessibilityLabel("\(choice.title)图标")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func selectIcon(_ choice: NoteFlowIcon) {
        appIcon = choice
        NoteFlowIdentity.apply(choice)
    }

    private func card(_ skin: Skin, selected: Bool) -> some View {
        let colors = store.current.colors
        let hovered = hoveredSkinID == skin.id
        let cardShape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        return Button {
            store.select(skin.id)
            selectIcon(NoteFlowIcon(forSkinID: skin.id))
        } label: {
            VStack(spacing: 9) {
                preview(skin)
                    .frame(width: 98, height: 48)
                Text(skin.name)
                    .font(.system(size: 12, weight: selected ? .semibold : .medium))
                    .foregroundStyle(selected ? colors.ink.color : colors.ink2.color)
                    .lineLimit(1)
            }
            .frame(width: 120)
            .padding(.top, 14)
            .padding(.bottom, 11)
            .background(selected ? colors.canvas.color : colors.raised.color, in: cardShape)
            .overlay {
                cardShape.strokeBorder(selected ? colors.accent.color : (hovered ? colors.separatorStrong.color : colors.hairline.color),
                                       lineWidth: 1.5)
            }
            .shadow(color: selected ? colors.accent.color.opacity(0.18) : .clear, radius: 4, y: 0)
            .contentShape(cardShape)
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { hoveredSkinID = skin.id }
            else if hoveredSkinID == skin.id { hoveredSkinID = nil }
        }
        .accessibilityLabel(skin.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func preview(_ skin: Skin) -> some View {
        let colors = skin.colors
        let previewShape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 3.5) {
                Capsule().fill(colors.ink3.color.opacity(0.4)).frame(width: 18, height: 2)
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(colors.canvas.color)
                    .frame(width: 22, height: 7)
                    .overlay(alignment: .leading) {
                        HStack(spacing: 2) {
                            RoundedRectangle(cornerRadius: 1).fill(colors.accent.color).frame(width: 3, height: 3)
                            Capsule().fill(colors.ink.color.opacity(0.65)).frame(width: 11, height: 2)
                        }
                        .padding(.leading, 2.5)
                    }
                Capsule().fill(colors.ink3.color.opacity(0.3)).frame(width: 15, height: 2)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 6)
            .frame(width: 32)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .background(colors.sidebar.color)

            VStack(alignment: .leading, spacing: 4) {
                Capsule().fill(colors.ink.color).frame(width: 26, height: 3.5)
                Capsule().fill(colors.ink3.color.opacity(0.32)).frame(width: 44, height: 2)
                Capsule().fill(colors.ink3.color.opacity(0.24)).frame(width: 34, height: 2)
                Spacer(minLength: 0)
                Capsule().fill(colors.accent.color).frame(width: 18, height: 4.5)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(colors.canvas.color)
        }
        .clipShape(previewShape)
        .overlay {
            previewShape.strokeBorder(colors.hairline.color, lineWidth: 1)
        }
        .accessibilityHidden(true)
    }
}

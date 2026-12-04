import AppKit

@MainActor extension PageTextView {
    @discardableResult func applySkin(_ skin: Skin) -> Bool {
        guard appliedSkin?.id != skin.id, let storage = textStorage else { return false }
        let prior = appliedSkin
        let face = typeface ?? .system
        let oldTypingAttributes = typingAttributes
        appliedSkin = skin
        insertionPointColor = skin.colors.ink.nsColor()
        let entire = NSRange(location: 0, length: storage.length)
        var changes: [(NSRange, [NSAttributedString.Key: Any])] = []
        storage.enumerateAttributes(in: entire) { attributes, range, _ in
            guard attributes[.attachment] == nil else { return }
            changes.append((range, Self.skinAttributes(attributes, from: prior, to: skin, face: face)))
        }
        storage.beginEditing()
        for (range, styled) in changes { storage.setAttributes(styled, range: range) }
        storage.endEditing()
        typingAttributes = Self.skinAttributes(oldTypingAttributes, from: prior, to: skin, face: face)
        hideSelectionToolbar()
        (layoutManager as? EditorLayoutManager)?.refreshQuotes()
        contentVersion &+= 1
        needsDisplay = true
        DispatchQueue.main.async { [weak self] in
            self?.reportHeadingLayout()
        }
        return true
    }

    static func styledCopy(_ original: NSAttributedString, skin: Skin, face: EditorTypeface) -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: original)
        face.apply(to: result)
        original.enumerateAttributes(in: NSRange(location: 0, length: original.length)) { attributes, range, _ in
            guard attributes[.attachment] == nil else { return }
            result.setAttributes(skinAttributes(result.attributes(at: range.location, effectiveRange: nil),
                                                from: nil, to: skin, face: face), range: range)
        }
        return result
    }

    private static func skinAttributes(_ original: [NSAttributedString.Key: Any], from prior: Skin?,
                                       to skin: Skin, face: EditorTypeface) -> [NSAttributedString.Key: Any] {
        var attributes = original
        let level = PageHeading.level(for: original) ?? 0
        if let paragraph = (original[.paragraphStyle] as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle,
           paragraph.lineSpacing == 4 || paragraph.paragraphSpacing == 10 || paragraph.paragraphSpacing == 14
            || (1...3).contains(level) {
            paragraph.lineSpacing = skin.type.lineSpacing
            paragraph.paragraphSpacing = 10
            if (1...3).contains(level) { paragraph.headerLevel = level }
            attributes[.paragraphStyle] = paragraph
        }
        if original[.explicitEditorTypeface] == nil, let font = original[.font] as? NSFont {
            let legacy: CGFloat = switch level {
            case 1: 30
            case 2: 24
            case 3: 19
            default: font.isFixedPitch ? 15 : 16
            }
            let candidates = prior.map { [$0.type] } ?? [Skin.sharedType, skin.type]
            let matches = candidates.contains { type in
                font.pointSize == ((1...3).contains(level) ? type.headingSize(level) : type.body)
            }
            let matchesPrevious = prior == nil && previousHeadingSizes[level]?.contains(font.pointSize) == true
            if matches || matchesPrevious || font.pointSize == legacy {
                let manager = NSFontManager.shared
                let traits = manager.traits(of: font)
                let isHeading = (1...3).contains(level)
                let size = isHeading ? skin.type.headingSize(level) : skin.type.body
                let resized: NSFont
                if isHeading && !font.isFixedPitch {
                    resized = face.font(size: size, weight: skin.type.headingWeight.fontWeight)
                } else {
                    resized = manager.convert(font, toSize: size)
                }
                attributes[.font] = traits.contains(.italicFontMask) ? manager.convert(resized, toHaveTrait: .italicFontMask) : resized
            }
        }
        for target in [TextColorTarget.foreground, .background] {
            if let raw = original[target.paletteAttribute] as? String, let slot = EditorColor(rawValue: raw) {
                target.apply(slot, to: &attributes)
            }
        }
        if original[TextColorTarget.foreground.paletteAttribute] == nil {
            let foreground = original[.foregroundColor] as? NSColor
            if foreground == nil || foreground == .textColor || foreground == .labelColor
                || foreground.map(isNeutralText) == true {
                attributes[.foregroundColor] = skin.colors.ink.nsColor()
            }
        }
        return attributes
    }

    // Recognize heading sizes written by older built-in skins when reopening a rich-text snapshot.
    private static let previousHeadingSizes: [Int: Set<CGFloat>] = [
        1: [19, 22, 26],
        2: [16, 17, 18, 20],
        3: [15, 15.5, 16.5, 17]
    ]

    private static func isNeutralText(_ color: NSColor) -> Bool {
        guard let rgb = color.usingColorSpace(.sRGB), rgb.alphaComponent == 1 else { return false }
        let components = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent]
        return (components.max() ?? 0) - (components.min() ?? 0) < 0.05
            && ((components.max() ?? 0) < 0.18 || (components.min() ?? 0) > 0.83)
    }
}

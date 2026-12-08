import AppKit

final class EditorLayoutManager: NSLayoutManager, NSLayoutManagerDelegate {
    private(set) var foldedRanges: [NSRange] = []

    override func processEditing(for storage: NSTextStorage, edited mask: NSTextStorageEditActions,
                                 range edited: NSRange, changeInLength delta: Int, invalidatedRange invalidated: NSRange) {
        // A changed cell can move every following row. Invalidate the complete
        // table so partially visible rows are redrawn with the same geometry.
        let affected = tableLayoutRange(in: storage, around: invalidated)
        super.processEditing(for: storage, edited: mask, range: edited,
                             changeInLength: delta, invalidatedRange: affected)
        if affected != invalidated { invalidateDisplay(forCharacterRange: affected) }
    }

    private func tableLayoutRange(in storage: NSTextStorage, around range: NSRange) -> NSRange {
        guard storage.length > 0, range.location <= storage.length, NSMaxRange(range) <= storage.length else { return range }
        let string = storage.string as NSString
        func table(at location: Int) -> NSTextTable? {
            let style = storage.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle
            return (style?.textBlocks.first as? NSTextTableBlock)?.table
        }
        var lower = range.location
        var upper = NSMaxRange(range)
        if lower < storage.length, let first = table(at: lower) {
            lower = string.paragraphRange(for: NSRange(location: lower, length: 0)).location
            while lower > 0, table(at: lower - 1) === first {
                lower = string.paragraphRange(for: NSRange(location: lower - 1, length: 0)).location
            }
        }
        let last = min(max(0, upper - 1), storage.length - 1)
        if let lastTable = table(at: last) {
            upper = NSMaxRange(string.paragraphRange(for: NSRange(location: last, length: 0)))
            while upper < storage.length, table(at: upper) === lastTable {
                upper = NSMaxRange(string.paragraphRange(for: NSRange(location: upper, length: 0)))
            }
        }
        return NSRange(location: lower, length: upper - lower)
    }

    @discardableResult
    func applyHeadingFolds(_ ranges: [NSRange]) -> Bool {
        guard foldedRanges != ranges, let textStorage else { return false }
        foldedRanges = ranges
        updateLayoutDelegate()
        let full = NSRange(location: 0, length: textStorage.length)
        invalidateGlyphs(forCharacterRange: full, changeInLength: 0, actualCharacterRange: nil)
        invalidateLayout(forCharacterRange: full, actualCharacterRange: nil)
        return true
    }

    func layoutManager(_ layoutManager: NSLayoutManager, shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
                       properties: UnsafePointer<NSLayoutManager.GlyphProperty>, characterIndexes: UnsafePointer<Int>,
                       font: NSFont, forGlyphRange glyphRange: NSRange) -> Int {
        guard !foldedRanges.isEmpty else { return 0 }
        var adjusted = Array(UnsafeBufferPointer(start: properties, count: glyphRange.length))
        var changed = false
        for index in adjusted.indices {
            let character = characterIndexes[index]
            guard let fold = foldedRanges.first(where: { NSLocationInRange(character, $0) }) else { continue }
            // Retain the paragraph separator immediately before a visible heading.
            if character == NSMaxRange(fold) - 1, NSMaxRange(fold) < (textStorage?.length ?? 0),
               adjusted[index].contains(.controlCharacter) {
                continue
            }
            adjusted[index] = .null
            changed = true
        }
        guard changed else { return 0 }
        adjusted.withUnsafeBufferPointer {
            layoutManager.setGlyphs(glyphs, properties: $0.baseAddress!, characterIndexes: characterIndexes,
                                    font: font, forGlyphRange: glyphRange)
        }
        return glyphRange.length
    }

    func layoutManager(_ layoutManager: NSLayoutManager, shouldSetLineFragmentRect lineFragmentRect: UnsafeMutablePointer<NSRect>,
                       lineFragmentUsedRect: UnsafeMutablePointer<NSRect>, baselineOffset: UnsafeMutablePointer<CGFloat>,
                       in textContainer: NSTextContainer, forGlyphRange glyphRange: NSRange) -> Bool {
        guard glyphRange.length > 0, !foldedRanges.isEmpty else { return false }
        let first = layoutManager.characterIndexForGlyph(at: glyphRange.location)
        let last = layoutManager.characterIndexForGlyph(at: NSMaxRange(glyphRange) - 1)
        guard foldedRanges.contains(where: { NSLocationInRange(first, $0) && NSLocationInRange(last, $0) }) else { return false }
        lineFragmentRect.pointee.size.height = 0
        lineFragmentUsedRect.pointee.size.height = 0
        baselineOffset.pointee = 0
        return true
    }

    func hidesCharacter(at index: Int) -> Bool {
        foldedRanges.contains { NSLocationInRange(index, $0) }
    }

    func intersectsFold(_ range: NSRange) -> Bool {
        range.length == 0 ? hidesCharacter(at: range.location)
            : foldedRanges.contains { NSIntersectionRange($0, range).length > 0 }
    }

    private func updateLayoutDelegate() {
        delegate = foldedRanges.isEmpty && callouts.isEmpty && dividerReplies.isEmpty
            && quotedReplies.isEmpty && highlightReplies.isEmpty && !hasPageLinks ? nil : self
    }

    func layoutManager(_ layoutManager: NSLayoutManager, paragraphSpacingBeforeGlyphAt glyphIndex: Int,
                       withProposedLineFragmentRect rect: NSRect) -> CGFloat {
        let character = characterIndexForGlyph(at: glyphIndex)
        let spacing = paragraphStyle(at: character).paragraphSpacingBefore
        guard !hidesCharacter(at: character) else { return spacing }
        if dividerReplies.contains(where: { $0.location == character }) {
            return spacing + Self.replyDividerSpacingBefore
        }
        if quotedReplies.contains(where: { $0.location == character })
            || highlightReplies.contains(where: { $0.location == character }) {
            return spacing + Self.replyCardSpacingBefore
        }
        let startsCallout = callouts.contains { $0.location == character }
        return startsCallout ? spacing + Self.calloutSpacingBefore : spacing
    }

    func layoutManager(_ layoutManager: NSLayoutManager, paragraphSpacingAfterGlyphAt glyphIndex: Int,
                       withProposedLineFragmentRect rect: NSRect) -> CGFloat {
        let character = characterIndexForGlyph(at: glyphIndex)
        let spacing = paragraphStyle(at: character).paragraphSpacing
        guard !hidesCharacter(at: character) else { return spacing }
        if dividerReplies.contains(where: { NSMaxRange($0) == character || NSMaxRange($0) == character + 1 }) {
            return spacing + Self.replyDividerSpacingAfter
        }
        if quotedReplies.contains(where: { NSMaxRange($0) == character || NSMaxRange($0) == character + 1 })
            || highlightReplies.contains(where: { NSMaxRange($0) == character || NSMaxRange($0) == character + 1 }) {
            return spacing + Self.replyCardSpacingAfter
        }
        let endsCallout = callouts.contains { NSMaxRange($0) == character + 1 }
        return endsCallout ? spacing + Self.calloutSpacingAfter : spacing
    }

    private func paragraphStyle(at character: Int) -> NSParagraphStyle {
        guard let textStorage, character < textStorage.length else { return .default }
        return textStorage.attribute(.paragraphStyle, at: character, effectiveRange: nil) as? NSParagraphStyle ?? .default
    }

    static let highlightColor = NSColor(srgbRed: 1, green: 0.76, blue: 0.16, alpha: 0.36)
    private static let calloutFrameInset: CGFloat = 4
    private static let calloutTextPadding: CGFloat = 16
    private static let calloutVerticalInset: CGFloat = 5
    // Account for the space already included below the baseline in the line fragment.
    private static let calloutTopPadding: CGFloat = 7 + calloutVerticalInset
    private static let calloutBottomPadding: CGFloat = 2 + calloutVerticalInset
    // Reserve the same additional space in layout to preserve the gap outside the frame.
    private static let calloutSpacingBefore: CGFloat = 6 + calloutVerticalInset
    private static let calloutSpacingAfter: CGFloat = 7 + calloutVerticalInset
    private static let replyDividerTopPadding: CGFloat = 12
    private static let replyDividerBottomPadding: CGFloat = 8
    private static let replyDividerSpacingBefore: CGFloat = 16
    private static let replyDividerSpacingAfter: CGFloat = 16
    private static let replyCardTextPadding: CGFloat = 18
    private static let replyCardTrailingPadding: CGFloat = 16
    private static let replyCardTopPadding: CGFloat = 12
    private static let replyCardBottomPadding: CGFloat = 4
    private static let replyCardSpacingBefore: CGFloat = 14
    private static let replyCardSpacingAfter: CGFloat = 14
    private static let providerBadgeHorizontalInset: CGFloat = 7
    private var quotes: [NSRange] = []
    private var callouts: [NSRange] = []
    private var dividerReplies: [NSRange] = []
    private var quotedReplies: [NSRange] = []
    private var highlightReplies: [NSRange] = []
    private var hasPageLinks = false
    static func isHighlight(_ color: NSColor) -> Bool {
        if color == highlightColor { return true }
        guard let rgb = color.usingColorSpace(.sRGB) else { return false }
        // Recognize the original yellow highlight in existing notes.
        return abs(rgb.alphaComponent - 0.36) < 0.02 && rgb.redComponent > 0.9
            && rgb.greenComponent > 0.56 && rgb.blueComponent < 0.27
    }

    func refreshQuotes() {
        guard let textStorage else { return }
        let full = NSRange(location: 0, length: textStorage.length)
        var foundPageLink = false
        textStorage.enumerateAttribute(.link, in: full) { value, _, stop in
            if PageLink.destination(value) != nil {
                foundPageLink = true
                stop.pointee = true
            }
        }
        if hasPageLinks != foundPageLink {
            hasPageLinks = foundPageLink
            updateLayoutDelegate()
        }
        removeTemporaryAttribute(.foregroundColor, forCharacterRange: full)
        var dividerReplies: [NSRange] = []
        var quotedReplies: [NSRange] = []
        var highlightReplies: [NSRange] = []
        textStorage.enumerateAttribute(AssistantReplyFormat.attribute, in: full) { value, range, _ in
            switch (value as? String).flatMap(AssistantReplyFormat.init(rawValue:)) {
            case .quote: Self.append(range, to: &quotedReplies)
            case .dividers: Self.append(range, to: &dividerReplies)
            case .highlight: Self.append(range, to: &highlightReplies)
            default: break
            }
        }
        quotes.removeAll(keepingCapacity: true)
        var callouts: [NSRange] = []
        let source = textStorage.string as NSString
        var prefixes: [NSRange] = []
        var styles: [(NSRange, NSParagraphStyle)] = []
        source.enumerateSubstrings(in: full, options: .byParagraphs) { paragraph, start, enclosing, _ in
            guard let paragraph else { return }
            let isQuote = paragraph.hasPrefix(Block.quote.prefix)
            let isCallout = paragraph.hasPrefix(PageTextView.calloutPrefix)
            if isQuote || isCallout {
                let prefixValue = isQuote ? Block.quote.prefix : PageTextView.calloutPrefix
                let prefix = NSRange(location: start.location, length: (prefixValue as NSString).length)
                prefixes.append(prefix)
                if isQuote {
                    Self.append(enclosing, to: &self.quotes)
                } else {
                    Self.append(enclosing, to: &callouts)
                }
                let prefixText = textStorage.attributedSubstring(from: prefix)
                let prefixWidth = ceil(prefixText.size().width)
                let calloutInset = Self.calloutFrameInset + Self.calloutTextPadding
                let initial = isCallout ? max(0, calloutInset - prefixWidth) : 0
                let indent = initial + prefixWidth
                let current = textStorage.attribute(.paragraphStyle, at: start.location, effectiveRange: nil) as? NSParagraphStyle
                if current?.headIndent != indent || current?.firstLineHeadIndent != initial ||
                    (isCallout && current?.tailIndent != -calloutInset) {
                    let style = current?.mutableCopy() as? NSMutableParagraphStyle ?? NSMutableParagraphStyle()
                    style.headIndent = indent
                    style.firstLineHeadIndent = initial
                    if isCallout { style.tailIndent = -calloutInset }
                    styles.append((enclosing, style))
                }
                return
            }

            // 为卡片式 AI 问答块（引用 / 高亮）统一补齐内边距，并收紧问题与模型徽章的间距。
            let inReplyCard = quotedReplies.contains { NSLocationInRange(start.location, $0) }
                || highlightReplies.contains { NSLocationInRange(start.location, $0) }
            guard inReplyCard, start.location < textStorage.length else { return }
            let current = textStorage.attribute(.paragraphStyle, at: start.location, effectiveRange: nil) as? NSParagraphStyle
            guard current?.textBlocks.isEmpty ?? true else { return }
            let isProvider = (textStorage.attribute(AssistantBox.attribute, at: start.location, effectiveRange: nil) as? String)
                == AssistantBox.provider.rawValue
            let nextStart = NSMaxRange(enclosing)
            let followedByProvider = nextStart < textStorage.length
                && (textStorage.attribute(AssistantBox.attribute, at: nextStart, effectiveRange: nil) as? String)
                == AssistantBox.provider.rawValue

            let targetFirst = isProvider
                ? Self.replyCardTextPadding + Self.providerBadgeHorizontalInset
                : max(current?.firstLineHeadIndent ?? 0, Self.replyCardTextPadding)
            let targetHead = isProvider
                ? Self.replyCardTextPadding + Self.providerBadgeHorizontalInset
                : max(current?.headIndent ?? 0, Self.replyCardTextPadding)
            let targetTail = (current?.tailIndent ?? 0) == 0 ? -Self.replyCardTrailingPadding : (current?.tailIndent ?? -Self.replyCardTrailingPadding)
            let targetBefore = isProvider ? 1 : (current?.paragraphSpacingBefore ?? 0)
            let targetAfter: CGFloat = isProvider ? 6 : (followedByProvider ? 4 : (current?.paragraphSpacing ?? 10))

            if current?.firstLineHeadIndent != targetFirst || current?.headIndent != targetHead
                || current?.tailIndent != targetTail || current?.paragraphSpacingBefore != targetBefore
                || current?.paragraphSpacing != targetAfter {
                let style = current?.mutableCopy() as? NSMutableParagraphStyle ?? NSMutableParagraphStyle()
                style.firstLineHeadIndent = targetFirst
                style.headIndent = targetHead
                style.tailIndent = targetTail
                style.paragraphSpacingBefore = targetBefore
                style.paragraphSpacing = targetAfter
                styles.append((enclosing, style))
            }
        }
        if self.callouts != callouts || self.dividerReplies != dividerReplies
            || self.quotedReplies != quotedReplies || self.highlightReplies != highlightReplies {
            self.callouts = callouts
            self.dividerReplies = dividerReplies
            self.quotedReplies = quotedReplies
            self.highlightReplies = highlightReplies
            updateLayoutDelegate()
            invalidateLayout(forCharacterRange: full, actualCharacterRange: nil)
        }
        if !styles.isEmpty {
            textStorage.beginEditing()
            for (range, style) in styles { textStorage.addAttribute(.paragraphStyle, value: style, range: range) }
            textStorage.endEditing()
        }
        for quote in quotes {
            addTemporaryAttribute(.foregroundColor, value: Theme.colors.ink2.nsColor(), forCharacterRange: quote)
        }
        for prefix in prefixes {
            addTemporaryAttribute(.foregroundColor, value: NSColor.clear, forCharacterRange: prefix)
        }
    }

    private static func append(_ range: NSRange, to regions: inout [NSRange]) {
        if let last = regions.last, NSMaxRange(last) == range.location {
            regions[regions.count - 1] = NSUnionRange(last, range)
        } else {
            regions.append(range)
        }
    }

    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        drawAssistantReplies(in: glyphsToShow, origin: origin)
        drawAssistantBoxes(in: glyphsToShow, origin: origin)
        drawCallouts(in: glyphsToShow, origin: origin)
        drawQuoteBars(in: glyphsToShow, origin: origin)
        drawPageLinks(in: glyphsToShow, origin: origin)
        super.drawBackground(forGlyphRange: includingTableRowEdges(glyphsToShow), at: origin)
    }

    override func drawGlyphs(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        let visible = includingTableRowEdges(glyphsToShow)
        guard visible.length > 0, let storage = textStorage, let container = textContainers.first else {
            super.drawGlyphs(forGlyphRange: visible, at: origin)
            return
        }
        // Marked text may shift the later paragraphs before textDidChange is delivered.
        // Resolve marker positions from the same text storage as the glyphs being drawn.
        let source = storage.string as NSString
        let characters = characterRange(forGlyphRange: visible, actualGlyphRange: nil)
        guard characters.length > 0, NSMaxRange(characters) <= source.length else {
            super.drawGlyphs(forGlyphRange: visible, at: origin)
            return
        }
        let paragraphs = source.paragraphRange(for: characters)
        let composing = container.textView?.markedRange()
        var cursor = visible.location
        source.enumerateSubstrings(in: paragraphs, options: .byParagraphs) { paragraph, range, _, _ in
            guard let paragraph, let (marker, checkbox) = Self.taskMarker(in: paragraph, startingAt: range.location),
                  NSLocationInRange(marker.location, characters), !self.hidesCharacter(at: marker.location),
                  composing.map({ $0.location == NSNotFound || NSIntersectionRange($0, marker).length == 0 }) ?? true
            else { return }
            let glyphs = self.glyphRange(forCharacterRange: marker, actualCharacterRange: nil)
            guard glyphs.length == 1, glyphs.location >= cursor,
                  NSMaxRange(glyphs) <= NSMaxRange(visible),
                  let layout = self.taskMarkerLayout(for: marker, in: container)
            else { return }
            self.drawPlainGlyphs(from: cursor, until: glyphs.location, origin: origin)
            let rect = layout.rect.offsetBy(dx: origin.x, dy: origin.y)
            self.drawTaskMarker(checkbox, in: rect)
            cursor = NSMaxRange(glyphs)
        }
        drawPlainGlyphs(from: cursor, until: NSMaxRange(visible), origin: origin)
    }

    private func includingTableRowEdges(_ glyphs: NSRange) -> NSRange {
        guard glyphs.length > 0, let storage = textStorage else { return glyphs }
        let characters = characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        guard characters.length > 0, NSMaxRange(characters) <= storage.length else { return glyphs }
        let source = storage.string as NSString
        func cell(at location: Int) -> NSTextTableBlock? {
            let style = storage.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle
            return style?.textBlocks.first as? NSTextTableBlock
        }
        func sameRow(_ lhs: NSTextTableBlock?, _ rhs: NSTextTableBlock) -> Bool {
            lhs?.table === rhs.table && lhs?.startingRow == rhs.startingRow
        }
        // Characters are ordered by cell, so a clipped redraw can start in a
        // later column while an earlier column still overlaps the dirty rect.
        var start = characters.location
        var end = NSMaxRange(characters)
        if let first = cell(at: start) {
            start = source.paragraphRange(for: NSRange(location: start, length: 0)).location
            while start > 0, sameRow(cell(at: start - 1), first) {
                start = source.paragraphRange(for: NSRange(location: start - 1, length: 0)).location
            }
        }
        if let last = cell(at: end - 1) {
            end = NSMaxRange(source.paragraphRange(for: NSRange(location: end - 1, length: 0)))
            while end < source.length, sameRow(cell(at: end), last) {
                end = NSMaxRange(source.paragraphRange(for: NSRange(location: end, length: 0)))
            }
        }
        guard start != characters.location || end != NSMaxRange(characters) else { return glyphs }
        return glyphRange(forCharacterRange: NSRange(location: start, length: end - start), actualCharacterRange: nil)
    }

    private func drawPlainGlyphs(from start: Int, until end: Int, origin: CGPoint) {
        if end > start {
            super.drawGlyphs(forGlyphRange: NSRange(location: start, length: end - start), at: origin)
        }
    }

    private func drawTaskMarker(_ checkbox: TaskCheckbox, in rect: CGRect) {
        let colors = Theme.colors
        let strokeWidth = max(1, rect.width * 0.09)
        let border = rect.insetBy(dx: strokeWidth / 2, dy: strokeWidth / 2)
        let radius = rect.width * 0.15
        let box = NSBezierPath(roundedRect: border, xRadius: radius, yRadius: radius)
        if checkbox == .checked {
            colors.accent.nsColor().setFill()
            box.fill()
            let check = NSBezierPath()
            let side = rect.width
            check.move(to: CGPoint(x: rect.minX + side * 0.25, y: rect.minY + side * 0.51))
            check.line(to: CGPoint(x: rect.minX + side * 0.43, y: rect.minY + side * 0.69))
            check.line(to: CGPoint(x: rect.minX + side * 0.75, y: rect.minY + side * 0.33))
            check.lineWidth = strokeWidth
            check.lineCapStyle = .round
            check.lineJoinStyle = .round
            colors.accentInkNSColor.setStroke()
            check.stroke()
        } else {
            colors.ink2.nsColor().setStroke()
            box.lineWidth = strokeWidth
            box.stroke()
        }
    }

    private static func taskMarker(in paragraph: String, startingAt start: Int) -> (NSRange, TaskCheckbox)? {
        let numbered = NumberedListPrefix.parse(paragraph)
        guard let checkbox = numbered?.task ?? TaskCheckbox.parse(paragraph) else { return nil }
        let location = start + (numbered?.taskOffset ?? 0)
        return (NSRange(location: location, length: 1), checkbox)
    }

    func taskMarker(at point: CGPoint, in container: NSTextContainer) -> (NSRange, TaskCheckbox)? {
        guard let storage = textStorage, storage.length > 0, numberOfGlyphs > 0 else { return nil }
        let glyph = glyphIndex(for: point, in: container)
        guard glyph < numberOfGlyphs else { return nil }
        var lineGlyphs = NSRange()
        let line = lineFragmentRect(forGlyphAt: glyph, effectiveRange: &lineGlyphs)
        guard point.y >= line.minY, point.y <= line.maxY else { return nil }
        let lineCharacters = characterRange(forGlyphRange: lineGlyphs, actualGlyphRange: nil)
        guard lineCharacters.length > 0, NSMaxRange(lineCharacters) <= storage.length else { return nil }
        let source = storage.string as NSString
        let paragraph = source.paragraphRange(for: NSRange(location: lineCharacters.location, length: 0))
        guard let (marker, checkbox) = Self.taskMarker(in: source.substring(with: paragraph), startingAt: paragraph.location),
              NSLocationInRange(marker.location, lineCharacters), !hidesCharacter(at: marker.location),
              let layout = taskMarkerLayout(for: marker, in: container),
              abs(point.x - layout.rect.midX) <= layout.width / 2 + 2 else { return nil }
        return (marker, checkbox)
    }

    private func taskMarkerLayout(for range: NSRange, in container: NSTextContainer)
        -> (rect: CGRect, width: CGFloat)? {
        let glyphs = glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        guard glyphs.length > 0 else { return nil }
        let bounds = boundingRect(forGlyphRange: glyphs, in: container)
        let line = lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
        let baseline = line.minY + location(forGlyphAt: glyphs.location).y
        let font = textStorage?.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont
            ?? NSFont.systemFont(ofSize: 14)
        let side = min(font.pointSize * 0.82, bounds.width - 1)
        guard side > 1 else { return nil }
        let rect = CGRect(x: bounds.midX - side / 2, y: baseline - (font.capHeight + side) / 2,
                          width: side, height: side)
        return (rect, bounds.width)
    }

    func layoutManager(_ layoutManager: NSLayoutManager, shouldUseTemporaryAttributes attributes: [NSAttributedString.Key: Any],
                       forDrawingToScreen toScreen: Bool, atCharacterIndex character: Int,
                       effectiveRange: NSRangePointer?) -> [NSAttributedString.Key: Any]? {
        guard toScreen else { return nil }
        guard hasPageLinks, let storage = textStorage, character < storage.length else { return attributes }
        var linkRange = NSRange()
        let link = storage.attribute(.link, at: character, longestEffectiveRange: &linkRange,
                                     in: NSRange(location: 0, length: storage.length))
        var range = effectiveRange.map { NSIntersectionRange($0.pointee, linkRange) } ?? linkRange
        defer { effectiveRange?.pointee = range }
        guard PageLink.destination(link) != nil else { return attributes }

        var styled = attributes
        styled[.underlineStyle] = 0
        styled[.foregroundColor] = Theme.colors.accent.nsColor()
        if hasPageMarker(in: storage, at: linkRange.location) {
            let marker = NSRange(location: linkRange.location, length: 1)
            if character == marker.location {
                range = marker
                styled[.foregroundColor] = NSColor.clear
            } else {
                let label = NSRange(location: NSMaxRange(marker), length: linkRange.length - marker.length)
                range = NSIntersectionRange(range, label)
            }
        }
        return styled
    }

    private func hasPageMarker(in storage: NSTextStorage, at location: Int) -> Bool {
        (storage.string as NSString).substring(with: NSRange(location: location, length: 1)) == PageLink.marker
    }

    private func drawPageLinks(in visible: NSRange, origin: NSPoint) {
        guard hasPageLinks, let storage = textStorage, let container = textContainers.first,
              let context = NSGraphicsContext.current?.cgContext else { return }
        let characters = characterRange(forGlyphRange: visible, actualGlyphRange: nil)
        let full = NSRange(location: 0, length: storage.length)
        let colors = Theme.colors
        var index = characters.location
        while index < min(NSMaxRange(characters), full.length) {
            var range = NSRange()
            let link = storage.attribute(.link, at: index, longestEffectiveRange: &range, in: full)
            index = NSMaxRange(range)
            guard PageLink.destination(link) != nil, !hidesCharacter(at: range.location) else { continue }
            let glyphs = glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            let paragraph = (storage.string as NSString).paragraphRange(for: range)
            let endsLine = NSMaxRange(paragraph) - NSMaxRange(range) <= 1
            enumerateLineFragments(forGlyphRange: glyphs) { line, _, _, lineGlyphs, _ in
                let portion = NSIntersectionRange(glyphs, lineGlyphs)
                let bounds = self.boundingRect(forGlyphRange: portion, in: container)
                    .offsetBy(dx: origin.x, dy: origin.y)
                guard bounds.width > 0, bounds.height > 2 else { return }
                let character = self.characterIndexForGlyph(at: portion.location)
                let font = storage.attribute(.font, at: character, effectiveRange: nil) as? NSFont
                let baseline = origin.y + line.minY + self.location(forGlyphAt: portion.location).y
                let centerY = font.map { baseline - $0.capHeight / 2 } ?? bounds.midY
                let height = bounds.height - 2
                let right: CGFloat = endsLine ? 6 : 0
                let badge = NSRect(x: bounds.minX, y: centerY - height / 2,
                                   width: bounds.width + right, height: height)
                let path = NSBezierPath(roundedRect: badge, xRadius: 6, yRadius: 6)
                colors.raised.nsColor().setFill()
                path.fill()
                colors.hairline.nsColor().setStroke()
                path.lineWidth = Theme.metrics.hairlineWidth
                path.stroke()

                if portion.location == glyphs.location, self.hasPageMarker(in: storage, at: range.location) {
                    let marker = self.glyphRange(forCharacterRange: NSRange(location: range.location, length: 1),
                                                 actualCharacterRange: nil)
                    let icon = self.boundingRect(forGlyphRange: marker, in: container)
                        .offsetBy(dx: origin.x, dy: origin.y)
                    let size = min(17, icon.height, icon.width + 2)
                    let iconBounds = NSRect(x: icon.midX - size / 2 + 3.5, y: centerY - size / 2,
                                            width: size, height: size)
                    WorkspaceGlyph.page.draw(in: context, bounds: iconBounds, color: colors.accent.nsColor().cgColor)
                }
            }
        }
    }

    // 引用式 AI 回复现已完整在正文列宽内渲染为精致卡片 + 内嵌强调竖条，保留空实现兼容调用方。
    func drawAssistantQuoteBars(in dirtyRect: NSRect, origin: NSPoint) {}

    private func replyBounds(for range: NSRange) -> NSRect {
        let glyphs = glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        var bounds = NSRect.null
        enumerateLineFragments(forGlyphRange: glyphs) { _, used, _, _, _ in
            bounds = bounds.union(used)
        }
        return bounds
    }

    private func drawAssistantReplies(in visible: NSRange, origin: NSPoint) {
        guard let storage = textStorage, let container = textContainers.first else { return }
        let characters = characterRange(forGlyphRange: visible, actualGlyphRange: nil)
        let full = NSRange(location: 0, length: storage.length)
        let colors = Theme.colors
        var index = characters.location
        while index < min(NSMaxRange(characters), full.length) {
            var range = NSRange()
            let value = storage.attribute(AssistantReplyFormat.attribute, at: index,
                                          longestEffectiveRange: &range, in: full)
            index = NSMaxRange(range)
            guard let value = value as? String, let format = AssistantReplyFormat(rawValue: value),
                  !hidesCharacter(at: range.location) else { continue }
            let bounds = replyBounds(for: range)
            guard !bounds.isNull, bounds.height > 0 else { continue }
            switch format {
            case .quote:
                let top = max(origin.y + 1, origin.y + bounds.minY - Self.replyCardTopPadding)
                let bottom = origin.y + bounds.maxY + Self.replyCardBottomPadding
                let card = NSRect(x: origin.x, y: top, width: container.containerSize.width, height: max(24, bottom - top))
                let path = NSBezierPath(roundedRect: card, xRadius: Theme.metrics.blockRadius, yRadius: Theme.metrics.blockRadius)
                colors.raised.nsColor().withAlphaComponent(0.78).setFill()
                path.fill()
                colors.hairline.nsColor().setStroke()
                path.lineWidth = Theme.metrics.hairlineWidth
                path.stroke()
                let bar = NSRect(x: card.minX + 6, y: card.minY + 11,
                                 width: 2.5, height: max(12, card.height - 22))
                colors.accent.nsColor().withAlphaComponent(0.82).setFill()
                NSBezierPath(roundedRect: bar, xRadius: 1.25, yRadius: 1.25).fill()
            case .dividers:
                colors.separatorStrong.nsColor().withAlphaComponent(0.75).setFill()
                let top = max(origin.y + 1, floor(origin.y + bounds.minY - Self.replyDividerTopPadding))
                let bottom = floor(origin.y + bounds.maxY + Self.replyDividerBottomPadding)
                NSBezierPath(rect: NSRect(x: origin.x, y: top, width: container.containerSize.width, height: 1)).fill()
                NSBezierPath(rect: NSRect(x: origin.x, y: bottom, width: container.containerSize.width, height: 1)).fill()
            case .highlight:
                let top = max(origin.y + 1, origin.y + bounds.minY - Self.replyCardTopPadding)
                let bottom = origin.y + bounds.maxY + Self.replyCardBottomPadding
                let card = NSRect(x: origin.x, y: top, width: container.containerSize.width, height: max(24, bottom - top))
                let path = NSBezierPath(roundedRect: card, xRadius: Theme.metrics.blockRadius, yRadius: Theme.metrics.blockRadius)
                colors.accentSoft.nsColor().withAlphaComponent(0.65).setFill()
                path.fill()
                colors.accent.nsColor().withAlphaComponent(0.24).setStroke()
                path.lineWidth = Theme.metrics.hairlineWidth
                path.stroke()
            }
        }
    }

    private func drawAssistantBoxes(in visible: NSRange, origin: NSPoint) {
        guard let storage = textStorage, let container = textContainers.first else { return }
        let characters = characterRange(forGlyphRange: visible, actualGlyphRange: nil)
        var index = characters.location
        while index < min(NSMaxRange(characters), storage.length) {
            var range = NSRange()
            let value = storage.attribute(AssistantBox.attribute, at: index,
                                          longestEffectiveRange: &range, in: NSRange(location: 0, length: storage.length))
            index = NSMaxRange(range)
            guard let kind = value as? String, let box = AssistantBox(rawValue: kind), !hidesCharacter(at: range.location) else { continue }
            let glyphs = glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            if box == .provider {
                let colors = Theme.colors
                enumerateLineFragments(forGlyphRange: glyphs) { _, _, _, lineGlyphs, _ in
                    let label = NSIntersectionRange(glyphs, lineGlyphs)
                    let bounds = self.boundingRect(forGlyphRange: label, in: container)
                    guard !bounds.isEmpty else { return }
                    let rect = bounds.offsetBy(dx: origin.x, dy: origin.y)
                        .insetBy(dx: -Self.providerBadgeHorizontalInset, dy: -2.5)
                    let badge = NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5)
                    colors.accentSoft.nsColor().setFill()
                    badge.fill()
                    colors.accent.nsColor().withAlphaComponent(0.22).setStroke()
                    badge.lineWidth = 0.75
                    badge.stroke()
                }
                continue
            }
            var bounds = NSRect.null
            enumerateLineFragments(forGlyphRange: glyphs) { _, used, _, _, _ in
                bounds = bounds.union(used)
            }
            guard !bounds.isNull, bounds.height > 0 else { continue }
            let rect = NSRect(x: origin.x - 7, y: origin.y + bounds.minY - 4,
                              width: container.containerSize.width + 14, height: bounds.height + 8)
            let colors = Theme.colors
            let radius = Theme.metrics.blockRadius
            let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
            (box == .question ? colors.raised : colors.canvas).nsColor().setFill()
            path.fill()
            (box == .question ? colors.hairline : colors.separatorStrong).nsColor().setStroke()
            path.lineWidth = Theme.metrics.hairlineWidth
            path.stroke()
        }
    }

    private func drawCallouts(in visible: NSRange, origin: NSPoint) {
        guard let container = textContainers.first else { return }
        let characters = characterRange(forGlyphRange: visible, actualGlyphRange: nil)
        let colors = Theme.colors
        let fill = colors.accentSoft.nsColor().withAlphaComponent(0.75)
        let border = colors.accent.nsColor().withAlphaComponent(0.28)
        for callout in callouts where NSIntersectionRange(characters, callout).length > 0 && !hidesCharacter(at: callout.location) {
            let glyphs = glyphRange(forCharacterRange: callout, actualCharacterRange: nil)
            var top = CGFloat.infinity
            var bottom: CGFloat = 0
            enumerateLineFragments(forGlyphRange: glyphs) { _, used, _, _, _ in
                top = min(top, used.minY)
                bottom = max(bottom, used.maxY)
            }
            guard top < bottom else { continue }
            let frameTop = max(0, origin.y + top - Self.calloutTopPadding)
            let rect = NSRect(x: origin.x + Self.calloutFrameInset, y: frameTop,
                              width: max(4, container.containerSize.width - 2 * Self.calloutFrameInset),
                              height: origin.y + bottom + Self.calloutBottomPadding - frameTop)
            let radius = Theme.metrics.blockRadius
            let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
            fill.setFill()
            path.fill()
            border.setStroke()
            path.lineWidth = Theme.metrics.hairlineWidth
            path.stroke()
        }
    }

    private func drawQuoteBars(in visible: NSRange, origin: NSPoint) {
        guard let container = textContainers.first else { return }
        let visibleCharacters = characterRange(forGlyphRange: visible, actualGlyphRange: nil)
        Theme.colors.ink3.nsColor().setFill()
        for quote in quotes where NSIntersectionRange(visibleCharacters, quote).length > 0 && !hidesCharacter(at: quote.location) {
            let glyphs = glyphRange(forCharacterRange: quote, actualCharacterRange: nil)
            var top = CGFloat.infinity
            var bottom: CGFloat = 0
            enumerateLineFragments(forGlyphRange: glyphs) { _, used, currentContainer, _, _ in
                guard currentContainer === container else { return }
                top = min(top, used.minY)
                bottom = max(bottom, used.maxY)
            }
            if bottom > top {
                let bar = NSRect(x: origin.x + 1, y: origin.y + top + 2, width: 3, height: max(3, bottom - top - 4))
                NSBezierPath(roundedRect: bar, xRadius: 1.5, yRadius: 1.5).fill()
            }
        }
    }

    override func fillBackgroundRectArray(_ rectArray: UnsafePointer<NSRect>, count rectCount: Int,
                                          forCharacterRange charRange: NSRange, color: NSColor) {
        guard Self.isHighlight(color) else {
            super.fillBackgroundRectArray(rectArray, count: rectCount, forCharacterRange: charRange, color: color)
            return
        }
        let strips = NSBezierPath()
        for index in 0..<rectCount {
            let rect = rectArray[index]
            if rect.width > 0, rect.height > 0 {
                strips.appendRoundedRect(rect.insetBy(dx: -2, dy: 0), xRadius: 4, yRadius: 4)
            }
        }
        strips.fill()
    }
}

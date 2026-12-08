import AppKit
import ImageIO
import UniformTypeIdentifiers

@MainActor enum ArticlePaste {
    private static let pendingImage = NSAttributedString.Key("noteflow.pendingImage")
    nonisolated static let imageSource = NSAttributedString.Key("noteflow.clipboardImageSource")
    private static let markdownPattern = #"(?m)^ {0,3}(?:#{1,6}[ \t]+\S|`{3,}|~{3,}|>[ \t]|[-+*][ \t]+\S|[0-9]{1,9}[.)][ \t]+\S|\|[^\n]+\|)|!?\[[^\]\n]+\]\([^\n]+\)|\*\*[^*\n]+\*\*|(?<!\w)\*[^*\n]+\*(?!\w)|(?<!\w)_[^_\n]+_(?!\w)|~~[^~\n]+~~|`[^`\n]+`"#
    private static let structuredHTML = #"(?i)<(?:h[1-6]|ul|ol|li|table|pre|blockquote|img|strong|b|em|i|code|a)\b"#

    struct RemoteImage: Sendable {
        let placeholder: String
        let sources: [URL]
        let fallback: String
        let link: URL?

        var fallbackText: NSAttributedString {
            var attributes = Block.body.attributes
            if let link { attributes[.link] = link }
            return NSAttributedString(string: fallback, attributes: attributes)
        }
    }

    struct Article {
        let text: NSAttributedString
        let images: [RemoteImage]
    }

    static func prepare(from board: NSPasteboard) -> Article? {
        if let rich = localContent(from: board) { return Article(text: rich, images: []) }
        let html = board.string(forType: .html)
        let plain = board.string(forType: .string)
        if let plain, (html == nil || html?.range(of: structuredHTML, options: .regularExpression) == nil),
           let markdown = prepareMarkdown(plain) { return markdown }
        if let html, let formatted = prepare(html, plainText: plain) { return formatted }
        if let plain { return prepareMarkdown(plain) }
        return nil
    }

    private static let clipboardWhitespace = try! NSRegularExpression(pattern: #"\s+"#)

    private static func restoringClipboardLineBreaks(_ plain: String, in rich: NSAttributedString) -> NSAttributedString {
        guard plain.utf8.count <= 12_000_000,
              plain.rangeOfCharacter(from: .newlines) != nil, plain != rich.string else { return rich }
        let wanted = plain.replacingOccurrences(of: "\r\n", with: "\n")
        let source = rich.string
        func gaps(_ text: String) -> [NSRange] {
            clipboardWhitespace.matches(in: text, range: NSRange(location: 0, length: text.utf16.count)).map(\.range)
        }
        func withoutWhitespace(_ text: String) -> String {
            clipboardWhitespace.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: text.utf16.count),
                                                        withTemplate: "")
        }
        // Match only equivalent text. Structured HTML can legitimately have different content.
        guard withoutWhitespace(wanted).utf16.elementsEqual(withoutWhitespace(source).utf16) else { return rich }
        let sourceText = source as NSString
        let wantedText = wanted as NSString
        let sourceGaps = gaps(source)
        var sourceIndex = 0
        var sourceWhitespace = 0
        var wantedWhitespace = 0
        var replacements: [(NSRange, String)] = []
        for gap in gaps(wanted) {
            let boundary = gap.location - wantedWhitespace
            wantedWhitespace += gap.length
            let breaks = wantedText.substring(with: gap).unicodeScalars.filter(CharacterSet.newlines.contains).count
            guard breaks > 0 else { continue }
            while sourceIndex < sourceGaps.count,
                  sourceGaps[sourceIndex].location - sourceWhitespace < boundary {
                sourceWhitespace += sourceGaps[sourceIndex].length
                sourceIndex += 1
            }
            // Leave leading and trailing clipboard whitespace to the normal import path.
            let position = boundary + sourceWhitespace
            guard position > 0, position < sourceText.length, NSMaxRange(gap) < wantedText.length else { continue }
            let matchingGap = sourceIndex < sourceGaps.count && sourceGaps[sourceIndex].location == position
            let target = matchingGap ? sourceGaps[sourceIndex] : NSRange(location: position, length: 0)
            let existing = sourceText.substring(with: target).unicodeScalars.filter(CharacterSet.newlines.contains).count
            let style = rich.attribute(.paragraphStyle, at: position, effectiveRange: nil) as? NSParagraphStyle
            guard existing < breaks, style?.textBlocks.isEmpty ?? true else { continue }
            replacements.append((target, String(repeating: "\n", count: breaks)))
        }
        guard !replacements.isEmpty else { return rich }
        let result = NSMutableAttributedString(attributedString: rich)
        for (target, value) in replacements.reversed() { result.replaceCharacters(in: target, with: value) }
        return result
    }

    static func prepareMarkdown(_ markdown: String) -> Article? {
        guard markdown.utf8.count <= 12_000_000 else { return nil }
        let trimmed = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = imageURL(trimmed), isImageLink(url), !trimmed.contains(where: \.isWhitespace) {
            let text = NSAttributedString(string: "图片", attributes: [imageSource: url])
            return replacingImageReferences(in: text)
        }
        guard markdown.range(of: markdownPattern, options: .regularExpression) != nil else { return nil }
        return replacingImageReferences(in: MarkdownNote.renderClipboard(markdown))
    }

    private static func replacingImageReferences(in source: NSAttributedString) -> Article {
        let text = NSMutableAttributedString(attributedString: source)
        var images: [RemoteImage] = []
        source.enumerateAttributes(in: NSRange(location: 0, length: source.length), options: .reverse) { attributes, range, _ in
            guard attributes[.attachment] == nil, attributes[pendingImage] == nil else { return }
            let explicit = (attributes[imageSource] as? URL).flatMap { imageURL($0.relativeString) }
            let link = (attributes[.link] as? URL).flatMap { isImageLink($0) ? $0 : nil }
            guard let url = explicit ?? link else { return }
            let alt = source.attributedSubstring(from: range).string
            if let attachment = inlineImage(url.absoluteString) {
                text.replaceCharacters(in: range, with: inheritingParagraph(from: attributes, in: attachment))
            } else {
                let image = remoteImage(sources: [url], alt: alt)
                images.append(image)
                text.replaceCharacters(in: range, with: pendingText(for: image, paragraph: attributes[.paragraphStyle]))
            }
        }
        return Article(text: text, images: images.reversed())
    }

    static func localContent(from board: NSPasteboard) -> NSAttributedString? {
        if let data = board.data(forType: .rtfd),
           let rich = try? NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtfd], documentAttributes: nil),
           rich.containsAttachments(in: NSRange(location: 0, length: rich.length)) {
            return normalize(rich)
        }
        if board.string(forType: .html) == nil {
            for type in [NSPasteboard.PasteboardType.png, .tiff] {
                if let data = board.data(forType: type), let attachment = imageAttachment(data) { return attachment }
            }
        }
        return nil
    }

    static func prepare(_ html: String, plainText: String? = nil) -> Article? {
        guard html.utf8.count <= 12_000_000 else { return nil }
        var remote: [RemoteImage] = []
        var embedded: [(String, NSAttributedString)] = []
        guard let markdown = ClipboardHTML.markdown(from: html, image: { candidates, alt in
            if let local = candidates.lazy.compactMap({ inlineImage($0) }).first {
                let placeholder = imagePlaceholder()
                embedded.append((placeholder, local))
                return placeholder
            }
            let image = remoteImage(sources: candidates.compactMap(imageURL), alt: alt)
            remote.append(image)
            return image.placeholder
        }) else { return nil }

        let text = NSMutableAttributedString(attributedString: MarkdownNote.renderClipboard(markdown))
        for (marker, image) in embedded {
            let location = (text.string as NSString).range(of: marker)
            if location.location != NSNotFound {
                let style = text.attributes(at: location.location, effectiveRange: nil)
                text.replaceCharacters(in: location, with: inheritingParagraph(from: style, in: image))
            }
        }

        for image in remote {
            let range = (text.string as NSString).range(of: image.placeholder)
            if range.location != NSNotFound {
                let paragraph = text.attribute(.paragraphStyle, at: range.location, effectiveRange: nil)
                text.replaceCharacters(in: range, with: pendingText(for: image, paragraph: paragraph))
            }
        }
        let linked = replacingImageReferences(in: text)
        let images = remote + linked.images
        let formatted = plainText.flatMap { plain in
            images.isEmpty && embedded.isEmpty ? restoringClipboardLineBreaks(plain, in: linked.text) : nil
        } ?? linked.text
        return Article(text: formatted, images: images)
    }

    static func snapshot(_ text: NSAttributedString) -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: text)
        let full = NSRange(location: 0, length: text.length)
        text.enumerateAttribute(pendingImage, in: full, options: .reverse) { value, range, _ in
            if let details = value as? [String: String], let title = details["title"] {
                let style = text.attributes(at: range.location, effectiveRange: nil)
                var fallback = Block.body.attributes
                fallback[.paragraphStyle] = style[.paragraphStyle]
                if let link = details["link"].flatMap(URL.init(string:)) { fallback[.link] = link }
                result.replaceCharacters(in: range, with: NSAttributedString(string: title, attributes: fallback))
            }
        }
        return result
    }

    static func inheritingParagraph(from attributes: [NSAttributedString.Key: Any], in replacement: NSAttributedString) -> NSAttributedString {
        guard let paragraph = attributes[.paragraphStyle], replacement.length > 0 else { return replacement }
        let styled = NSMutableAttributedString(attributedString: replacement)
        styled.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: styled.length))
        return styled
    }

    private static func imagePlaceholder() -> String { "NFIMG" + UUID().uuidString.replacingOccurrences(of: "-", with: "") + "END" }

    private static func imageURL(_ raw: String) -> URL? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("//") { return URL(string: "https:" + value) }
        if value.hasPrefix("/backend-api/estuary/content") || value.hasPrefix("/backend-api/files/") {
            return URL(string: "https://chatgpt.com" + value)
        }
        return URL(string: value)
    }

    static func isImageLink(_ url: URL) -> Bool {
        let extensionIsImage = ["png", "jpg", "jpeg", "webp", "gif", "avif", "heic", "tiff", "bmp"].contains(url.pathExtension.lowercased())
        if url.scheme == "sandbox" { return extensionIsImage }
        return ArticleImageFetcher.isAllowed(url) && (extensionIsImage || url.path == "/backend-api/estuary/content")
    }

    private static func remoteImage(sources: [URL], alt: String?) -> RemoteImage {
        let link = sources.first { ["https", "http"].contains($0.scheme?.lowercased() ?? "") && $0.user == nil && $0.password == nil }
        let caption = alt?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let fallback = caption.isEmpty || caption == "图片" ? "［图片未能导入］" : "［图片：\(caption)］"
        return RemoteImage(placeholder: imagePlaceholder(), sources: sources.filter(ArticleImageFetcher.isAllowed), fallback: fallback, link: link)
    }

    private static func pendingText(for image: RemoteImage, paragraph: Any?) -> NSAttributedString {
        var attributes = Block.body.attributes
        attributes[.paragraphStyle] = paragraph
        attributes[.foregroundColor] = NSColor.clear
        var details = ["title": image.fallback]
        details["link"] = image.link?.absoluteString
        attributes[pendingImage] = details
        return NSAttributedString(string: image.placeholder, attributes: attributes)
    }

    static func normalize(_ text: NSAttributedString) -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: text)
        let full = NSRange(location: 0, length: text.length)
        text.enumerateAttribute(.foregroundColor, in: full) { value, range, _ in
            let color = (value as? NSColor)?.usingColorSpace(.deviceRGB)
            let brightness = color.map { $0.redComponent + $0.greenComponent + $0.blueComponent }
            let background = text.attribute(.backgroundColor, at: range.location, effectiveRange: nil)
            if brightness.map({ $0 < 0.48 || ($0 > 2.85 && background == nil) }) ?? true {
                result.addAttribute(.foregroundColor, value: NSColor.textColor, range: range)
            }
        }
        return result
    }

    static func load(_ items: [RemoteImage]) async -> [String: NSAttributedString] {
        var output: [String: NSAttributedString] = [:]
        // Keep concurrency low so pasting long articles does not monopolize connections or memory.
        for start in stride(from: 0, to: items.count, by: 4) {
            let batch = items[start..<min(start + 4, items.count)]
            let downloaded = await withTaskGroup(of: (String, Data?).self) { group in
                for item in batch {
                    group.addTask { await (item.placeholder, ArticleImageFetcher.fetch(item.sources)) }
                }
                var images: [(String, Data)] = []
                for await (marker, data) in group {
                    if let data { images.append((marker, data)) }
                }
                return images
            }
            for (marker, data) in downloaded { output[marker] = imageAttachment(data) }
        }
        return output
    }

    static func image(of attachment: NSTextAttachment) -> NSImage? {
        if let bytes = attachment.fileWrapper?.regularFileContents, let image = NSImage(data: bytes) { return image }
        return (attachment.attachmentCell as? NSTextAttachmentCell)?.image
    }

    private static let previews = NSCache<NSTextAttachment, NSImage>()

    private static func scaledImage(for attachment: NSTextAttachment, width: CGFloat) -> NSImage? {
        let original: NSImage
        if let cached = previews.object(forKey: attachment) {
            original = cached
        } else {
            guard let decoded = image(of: attachment), decoded.size.width > 0, decoded.size.height > 0 else { return nil }
            original = decoded
            previews.countLimit = 32
            previews.setObject(decoded, forKey: attachment)
        }
        let scale = min(1, width / original.size.width)
        let copy = original.copy() as? NSImage
        copy?.size = NSSize(width: floor(original.size.width * scale), height: max(1, floor(original.size.height * scale)))
        return copy
    }

    static func measuringCopy(_ source: NSAttributedString, width: CGFloat) -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: source)
        MarkdownTable.isolateLayout(in: result)
        source.enumerateAttribute(.attachment, in: NSRange(location: 0, length: source.length)) { value, range, _ in
            guard let attachment = value as? NSTextAttachment, let image = scaledImage(for: attachment, width: width) else { return }
            let clone = NSTextAttachment()
            clone.attachmentCell = NSTextAttachmentCell(imageCell: image)
            result.addAttribute(.attachment, value: clone, range: range)
        }
        return result
    }

    static func fitImages(in view: NSTextView, width: CGFloat) {
        guard let storage = view.textStorage, let manager = view.layoutManager else { return }
        if let editor = view as? PageTextView, editor.imageLayoutWidth == width && editor.imageLayoutVersion == editor.contentVersion { return }
        if let editor = view as? PageTextView {
            editor.imageLayoutWidth = width
            editor.imageLayoutVersion = editor.contentVersion
        }
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard let attachment = value as? NSTextAttachment, let image = scaledImage(for: attachment, width: width) else { return }
            let cell = attachment.attachmentCell as? NSTextAttachmentCell
            if cell?.image?.size != image.size || cell == nil {
                attachment.attachmentCell = NSTextAttachmentCell(imageCell: image)
                manager.invalidateLayout(forCharacterRange: range, actualCharacterRange: nil)
            }
        }
    }

    private static func inlineImage(_ value: String) -> NSAttributedString? {
        guard value.lowercased().hasPrefix("data:image/"), let comma = value.firstIndex(of: ","),
              value[..<comma].lowercased().hasSuffix(";base64"),
              let data = Data(base64Encoded: String(value[value.index(after: comma)...])) else { return nil }
        return imageAttachment(data)
    }

    static func attachmentFromFile(_ data: Data) -> NSAttributedString? { imageAttachment(data) }

    private static func imageAttachment(_ data: Data) -> NSAttributedString? {
        guard data.count <= 14_000_000, let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceThumbnailMaxPixelSize: 3200] as CFDictionary
        guard let pixels = CGImageSourceCreateThumbnailAtIndex(src, 0, options) else { return nil }
        let png = NSMutableData()
        guard let output = CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(output, pixels, nil)
        guard CGImageDestinationFinalize(output) else { return nil }
        let wrapper = FileWrapper(regularFileWithContents: png as Data)
        wrapper.preferredFilename = "image.png"
        let attachment = NSTextAttachment(fileWrapper: wrapper)
        let image = NSImage(cgImage: pixels, size: NSSize(width: pixels.width, height: pixels.height))
        attachment.attachmentCell = NSTextAttachmentCell(imageCell: image)
        return NSAttributedString(attachment: attachment)
    }
}

private final class ArticleImageFetcher: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    // Keep automatic imports to the image hosts and image endpoints used by supported sources.
    nonisolated static func isAllowed(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443, let host = url.host?.lowercased() else { return false }
        if host == "chatgpt.com" || host == "chat.openai.com" {
            return url.path == "/backend-api/estuary/content"
                || (url.path.hasPrefix("/backend-api/files/") && url.path.hasSuffix("/download"))
        }
        if host == "oaiusercontent.com" || host.hasSuffix(".oaiusercontent.com") { return true }
        return host == "mmbiz.qpic.cn" || host == "mmbiz.qlogo.cn" || host == "wx.qlogo.cn"
            || host.hasPrefix("mmbiz") && host.hasSuffix(".qpic.cn")
    }

    nonisolated static func fetch(_ urls: [URL]) async -> Data? {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 15
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        let session = URLSession(configuration: config, delegate: ArticleImageFetcher(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        for url in urls.prefix(3) where !Task.isCancelled {
            guard let (bytes, response) = try? await session.bytes(from: url),
                  let response = response as? HTTPURLResponse, response.statusCode == 200,
                  response.mimeType?.hasPrefix("image/") == true || response.mimeType == "application/octet-stream",
                  response.expectedContentLength <= 14_000_000 else { continue }
            var data = Data()
            do {
                for try await byte in bytes {
                    data.append(byte)
                    if data.count > 14_000_000 { break }
                }
                if data.count <= 14_000_000, !data.isEmpty,
                   CGImageSourceCreateWithData(data as CFData, nil) != nil { return data }
            } catch {}
        }
        return nil
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(request.url.map(Self.isAllowed) == true ? request : nil)
    }
}

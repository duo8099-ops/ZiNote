import AppKit
import CryptoKit

extension NSAttributedString.Key {
    static let markdownImageAlternative = Self("noteflow.markdownImageAlternative")
}

struct StorageLocationError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct MarkdownConflict: LocalizedError {
    enum Reason {
        case modified
        case missing
        case unreadable
    }

    let id: UUID
    let filename: String
    let reason: Reason

    var errorDescription: String? {
        switch reason {
        case .modified: "磁盘上的「\(filename)」有新版本，本次编辑尚未保存。"
        case .missing: "找不到原文件「\(filename)」，本次编辑尚未保存。"
        case .unreadable: "暂时无法读取「\(filename)」，本次编辑尚未保存。"
        }
    }
}

@MainActor final class MarkdownLibrary {
    let directory: URL
    private let manager = FileManager.default
    private var entries: [UUID: Entry] = [:]
    private var lastGroups: [NoteGroup]?

    private struct Entry {
        let url: URL
        let content: Data
        let note: Note
        var legacyBody: String? = nil
    }

    private struct Metadata: Codable {
        let id: UUID
        let title: String
        let parentID: UUID?
        let groupID: UUID?
        let favorite: Bool?
        let trashed: Bool?
        let order: Int?
        let tags: [String]?
        let archived: Bool?
        // A migration interrupted before the body write can still read the original header.
        let legacyDigest: String?

        init(_ note: Note, legacyDigest: String? = nil) {
            id = note.id
            title = note.title
            parentID = note.parentID
            groupID = note.groupID
            favorite = note.favorite
            trashed = note.trashed
            order = note.order
            tags = note.tags
            archived = note.archived
            self.legacyDigest = legacyDigest
        }
    }

    private struct Formatting: Codable {
        let digest: String
        let rows: [PageRow]
    }

    init(directory: URL) { self.directory = directory }

    var exists: Bool {
        manager.fileExists(atPath: directory.appendingPathComponent(".groups.json").path)
    }

    var hasLegacyNotes: Bool { entries.values.contains { $0.legacyBody != nil } }

    func hasPendingChanges(_ data: WorkspaceData) -> Bool {
        lastGroups != data.groups || data.notes.contains { entries[$0.id]?.note != $0 }
    }

    func modificationDate(for id: UUID) -> Date? {
        guard let url = entries[id]?.url else { return nil }
        return (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    func noteID(at url: URL) -> UUID? {
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        return entries.values.first {
            $0.url.resolvingSymlinksInPath().standardizedFileURL.path == path
        }?.note.id
    }

    func calendarDocumentIDs() async -> [Date: [UUID]] {
        guard !entries.isEmpty else { return [:] }
        let directory = directory
        let filesByID = entries.mapValues(\.url)
        let worker = Task.detached(priority: .userInitiated) {
            let keys: Set<URLResourceKey> = [.contentModificationDateKey]
            let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys),
                                                                    options: .skipsHiddenFiles)
            let byName = files.map {
                Dictionary($0.map { ($0.lastPathComponent, $0) }, uniquingKeysWith: { first, _ in first })
            }
            var dated: [(UUID, Date)] = []
            for (id, original) in filesByID {
                guard !Task.isCancelled else { return [Date: [UUID]]() }
                let file = byName == nil ? original : byName?[original.lastPathComponent]
                if let file, let edited = (try? file.resourceValues(forKeys: keys))?.contentModificationDate {
                    dated.append((id, edited))
                }
            }
            let calendar = Calendar.planner
            return Dictionary(grouping: dated.sorted { $0.1 > $1.1 }) {
                calendar.startOfDay(for: $0.1)
            }.mapValues { $0.map(\.0) }
        }
        return await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
    }

    private func digest(_ body: String) -> String {
        SHA256.hash(data: Data(body.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func load() throws -> WorkspaceData {
        let index = directory.appendingPathComponent(".groups.json")
        let groups = manager.fileExists(atPath: index.path) ? try JSONDecoder().decode([NoteGroup].self, from: Data(contentsOf: index)) : []
        let files = try manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            .filter { $0.pathExtension.lowercased() == "md" }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        var notes: [Note] = []
        var loadedEntries: [UUID: Entry] = [:]
        for file in files {
            let bytes = try Data(contentsOf: file)
            let entry = try readEntry(from: bytes, at: file)
            let id = entry.note.id
            guard loadedEntries[id] == nil else {
                throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey: "有两篇 Markdown 使用相同的笔记 ID：\(file.lastPathComponent)"])
            }
            notes.append(entry.note)
            loadedEntries[id] = entry
        }
        entries = loadedEntries
        lastGroups = groups
        return WorkspaceData(notes: notes, groups: groups)
    }

    func save(_ data: WorkspaceData) throws {
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        var firstConflict: MarkdownConflict?
        for note in data.notes {
            do { try save(note) }
            catch let conflict as MarkdownConflict {
                if firstConflict == nil { firstConflict = conflict }
            }
        }
        if lastGroups != data.groups || !exists {
            try JSONEncoder().encode(data.groups).write(to: directory.appendingPathComponent(".groups.json"), options: .atomic)
            lastGroups = data.groups
        }
        if let firstConflict { throw firstConflict }
    }

    func save(_ note: Note) throws {
        let old = entries[note.id]
        if old?.note == note, old?.legacyBody == nil { return }
        if let old { try verifyDiskVersion(old) }

        let rows = note.rows ?? [PageRow(cells: [PageText(content: note.content, richText: note.richText)])]
        let body: String
        if let old, let legacyBody = old.legacyBody, old.note.rows == note.rows {
            body = legacyBody
        } else if let old, old.note.rows == note.rows, old.note.content == note.content, old.note.richText == note.richText {
            body = String(decoding: old.content, as: UTF8.self)
        } else {
            body = try MarkdownNote.encode(rows, noteID: note.id, in: directory)
        }
        let content = Data(body.utf8)
        let legacyDigest = old.flatMap { entry in
            entry.legacyBody.map { _ in digest(String(decoding: entry.content, as: UTF8.self)) }
        }
        // Encoding attachments can take time. Check again before changing the note files.
        if let old, old.content != content { try verifyDiskVersion(old) }
        var destination = old?.url ?? availableFile(for: note)
        if let old, old.legacyBody != nil || old.note.title != note.title {
            let next = availableFile(for: note, keeping: old.url)
            if next != old.url {
                let oldMetadata = Metadata(old.note, legacyDigest: legacyDigest)
                try writeMetadata(oldMetadata, for: next)
                try manager.moveItem(at: old.url, to: next)
                destination = next
                entries[note.id] = Entry(url: next, content: old.content, note: old.note, legacyBody: old.legacyBody)
                try? manager.removeItem(at: metadataURL(for: old.url))
            }
        }
        let format = formatURL(note.id)
        try manager.createDirectory(at: format.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListEncoder().encode(Formatting(digest: digest(body), rows: rows)).write(to: format, options: .atomic)
        try writeMetadata(Metadata(note, legacyDigest: legacyDigest), for: destination)
        if old == nil {
            let staged = metadataURL(for: destination).deletingLastPathComponent()
                .appendingPathComponent(UUID().uuidString + ".tmp")
            defer { try? manager.removeItem(at: staged) }
            try content.write(to: staged, options: .atomic)
            try manager.moveItem(at: staged, to: destination)
        } else if old?.content != content {
            try content.write(to: destination, options: .atomic)
        }
        entries[note.id] = Entry(url: destination, content: content, note: note)
    }

    private func verifyDiskVersion(_ entry: Entry) throws {
        let bytes: Data
        do {
            bytes = try Data(contentsOf: entry.url)
        } catch {
            let code = (error as? CocoaError)?.code
            let reason: MarkdownConflict.Reason = code == .fileReadNoSuchFile || code == .fileNoSuchFile
                ? .missing : .unreadable
            throw MarkdownConflict(id: entry.note.id, filename: entry.url.lastPathComponent, reason: reason)
        }
        guard bytes == entry.content else {
            throw MarkdownConflict(id: entry.note.id, filename: entry.url.lastPathComponent, reason: .modified)
        }
    }

    func preserveEditAndReadExternal(_ note: Note) throws -> (copy: Note, original: Note, reloaded: Bool) {
        guard let old = entries[note.id] else { throw StorageLocationError("找不到对应的原始笔记。") }
        let external: Entry?
        do {
            let bytes = try Data(contentsOf: old.url)
            let current = try readEntry(from: bytes, at: old.url, fallbackID: note.id)
            external = current.note.id == note.id ? current : nil
        } catch {
            external = nil
        }

        var copy = note
        copy.id = UUID()
        copy.title = note.name + "（编辑副本）"
        copy.parentID = nil
        copy.order = nil
        copy.trashed = false
        try save(copy)
        if let external {
            entries[note.id] = external
        } else {
            // Keep the last readable snapshot without rescheduling a legacy migration.
            entries[note.id] = Entry(url: old.url, content: old.content, note: old.note)
        }
        return (copy, external?.note ?? old.note, external != nil)
    }

    private func readEntry(from bytes: Data, at file: URL, fallbackID: UUID? = nil) throws -> Entry {
        guard let text = String(data: bytes, encoding: .utf8) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        let index = metadataURL(for: file)
        let stored = manager.fileExists(atPath: index.path)
            ? try JSONDecoder().decode(Metadata.self, from: Data(contentsOf: index)) : nil
        var legacyBody: String?
        var properties = stored
        if stored == nil || stored?.legacyDigest.map({ $0 == digest(text) }) == true {
            let (fields, body) = split(text)
            if let id = fields["id"].flatMap(UUID.init(uuidString:)),
               let title = decodeTitle(fields["title"]),
               Set(fields.keys).isSubset(of: ["id", "title", "parent", "group", "favorite", "trashed", "order", "tags", "archived"]) {
                legacyBody = body
                if stored == nil {
                    properties = Metadata(Note(id: id, title: title,
                        parentID: fields["parent"].flatMap(UUID.init(uuidString:)),
                        groupID: fields["group"].flatMap(UUID.init(uuidString:)),
                        favorite: fields["favorite"] == "true", trashed: fields["trashed"] == "true",
                        order: fields["order"].flatMap(Int.init), tags: decodeTags(fields["tags"]),
                        archived: fields["archived"] == "true" ? true : nil))
                }
            }
        }
        let body = legacyBody ?? text
        let id = properties?.id ?? fallbackID ?? UUID()
        let cached = try? PropertyListDecoder().decode(Formatting.self, from: Data(contentsOf: formatURL(id)))
        let rows = cached?.digest == digest(body) ? cached?.rows.flatMap(MarkdownNote.upgradeCodeRows) : nil
        let note = Note(id: id, title: properties?.title ?? file.deletingPathExtension().lastPathComponent,
                        rows: rows ?? MarkdownNote.decode(body, in: directory),
                        parentID: properties?.parentID, groupID: properties?.groupID,
                        favorite: properties?.favorite, trashed: properties?.trashed,
                        order: properties?.order, tags: properties?.tags, archived: properties?.archived)
        return Entry(url: file, content: bytes, note: note, legacyBody: legacyBody)
    }

    func readImportedNote(at file: URL) throws -> Note {
        let raw = try String(contentsOf: file, encoding: .utf8)
        let (metadata, body) = split(raw)
        return Note(title: decodeTitle(metadata["title"]) ?? file.deletingPathExtension().lastPathComponent,
                    rows: MarkdownNote.decode(body, in: file.deletingLastPathComponent()), tags: decodeTags(metadata["tags"]))
    }

    func copyWorkspace(to destination: URL) throws -> MarkdownLibrary {
        let from = directory.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        let to = destination.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        guard !to.starts(with: from), !from.starts(with: to) else {
            throw StorageLocationError("请选择与当前笔记文件夹互不包含的位置。")
        }
        let existing = try manager.contentsOfDirectory(at: destination, includingPropertiesForKeys: nil)
        guard existing.allSatisfy({ $0.lastPathComponent == ".DS_Store" }) else {
            throw StorageLocationError("请选择空文件夹，以免覆盖已有文件。可以在选择窗口中新建一个。")
        }

        let sources = try manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent != ".DS_Store" }
        let stage = destination.appendingPathComponent(".NoteFlow-copy-" + UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: stage, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: stage) }

        for source in sources {
            try manager.copyItem(at: source, to: stage.appendingPathComponent(source.lastPathComponent))
        }
        let staged = MarkdownLibrary(directory: stage)
        guard staged.exists else { throw StorageLocationError("当前笔记文件夹缺少资料，未切换保存位置。") }
        _ = try staged.load()

        var installed: [URL] = []
        do {
            for source in sources {
                let name = source.lastPathComponent
                let target = destination.appendingPathComponent(name)
                try manager.moveItem(at: stage.appendingPathComponent(name), to: target)
                installed.append(target)
            }
            let result = MarkdownLibrary(directory: destination)
            _ = try result.load()
            return result
        } catch {
            for url in installed.reversed() {
                try? manager.moveItem(at: url, to: stage.appendingPathComponent(url.lastPathComponent))
            }
            throw error
        }
    }

    private func availableFile(for note: Note, keeping existing: URL? = nil) -> URL {
        let safe = note.name.replacingOccurrences(of: #"[^\p{L}\p{N} _-]"#, with: "_", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let title = safe.isEmpty ? "无标题" : String(safe.prefix(42))
        let preferred = directory.appendingPathComponent(title + ".md")
        if let existing, existing.lastPathComponent.compare(preferred.lastPathComponent, options: .caseInsensitive) == .orderedSame {
            return existing
        }
        var candidate = preferred
        var suffix = 2
        while manager.fileExists(atPath: candidate.path), candidate != existing {
            candidate = directory.appendingPathComponent("\(title) \(suffix).md")
            suffix += 1
        }
        return candidate
    }

    private func formatURL(_ id: UUID) -> URL {
        directory.appendingPathComponent(".formatting").appendingPathComponent(id.uuidString + ".plist")
    }

    private func metadataURL(for file: URL) -> URL {
        let key = digest(file.lastPathComponent.precomposedStringWithCanonicalMapping)
        return directory.appendingPathComponent(".metadata").appendingPathComponent(key + ".json")
    }

    private func writeMetadata(_ metadata: Metadata, for file: URL) throws {
        let index = metadataURL(for: file)
        try manager.createDirectory(at: index.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(metadata).write(to: index, options: .atomic)
    }

    private func decodeTags(_ raw: String?) -> [String]? {
        guard let raw, let tags = try? JSONDecoder().decode([String].self, from: Data(raw.utf8)) else { return nil }
        return NoteTags.normalize(tags)
    }

    private func decodeTitle(_ raw: String?) -> String? {
        guard let raw else { return nil }
        return (try? JSONDecoder().decode(String.self, from: Data(raw.utf8))) ?? raw
    }

    private func split(_ text: String) -> ([String: String], String) {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        guard normalized.hasPrefix("---\n"), let end = normalized.dropFirst(4).range(of: "\n---\n") else { return ([:], normalized) }
        var fields: [String: String] = [:]
        for line in normalized.dropFirst(4)[..<end.lowerBound].split(separator: "\n") {
            guard let divider = line.firstIndex(of: ":") else { continue }
            fields[String(line[..<divider])] = line[line.index(after: divider)...].trimmingCharacters(in: .whitespaces)
        }
        guard fields["id"] != nil || fields["title"] != nil else { return ([:], normalized) }
        return (fields, String(normalized[end.upperBound...]))
    }
}

@MainActor enum MarkdownNote {
    private static let columns = "<!-- noteflow:columns -->"
    private static let column = "<!-- noteflow:column -->"
    private static let end = "<!-- noteflow:end-columns -->"

    static func export(_ note: Note, to folder: URL) throws {
        let manager = FileManager.default
        let scratch = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: scratch, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: scratch) }

        let rows = note.rows ?? [PageRow(cells: [PageText(content: note.content, richText: note.richText)])]
        let body = try encode(rows, noteID: note.id, in: scratch)
        let slug = note.name.replacingOccurrences(of: #"[^\p{L}\p{N} _-]"#, with: "_", options: .regularExpression)
        let name = String(slug.prefix(64))
        let document = scratch.appendingPathComponent(name + ".md")
        var text = body
        if let tags = note.tags, !tags.isEmpty {
            let encoder = JSONEncoder()
            let title = String(decoding: try encoder.encode(note.title), as: UTF8.self)
            let encodedTags = String(decoding: try encoder.encode(tags), as: UTF8.self)
            text = "---\ntitle: \(title)\ntags: \(encodedTags)\n---\n" + body
        }
        try text.write(to: document, atomically: true, encoding: .utf8)

        var target = folder.appendingPathComponent(name, isDirectory: true)
        var suffix = 2
        while manager.fileExists(atPath: target.path) {
            target = folder.appendingPathComponent("\(name) \(suffix)", isDirectory: true)
            suffix += 1
        }
        try manager.moveItem(at: scratch, to: target)
    }

    private static let inlineWhiteboard = "<!-- noteflow:inline-whiteboard "

    static func encode(_ rows: [PageRow], noteID: UUID, in directory: URL, inlineAssets: Bool = false) throws -> String {
        try rows.map { row in
            if let code = row.codeBlock { return code.markdown }
            if let board = row.whiteboard {
                if inlineAssets {
                    return inlineWhiteboard + (try JSONEncoder().encode(board)).base64EncodedString() + " -->"
                }
                return try encodeWhiteboard(board, rowID: row.id, noteID: noteID, in: directory)
            }
            let cells = try row.cells.map { try encodeText($0.attributed, noteID: noteID, in: directory, inlineAssets: inlineAssets) }
            if cells.count == 1 { return cells[0] }
            return columns + "\n" + cells.joined(separator: "\n" + column + "\n") + "\n" + end
        }.joined(separator: "\n")
    }

    private static func encodeWhiteboard(_ board: Whiteboard, rowID: UUID, noteID: UUID,
                                         in directory: URL) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(board)
        let hash = SHA256.hash(data: data).prefix(12).map { String(format: "%02x", $0) }.joined()
        let stem = "assets/\(noteID.uuidString.lowercased())/whiteboard-\(rowID.uuidString.lowercased())-\(hash)"
        let json = directory.appendingPathComponent(stem + ".json")
        let image = directory.appendingPathComponent(stem + ".png")
        let manager = FileManager.default
        try manager.createDirectory(at: json.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !manager.fileExists(atPath: image.path) {
            guard let png = board.previewPNG() else { throw StorageLocationError("无法生成白板预览。") }
            try png.write(to: image, options: .atomic)
        }
        if !manager.fileExists(atPath: json.path) { try data.write(to: json, options: .atomic) }
        return "![白板](\(stem).png)"
    }

    private static func decodeWhiteboard(_ line: String, in directory: URL) -> PageRow? {
        if line.hasPrefix(inlineWhiteboard), line.hasSuffix(" -->"),
           let data = Data(base64Encoded: String(line.dropFirst(inlineWhiteboard.count).dropLast(4))),
           let board = try? JSONDecoder().decode(Whiteboard.self, from: data) {
            return PageRow(cells: [], whiteboard: board)
        }
        let prefix = "![白板]("
        guard line.hasPrefix(prefix), line.hasSuffix(".png)") else { return nil }
        let stem = String(line.dropFirst(prefix.count).dropLast(5))
        let segments = stem.split(separator: "/", omittingEmptySubsequences: false)
        guard segments.count == 3, segments[0] == "assets", UUID(uuidString: String(segments[1])) != nil,
              segments[2].hasPrefix("whiteboard-") else { return nil }
        let identity = segments[2].dropFirst("whiteboard-".count)
        let hash = identity.dropFirst(37)
        guard let id = UUID(uuidString: String(identity.prefix(36))), identity.dropFirst(36).first == "-",
              hash.utf8.count == 24, hash.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { return nil }
        let root = directory.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        let file = directory.appendingPathComponent(stem + ".json").resolvingSymlinksInPath().standardizedFileURL
        guard file.pathComponents.starts(with: root),
              let data = try? Data(contentsOf: file),
              let board = try? JSONDecoder().decode(Whiteboard.self, from: data) else { return nil }
        return PageRow(id: id, cells: [], whiteboard: board)
    }

    private static func encodeText(_ text: NSAttributedString, noteID: UUID, in directory: URL,
                                   inlineAssets: Bool) throws -> String {
        let string = text.string as NSString
        var output = ""
        var offset = 0
        var codeLanguage: String?
        var codeFence = "```"
        func endCode() {
            guard codeLanguage != nil else { return }
            if output.last != "\n" { output += "\n" }
            output += codeFence
            codeLanguage = nil
        }
        func blockEnd(from firstLine: NSRange, attribute: NSAttributedString.Key, value: String) -> Int {
            var end = NSMaxRange(firstLine)
            while end < string.length, text.attribute(attribute, at: end, effectiveRange: nil) as? String == value {
                end = NSMaxRange(string.paragraphRange(for: NSRange(location: end, length: 0)))
            }
            return end
        }
        while offset < string.length {
            let line = string.paragraphRange(for: NSRange(location: offset, length: 0))
            if let value = text.attribute(AssistantReplyFormat.attribute, at: offset, effectiveRange: nil) as? String,
               let format = AssistantReplyFormat(rawValue: value) {
                endCode()
                let end = blockEnd(from: line, attribute: AssistantReplyFormat.attribute, value: value)
                let hasNewline = string.character(at: end - 1) == 10
                let range = NSRange(location: offset, length: end - offset - (hasNewline ? 1 : 0))
                let content = NSMutableAttributedString(attributedString: text.attributedSubstring(from: range))
                content.removeAttribute(AssistantReplyFormat.attribute, range: NSRange(location: 0, length: content.length))
                let body = try encodeText(content, noteID: noteID, in: directory, inlineAssets: inlineAssets)
                if !output.isEmpty && output.last != "\n" { output += "\n" }
                output += format.openingMarker + "\n" + format.wrapMarkdown(body) + "\n"
                output += AssistantReplyFormat.closingMarker + (hasNewline ? "\n" : "")
                offset = end
                continue
            }
            if let kind = text.attribute(AssistantBox.attribute, at: offset, effectiveRange: nil) as? String,
               let box = AssistantBox(rawValue: kind) {
                endCode()
                let end = blockEnd(from: line, attribute: AssistantBox.attribute, value: kind)
                let hasNewline = string.character(at: end - 1) == 10
                let range = NSRange(location: offset, length: end - offset - (hasNewline ? 1 : 0))
                let content = NSMutableAttributedString(attributedString: text.attributedSubstring(from: range))
                content.removeAttribute(AssistantBox.attribute, range: NSRange(location: 0, length: content.length))
                if !output.isEmpty && output.last != "\n" { output += "\n" }
                output += box.openingMarker + "\n"
                output += try encodeText(content, noteID: noteID, in: directory, inlineAssets: inlineAssets)
                output += "\n" + AssistantBox.closingMarker + (hasNewline ? "\n" : "")
                offset = end
                continue
            }
            let hasNewline = NSMaxRange(line) > offset && string.character(at: NSMaxRange(line) - 1) == 10
            var content = NSRange(location: offset, length: line.length - (hasNewline ? 1 : 0))
            let plain = string.substring(with: content)
            let traits = text.attributes(at: offset, effectiveRange: nil)
            if let language = traits[.markdownCodeLanguage] as? String {
                if codeLanguage != language {
                    endCode()
                    if !output.isEmpty && output.last != "\n" { output += "\n" }
                    var end = offset
                    var longestRun = 2
                    while end < string.length, text.attribute(.markdownCodeLanguage, at: end, effectiveRange: nil) as? String == language {
                        let paragraph = string.paragraphRange(for: NSRange(location: end, length: 0))
                        let content = string.substring(with: paragraph)
                        longestRun = max(longestRun, content.split(whereSeparator: { $0 != "`" }).map(\.count).max() ?? 0)
                        end = NSMaxRange(paragraph)
                    }
                    codeFence = String(repeating: "`", count: longestRun + 1)
                    output += codeFence + language + "\n"
                    codeLanguage = language
                }
                output += plain + (hasNewline ? "\n" : "")
                offset = NSMaxRange(line)
                continue
            }
            if codeLanguage != nil { endCode(); output += "\n" }
            if let table = MarkdownTable.encode(text, from: offset, cellMarkup: { value, attributes, header in
                if inlineAssets, let source = attributes[ArticlePaste.imageSource] as? URL {
                    return imageMarkup(attributes[.markdownImageAlternative] as? String ?? "图片", source.relativeString)
                }
                return markup(value, attributes: attributes, isHeading: header, inTable: true)
            }) {
                output += table.markdown
                offset = table.end
                continue
            }
            let heading = PageHeading.level(for: traits)
            let prefixes = [(Block.quote.prefix, "> "), (PageTextView.calloutPrefix, "> [!NOTE] "),
                            ("☐ ", "- [ ] "), ("☑ ", "- [x] "), ("• ", "- ")]
            let paragraphStyle = traits[.paragraphStyle] as? NSParagraphStyle
            let indent = String(repeating: " ", count: min(12, max(0, Int((paragraphStyle?.firstLineHeadIndent ?? 0) / 8))))
            if let noteID = traits[.markdownFootnoteDefinition] as? String, plain.hasPrefix("[\(noteID)] ") {
                output += "[^\(noteID)]: "
                let size = ("[\(noteID)] " as NSString).length
                content.location += size
                content.length -= size
            } else if let numbered = NumberedListPrefix.parse(plain), let task = numbered.task {
                output += indent + numbered.numberText + task.markdown
                content.location += numbered.text.utf16.count
                content.length -= numbered.text.utf16.count
            } else if let (prefix, markdown) = prefixes.first(where: { plain.hasPrefix($0.0) }) {
                if prefix == "• " || prefix == "☐ " || prefix == "☑ " { output += indent }
                output += markdown
                let size = (prefix as NSString).length
                content.location += size
                content.length -= size
            } else if plain == Block.divider.prefix {
                output += "---" + (hasNewline ? "\n" : "")
                offset = NSMaxRange(line)
                continue
            } else if let heading {
                output += String(repeating: "#", count: heading) + " "
            } else if plain.range(of: #"^\d{1,9}\. "#, options: .regularExpression) != nil {
                output += indent
            }
            var cursor = content.location
            while cursor < NSMaxRange(content) {
                var span = NSRange()
                let attributes = text.attributes(at: cursor, longestEffectiveRange: &span, in: content)
                if inlineAssets, let source = attributes[ArticlePaste.imageSource] as? URL {
                    let alt = attributes[.markdownImageAlternative] as? String ?? "图片"
                    output += imageMarkup(alt, source.relativeString)
                } else if let attachment = attributes[.attachment] as? NSTextAttachment,
                   let data = attachment.fileWrapper?.regularFileContents ?? ArticlePaste.image(of: attachment)?.tiffRepresentation {
                    let ext = assetExtension(attachment.fileWrapper?.preferredFilename)
                    if inlineAssets {
                        let mime = ext == "jpg" ? "jpeg" : ext == "tif" ? "tiff" : ext
                        output += imageMarkup("图片", "data:image/\(mime);base64,\(data.base64EncodedString())")
                        cursor = NSMaxRange(span)
                        continue
                    }
                    let name = digest(Data(data).base64EncodedString()).prefix(20)
                    let relative = "assets/\(noteID.uuidString.lowercased())/\(name).\(ext)"
                    let url = directory.appendingPathComponent(relative)
                    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    if !FileManager.default.fileExists(atPath: url.path) { try data.write(to: url, options: .atomic) }
                    output += "![图片](\(relative))"
                } else {
                    let fragment = string.substring(with: span)
                    output += markup(fragment, attributes: attributes, isHeading: heading != nil)
                }
                cursor = NSMaxRange(span)
            }
            if hasNewline { output += "\n" }
            offset = NSMaxRange(line)
        }
        endCode()
        return output
    }

    private static func digest(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static func imageMarkup(_ alt: String, _ url: String) -> String {
        let title = alt.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "]", with: "\\]")
        let path = url.replacingOccurrences(of: " ", with: "%20").replacingOccurrences(of: ")", with: "%29")
        return "![\(title)](\(path))"
    }

    private static func assetExtension(_ filename: String?) -> String {
        let ext = filename.map { URL(fileURLWithPath: $0).pathExtension.lowercased() } ?? ""
        return ["png", "jpg", "jpeg", "tif", "tiff", "gif", "webp", "bmp"].contains(ext) ? ext : "tiff"
    }

    private static func markup(_ value: String, attributes: [NSAttributedString.Key: Any], isHeading: Bool, inTable: Bool = false) -> String {
        if value.contains("\u{2028}") {
            return value.components(separatedBy: "\u{2028}").map {
                markup($0, attributes: attributes, isHeading: isHeading, inTable: inTable)
            }.joined(separator: "<br>")
        }
        guard !value.trimmingCharacters(in: .whitespaces).isEmpty else { return value }
        if let id = attributes[.markdownFootnoteReference] as? String, value == "[\(id)]" { return "[^\(id)]" }
        let font = attributes[.font] as? NSFont
        let punctuation: Set<Character> = ["\\", "`", "*", "_", "[", "]", "<", ">", "~", "#", "|"]
        var output = value.reduce(into: "") { result, character in
            if punctuation.contains(character) { result.append("\\") }
            result.append(character)
        }
        if font?.isFixedPitch == true {
            let longestRun = value.split(whereSeparator: { $0 != "`" }).map(\.count).max() ?? 0
            let tick = String(repeating: "`", count: longestRun + 1)
            let content = inTable ? value.replacingOccurrences(of: "|", with: "\\|") : value
            let padding = content.hasPrefix("`") || content.hasSuffix("`")
                || (content.hasPrefix(" ") && content.hasSuffix(" ")) ? " " : ""
            output = tick + padding + content + padding + tick
        } else if let font {
            let traits = NSFontManager.shared.traits(of: font)
            if traits.contains(.italicFontMask) { output = "*" + output + "*" }
            if traits.contains(.boldFontMask) && !isHeading { output = "**" + output + "**" }
        }
        if let link = attributes[.link] {
            let url = String(describing: link).replacingOccurrences(of: " ", with: "%20").replacingOccurrences(of: ")", with: "%29")
            output = "[\(output)](\(url))"
        }
        if let value = attributes[.strikethroughStyle] as? Int, value != 0 { output = "~~" + output + "~~" }
        return output
    }

    static func decode(_ body: String, in directory: URL) -> [PageRow] {
        var rows: [PageRow] = []
        var lines: [String] = []
        var cells: [PageText]?
        var fence: CodeFence?
        var blockFence: CodeFence?
        var codeLines: [Substring] = []
        var assistantEnd: String?
        func text() -> PageText { PageText(renderText(lines.joined(separator: "\n"), in: directory)) }
        let source = body.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let sourceLines = source.components(separatedBy: "\n")
        for (index, line) in sourceLines.enumerated() {
            if let open = blockFence {
                if open.closes(line) {
                    rows.append(PageRow(cells: [], codeBlock: CodeBlock(text: codeLines.joined(separator: "\n"), language: open.language)))
                    blockFence = nil
                    codeLines = []
                } else if index != sourceLines.count - 1 || !line.isEmpty {
                    codeLines.append(open.contentLine(line))
                }
                continue
            }
            if let open = fence {
                lines.append(line)
                if open.closes(line) { fence = nil }
                continue
            }
            if let open = CodeFence(opening: line) {
                if cells == nil, assistantEnd == nil {
                    if !lines.isEmpty { rows.append(PageRow(cells: [text()])) }
                    lines = []
                    blockFence = open
                } else {
                    fence = open
                    lines.append(line)
                }
                continue
            }
            if let end = assistantEnd {
                lines.append(line)
                if line == end { assistantEnd = nil }
                continue
            }
            if AssistantReplyFormat.allCases.contains(where: { $0.openingMarker == line }),
               sourceLines[(index + 1)...].contains(AssistantReplyFormat.closingMarker) {
                assistantEnd = AssistantReplyFormat.closingMarker
            } else if AssistantBox.allCases.contains(where: { $0.openingMarker == line }),
                      sourceLines[(index + 1)...].contains(AssistantBox.closingMarker) {
                assistantEnd = AssistantBox.closingMarker
            }
            if assistantEnd != nil { lines.append(line); continue }
            if cells == nil, var board = decodeWhiteboard(line, in: directory) {
                if !lines.isEmpty { rows.append(PageRow(cells: [text()])) }
                lines = []
                if rows.contains(where: { $0.id == board.id }) { board.id = UUID() }
                rows.append(board)
                continue
            }
            switch line {
            case columns where cells == nil:
                if !lines.isEmpty { rows.append(PageRow(cells: [text()])) }
                lines = []
                cells = []
            case column where cells != nil:
                cells?.append(text())
                lines = []
            case end where cells != nil:
                cells?.append(text())
                rows.append(PageRow(cells: cells ?? [PageText()]))
                lines = []
                cells = nil
            default:
                lines.append(line)
            }
        }
        if let open = blockFence {
            rows.append(PageRow(cells: [], codeBlock: CodeBlock(text: codeLines.joined(separator: "\n"), language: open.language)))
        }
        if let cells { rows.append(PageRow(cells: cells + [text()])) }
        else if !lines.isEmpty || rows.last?.cells.isEmpty != false { rows.append(PageRow(cells: [text()])) }
        return rows
    }

    // Lift previously saved fenced paragraphs into standalone rows without decoding
    // the surrounding prose from Markdown and losing its rich-text attributes.
    fileprivate static func upgradeCodeRows(_ row: PageRow) -> [PageRow] {
        guard row.cells.count == 1, let cell = row.cells.first,
              cell.markdownRuns?.contains(where: { $0.codeLanguage != nil }) == true else { return [row] }
        let text = cell.attributed
        let source = text.string as NSString
        var rows: [PageRow] = []
        var proseStart = 0
        var offset = 0
        func codeLanguage(at index: Int) -> String? {
            let attributes = text.attributes(at: index, effectiveRange: nil)
            guard attributes[AssistantBox.attribute] == nil,
                  attributes[AssistantReplyFormat.attribute] == nil else { return nil }
            return attributes[.markdownCodeLanguage] as? String
        }
        while offset < source.length {
            let line = source.paragraphRange(for: NSRange(location: offset, length: 0))
            guard let language = codeLanguage(at: offset) else { offset = NSMaxRange(line); continue }
            if proseStart < offset {
                let end = source.character(at: offset - 1) == 10 ? offset - 1 : offset
                rows.append(PageRow(cells: [PageText(text.attributedSubstring(from: NSRange(location: proseStart, length: end - proseStart)))]))
            }
            var end = NSMaxRange(line)
            while end < source.length, codeLanguage(at: end) == language {
                end = NSMaxRange(source.paragraphRange(for: NSRange(location: end, length: 0)))
            }
            let contentEnd = end < source.length && source.character(at: end - 1) == 10 ? end - 1 : end
            let content = source.substring(with: NSRange(location: offset, length: contentEnd - offset))
            rows.append(PageRow(cells: [], codeBlock: CodeBlock(text: content, language: language)))
            offset = end
            proseStart = end
        }
        guard !rows.isEmpty else { return [row] }
        let suffix = NSRange(location: proseStart, length: source.length - proseStart)
        rows.append(PageRow(cells: [PageText(text.attributedSubstring(from: suffix))]))
        return rows
    }

    static func renderAssistant(_ markdown: String,
                                bodyStyle: [NSAttributedString.Key: Any] = Block.body.attributes) -> NSAttributedString {
        let normalized = markdown.replacingOccurrences(of: "\r\n", with: "\n")
        var lines = normalized.components(separatedBy: "\n")
        if let first = lines.first?.lowercased(), ["```markdown", "```md"].contains(first),
           lines.count > 2, lines.last == "```" {
            lines.removeFirst()
            lines.removeLast()
        }
        return renderText(lines.joined(separator: "\n"), bodyStyle: bodyStyle)
    }

    static func renderClipboard(_ markdown: String) -> NSAttributedString {
        let text = NSMutableAttributedString(attributedString: renderText(
            markdown.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        ))
        // Clipboard line breaks in prose should remain editable as ordinary editor paragraphs.
        // Inside a table, a paragraph break would instead create a new cell.
        let source = text.string as NSString
        var end = source.length
        while end > 0 {
            let range = source.range(of: "\u{2028}", options: .backwards, range: NSRange(location: 0, length: end))
            guard range.location != NSNotFound else { break }
            end = range.location
            let style = text.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle
            if style?.textBlocks.isEmpty != false { text.replaceCharacters(in: range, with: "\n") }
        }
        return text
    }

    static func renderFilePreview(_ markdown: String, in directory: URL?) -> NSAttributedString {
        renderText(markdown.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n"), in: directory)
    }

    private static func renderText(_ markdown: String, in directory: URL? = nil,
                                   bodyStyle: [NSAttributedString.Key: Any] = Block.body.attributes) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let lines = markdown.components(separatedBy: "\n")
        let footnotes = Set(lines.compactMap { footnoteDefinition(in: $0)?.id })
        var fence: (marker: String, language: String)?
        var index = 0
        var previousStyle = bodyStyle
        var emittedLine = false
        func appendLine(_ text: NSAttributedString, style: [NSAttributedString.Key: Any]) {
            if emittedLine {
                result.append(NSAttributedString(string: "\n", attributes: previousStyle))
            }
            result.append(text)
            previousStyle = style
            emittedLine = true
        }
        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let open = fence {
                if trimmed.count >= open.marker.count && trimmed.allSatisfy({ $0 == open.marker.first }) {
                    fence = nil
                    index += 1
                    continue
                }
                var style = Block.code.attributes
                style[.markdownCodeLanguage] = open.language
                style[.backgroundColor] = NSColor.quaternaryLabelColor.withAlphaComponent(0.10)
                appendLine(NSAttributedString(string: line, attributes: style), style: style)
            } else if let format = AssistantReplyFormat.allCases.first(where: { $0.openingMarker == line }),
                      let end = lines[(index + 1)...].firstIndex(of: AssistantReplyFormat.closingMarker) {
                let body = format.unwrapMarkdown(lines[(index + 1)..<end])
                let content = NSMutableAttributedString(attributedString: renderText(body, in: directory, bodyStyle: bodyStyle))
                content.addAttribute(AssistantReplyFormat.attribute, value: format.rawValue,
                                     range: NSRange(location: 0, length: content.length))
                var separator = bodyStyle
                if content.length > 0,
                   let paragraph = content.attribute(.paragraphStyle, at: content.length - 1,
                                                     effectiveRange: nil) as? NSParagraphStyle,
                   !paragraph.textBlocks.isEmpty {
                    separator[.paragraphStyle] = paragraph
                }
                appendLine(content, style: separator)
                index = end + 1
                continue
            } else if let box = AssistantBox.allCases.first(where: { $0.openingMarker == line }),
                      let end = lines[(index + 1)...].firstIndex(of: AssistantBox.closingMarker) {
                let body = lines[(index + 1)..<end].joined(separator: "\n")
                if box == .provider {
                    let style = AssistantBox.providerStyle
                    var separator = style
                    separator[AssistantBox.attribute] = nil
                    let label = decodeInline(body, style: [:], in: nil, footnotes: []).string
                    appendLine(NSAttributedString(string: label, attributes: style), style: separator)
                } else {
                    let content = NSMutableAttributedString(attributedString: renderText(body, in: directory, bodyStyle: bodyStyle))
                    content.addAttribute(AssistantBox.attribute, value: box.rawValue, range: NSRange(location: 0, length: content.length))
                    appendLine(content, style: bodyStyle)
                }
                index = end + 1
                continue
            } else if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                let marker = String(trimmed.prefix { $0 == trimmed.first })
                let language = trimmed.dropFirst(marker.count).split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
                fence = (marker, language)
            } else if let table = MarkdownTable.parse(lines, at: index) {
                let styled = table.attributed(bodyStyle: bodyStyle) { cell, style in
                    decodeInline(cell, style: style, in: directory, footnotes: footnotes)
                }
                appendLine(styled, style: styled.attributes(at: styled.length - 1, effectiveRange: nil))
                index += table.lineCount
                continue
            } else {
                let styled = paragraph(line, bodyStyle: bodyStyle, directory: directory, footnotes: footnotes)
                appendLine(styled.text, style: styled.style)
            }
            index += 1
        }
        return result
    }

    private static func paragraph(_ source: String, bodyStyle: [NSAttributedString.Key: Any],
                                  directory: URL?, footnotes: Set<String>)
        -> (text: NSAttributedString, style: [NSAttributedString.Key: Any]) {
        var line = source
        var prefix = ""
        var style = bodyStyle
        if let title = line.range(of: #"^#{1,6}[ \t]+"#, options: .regularExpression) {
            let level = line[title].prefix { $0 == "#" }.count
            line.removeSubrange(title)
            line = line.replacingOccurrences(of: #"[ \t]+#+[ \t]*$"#, with: "", options: .regularExpression)
            style = headingStyle(level)
        } else if let note = footnoteDefinition(in: line) {
            prefix = "[\(note.id)] "
            line = note.body
            style[.markdownFootnoteDefinition] = note.id
        } else if line == ">" || line.hasPrefix("> ") {
            line = line == ">" ? "" : String(line.dropFirst(2))
            prefix = Block.quote.prefix
            if line.hasPrefix("[!NOTE] ") {
                line = String(line.dropFirst("[!NOTE] ".count))
                prefix = PageTextView.calloutPrefix
            }
        } else if let marker = listMarker(in: line) {
            line = marker.body
            prefix = marker.visible
            let paragraph = (style[.paragraphStyle] as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle
                ?? NSMutableParagraphStyle()
            paragraph.firstLineHeadIndent = CGFloat(marker.indent) * 8
            paragraph.headIndent = paragraph.firstLineHeadIndent + ceil(NSAttributedString(string: prefix, attributes: style).size().width)
            style[.paragraphStyle] = paragraph
        } else if line.range(of: #"^ {0,3}(?:(?:- *){3,}|(?:\* *){3,}|(?:_ *){3,})$"#, options: .regularExpression) != nil {
            line = Block.divider.prefix
        }
        let result = NSMutableAttributedString(string: prefix, attributes: style)
        result.append(decodeInline(line, style: style, in: directory, footnotes: footnotes))
        return (result, style)
    }

    private static func headingStyle(_ level: Int) -> [NSAttributedString.Key: Any] {
        if level == 1 { return Block.h1.attributes }
        if level == 2 { return Block.h2.attributes }
        if level == 3 { return Block.h3.attributes }
        var style = Block.body.attributes
        let paragraph = (style[.paragraphStyle] as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle
            ?? NSMutableParagraphStyle()
        paragraph.headerLevel = level
        style[.paragraphStyle] = paragraph
        style[.font] = NSFont.systemFont(ofSize: CGFloat(22 - level), weight: .semibold)
        return style
    }

    private static func listMarker(in line: String) -> (visible: String, body: String, indent: Int)? {
        let indentation = line.prefix { $0 == " " || $0 == "\t" || $0 == "\u{00A0}" }
        let indent = min(12, indentation.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) })
        var text = String(line.dropFirst(indentation.count))
        if let bullet = text.range(of: #"^[-*+][ \t]+"#, options: .regularExpression) {
            text.removeSubrange(bullet)
            if let task = TaskCheckbox.markdownPrefix(in: text) {
                text.removeSubrange(task.range)
                return (task.checkbox.text, text, indent)
            }
            return ("• ", text, indent)
        }
        if let number = text.range(of: #"^\d{1,9}[.)][ \t]+"#, options: .regularExpression) {
            let numeral = text[number].prefix { $0.isNumber }
            let body = String(text[number.upperBound...])
            if let task = TaskCheckbox.markdownPrefix(in: body) {
                return (task.checkbox.text + numeral + ". ", String(body[task.range.upperBound...]), indent)
            }
            return (numeral + ". ", body, indent)
        }
        return nil
    }

    private static let footnotePattern = try! NSRegularExpression(pattern: #"^\[\^([A-Za-z0-9_-]+)\]:[ \t]*(.*)$"#)
    private static let referencePattern = try! NSRegularExpression(pattern: #"\[\^([A-Za-z0-9_-]+)\]"#)
    private static let inlineBreakPattern = try! NSRegularExpression(pattern: #"<br\s*/?\s*>"#, options: .caseInsensitive)

    private static func footnoteDefinition(in line: String) -> (id: String, body: String)? {
        let source = line as NSString
        guard let match = footnotePattern.firstMatch(in: line, range: NSRange(location: 0, length: source.length)) else { return nil }
        return (source.substring(with: match.range(at: 1)), source.substring(with: match.range(at: 2)))
    }

    private static func decodeInline(_ line: String, style: [NSAttributedString.Key: Any],
                                     in directory: URL?, footnotes: Set<String>) -> NSAttributedString {
        let mayContainEscapedReference = line.contains("\\[^")
        guard let parsed = try? AttributedString(markdown: line, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else {
            return NSAttributedString(string: line, attributes: style)
        }
        let result = NSMutableAttributedString()
        var keyboardStyle = false
        for run in parsed.runs {
            let fragment = String(parsed[run.range].characters)
            let intent = run.inlinePresentationIntent
            var attributes = style
            if intent?.contains(.inlineHTML) == true {
                let lower = fragment.lowercased()
                if lower == "<kbd>" { keyboardStyle = true; continue }
                if lower == "</kbd>" { keyboardStyle = false; continue }
                if lower.range(of: #"^</?(div|span|p)(?:\s[^>]*)?>$"#, options: .regularExpression) != nil { continue }
                let range = NSRange(location: 0, length: fragment.utf16.count)
                let breaks = inlineBreakPattern.matches(in: fragment, range: range)
                if !breaks.isEmpty, breaks.reduce(0, { $0 + $1.range.length }) == range.length {
                    result.append(NSAttributedString(string: String(repeating: "\u{2028}", count: breaks.count), attributes: style))
                    continue
                }
            }
            if let font = attributes[.font] as? NSFont {
                let manager = NSFontManager.shared
                var chosen = font
                if intent?.contains(.stronglyEmphasized) == true { chosen = manager.convert(chosen, toHaveTrait: .boldFontMask) }
                if intent?.contains(.emphasized) == true { chosen = manager.convert(chosen, toHaveTrait: .italicFontMask) }
                if intent?.contains(.code) == true || keyboardStyle {
                    chosen = .monospacedSystemFont(ofSize: font.pointSize, weight: .regular)
                    attributes[.backgroundColor] = NSColor.quaternaryLabelColor.withAlphaComponent(0.12)
                }
                if intent?.contains(.strikethrough) == true { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
                attributes[.font] = chosen
            }
            if let image = run.imageURL {
                let alt = fragment.isEmpty ? "图片" : fragment
                let embedded = image.absoluteString.range(of: #"^data:image/[a-zA-Z0-9.+-]+;base64,"#, options: .regularExpression)
                    .flatMap { Data(base64Encoded: String(image.absoluteString[$0.upperBound...])) }
                let attachment = embedded.flatMap(ArticlePaste.attachmentFromFile)
                    ?? (image.scheme == nil ? directory.flatMap { localImage(image.relativeString, in: $0) } : nil)
                if let attachment {
                    let snapshot = NSMutableAttributedString(attributedString: attachment)
                    snapshot.addAttributes([ArticlePaste.imageSource: image, .markdownImageAlternative: alt],
                                           range: NSRange(location: 0, length: snapshot.length))
                    result.append(snapshot)
                    continue
                }
                attributes[ArticlePaste.imageSource] = image
                attributes[.markdownImageAlternative] = alt
                if let scheme = image.scheme?.lowercased(), ["https", "http"].contains(scheme) { attributes[.link] = image }
                result.append(NSAttributedString(string: fragment.isEmpty ? "图片" : fragment, attributes: attributes))
                continue
            }
            if let url = run.link {
                if directory == nil, url.scheme == "sandbox", ArticlePaste.isImageLink(url) { attributes[ArticlePaste.imageSource] = url }
                if directory != nil || ["https", "http", "mailto"].contains(url.scheme?.lowercased() ?? "") {
                    attributes[.link] = url
                }
            }
            let allowReferences = intent?.contains(.code) != true && run.link == nil && !footnotes.isEmpty && !mayContainEscapedReference
            appendInline(fragment, attributes: attributes, footnotes: allowReferences ? footnotes : [], to: result)
        }
        return result
    }

    private static func appendInline(_ fragment: String, attributes: [NSAttributedString.Key: Any],
                                     footnotes: Set<String>, to result: NSMutableAttributedString) {
        let text = fragment as NSString
        var start = 0
        if !footnotes.isEmpty {
            for match in referencePattern.matches(in: fragment, range: NSRange(location: 0, length: text.length)) {
                let id = text.substring(with: match.range(at: 1))
                guard footnotes.contains(id) else { continue }
                result.append(NSAttributedString(string: text.substring(with: NSRange(location: start, length: match.range.location - start)), attributes: attributes))
                var referenceStyle = attributes
                referenceStyle[.markdownFootnoteReference] = id
                referenceStyle[.superscript] = 1
                result.append(NSAttributedString(string: "[\(id)]", attributes: referenceStyle))
                start = NSMaxRange(match.range)
            }
        }
        result.append(NSAttributedString(string: text.substring(from: start), attributes: attributes))
    }

    private static func localImage(_ encodedPath: String, in directory: URL) -> NSAttributedString? {
        guard let path = encodedPath.removingPercentEncoding, !path.hasPrefix("/") else { return nil }
        let root = directory.resolvingSymlinksInPath().path + "/"
        let url = directory.appendingPathComponent(path).resolvingSymlinksInPath()
        guard url.path.hasPrefix(root), let data = try? Data(contentsOf: url) else { return nil }
        return ArticlePaste.attachmentFromFile(data)
    }
}

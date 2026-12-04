import Foundation

struct CodeBlock: Codable, Equatable {
    var text = ""
    var language = ""

    var markdown: String {
        let info = language.components(separatedBy: .newlines).first ?? ""
        let character: Character = info.contains("`") ? "~" : "`"
        let longest = text.split(whereSeparator: { $0 != character }).map(\.count).max() ?? 0
        let marker = String(repeating: character, count: max(3, longest + 1))
        let separator = info.first == character ? " " : ""
        return marker + separator + info + "\n" + (text.isEmpty ? "" : text + "\n") + marker
    }
}

struct CodeFence {
    let marker: String
    let language: String
    let indentation: Int

    init?(opening line: String) {
        indentation = line.prefix { $0 == " " }.count
        guard indentation <= 3 else { return nil }
        let body = line.dropFirst(indentation)
        guard let character = body.first, character == "`" || character == "~" else { return nil }
        marker = String(body.prefix { $0 == character })
        guard marker.count >= 3 else { return nil }
        language = body.dropFirst(marker.count).trimmingCharacters(in: .whitespaces)
        guard character != "`" || !language.contains("`") else { return nil }
    }

    func closes(_ line: String) -> Bool {
        let leading = line.prefix { $0 == " " }.count
        let body = line.dropFirst(leading).trimmingCharacters(in: .whitespaces)
        return leading <= 3 && body.count >= marker.count && body.allSatisfy { $0 == marker.first }
    }

    func contentLine(_ line: String) -> Substring {
        line.dropFirst(min(indentation, line.prefix { $0 == " " }.count))
    }
}

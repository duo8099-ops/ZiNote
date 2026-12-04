import AppKit

enum NoteFlowIcon: String, CaseIterable, Identifiable {
    case cobalt
    case frost = "original"
    case coral

    static let storageKey = "noteFlow.appIcon"
    var id: Self { self }

    init(forSkinID id: String) {
        switch id {
        case Skin.prism.id: self = .cobalt
        case Skin.creamFruit.id: self = .coral
        default: self = .frost
        }
    }

    var title: String {
        switch self {
        case .cobalt: "钴蓝"
        case .frost: "霜白"
        case .coral: "珊瑚"
        }
    }
}

@MainActor enum NoteFlowIdentity {
    private static let original: NSImage = {
        if let url = Bundle.main.url(forResource: "NoteFlow", withExtension: "icns"),
           let image = NSImage(contentsOf: url) { return image }
        return NSImage(systemSymbolName: "note.text", accessibilityDescription: "ZiNote") ?? NSImage()
    }()
    private static var variants: [NoteFlowIcon: NSImage] = [:]

    static func image(for choice: NoteFlowIcon) -> NSImage {
        if let image = variants[choice] { return image }
        guard let url = Bundle.main.url(forResource: "NoteFlow-" + choice.rawValue, withExtension: "png"),
              let image = NSImage(contentsOf: url) else { return original }
        variants[choice] = image
        return image
    }

    static func apply(_ choice: NoteFlowIcon) {
        NSApplication.shared.applicationIconImage = image(for: choice)
    }
}

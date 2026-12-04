import SwiftUI
import Translation

@available(macOS 15, *)
struct WhiteboardTranslation: View {
    struct TextChange {
        let source: String
        let target: String
    }

    private struct Language: Identifiable {
        let id: String
        let name: String
    }

    private static let languages = [
        Language(id: "zh-Hans", name: "简体中文"), Language(id: "en", name: "英语"),
        Language(id: "ja", name: "日语"), Language(id: "ko", name: "韩语"),
        Language(id: "fr", name: "法语"), Language(id: "de", name: "德语"),
        Language(id: "es", name: "西班牙语")
    ]

    let items: [WhiteboardElement]
    let apply: ([UUID: TextChange]) -> Void
    @State private var source = "zh-Hans"
    @State private var target = "en"
    @State private var configuration: TranslationSession.Configuration?
    @State private var running = false
    @State private var error: String?
    @State private var preview: [UUID: TextChange] = [:]

    private var candidates: [WhiteboardElement] {
        items.filter { $0.kind.textEditable && $0.locked != true && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("翻译白板文字").font(.headline)
            Picker("原文语言", selection: $source) {
                ForEach(Self.languages) { Text($0.name).tag($0.id) }
            }
            Picker("目标语言", selection: $target) {
                ForEach(Self.languages) { Text($0.name).tag($0.id) }
            }
            .disabled(running)
            if let error {
                Text(error).font(.caption).foregroundStyle(.red)
            } else if !preview.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(candidates) { item in
                            if let changed = preview[item.id] {
                                VStack(alignment: .leading) {
                                    Text(changed.source).foregroundStyle(.secondary)
                                    Text(changed.target)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
                .frame(maxHeight: 180)
            } else {
                Text("使用 macOS 系统翻译。首次使用可能需要下载语言包。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button(running ? "翻译中…" : "预览译文", action: start)
                    .disabled(source == target || candidates.isEmpty || running)
                Button("应用译文") { apply(preview) }.disabled(preview.isEmpty || running)
            }
        }
        .onChange(of: source) { _, _ in preview = [:]; error = nil }
        .onChange(of: target) { _, _ in preview = [:]; error = nil }
        .translationTask(configuration) { session in
            let requests = candidates.map { TranslationSession.Request(sourceText: $0.text, clientIdentifier: $0.id.uuidString) }
            do {
                let responses = try await session.translations(from: requests)
                let changes = responses.reduce(into: [UUID: TextChange]()) { result, response in
                    if let id = response.clientIdentifier.flatMap(UUID.init(uuidString:)) {
                        result[id] = TextChange(source: response.sourceText, target: response.targetText)
                    }
                }
                preview = changes
            } catch {
                self.error = error.localizedDescription
            }
            running = false
        }
    }

    private func start() {
        running = true
        error = nil
        preview = [:]
        let from = Locale.Language(identifier: source)
        let to = Locale.Language(identifier: target)
        if configuration?.source == from && configuration?.target == to {
            configuration?.invalidate()
        } else {
            configuration = .init(source: from, target: to)
        }
    }
}

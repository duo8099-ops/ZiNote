import SwiftUI

struct AIModelEditorContext: Identifiable {
    let id = UUID()
    let endpoint: AIEndpoint?
    var initialSettings: AIModelSettings? = nil
}

struct AIModelEditor: View {
    @Environment(\.dismiss) private var dismiss
    private let original: AIEndpoint?
    private let wasCurrent: Bool
    @State private var modelSettings: AIModelSettings
    @State private var key = ""
    @State private var showDraftKey = false
    @State private var hasKey: Bool
    @State private var configuredProviders: Set<AIProvider>
    @State private var availableModels: [String] = []
    @State private var checkingConnection = false
    @State private var showRemoveKey = false
    @State private var credentialError = false
    @State private var status = ""
    @State private var activateAfterSaving: Bool

    init(context: AIModelEditorContext) {
        let endpoint = context.endpoint
        original = endpoint
        wasCurrent = endpoint != nil && endpoint == (try? AIModelSettings.current().endpoint())
        var draft = context.initialSettings ?? AIModelSettings()
        if context.initialSettings == nil { draft.model = "" }
        if let endpoint {
            draft.provider = endpoint.provider
            draft.model = endpoint.model
            if endpoint.provider.acceptsCustomAddress { draft.address = endpoint.baseURL.absoluteString }
        }
        _modelSettings = State(initialValue: draft)
        _hasKey = State(initialValue: (try? draft.endpoint(requiresModel: false).credentials.isConfigured) == true)
        _configuredProviders = State(initialValue: AIModelSettings.current().configuredProviders())
        _activateAfterSaving = State(initialValue: endpoint == nil)
    }

    var body: some View {
        let colors = Theme.colors
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(original == nil ? "新增模型" : "编辑模型")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(colors.ink.color)
                Spacer()
                Button {
                    modelSettings.provider = .custom
                } label: {
                    Label("新增自定义模型", systemImage: "plus")
                }
                .buttonStyle(PrismButtonStyle(prominent: modelSettings.provider == .custom))
                .accessibilityAddTraits(modelSettings.provider == .custom ? .isSelected : [])
            }
            VStack(alignment: .leading, spacing: 12) {
                providerTags("云端 API", providers: AIProvider.mainland + [.openAI])
                providerTags("订阅套餐", providers: AIProvider.subscriptions)
                providerTags("本地模型", providers: AIProvider.local)
            }
            VStack(alignment: .leading, spacing: 8) {
                if modelSettings.provider.acceptsCustomAddress {
                    let prompt = modelSettings.provider.baseURL?.absoluteString ?? "https://api.example.com/v1"
                    TextField("API 基础地址", text: $modelSettings.address, prompt: Text(prompt))
                        .textFieldStyle(.roundedBorder)
                }
                HStack {
                    TextField("模型 ID", text: $modelSettings.model, prompt: Text("选择或手动填写模型 ID"))
                        .textFieldStyle(.roundedBorder)
                    if !modelOptions.isEmpty {
                        Menu("选择模型") {
                            ForEach(modelOptions, id: \.self) { model in
                                Button(model) { modelSettings.model = model }
                            }
                        }
                        .fixedSize()
                    }
                }
                if let hint = modelSettings.provider.setupHint {
                    Text(hint)
                        .font(.system(size: 11.5))
                        .foregroundStyle(colors.ink3.color)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .onChange(of: modelSettings.provider) { _, _ in resetCredentialDraft() }
            .onChange(of: modelSettings.address) { _, _ in resetCredentialDraft() }

            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text(modelSettings.provider.isLocal ? "API KEY（可选）" : "API KEY")
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(0.5)
                        .foregroundStyle(colors.ink3.color)
                    Spacer()
                    if let url = modelSettings.provider.officialAPIURL {
                        Link(destination: url) {
                            Label(modelSettings.provider.isLocal ? "官方 API 文档" : "获取 API Key",
                                  systemImage: "arrow.up.right.square")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundStyle(colors.accent.color)
                        .help("在浏览器中打开 \(modelSettings.provider.title) 官方页面")
                    }
                }
                HStack(spacing: 8) {
                    let placeholder = hasKey ? "••••••••••••••••••••••••••••" : "输入 \(modelSettings.provider.title) API Key"
                    Group {
                        if showDraftKey {
                            TextField(placeholder, text: $key)
                        } else {
                            SecureField(placeholder, text: $key)
                        }
                    }
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(colors.ink.color)
                    .padding(.horizontal, 11)
                    .frame(height: 36)
                    .background(colors.canvas.color, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(colors.separatorStrong.color, lineWidth: 1)
                            .allowsHitTesting(false)
                    }
                    Button { showDraftKey.toggle() } label: {
                        Image(systemName: showDraftKey ? "eye.slash" : "eye")
                            .font(.system(size: 13))
                            .foregroundStyle(colors.ink2.color)
                            .frame(width: 36, height: 36)
                            .background(colors.canvas.color, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(colors.separatorStrong.color, lineWidth: 1)
                                    .allowsHitTesting(false)
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(key.isEmpty)
                    .opacity(key.isEmpty ? 0.55 : 1)
                    .accessibilityLabel(showDraftKey ? "隐藏刚输入的密钥" : "显示刚输入的密钥")
                }
                .onChange(of: key) { _, value in
                    if value.isEmpty { showDraftKey = false }
                }

                HStack {
                    Label(hasKey ? "已加密保存" : (modelSettings.provider.isLocal ? "未设置密钥" : "未设置"),
                          systemImage: hasKey ? "checkmark.circle" : "key")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(hasKey ? SkinColor("#059669", "#34D399").color : colors.ink2.color)
                    Spacer()
                    if hasKey {
                        Button("清除密钥") { showRemoveKey = true }
                            .buttonStyle(.plain)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(SkinColor("#DC2626", "#F87171").color)
                    }
                }
                .padding(.top, 2)
            }
            .padding(.top, 4)

            if !status.isEmpty {
                Text(status)
                    .font(.system(size: 12))
                    .foregroundStyle(credentialError ? Color.red : colors.ink2.color)
            }

            if modelSettings.provider == .deepSeek {
                DisclosureGroup("旧版密钥维护（迁移旧版密钥 / 移除旧版钥匙串条目）") {
                    HStack(spacing: 8) {
                        if hasKey {
                            Button("移除旧版钥匙串条目", action: removeLegacyCredential)
                                .buttonStyle(PrismButtonStyle(height: 28, horizontalPadding: 11, fontSize: 11.5))
                        } else {
                            Button("迁移旧版密钥", action: migrateCredential)
                                .buttonStyle(PrismButtonStyle(height: 28, horizontalPadding: 11, fontSize: 11.5))
                        }
                    }
                    .padding(.top, 6)
                }
                .font(.system(size: 11.5))
                .foregroundStyle(colors.ink3.color)
            }

            if original != nil, !wasCurrent {
                Toggle("设为当前模型", isOn: $activateAfterSaving)
            }

            HStack(spacing: 10) {
                Button("取消") { dismiss() }
                    .buttonStyle(PrismButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Spacer()
                if checkingConnection { ProgressView().controlSize(.small) }
                Button("获取模型", action: { checkCredential(listOnly: true) })
                    .buttonStyle(PrismButtonStyle())
                    .disabled(!canUseCredential)
                Button("验证连接", action: { checkCredential(listOnly: false) })
                    .buttonStyle(PrismButtonStyle())
                    .help(modelSettings.provider.isLocal ? "向本机服务发送一条简短测试消息。"
                          : "发送一条简短的测试消息，可能计入用量。")
                    .disabled(!canUseCredential || (try? modelSettings.endpoint()) == nil)
                Button("保存模型", action: saveCredential)
                    .buttonStyle(PrismButtonStyle(prominent: true))
                    .disabled(!canUseCredential || (try? modelSettings.endpoint()) == nil)
            }
            .padding(.top, 4)
        }
        .font(.system(size: 13))
        .padding(24)
        .frame(width: 540)
        .background(colors.canvas.color)
        .disabled(checkingConnection)
        .interactiveDismissDisabled(checkingConnection)
        .alert("移除 API Key？", isPresented: $showRemoveKey) {
            Button("取消", role: .cancel) {}
            Button("移除", role: .destructive) { removeCredential() }
        } message: {
            Text("同一服务地址下共用此密钥的模型都将无法调用。")
        }
    }

    private func providerTags(_ title: String, providers: [AIProvider]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Theme.colors.ink3.color)
            HStack(spacing: 7) {
                ForEach(providers) { provider in
                    let selected = modelSettings.provider == provider
                    let configured = configuredProviders.contains(provider)
                    let configuredColor = SkinColor("#137854", "#72D9AF").color
                    Button {
                        modelSettings.provider = provider
                    } label: {
                        HStack(spacing: 4) {
                            if configured {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 10))
                                    .foregroundStyle(selected ? Theme.colors.accentInk : configuredColor)
                                    .accessibilityHidden(true)
                            }
                            Text(provider.tagTitle)
                        }
                    }
                    .buttonStyle(PrismButtonStyle(prominent: selected, height: 27, horizontalPadding: 9, fontSize: 11.5))
                    .overlay {
                        if configured && !selected {
                            RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous)
                                .strokeBorder(configuredColor.opacity(0.6), lineWidth: 1)
                                .allowsHitTesting(false)
                        }
                    }
                    .accessibilityLabel(provider.tagTitle)
                    .accessibilityValue(configured ? "已配置" : "")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .help(configured ? "\(provider.title) · 已配置" : provider.title)
                }
            }
        }
    }

    private var modelOptions: [String] {
        let suggested = modelSettings.provider.suggestedModels
        let suggestedIDs = Set(suggested)
        return suggested + availableModels.filter { !suggestedIDs.contains($0) }
    }

    private var canUseCredential: Bool {
        (try? modelSettings.endpoint(requiresModel: false)) != nil
            && (modelSettings.provider.isLocal || hasKey || !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    private func resetCredentialDraft() {
        key = ""
        showDraftKey = false
        hasKey = (try? modelSettings.endpoint(requiresModel: false).credentials.isConfigured) == true
        availableModels = []
        credentialError = false
        status = ""
    }

    private func saveCredential() {
        do {
            let endpoint = try modelSettings.endpoint()
            let applied = AIModelSettings.current()
            let previouslyConfigured = applied.configuredEndpoints()
            if key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                _ = try endpoint.requestKey()
            } else {
                try endpoint.credentials.save(AIClient.normalizedKey(key))
            }
            let saved = applied.applying(endpoint, previouslyConfigured: previouslyConfigured,
                                         replacing: original,
                                         activate: activateAfterSaving || original == (try? applied.endpoint()))
            try saved.save()
            dismiss()
        } catch {
            credentialError = true
            status = error.localizedDescription
        }
    }

    private func checkCredential(listOnly: Bool) {
        guard !checkingConnection else { return }
        let draft = modelSettings
        let pasted = key.trimmingCharacters(in: .whitespacesAndNewlines)
        checkingConnection = true
        status = ""
        Task { @MainActor in
            defer { checkingConnection = false }
            do {
                let endpoint = try draft.endpoint(requiresModel: !listOnly)
                let token = try pasted.isEmpty ? endpoint.requestKey() : AIClient.normalizedKey(pasted)
                if listOnly {
                    let models = try await AIClient.listModels(for: endpoint, key: token)
                    availableModels = models
                    if endpoint.provider.isLocal, draft.model.isEmpty, models.count == 1 {
                        modelSettings.model = models[0]
                    }
                    status = models.isEmpty ? "服务返回空模型列表，可手动填写模型 ID。" : "已获取 \(models.count) 个模型。请选择文本对话模型。"
                } else {
                    try await AIClient.verifyConnection(to: endpoint, key: token)
                    status = "连接成功，模型 \(endpoint.model) 已返回回复。"
                }
                credentialError = false
            } catch {
                credentialError = true
                if draft.provider.isLocal, let issue = error as? URLError,
                   [.cannotConnectToHost, .cannotFindHost, .timedOut].contains(issue.code) {
                    status = "无法连接本机模型服务。请确认服务已启动，且地址和端口正确。"
                } else {
                    status = listOnly ? "\(error.localizedDescription) 可使用预选模型或手动填写模型 ID。" : error.localizedDescription
                }
            }
        }
    }

    private func migrateCredential() {
        do {
            let removed = try LegacyDeepSeekCredential.migrate(to: .local)
            key = ""
            hasKey = true
            configuredProviders = AIModelSettings.current().configuredProviders()
            credentialError = !removed
            status = removed ? "密钥已迁移并移除旧条目。" : "密钥已迁移。旧条目无法静默移除，可在「钥匙串访问」中删除 NoteFlow.DeepSeek。"
        } catch {
            credentialError = true
            status = error.localizedDescription
        }
    }

    private func removeLegacyCredential() {
        // Keep the old entry if the new encrypted file cannot be opened.
        guard (try? DeepSeekCredentials.local.load()) != nil else {
            credentialError = true
            status = "请先重新保存可读取的 API Key。"
            return
        }
        let removed = LegacyDeepSeekCredential.remove()
        credentialError = !removed
        status = removed ? "旧版钥匙串条目已清除。" : "无法静默移除旧条目。可在「钥匙串访问」中删除 NoteFlow.DeepSeek。"
    }

    private func removeCredential() {
        do {
            let endpoint = try modelSettings.endpoint(requiresModel: false)
            try endpoint.credentials.remove()
            configuredProviders = AIModelSettings.current().configuredProviders()
            status = "已移除 \(endpoint.provider.title) 的 API Key。"
            credentialError = false
        } catch {
            credentialError = true
            status = "无法移除密钥文件，请重试。"
        }
        hasKey = (try? modelSettings.endpoint(requiresModel: false).credentials.isConfigured) == true
        key = ""
    }

}

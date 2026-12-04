import CryptoKit
import Foundation

enum AIProvider: String, CaseIterable, Identifiable, Codable {
    case deepSeek, volcengine, volcengineAgentPlan, bigModel
    case dashScope, dashScopeTokenPlan, dashScopeCodingPlan
    case openAI, ollama, lmStudio, custom

    var id: Self { self }

    static let mainland: [Self] = [.deepSeek, .volcengine, .bigModel, .dashScope]
    static let subscriptions: [Self] = [.volcengineAgentPlan, .dashScopeTokenPlan, .dashScopeCodingPlan]

    static let local: [Self] = [.ollama, .lmStudio]

    var isLocal: Bool { Self.local.contains(self) }
    var acceptsCustomAddress: Bool { self == .custom || isLocal }

    var title: String {
        switch self {
        case .deepSeek: "DeepSeek"
        case .volcengine: "火山方舟 · 豆包"
        case .volcengineAgentPlan: "火山方舟 · Agent Plan"
        case .bigModel: "智谱 GLM · 通用 API"
        case .dashScope: "阿里云百炼 · 通义千问"
        case .dashScopeTokenPlan: "阿里云百炼 · Token Plan"
        case .dashScopeCodingPlan: "阿里云百炼 · Coding Plan"
        case .openAI: "OpenAI"
        case .ollama: "Ollama"
        case .lmStudio: "LM Studio"
        case .custom: "自定义兼容接口"
        }
    }

    var tagTitle: String {
        switch self {
        case .volcengine: "火山方舟"
        case .volcengineAgentPlan: "方舟 Agent Plan"
        case .bigModel: "智谱 GLM"
        case .dashScope: "百炼千问"
        case .dashScopeTokenPlan: "百炼 Token Plan"
        case .dashScopeCodingPlan: "百炼 Coding Plan"
        default: title
        }
    }

    var baseURL: URL? {
        let address: String
        switch self {
        case .deepSeek: address = "https://api.deepseek.com"
        case .volcengine: address = "https://ark.cn-beijing.volces.com/api/v3"
        case .volcengineAgentPlan: address = "https://ark.cn-beijing.volces.com/api/plan/v3"
        case .bigModel: address = "https://open.bigmodel.cn/api/paas/v4"
        case .dashScope: address = "https://dashscope.aliyuncs.com/compatible-mode/v1"
        case .dashScopeTokenPlan: address = "https://token-plan.cn-beijing.maas.aliyuncs.com/compatible-mode/v1"
        case .dashScopeCodingPlan: address = "https://coding.dashscope.aliyuncs.com/v1"
        case .openAI: address = "https://api.openai.com/v1"
        case .ollama: address = "http://127.0.0.1:11434/v1"
        case .lmStudio: address = "http://127.0.0.1:1234/v1"
        case .custom: return nil
        }
        return URL(string: address)
    }

    var officialAPIURL: URL? {
        let address: String
        switch self {
        case .deepSeek: address = "https://platform.deepseek.com/api_keys"
        case .volcengine: address = "https://console.volcengine.com/ark/region:cn-beijing/apiKey"
        case .volcengineAgentPlan: address = "https://ark.volcengine.com/region:cn-beijing/subscription/agent-plan"
        case .bigModel: address = "https://bigmodel.cn/usercenter/proj-mgmt/apikeys"
        case .dashScope: address = "https://bailian.console.aliyun.com/cn-beijing/model/settings/api-key"
        case .dashScopeTokenPlan: address = "https://bailian.console.aliyun.com/cn-beijing/subscription/token-plan/personal"
        case .dashScopeCodingPlan: address = "https://bailian.console.aliyun.com/cn-beijing/subscription/coding-plan"
        case .openAI: address = "https://platform.openai.com/api-keys"
        case .ollama: address = "https://docs.ollama.com/api/openai-compatibility"
        case .lmStudio: address = "https://lmstudio.ai/docs/developer/openai-compat"
        case .custom: return nil
        }
        return URL(string: address)
    }

    var suggestedModels: [String] {
        switch self {
        case .deepSeek: ["deepseek-flash", "deepseek-v4-pro"]
        case .volcengine: ["doubao-seed-2-0-mini-260215", "doubao-seed-2-0-lite-260215", "doubao-seed-2-0-pro-260215"]
        case .volcengineAgentPlan: ["doubao-seed-2.0-mini", "doubao-seed-2.1-lite", "glm-5.3", "glm-5.3-flash"]
        case .bigModel: ["glm-5.3", "glm-5.3-flash", "glm-4.7-flash"]
        case .dashScope: ["qwen3.8-flash", "qwen3.8-max"]
        case .dashScopeTokenPlan: ["qwen3.8-flash", "qwen3.8-max", "qwen4-max"]
        case .dashScopeCodingPlan: ["qwen3.7-plus"]
        case .openAI, .ollama, .lmStudio, .custom: []
        }
    }

    var setupHint: String? {
        switch self {
        case .volcengine: "使用火山方舟普通 API Key。也可以填写在方舟控制台创建的推理接入点 ID。"
        case .volcengineAgentPlan: "使用 Agent Plan 专属 API Key。可用模型以你订阅的套餐为准。"
        case .bigModel: "使用智谱开放平台 API Key，按账户余额或通用 API 资源包计费。GLM Coding Plan 用于编程场景。"
        case .dashScope: "使用百炼按量付费 API Key。"
        case .dashScopeTokenPlan: "使用 Token Plan 专属 API Key。可用模型以你订阅的套餐为准。"
        case .dashScopeCodingPlan: "使用百炼 Coding Plan 专属 API Key。"
        case .ollama: "启动 Ollama 并准备好模型，然后点击「获取模型」。"
        case .lmStudio: "在 LM Studio 中启动本地服务器，然后点击「获取模型」。"
        case .deepSeek, .openAI, .custom: nil
        }
    }
}

struct AIEndpoint: Codable, Hashable {
    let provider: AIProvider
    let baseURL: URL
    let model: String

    var credentials: DeepSeekCredentials {
        credentials(in: .local)
    }

    func requestKey(in store: DeepSeekCredentials = .local) throws -> String? {
        let vault = credentials(in: store)
        if provider.isLocal, !vault.isConfigured { return nil }
        return try vault.load()
    }

    func credentials(in store: DeepSeekCredentials) -> DeepSeekCredentials {
        switch provider {
        case .deepSeek: store
        case .openAI: store.scoped(to: "OpenAI")
        case .custom, .ollama, .lmStudio:
            store.scoped(to: (provider == .custom ? "Custom" : provider.rawValue) + "-" + SHA256.hash(data: Data(baseURL.absoluteString.utf8))
                .map { String(format: "%02x", $0) }.joined())
        default: store.scoped(to: provider.rawValue)
        }
    }
}

struct AIModelSettings: Codable, Equatable {
    static let storageKey = "aiModelSettings"

    var provider: AIProvider = .deepSeek
    var deepSeekModel = AIProvider.deepSeek.suggestedModels[0]
    var openAIModel = ""
    var customModel = ""
    var customBaseURL = ""
    private var savedEndpoints: [AIEndpoint]?
    private var providerModels: [AIProvider: String]?
    private var localAddresses: [AIProvider: String]?

    var address: String {
        get {
            provider.isLocal ? localAddresses?[provider] ?? provider.baseURL?.absoluteString ?? "" : customBaseURL
        }
        set {
            if provider.isLocal {
                var addresses = localAddresses ?? [:]
                addresses[provider] = newValue
                localAddresses = addresses
            } else {
                customBaseURL = newValue
            }
        }
    }

    var model: String {
        get {
            switch provider {
            case .deepSeek: deepSeekModel
            case .openAI: openAIModel
            case .custom: customModel
            default: providerModels?[provider] ?? provider.suggestedModels.first ?? ""
            }
        }
        set {
            switch provider {
            case .deepSeek: deepSeekModel = newValue
            case .openAI: openAIModel = newValue
            case .custom: customModel = newValue
            default:
                var models = providerModels ?? [:]
                models[provider] = newValue
                providerModels = models
            }
        }
    }

    static func current(from defaults: UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey: storageKey),
              let saved = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return saved
    }

    func save(to defaults: UserDefaults = .standard) throws {
        defaults.set(try JSONEncoder().encode(self), forKey: Self.storageKey)
    }

    func configuredEndpoints(in store: DeepSeekCredentials = .local) -> [AIEndpoint] {
        let endpoints = savedEndpoints ?? [AIProvider.deepSeek, .openAI, .custom].compactMap { provider in
            var settings = self
            settings.provider = provider
            return try? settings.endpoint()
        }
        var seen: Set<AIEndpoint> = []
        return endpoints.filter {
            seen.insert($0).inserted && ($0.provider.isLocal || $0.credentials(in: store).isConfigured)
        }
    }

    func configuredProviders(in store: DeepSeekCredentials = .local) -> Set<AIProvider> {
        var providers = Set(configuredEndpoints(in: store).map(\.provider))
        // Fixed cloud providers share a saved key across their models.
        for provider in AIProvider.allCases where !provider.acceptsCustomAddress {
            guard let baseURL = provider.baseURL else { continue }
            let endpoint = AIEndpoint(provider: provider, baseURL: baseURL, model: "")
            if endpoint.credentials(in: store).isConfigured { providers.insert(provider) }
        }
        return providers
    }

    func applying(_ endpoint: AIEndpoint, previouslyConfigured: [AIEndpoint],
                  replacing original: AIEndpoint?, activate: Bool) -> Self {
        var saved = self
        if activate {
            saved.provider = endpoint.provider
            saved.model = endpoint.model
            if endpoint.provider.acceptsCustomAddress { saved.address = endpoint.baseURL.absoluteString }
        }
        var endpoints = savedEndpoints ?? previouslyConfigured
        if let original, let index = endpoints.firstIndex(of: original) {
            endpoints[index] = endpoint
        } else {
            endpoints.append(endpoint)
        }
        var seen: Set<AIEndpoint> = []
        saved.savedEndpoints = endpoints.filter { seen.insert($0).inserted }
        return saved
    }

    func endpoint(requiresModel: Bool = true) throws -> AIEndpoint {
        let model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !requiresModel || !model.isEmpty else {
            throw AIClient.Failure(message: "请选择或输入要使用的模型 ID。")
        }

        let baseURL: URL
        if let preset = provider.baseURL, !provider.isLocal {
            baseURL = preset
        } else {
            let addressError = provider.isLocal
                ? "请输入本机服务地址，例如 \(provider.baseURL?.absoluteString ?? "http://127.0.0.1:11434/v1")。"
                : "请输入 HTTPS API 基础地址，例如 https://api.example.com/v1。"
            guard var components = URLComponents(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
                  let scheme = components.scheme?.lowercased(), let host = components.host?.lowercased(),
                  !host.isEmpty, !host.contains(where: \.isWhitespace),
                  components.user == nil, components.password == nil, components.query == nil, components.fragment == nil
            else { throw AIClient.Failure(message: addressError) }
            if provider.isLocal {
                guard ["http", "https"].contains(scheme), ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host) else {
                    throw AIClient.Failure(message: addressError)
                }
            } else if scheme != "https" {
                throw AIClient.Failure(message: addressError)
            }
            components.scheme = scheme
            components.host = host
            if (scheme == "https" && components.port == 443) || (scheme == "http" && components.port == 80) {
                components.port = nil
            }
            while components.percentEncodedPath.hasSuffix("/") { components.percentEncodedPath.removeLast() }
            guard !components.path.hasSuffix("/chat/completions"), !components.path.hasSuffix("/models") else {
                throw AIClient.Failure(message: addressError)
            }
            if provider.isLocal, components.path.isEmpty { components.path = "/v1" }
            guard let url = components.url else { throw AIClient.Failure(message: "API 基础地址无效。") }
            baseURL = url
        }
        return AIEndpoint(provider: provider, baseURL: baseURL, model: model)
    }
}

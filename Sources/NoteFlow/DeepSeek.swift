import Foundation

enum AIClient {
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static let directSession = URLSession(configuration: .ephemeral, delegate: NoRedirects(), delegateQueue: nil)

    private static let localSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.connectionProxyDictionary = [
            "HTTPEnable": 0, "HTTPSEnable": 0, "SOCKSEnable": 0,
            "ProxyAutoConfigEnable": 0, "ProxyAutoDiscoveryEnable": 0
        ]
        return URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }()

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private struct Response: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable { let content: String? }
            let message: Message
            let finish_reason: String?
        }
        let choices: [Choice]
        let model: String?
    }

    private struct Models: Decodable {
        struct Model: Decodable { let id: String }
        let data: [Model]
    }

    static func normalizedKey(_ value: String) throws -> String {
        let surrounding = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'“”‘’\u{FEFF}\u{200B}"))
        var key = value.trimmingCharacters(in: surrounding)
        if let separator = key.firstIndex(where: \.isWhitespace), key[..<separator].lowercased() == "bearer" {
            key = key[separator...].trimmingCharacters(in: surrounding)
        }
        guard !key.isEmpty else { throw Failure(message: "请先在「设置 → AI 功能」保存 API Key。") }
        guard !key.contains("://"), key.unicodeScalars.allSatisfy({ (0x21...0x7E).contains($0.value) }) else {
            throw Failure(message: "API Key 格式不正确。请粘贴服务商生成的完整 Key。")
        }
        return key
    }

    static func listModels(for endpoint: AIEndpoint, key: String?, using session: URLSession? = nil) async throws -> [String] {
        let request = try authorizedRequest(path: "models", endpoint: endpoint, key: key, timeout: 15)
        let data = try await send(request, using: session ?? (endpoint.provider.isLocal ? localSession : directSession))
        guard let models = try? JSONDecoder().decode(Models.self, from: data) else {
            throw Failure(message: "服务返回了无法识别的模型列表。可手动填写模型 ID。")
        }
        return Set(models.data.map(\.id).filter { !$0.isEmpty }).sorted()
    }

    struct Generation {
        let content: String
        let model: String
    }

    struct Exchange {
        let question: String
        let answer: String
    }

    static func verifyConnection(to endpoint: AIEndpoint, key: String?, using session: URLSession? = nil) async throws {
        _ = try await generate("只回复 OK。", endpoint: endpoint, key: key,
                               verification: true, using: session)
    }

    static func generate(_ input: String, context: String = "", improve: Bool,
                         endpoint: AIEndpoint, key: String?,
                         history: [Exchange] = [],
                         using session: URLSession? = nil) async throws -> Generation {
        try await generate(input, context: context, improve: improve, endpoint: endpoint, key: key,
                           history: history, verification: false, using: session)
    }

    private static func generate(_ input: String, context: String = "", improve: Bool = false,
                                 endpoint: AIEndpoint, key: String?, history: [Exchange] = [],
                                 verification: Bool, using session: URLSession?) async throws -> Generation {
        var request = try authorizedRequest(path: "chat/completions", endpoint: endpoint, key: key, timeout: endpoint.provider.isLocal ? 180 : 60)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let instruction = improve
            ? "润色用户提供的正文，保留原意、事实和语言。只输出润色后的正文，不要用代码围栏包裹。"
            : "使用提问的语言直接回答，输出可插入笔记的内容。需要结构时使用简洁的标题和列表。不要用代码围栏包裹整篇答案。只有用户要求或问题确实需要时才给代码示例。"
        // 提问时把引用内容一起发过去，模型才知道「这段」指的是哪一段。
        let content: String
        if improve || context.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            content = input
        } else {
            content = "【参考内容】\n\(context)\n\n【要求】\n\(input)"
        }
        var messages = [["role": "system", "content": instruction]]
        if !improve {
            for exchange in history.suffix(6) {
                messages.append(["role": "user", "content": exchange.question])
                messages.append(["role": "assistant", "content": exchange.answer])
            }
        }
        messages.append(["role": "user", "content": content])
        var payload: [String: Any] = ["model": endpoint.model, "stream": false, "messages": messages]
        if endpoint.provider == .deepSeek || (verification && endpoint.provider == .bigModel) {
            payload["thinking"] = ["type": "disabled"]
        }
        if verification, !endpoint.provider.acceptsCustomAddress {
            let limit = endpoint.provider == .openAI ? "max_completion_tokens" : "max_tokens"
            payload[limit] = 256
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        let data = try await send(request, using: session ?? (endpoint.provider.isLocal ? localSession : directSession))
        let response = try JSONDecoder().decode(Response.self, from: data)
        let choice = response.choices.first
        guard let content = choice?.message.content?.trimmingCharacters(in: .whitespacesAndNewlines),
              !content.isEmpty, choice?.finish_reason != "content_filter" else {
            throw Failure(message: "所选模型没有返回可插入的文字。")
        }
        let reportedModel = response.model?.trimmingCharacters(in: .whitespacesAndNewlines)
        return Generation(content: content, model: reportedModel.flatMap { $0.isEmpty ? nil : $0 } ?? endpoint.model)
    }

    private static func authorizedRequest(path: String, endpoint: AIEndpoint, key: String?, timeout: TimeInterval) throws -> URLRequest {
        var request = URLRequest(url: endpoint.baseURL.appendingPathComponent(path), cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: timeout)
        if let key {
            request.setValue("Bearer \(try normalizedKey(key))", forHTTPHeaderField: "Authorization")
        } else if !endpoint.provider.isLocal {
            throw Failure(message: "请先在「设置 → AI 功能」保存 API Key。")
        }
        return request
    }

    private static func send(_ request: URLRequest, using session: URLSession) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: return data
        case 401: throw Failure(message: "服务拒绝了此 API Key（401）。请在「设置 → AI 功能」验证连接或更换密钥。")
        case 402: throw Failure(message: "服务账户余额不足（402）。")
        case 403: throw Failure(message: "服务拒绝了此请求（403）。请检查账户或 API Key 权限。")
        case 404: throw Failure(message: "服务找不到所请求的模型或接口（404）。")
        case 429: throw Failure(message: "请求过于频繁，请稍后重试。")
        case let status: throw Failure(message: "模型请求失败（HTTP \(status)）。")
        }
    }
}

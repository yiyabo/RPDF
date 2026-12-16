import Foundation
import Security

enum Vendor: String, Codable, CaseIterable {
    case deepseek = "DeepSeek", kimi = "Kimi", kimiWorld = "Kimi 国际版", gemini = "Gemini", openai = "OpenAI", custom = "自定义"
    var endpoint: String {
        switch self {
        case .deepseek: return "https://api.deepseek.com"
        case .kimi: return "https://api.moonshot.cn/v1"
        case .kimiWorld: return "https://api.moonshot.ai/v1"
        case .gemini: return "https://generativelanguage.googleapis.com/v1beta/openai"
        case .openai: return "https://api.openai.com/v1"
        case .custom: return ""
        }
    }
    var models: [String] {
        switch self {
        case .deepseek: return ["deepseek-flash","deepseek-v4-pro"]
        case .kimi,.kimiWorld: return ["kimi-k2.6","kimi-k2.5"]
        case .gemini: return ["gemini-4-hydrogen","gemini-3.7-flash"]
        case .openai: return ["gpt-5.4-mini","gpt-5.4"]
        case .custom: return []
        }
    }
}
extension String {
    var clean: String { trimmingCharacters(in:.whitespacesAndNewlines) }
}
struct AIError: LocalizedError {
    let message: String
    init(_ text:String) { message = text }
    var errorDescription: String? { message }
}
struct Profile: Codable, Equatable {
    var vendor: Vendor
    var model: String
    var host: String
    var stream: Bool = true
    var hasKey = false
    init(_ vendor: Vendor) {
        self.vendor = vendor
        self.model = vendor.models.first ?? ""
        host = vendor.endpoint
    }
    func destination() throws -> URL {
        let target = vendor == .custom ? host.clean : vendor.endpoint
        guard var parts = URLComponents(string:target), let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.fragment == nil, parts.query == nil,
              parts.scheme == "https" || (parts.scheme=="http" && ["127.0.0.1","localhost","[::1]","::1"].contains(host.lowercased())) else {
            throw AIError(tr("请填入 HTTPS 接口地址。本机服务也可使用 http://localhost 或 127.0.0.1。"))
        }
        while parts.path.hasSuffix("/") { parts.path.removeLast() }
        if !parts.path.hasSuffix("/chat/completions") { parts.path += "/chat/completions" }
        guard let url = parts.url else { throw AIError(tr("接口地址格式有误。")) }
        return url
    }
    func validated(_ key: String) throws -> Connection {
        guard !model.clean.isEmpty else { throw AIError(tr("请填写模型 ID。")) }
        let url = try destination()
        if key.clean.isEmpty && vendor != .custom { throw AIError(tr("请填写 \(vendor.label) API Key。","Enter your \(vendor.label) API key.")) }
        if key.clean.contains(where:{$0.isWhitespace}) { throw AIError(tr("密钥中不能包含空格或换行。")) }
        return Connection(profile:self,url:url,key:key.clean)
    }
}
struct Preferences: Codable {
    var selected = Vendor.deepseek
    var profiles = [String:Profile]()
    var language = "简体中文"
    var auto = false
    func profile(_ v:Vendor) -> Profile { profiles[v.rawValue] ?? Profile(v) }
    var current: Profile { profile(selected) }
    var configured: Bool { profiles[selected.rawValue] != nil && (current.hasKey || selected == .custom) }
}
enum Secret {
    static func query(_ profile: Profile) throws -> [String:Any] {
        let account = try profile.destination().absoluteString
        #if CHECK
        let service = "studio.zhijian.PDFReader.testSecrets"
        #else
        let service = "studio.zhijian.PDFReader.api"
        #endif
        return [kSecClass as String:kSecClassGenericPassword,
                kSecAttrService as String:service,
                kSecAttrAccount as String:account]
    }
    static func read(_ profile: Profile) throws -> String {
        if !profile.hasKey { return "" }
        var q = try query(profile)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary,&result)
        guard status == errSecSuccess, let data = result as? Data, let text = String(data:data,encoding:.utf8) else {
            throw AIError(tr("无法读取钥匙串中的密钥。请在模型设置中重新输入。"))
        }
        return text
    }
    static func set(_ key: String, for profile: Profile) throws {
        var q = try query(profile)
        let status: OSStatus
        if key.isEmpty {
            status = SecItemDelete(q as CFDictionary)
            if status==errSecItemNotFound { return }
        } else {
            let attrs = [kSecValueData as String:Data(key.utf8)]
            let update = SecItemUpdate(q as CFDictionary,attrs as CFDictionary)
            if update == errSecItemNotFound {
                q[kSecValueData as String] = Data(key.utf8)
                q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
                status = SecItemAdd(q as CFDictionary,nil)
            } else { status = update }
        }
        if status != errSecSuccess { throw AIError(tr("钥匙串未能保存更改（\(status)）。请检查钥匙串权限。","Keychain could not save your changes (\(status)). Check access permissions.")) }
    }
}
final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void) { completionHandler(nil) }
}
struct Connection {
    let profile: Profile
    let url: URL
    let key: String
    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 120
        c.timeoutIntervalForResource = 360
        c.urlCache = nil
        c.httpCookieStorage = nil
        c.urlCredentialStorage = nil
        return URLSession(configuration:c,delegate:NoRedirect(),delegateQueue:nil)
    }()
    func request(_ messages:[[String:String]], selection:Bool = false) throws -> URLRequest {
        var r = URLRequest(url:url)
        r.httpMethod = "POST"
        r.setValue("application/json",forHTTPHeaderField:"Content-Type")
        if !key.isEmpty { r.setValue("Bearer "+key,forHTTPHeaderField:"Authorization") }
        var body:[String:Any] = ["model":profile.model.clean,"stream":profile.stream,"messages":messages]
        // Skip reasoning for selection translation. Chat and
        // third-party OpenAI-compatible endpoints retain their own defaults.
        if selection, profile.vendor == .deepseek, Vendor.deepseek.models.contains(profile.model.clean) {
            body["thinking"] = ["type":"disabled"]
        }
        r.httpBody = try JSONSerialization.data(withJSONObject:body)
        return r
    }
    func text(from data: Data) throws -> (String,Bool) {
        guard let payload = try? JSONSerialization.jsonObject(with:data) as? [String:Any] else {
            throw AIError(tr("返回的数据格式无法识别。请检查接口是否兼容 Chat Completions。"))
        }
        if payload["error"] != nil { throw AIError(tr("模型服务返回错误，请检查模型 ID、额度或上下文长度。")) }
        guard let first = (payload["choices"] as? [[String:Any]])?.first else { return ("",false) }
        let delta = (first["delta"] ?? first["message"]) as? [String:Any]
        let parts = delta?["content"] as? [[String:Any]]
        let value = delta?["content"] as? String ?? parts?.compactMap{$0["text"] as? String}.joined() ?? ""
        return (value,first["finish_reason"] as? String == "length")
    }
    func run(_ messages:[[String:String]], partial: @escaping @MainActor (String)->Void) async throws -> String {
        try await receive(messages,selection:false,partial:partial).text
    }
    func receive(_ messages:[[String:String]], selection:Bool, partial:@escaping @MainActor (String)->Void) async throws -> (text:String, complete:Bool) {
        try Task.checkCancellation()
        let (bytes,response) = try await Self.session.bytes(for:request(messages,selection:selection))
        defer { if Task.isCancelled { bytes.task.cancel() } }
        guard let http = response as? HTTPURLResponse else { throw AIError(tr("服务未返回 HTTP 响应。")) }
        guard (200...299).contains(http.statusCode) else {
            bytes.task.cancel()
            let info: String
            switch http.statusCode {
            case 401,403: info = tr("请检查 API Key 和模型访问权限。")
            case 402: info = tr("请检查账户余额。")
            case 404: info = tr("请检查接口地址和模型 ID。")
            case 413: info = tr("文档过长，请使用当前页或选中文字。")
            case 429: info = tr("请求过于频繁或额度不足，请稍后再试。")
            case 400,422: info = tr("请检查模型名称、流式选项或尝试缩小提问范围。")
            case 300...399: info = tr("接口要求跳转。请填写最终服务地址。")
            default: info = tr("请稍后重试或更换服务。")
            }
            throw AIError("HTTP \(http.statusCode) · \(info)")
        }
        var answer = "", raw = ""
        var streamed = false, truncated = false
        let interval = selection ? 0.040 : 0.095
        var update = Date.distantPast
        var finished = false
        for try await line in bytes.lines {
            try Task.checkCancellation()
            if line.hasPrefix("data:") {
                streamed = true
                let part = String(line.dropFirst(5)).clean
                if part == "[DONE]" { finished = true; break }
                if part.isEmpty { continue }
                let (token,short) = try text(from:Data(part.utf8))
                truncated = truncated || short
                answer += token
                if !token.isEmpty && Date().timeIntervalSince(update) >= interval {
                    update = Date()
                    await partial(answer)
                }
                if answer.utf8.count > 800_000 { bytes.task.cancel(); throw AIError(tr("回复过长，请缩小提问范围。")) }
            } else if !streamed && !line.hasPrefix(":") && !line.hasPrefix("event:") {
                raw += line
                if raw.utf8.count > 4_000_000 { bytes.task.cancel(); throw AIError(tr("返回的数据过大。")) }
            }
        }
        try Task.checkCancellation()
        if !streamed { (answer,truncated) = try text(from:Data(raw.utf8)) }
        if answer.clean.isEmpty { throw AIError(tr("没有收到正文。请检查模型 ID 或切换流式设置。")) }
        let interrupted = streamed && !finished && http.value(forHTTPHeaderField:"Content-Type")?.contains("event-stream")==true
        if truncated { answer += tr("\n\n*已达到模型的输出长度限制。*") }
        else if interrupted {
            answer += tr("\n\n*流式连接已结束，请确认回复是否完整。*")
        }
        return (answer,!truncated && !interrupted)
    }
}

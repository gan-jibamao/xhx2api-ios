import Foundation

// MARK: - 错误

enum APIError: LocalizedError, Equatable {
    case unauthorized
    case http(Int, String?)
    case decoding(String)
    case transport(String)
    case timeout(Int)
    case invalidURL

    var errorDescription: String? {
        switch self {
        case .unauthorized: return "密钥无效或未填写"
        case .http(let code, let msg): return msg?.isEmpty == false ? msg : "HTTP \(code)"
        case .decoding(let detail): return "数据解析失败：\(detail)"
        case .transport(let detail): return detail
        case .timeout(let seconds): return "请求超时（\(seconds) 秒无响应）"
        case .invalidURL: return "服务器地址无效"
        }
    }
}

// MARK: - 客户端

/// 与 xhx2api 面板通信的唯一入口。
///
/// 所有请求走 `/panel/api/*` + `Authorization: Bearer <api_key>`（panel.go:231 的 authOK）。
/// 超时时间逐接口照抄面板前端 app.js 的 timeoutMs 表：签到 200s、冬季打卡 1300s、
/// 单号操作 90s、积分 60s/90s。iOS 默认 60s 会把长任务判死。
struct APIClient: Sendable {
    var baseURL: URL
    var apiKey: String
    var session: URLSession

    init(baseURL: URL, apiKey: String, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.session = session
    }

    static let apiPrefix = "panel/api"

    /// 面板 JSON 字段全是 snake_case。
    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    // MARK: 基础请求

    private func makeRequest(
        path: String,
        method: String,
        query: [URLQueryItem],
        body: Data?,
        timeout: TimeInterval
    ) throws -> URLRequest {
        // 用字符串拼接而不是 appendingPathComponent：uid 里可能有需要转义的字符，
        // 已经 encode 过的片段（%20）不能被再编码一次成 %2520。
        var base = baseURL.absoluteString
        while base.hasSuffix("/") { base.removeLast() }
        guard var comps = URLComponents(string: base + "/" + path) else {
            throw APIError.invalidURL
        }
        if !query.isEmpty { comps.queryItems = query }
        guard let url = comps.url else { throw APIError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeout
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if !apiKey.isEmpty {
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return req
    }

    /// 网关错误体是 `{"error":"…"}`；nginx 可能是 HTML 页。两种都压成一句人话。
    private static func serverMessage(_ raw: String, code: Int) -> String {
        if let data = raw.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let msg = obj["error"] as? String,
           !msg.isEmpty {
            return msg
        }
        let stripped = raw
            .replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if stripped.isEmpty { return "HTTP \(code)" }
        return String(stripped.prefix(160))
    }

    private func execute(_ req: URLRequest, timeout: TimeInterval) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            // 取消必须原样抛出：包成 transport 上层就认不出「下拉刷新被打断」了
            if error.isCancellation { throw error }
            if let urlError = error as? URLError, urlError.code == .timedOut {
                throw APIError.timeout(Int(timeout))
            }
            let ns = error as NSError
            if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorTimedOut {
                throw APIError.timeout(Int(timeout))
            }
            throw APIError.transport(error.humanMessage)
        }
        guard let http = response as? HTTPURLResponse else {
            throw APIError.transport("无 HTTP 响应")
        }
        if http.statusCode == 401 { throw APIError.unauthorized }
        guard (200..<300).contains(http.statusCode) else {
            let raw = String(data: data.prefix(800), encoding: .utf8) ?? ""
            throw APIError.http(http.statusCode, Self.serverMessage(raw, code: http.statusCode))
        }
        return data
    }

    private static func encodeBody(_ body: (any Encodable)?) -> Data? {
        guard let body else { return nil }
        // JSONValue 的键是配置原样（snake_case 已经是对的），不能再被转一次
        if let json = body as? JSONValue {
            let enc = JSONEncoder()
            enc.outputFormatting = [.withoutEscapingSlashes]
            return try? enc.encode(json)
        }
        let enc = JSONEncoder()
        enc.keyEncodingStrategy = .convertToSnakeCase
        enc.outputFormatting = [.withoutEscapingSlashes]
        return try? enc.encode(AnyEncodable(body))
    }

    // MARK: 公开请求方法

    func getData(
        _ path: String,
        query: [URLQueryItem] = [],
        timeout: TimeInterval = 12
    ) async throws -> Data {
        let req = try makeRequest(path: path, method: "GET", query: query, body: nil, timeout: timeout)
        return try await execute(req, timeout: timeout)
    }

    @discardableResult
    func postData(
        _ path: String,
        query: [URLQueryItem] = [],
        body: (any Encodable)? = nil,
        timeout: TimeInterval = 300
    ) async throws -> Data {
        let req = try makeRequest(
            path: path,
            method: "POST",
            query: query,
            body: Self.encodeBody(body),
            timeout: timeout
        )
        return try await execute(req, timeout: timeout)
    }

    func get<T: Decodable>(
        _ path: String,
        query: [URLQueryItem] = [],
        timeout: TimeInterval = 12
    ) async throws -> T {
        let data = try await getData(path, query: query, timeout: timeout)
        do {
            return try Self.decoder.decode(T.self, from: data)
        } catch {
            throw APIError.decoding(String(describing: error))
        }
    }

    /// 原样键名解码（不做 snake→camel 转换）：`config` 的 JSON 要原样回写。
    func getPlain<T: Decodable>(
        _ path: String,
        query: [URLQueryItem] = [],
        timeout: TimeInterval = 12
    ) async throws -> T {
        let data = try await getData(path, query: query, timeout: timeout)
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw APIError.decoding(String(describing: error))
        }
    }

    func post<T: Decodable>(
        _ path: String,
        query: [URLQueryItem] = [],
        body: (any Encodable)? = nil,
        timeout: TimeInterval = 300
    ) async throws -> T {
        let data = try await postData(path, query: query, body: body, timeout: timeout)
        do {
            return try Self.decoder.decode(T.self, from: data)
        } catch {
            throw APIError.decoding(String(describing: error))
        }
    }

    /// 忽略响应体的 POST（服务端回什么都能过），用于触发类操作。
    func postVoid(
        _ path: String,
        query: [URLQueryItem] = [],
        body: (any Encodable)? = nil,
        timeout: TimeInterval = 60
    ) async throws {
        _ = try await postData(path, query: query, body: body, timeout: timeout)
    }
}

/// 类型擦除，用于可选 body。
struct AnyEncodable: Encodable {
    private let encodeImpl: (Encoder) throws -> Void
    init(_ wrapped: any Encodable) { encodeImpl = wrapped.encode }
    func encode(to encoder: Encoder) throws { try encodeImpl(encoder) }
}

// MARK: - 端点

extension APIClient {
    /// 路径里的 uid 做 percent 编码（uid 可能含特殊字符）。
    static func enc(_ segment: String) -> String {
        segment.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? segment
    }

    private func api(_ suffix: String) -> String {
        "\(Self.apiPrefix)/\(suffix)"
    }

    // MARK: 读

    func overview() async throws -> OverviewResponse {
        try await get(api("overview"), timeout: 15)
    }

    func models() async throws -> ModelsResponse {
        try await get(api("models"), timeout: 20)
    }

    /// 从上游刷新模型目录（可能要打上游，放宽到 90s）。
    func refreshModels() async throws -> JSONValue {
        try await post(api("models/refresh"), timeout: 90)
    }

    func logs(limit: Int = 300) async throws -> LogsResponse {
        try await get(api("logs"), query: [URLQueryItem(name: "limit", value: String(limit))])
    }

    func requests(limit: Int = 100) async throws -> RequestsResponse {
        try await get(api("requests"), query: [URLQueryItem(name: "limit", value: String(limit))])
    }

    func usage() async throws -> UsageSnapshot {
        try await get(api("usage"), timeout: 30)
    }

    func resetUsage() async throws -> JSONValue {
        try await post(api("usage/reset"), timeout: 30)
    }

    func errors(top: Int = 50) async throws -> ErrorSnapshot {
        try await get(api("errors"), query: [URLQueryItem(name: "top", value: String(top))], timeout: 20)
    }

    /// 配置：键名原样保留（不 camelCase），保存时整份 JSON 回写。
    func config() async throws -> ConfigEnvelope {
        try await getPlain(api("config"), timeout: 20)
    }

    func saveConfig(_ body: JSONValue, replace: Bool = false) async throws -> ConfigSaveResult {
        let query = replace ? [URLQueryItem(name: "mode", value: "replace")] : []
        return try await post(api("config"), query: query, body: body, timeout: 30)
    }

    func points() async throws -> PointsResponse {
        try await get(api("points"), timeout: 60)
    }

    func bills(uid: String, limit: Int = 50) async throws -> BillsResponse {
        try await get(
            api("accounts/\(Self.enc(uid))/bills"),
            query: [URLQueryItem(name: "limit", value: String(limit))],
            timeout: 30
        )
    }

    // MARK: 单号操作

    /// 单号签到：后端要起无头浏览器过滑块，前端给 200s（app.js:742）。
    func checkin(uid: String) async throws -> CheckinOutcome {
        try await post(api("accounts/\(Self.enc(uid))/checkin"), timeout: 200)
    }

    /// 刷新单号余额（后端 30s 上限）。
    func refreshBalance(uid: String) async throws -> JSONValue {
        try await post(api("accounts/\(Self.enc(uid))/balance"), timeout: 60)
    }

    func accountAction(_ uid: String, _ action: String, timeout: TimeInterval = 30) async throws -> JSONValue {
        try await post(api("accounts/\(Self.enc(uid))/\(action)"), timeout: timeout)
    }

    func setPriority(uid: String, priority: Int) async throws -> JSONValue {
        struct Body: Encodable { let priority: Int }
        return try await post(api("accounts/\(Self.enc(uid))/priority"), body: Body(priority: priority), timeout: 20)
    }

    func setPassword(uid: String, password: String) async throws -> JSONValue {
        struct Body: Encodable { let password: String }
        return try await post(api("accounts/\(Self.enc(uid))/set-password"), body: Body(password: password), timeout: 40)
    }

    func bindDevice(uid: String) async throws -> JSONValue {
        try await post(api("accounts/\(Self.enc(uid))/bind-device"), timeout: 45)
    }

    /// 补领积分（桌面端 + 移动端两笔一次性奖励，幂等）。
    func claimPoints(uid: String) async throws -> ClaimResult {
        try await post(api("accounts/\(Self.enc(uid))/points/claim"), timeout: 90)
    }

    // MARK: 批量

    func batch(_ action: String, timeout: TimeInterval = 300) async throws -> JSONValue {
        try await post(api(action), timeout: timeout)
    }

    // MARK: 添加账号

    /// 导入账号：账号 JSON / 裸 access_token / office-raccoon:// 回调链接。
    func importAccount(_ content: String) async throws -> JSONValue {
        struct Body: Encodable { let content: String }
        return try await post(api("accounts/import"), body: Body(content: content), timeout: 60)
    }

    /// 扫描网关机器上的客户端目录（只读）。
    func scanClient() async throws -> ScanResponse {
        try await get(api("accounts/scan"), timeout: 40)
    }

    func importScanned(paths: [String]) async throws -> JSONValue {
        struct Body: Encodable { let paths: [String] }
        return try await post(api("accounts/scan/import"), body: Body(paths: paths), timeout: 60)
    }

    // MARK: 登录

    func startQR() async throws -> QRStartResponse {
        try await post(api("login/qr/start"), timeout: 30)
    }

    func pollQR(id: String) async throws -> QRPollResponse {
        try await get(api("login/qr/poll"), query: [URLQueryItem(name: "id", value: id)], timeout: 40)
    }

    /// 二维码 PNG：`login/qr/png` 走 Bearer 头鉴权（img 标签式的 ?key= 不需要）。
    func qrPNG(id: String) async throws -> Data {
        try await getData(api("login/qr/png"), query: [URLQueryItem(name: "id", value: id)], timeout: 30)
    }

    func startDevice() async throws -> DeviceStartResponse {
        try await post(api("login/device/start"), timeout: 30)
    }

    func pollDevice(id: String) async throws -> DevicePollResponse {
        try await get(api("login/device/poll"), query: [URLQueryItem(name: "id", value: id)], timeout: 45)
    }

    /// 手机号 + 密码自动授权：后端起无头浏览器过滑块，最多 200s。
    func deviceAuto(phone: String, password: String) async throws -> DeviceAutoResponse {
        struct Body: Encodable {
            let phone: String
            let password: String
        }
        return try await post(api("login/device/auto"), body: Body(phone: phone, password: password), timeout: 200)
    }

    /// 授权码换票（粘 office-raccoon:// 回调链接或 code）。
    func loginCode(_ code: String) async throws -> JSONValue {
        struct Body: Encodable { let code: String }
        return try await post(api("login/code"), body: Body(code: code), timeout: 60)
    }

    func passwordLogin(phone: String, password: String) async throws -> JSONValue {
        struct Body: Encodable {
            let phone: String
            let password: String
        }
        return try await post(api("login/password"), body: Body(phone: phone, password: password), timeout: 60)
    }
}

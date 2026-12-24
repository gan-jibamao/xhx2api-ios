import Foundation

// MARK: - 自由形状 JSON

/// 面板有若干自由结构接口（`config`、`bills`、`scheduler.config`、`browser` 等）。
/// 统一用 JSONValue 承载，避免为每个接口写一份一次性模型。
enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null; return }
        if let v = try? c.decode(Bool.self) { self = .bool(v); return }
        if let v = try? c.decode(Int.self) { self = .int(v); return }
        if let v = try? c.decode(Double.self) { self = .double(v); return }
        if let v = try? c.decode(String.self) { self = .string(v); return }
        if let v = try? c.decode([JSONValue].self) { self = .array(v); return }
        if let v = try? c.decode([String: JSONValue].self) { self = .object(v); return }
        self = .null
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .int(let v): try c.encode(v)
        case .double(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }

    var displayText: String {
        switch self {
        case .null: return "—"
        case .bool(let v): return v ? "开" : "关"
        case .int(let v): return String(v)
        case .double(let v): return String(format: "%g", v)
        case .string(let v): return v
        case .array(let v): return v.map(\.displayText).joined(separator: ", ")
        case .object: return "{…}"
        }
    }

    var boolValue: Bool? { if case .bool(let v) = self { return v }; return nil }
    var intValue: Int? { if case .int(let v) = self { return v }; return nil }
    var doubleValue: Double? {
        switch self {
        case .double(let v): return v
        case .int(let v): return Double(v)
        default: return nil
        }
    }
    var stringValue: String? { if case .string(let v) = self { return v }; return nil }
    var objectValue: [String: JSONValue]? { if case .object(let v) = self { return v }; return nil }
    var arrayValue: [JSONValue]? { if case .array(let v) = self { return v }; return nil }

    /// 缩进 + 键排序的 JSON 文本：给「高级 JSON 编辑」与原始响应用。
    var prettyText: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard
            let data = try? encoder.encode(self),
            let text = String(data: data, encoding: .utf8)
        else { return "—" }
        return text
    }
}

// MARK: - 概览

struct Counts: Codable, Sendable, Equatable {
    let total: Int
    let healthy: Int
    let cooling: Int
    let disabled: Int
    let inFlight: Int
    let available: Int
}

/// 账号条目：对应 Go `pool.Entry`（internal/pool/pool.go:114）。
struct Account: Codable, Identifiable, Hashable, Sendable {
    var id: String { uid }
    let uid: String
    let nickname: String
    let disabled: Bool
    let paused: Bool
    let cooldownUntil: Int64
    let cooldownKind: String?
    let cooldownNote: String?
    let breakerUntil: Int64
    let degradeUntil: Int64
    let failCount: Int
    let inFlight: Int
    let credits: Int64
    let creditAt: String?
    let checkedIn: String
    let lastError: String?
    let lastUsed: Int64
    let lastSuccess: Int64
    let total: Int64
    let success: Int64
    let fail: Int64
    let avgLatencyMs: Int64
    let dailyRequests: Int64?
    let dailyTokens: Int64?
    let sessionDead: Int
    let weight: Double
    let expiresAt: Int64
    let importedAt: String?
    let hasRefresh: Bool
    let deviceBound: String?
    let hasPassword: Bool
    let hasPhone: Bool
    let phone: String?
    let paid: Bool
    let paidUntil: String?
    let autoDisabled: Bool?
    let realm: String?

    var displayName: String {
        if !nickname.isEmpty { return nickname }
        if let phone, !phone.isEmpty { return phone }
        return String(uid.prefix(10))
    }
}

struct UpstreamInfo: Codable, Sendable {
    let llmBase: String?
    let authBase: String?
}

struct JobResult: Codable, Sendable {
    let job: String
    let startedAt: String
    let endedAt: String
    let ok: Int
    let failed: Int
    let skipped: Int
    let manual: Int?
    let details: [String]?

    var summary: String {
        var text = "成功 \(ok) / 跳过 \(skipped) / 失败 \(failed)"
        if let manual, manual > 0 { text += "（其中 \(manual) 个需手动过验证）" }
        return text
    }
}

struct SchedulerSnapshot: Codable, Sendable {
    let config: JSONValue?
    let results: [String: JobResult]?
    let manualClaim: [String: String]?

    var resultList: [JobResult] {
        (results ?? [:]).values.sorted { $0.job < $1.job }
    }
}

struct RequestsSummary: Codable, Sendable {
    let total: Int64
    let success: Int64
    let failure: Int64
    let inFlight: Int64
    let rpm: Double
    let tokensTotal: Int64
    let latencyP50Ms: Int64
    let latencyP95Ms: Int64
    let latencyAvgMs: Int64
    let unmetered: Int64
    let cacheHitTokens: Int64
    let cacheMissTokens: Int64
    let cacheHitRate: Double
}

struct OverviewResponse: Codable, Sendable {
    let version: String
    let startedAt: String
    let uptimeS: Int
    let counts: Counts
    let accounts: [Account]?
    let loginSessions: Int?
    let callbackBase: String?
    let upstream: UpstreamInfo?
    let scheduler: SchedulerSnapshot?
    let browser: JSONValue?
    let requests: RequestsSummary?

    var accountList: [Account] { accounts ?? [] }
}

// MARK: - 模型目录

struct ModelInfo: Codable, Identifiable, Sendable {
    let id: String
    let name: String
    let category: String
    let contextLength: Int
    let maxOutputTokens: Int
    let reasoning: Bool
    let vision: Bool
    let credits: String
    let billingStatus: String
    let freeNote: String
    let baseCredits: String
    let visible: Bool
    let unlisted: Bool
    let hidden: Bool
    let isDefault: Bool
    let aliases: [String]
    let recentMs: Int
    let recentFailures: Int

    enum CodingKeys: String, CodingKey {
        case id, name, category, contextLength, maxOutputTokens
        case reasoning, vision, credits, billingStatus, freeNote, baseCredits
        case visible, unlisted, hidden
        case isDefault = "default"
        case aliases, recentMs, recentFailures
    }
}

struct ModelOrphan: Codable, Identifiable, Sendable {
    var id: String { alias + target }
    let alias: String
    let target: String
}

struct ModelsResponse: Codable, Sendable {
    let models: [ModelInfo]?
    let refreshedAt: String
    let count: Int
    let defaultModel: String
    let orphans: [ModelOrphan]?
    let imageModels: [String]?

    var modelList: [ModelInfo] { models ?? [] }
    var orphanList: [ModelOrphan] { orphans ?? [] }
    var imageList: [String] { imageModels ?? [] }
}

// MARK: - 用量

struct UsageStat: Codable, Sendable {
    let uid: String?
    let account: String?
    let requests: Int64
    let failures: Int64
    let promptTokens: Int64
    let completionTokens: Int64
    let totalTokens: Int64
    let lastUsed: String?
    let cacheHitTokens: Int64
    let cacheMissTokens: Int64
    let cacheHitRate: Double
}

struct ModelStat: Codable, Sendable {
    let model: String
    let requests: Int64
    let failures: Int64
    let promptTokens: Int64
    let completionTokens: Int64
    let totalTokens: Int64
    let lastUsed: String?
    let cacheHitTokens: Int64
    let cacheMissTokens: Int64
    let cacheHitRate: Double
}

struct DayBucket: Codable, Identifiable, Sendable {
    var id: String { date }
    let date: String
    let requests: Int64
    let failures: Int64
    let promptTokens: Int64
    let completionTokens: Int64
    let totalTokens: Int64
    let cacheHitTokens: Int64
    let cacheMissTokens: Int64
    let cacheHitRate: Double
}

struct UsageEvent: Codable, Sendable {
    let time: String
    let uid: String?
    let account: String?
    let model: String?
    let proto: String?
    let stream: Bool
    let status: Int
    let errorKind: String?
    let promptTokens: Int64
    let completionTokens: Int64
    let totalTokens: Int64
    let cacheHitTokens: Int64
    let cacheMissTokens: Int64
    let durationMs: Int64
    let ttfbMs: Int64?
    let attempts: Int?

    enum CodingKeys: String, CodingKey {
        case time, uid, account, model
        case proto = "protocol"
        case stream, status, errorKind
        case promptTokens, completionTokens, totalTokens
        case cacheHitTokens, cacheMissTokens
        case durationMs, ttfbMs, attempts
    }
}

struct UsageSnapshot: Codable, Sendable {
    let lifetime: UsageStat
    let accounts: [UsageStat]?
    let models: [ModelStat]?
    let days: [DayBucket]?
    let recent: [UsageEvent]?

    var accountList: [UsageStat] { accounts ?? [] }
    var modelList: [ModelStat] { models ?? [] }
    var dayList: [DayBucket] { days ?? [] }
    var recentList: [UsageEvent] { recent ?? [] }
}

// MARK: - 错误分布

struct ErrorModelCount: Codable, Sendable {
    let model: String
    let count: Int64
}

struct ErrorBucket: Codable, Identifiable, Sendable {
    var id: String { kind + "|" + template }
    let kind: String
    let template: String
    let count: Int64
    let firstSeen: String
    let lastSeen: String
    let models: [ErrorModelCount]?
    let sample: String?
    let lastRequestId: String?
}

struct ErrorSnapshot: Codable, Sendable {
    let totalFailures: Int64
    let distinct: Int
    let byKind: [String: Int64]?
    let byStatus: [String: Int64]?
    let top: [ErrorBucket]?

    var kindList: [(key: String, value: Int64)] {
        (byKind ?? [:]).sorted { $0.value > $1.value }
    }
    var bucketList: [ErrorBucket] { top ?? [] }
}

// MARK: - 请求记录

struct ModelMetric: Codable, Sendable {
    let requests: Int64
    let failures: Int64
    let promptTokens: Int64
    let completionTokens: Int64
    let totalTokens: Int64
    let sumMs: Int64
    let cacheHitTokens: Int64
    let cacheMissTokens: Int64
    let cacheHitRate: Double
}

struct RequestMetrics: Codable, Sendable {
    let since: String
    let total: Int64
    let success: Int64
    let failure: Int64
    let inFlight: Int64
    let byStatus: [String: Int64]?
    let byProtocol: [String: Int64]?
    let byModel: [String: ModelMetric]?
    let latencyP50Ms: Int64
    let latencyP95Ms: Int64
    let latencyAvgMs: Int64
    let rpm: Double
    let tokensTotal: Int64
    let cacheHitTokens: Int64
    let cacheMissTokens: Int64
    let cacheHitRate: Double
    let unmetered: Int64

    var successRate: Double? {
        guard total > 0 else { return nil }
        return Double(success) / Double(total) * 100
    }
}

struct RequestEvent: Codable, Identifiable, Sendable {
    let id: String
    let time: String
    let method: String
    let path: String
    let proto: String?
    let model: String?
    let uid: String?
    let account: String?
    let status: Int
    let errorKind: String?
    let error: String?
    let durationMs: Int64
    let ttfbMs: Int64?
    let promptTokens: Int64?
    let completionTokens: Int64?
    let totalTokens: Int64?
    let cacheHitTokens: Int64?
    let cacheMissTokens: Int64?
    let usageMissing: Bool?
    let stream: Bool?
    let attempts: Int?
    let rotations: Int?
    let clientIp: String?
    let egressIp: String?
    let userAgent: String?
    let requestBytes: Int64?
    let estimatedInputTokens: Int64?

    enum CodingKeys: String, CodingKey {
        case id, time, method, path
        case proto = "protocol"
        case model, uid, account, status, errorKind, error
        case durationMs, ttfbMs
        case promptTokens, completionTokens, totalTokens
        case cacheHitTokens, cacheMissTokens, usageMissing
        case stream, attempts, rotations, clientIp, egressIp, userAgent
        case requestBytes, estimatedInputTokens
    }
}

struct RequestsResponse: Codable, Sendable {
    let metrics: RequestMetrics?
    let events: [RequestEvent]?

    var eventList: [RequestEvent] { events ?? [] }
}

struct LogsResponse: Codable, Sendable {
    let lines: [String]?
    var lineList: [String] { lines ?? [] }
}

// MARK: - 配置

struct ConfigEnvelope: Codable, Sendable {
    let path: String
    let config: JSONValue
}

struct ConfigSaveResult: Codable, Sendable {
    let ok: Bool
    let restartRequired: [String]?

    var needsRestart: Bool { !(restartRequired ?? []).isEmpty }

    var summary: String {
        if let keys = restartRequired, !keys.isEmpty {
            return "已保存 · 需重启生效：\(keys.joined(separator: "、"))"
        }
        return "已保存并热生效"
    }
}

// MARK: - 积分

struct DailyClaimState: Codable, Sendable {
    let enabled: Bool
    let status: String
    let points: Int64
}

struct TaskState: Codable, Identifiable, Sendable {
    var id: String { key }
    let key: String
    let name: String?
    let status: String
    let statusLabel: String
    let points: Int64?
    let activeDays: Int?
    let activeTarget: Int?
    let deadline: String?
}

struct InviteInfo: Codable, Sendable {
    let inviteCode: String
    let registerRewardPoints: Int64
    let grantedPoints: Int64
    let registeredInviteeCount: Int?
    let remainingRewardInvitees: Int?
    let marketingText: String?
}

struct TaskBoard: Codable, Sendable {
    let newUser: [TaskState]?
    let invitee: [TaskState]?
    let invite: InviteInfo?

    // JSON 键是 new_user_tasks / invitee_tasks（Go struct 字段名）；snake→camel 后是 newUserTasks
    enum CodingKeys: String, CodingKey {
        case newUser = "newUserTasks"
        case invitee = "inviteeTasks"
        case invite
    }

    var newUserList: [TaskState] { newUser ?? [] }
    var inviteeList: [TaskState] { invitee ?? [] }
}

struct PointSource: Codable, Identifiable, Sendable {
    var id: String { key }
    let key: String
    let name: String
    let points: Int64
    let count: Int
    let lastAt: String
    let claimed: Bool
    let hint: String?
}

struct PointAudit: Codable, Sendable {
    let uid: String
    let remain: Int64
    let daily: Int64
    let reward: Int64
    let topup: Int64
    let expire: Int64
    let sources: [PointSource]?
    let dailyClaim: DailyClaimState?
    let tasks: TaskBoard?
    let tasksError: String?
    let spent7D: Int64
    let spentToday: Int64
    let burnPerDay: Double
    let daysLeft: Double
    let nextDailyAt: String
    let note: String

    var sourceList: [PointSource] { sources ?? [] }
}

struct PointsRow: Codable, Identifiable, Sendable {
    var id: String { uid }
    let uid: String
    let nickname: String
    let audit: PointAudit?
    let error: String?
}

struct PointsResponse: Codable, Sendable {
    let accounts: [PointsRow]?
    var rows: [PointsRow] { accounts ?? [] }
}

struct ClaimResult: Codable, Sendable {
    let uid: String
    let desktopGranted: Bool?
    let mobileGranted: Bool?
    let desktopError: String?
    let mobileError: String?
    let remain: Int64?
    let total: Int64?

    var summary: String {
        var parts: [String] = []
        if desktopGranted == true { parts.append("桌面端 +1 笔") }
        if mobileGranted == true { parts.append("移动端 +1 笔") }
        if parts.isEmpty { parts.append("无新的可领奖励") }
        if let remain { parts.append("余额 \(remain)") }
        return parts.joined(separator: " · ")
    }
}

// MARK: - 单号操作

struct CheckinOutcome: Codable, Sendable {
    let uid: String
    let nickname: String
    let status: String
    let credits: Int64
    let message: String
    let deviceBound: String?

    var isOK: Bool { status == "ok" || status == "already" }
}

struct BillRow: Codable, Sendable {
    let title: String?
    let amount: Int64?
    let time: String?
    let type: String?
    let raw: JSONValue?

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let value = (try? c.decode(JSONValue.self)) ?? .null
        raw = value
        let obj = value.objectValue ?? [:]
        title = obj["title"]?.stringValue ?? obj["remark"]?.stringValue ?? obj["name"]?.stringValue
        amount = (obj["amount"]?.intValue ?? obj["points"]?.intValue).map { Int64($0) }
        // snake_case 已被解码器转成 camelCase，这里两种都认
        time = obj["time"]?.stringValue ?? obj["createdAt"]?.stringValue ?? obj["created_at"]?.stringValue
        type = obj["type"]?.stringValue ?? obj["bizType"]?.stringValue ?? obj["biz_type"]?.stringValue
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(raw ?? .null)
    }
}

struct BillsResponse: Codable, Sendable {
    let bills: [BillRow]?
    var rows: [BillRow] { bills ?? [] }
}

// MARK: - 登录

struct QRStartResponse: Codable, Sendable {
    let id: String
    let content: String
    let status: String
}

struct QRPollResponse: Codable, Sendable {
    let status: String
    let done: Bool
    let uid: String?
    let nickname: String?
}

struct DeviceStartResponse: Codable, Sendable {
    let id: String
    let url: String
}

struct DevicePollResponse: Codable, Sendable {
    let done: Bool
    let status: String
    let uid: String?
    let nickname: String?
}

struct DeviceAutoResponse: Codable, Sendable {
    let ok: Bool
    let manual: Bool?
    let id: String?
    let url: String?
    let error: String?
    let uid: String?
    let nickname: String?
    let hasRefresh: Bool?
}

// MARK: - 扫描

struct ScanLocation: Codable, Identifiable, Sendable {
    var id: String { path }
    let path: String
    let source: String
    let exists: Bool
    let size: Int64?
}

struct ScanCandidate: Codable, Identifiable, Sendable {
    var id: String { path }
    let path: String
    let source: String
    let tokenMasked: String
    let uid: String?
    let nickname: String?
    let phone: String?
    let expiresAt: Int64?
    let hasRefresh: Bool
    let alreadyImported: Bool?
    let verifyError: String?
}

struct ScanResponse: Codable, Sendable {
    let platform: String
    let locations: [ScanLocation]?
    let candidates: [ScanCandidate]?
}

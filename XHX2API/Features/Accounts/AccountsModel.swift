import Foundation
import Combine

/// 面板的批量任务（app.js:972-976）。
enum BatchAction: String, CaseIterable, Identifiable {
    case checkinAll = "checkin_all"
    case winterAll = "winter_all"
    case keepaliveAll = "keepalive_all"
    case balanceAll = "balance_all"
    case bindDeviceAll = "accounts/bind-device-all"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .checkinAll: return "全部签到"
        case .winterAll: return "冬季打卡"
        case .keepaliveAll: return "保活续期"
        case .balanceAll: return "刷新余额"
        case .bindDeviceAll: return "补绑设备"
        }
    }

    var systemImage: String {
        switch self {
        case .checkinAll: return "checkmark.circle"
        case .winterAll: return "snowflake"
        case .keepaliveAll: return "heart.text.square"
        case .balanceAll: return "arrow.clockwise.circle"
        case .bindDeviceAll: return "iphone.gen3.badge.plus"
        }
    }

    /// 冬季打卡每号跑一次 agent 对话，前端给 1300s（app.js:972）。
    var timeout: TimeInterval {
        self == .winterAll ? 1300 : 300
    }
}

/// 账号列表筛选项。
enum AccountFilter: String, CaseIterable, Identifiable {
    case all, healthy, cooling, disabled, paused, unbound

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部"
        case .healthy: return "可用"
        case .cooling: return "冷却中"
        case .disabled: return "已禁用"
        case .paused: return "已暂停"
        case .unbound: return "未绑设备"
        }
    }

    var symbol: String {
        switch self {
        case .all: return "square.grid.2x2"
        case .healthy: return "checkmark.circle"
        case .cooling: return "hourglass"
        case .disabled: return "nosign"
        case .paused: return "pause.circle"
        case .unbound: return "iphone.slash"
        }
    }

    func matches(_ account: Account, now: Date = Date()) -> Bool {
        switch self {
        case .all: return true
        case .healthy:
            return !account.disabled && !account.paused && !isCooling(account, now: now)
        case .cooling:
            return isCooling(account, now: now)
        case .disabled:
            return account.disabled
        case .paused:
            return account.paused
        case .unbound:
            return account.deviceBound != "bound"
        }
    }

    private func isCooling(_ account: Account, now: Date) -> Bool {
        account.cooldownUntil > 0 && TimeInterval(account.cooldownUntil) > now.timeIntervalSince1970
    }
}

/// 账号池的数据、筛选与单号操作。
@MainActor
final class AccountsModel: ObservableObject {
    private let loader = Loader<OverviewResponse>()
    private var cancellables: Set<AnyCancellable> = []

    @Published var query = ""
    @Published var filter: AccountFilter = .all
    @Published var toast: Toast?
    @Published private(set) var busyUIDs: Set<String> = []
    @Published private(set) var runningBatch: BatchAction?
    @Published private(set) var isReloading = false

    init() {
        // Loader 变更需要中继，否则列表数据回来时界面不刷新。
        loader.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    var overview: OverviewResponse? { loader.value }
    var accounts: [Account] { loader.value?.accountList ?? [] }
    var counts: Counts? { loader.value?.counts }
    var scheduler: SchedulerSnapshot? { loader.value?.scheduler }
    var isLoading: Bool { loader.isLoading }
    var error: String? { loader.error }
    var lastUpdated: Date? { loader.lastUpdated }

    var isSearching: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var filtered: [Account] {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return accounts.filter { account in
            guard filter.matches(account) else { return false }
            guard !keyword.isEmpty else { return true }
            return account.displayName.localizedCaseInsensitiveContains(keyword)
                || account.uid.localizedCaseInsensitiveContains(keyword)
                || (account.phone ?? "").localizedCaseInsensitiveContains(keyword)
        }
    }

    var emptyTitle: String {
        filter == .all ? "还没有账号" : "没有符合条件的账号"
    }

    var emptyMessage: String {
        filter == .all
            ? "在「更多 → 添加账号」导入凭证，或到网页面板登录后下拉刷新"
            : "换个筛选条件，或把筛选切回「全部」"
    }

    func count(for option: AccountFilter) -> Int {
        accounts.filter { option.matches($0) }.count
    }

    // MARK: 读取

    func refreshIfStale(after interval: TimeInterval = 3, using client: APIClient?) async {
        if loader.isLoading { return }
        if let last = loader.lastUpdated, Date().timeIntervalSince(last) < interval { return }
        await load(using: client)
    }

    func load(using client: APIClient?, force: Bool = false) async {
        guard let client else {
            toast = Toast(kind: .failure, text: "尚未配置服务器地址")
            return
        }
        if force { isReloading = true }
        defer { if force { isReloading = false } }
        await loader.load(force: force) { try await client.overview() }
        if force, let error = loader.error {
            toast = Toast(kind: .failure, text: error)
        }
    }

    // MARK: 单号操作

    /// 签到：返回结果给人看（各状态文案来自 scheduler.CheckinOutcome）。
    func checkin(_ account: Account, using client: APIClient?) async {
        guard let client else { return }
        guard !busyUIDs.contains(account.uid) else { return }
        busyUIDs.insert(account.uid)
        defer { _ = busyUIDs.remove(account.uid) }
        do {
            let outcome = try await client.checkin(uid: account.uid)
            let kind: Toast.Kind = outcome.isOK ? .success : .info
            toast = Toast(kind: kind, text: outcome.message.isEmpty ? outcome.status : outcome.message)
            await load(using: client, force: true)
        } catch {
            toast = Toast(kind: .failure, text: "签到失败：\(error.humanMessage)")
        }
    }

    func refreshBalance(_ account: Account, using client: APIClient?) async {
        guard let client else { return }
        guard !busyUIDs.contains(account.uid) else { return }
        busyUIDs.insert(account.uid)
        defer { _ = busyUIDs.remove(account.uid) }
        do {
            let value = try await client.refreshBalance(uid: account.uid)
            let outcome = ActionOutcome(value)
            let remain = value.objectValue?["remain"]?.intValue
            let text = remain.map { "余额 \($0)" } ?? (outcome.message ?? "余额已刷新")
            toast = Toast(kind: .success, text: text)
            await load(using: client, force: true)
        } catch {
            toast = Toast(kind: .failure, text: "刷新余额失败：\(error.humanMessage)")
        }
    }

    /// 暂停 / 恢复 / 启用 / 禁用 / 复活 / 移除 / 补绑设备 等无参动作。
    func perform(_ action: String, on account: Account, title: String, using client: APIClient?) async {
        guard let client else { return }
        guard !busyUIDs.contains(account.uid) else { return }
        busyUIDs.insert(account.uid)
        defer { _ = busyUIDs.remove(account.uid) }
        do {
            let value = try await client.accountAction(account.uid, action)
            let outcome = ActionOutcome(value)
            if outcome.ok {
                toast = Toast(kind: .success, text: outcome.message ?? "\(title)已提交")
                await load(using: client, force: true)
            } else {
                toast = Toast(kind: .failure, text: "\(title)失败：\(outcome.message ?? "服务器拒绝了该操作")")
            }
        } catch {
            toast = Toast(kind: .failure, text: "\(title)失败：\(error.humanMessage)")
        }
    }

    // MARK: 批量

    func run(_ action: BatchAction, using client: APIClient?) async {
        guard runningBatch == nil else { return }
        guard let client else {
            toast = Toast(kind: .failure, text: "尚未配置服务器地址")
            return
        }
        runningBatch = action
        defer { runningBatch = nil }
        do {
            let value = try await client.batch(action.rawValue, timeout: action.timeout)
            let outcome = ActionOutcome(value)
            if outcome.ok {
                if let job = try? decodeJobResult(value) {
                    toast = Toast(kind: job.failed > 0 ? .info : .success, text: "\(action.title) · \(job.summary)")
                } else {
                    toast = Toast(kind: .success, text: outcome.message ?? "\(action.title)已提交")
                }
                await load(using: client, force: true)
            } else {
                toast = Toast(kind: .failure, text: "\(action.title)失败：\(outcome.message ?? "服务器拒绝了该操作")")
            }
        } catch {
            toast = Toast(kind: .failure, text: "\(action.title)失败：\(error.humanMessage)")
        }
    }

    private func decodeJobResult(_ value: JSONValue) throws -> JobResult? {
        guard let data = try? JSONEncoder().encode(value) else { return nil }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try? decoder.decode(JobResult.self, from: data)
    }
}

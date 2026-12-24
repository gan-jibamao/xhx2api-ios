import SwiftUI
import Combine

enum LogChannel: String, CaseIterable, Identifiable {
    case requests = "请求记录"
    case process = "进程日志"

    var id: String { rawValue }
}

@MainActor
final class LogsModel: ObservableObject {
    private let requestsLoader = Loader<RequestsResponse>()
    private let logsLoader = Loader<LogsResponse>()
    private var cancellables: Set<AnyCancellable> = []

    @Published var channel: LogChannel = .requests
    @Published var query = ""
    @Published var onlyFailures = false
    @Published private(set) var isLoadingRequests = false
    @Published private(set) var isLoadingLogs = false

    init() {
        requestsLoader.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        logsLoader.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    var requests: RequestsResponse? { requestsLoader.value }
    var metrics: RequestMetrics? { requestsLoader.value?.metrics }
    var requestError: String? { requestsLoader.error }
    var logError: String? { logsLoader.error }

    var lines: [String] { logsLoader.value?.lineList ?? [] }

    var filteredEvents: [RequestEvent] {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return (requests?.eventList ?? []).filter { event in
            if onlyFailures, event.status < 400, event.errorKind == nil || event.errorKind == "" {
                return false
            }
            guard !keyword.isEmpty else { return true }
            let haystack = [
                event.model ?? "",
                event.uid ?? "",
                event.account ?? "",
                event.path,
                event.error ?? "",
                event.clientIp ?? "",
                event.egressIp ?? ""
            ].joined(separator: " ")
            return haystack.localizedCaseInsensitiveContains(keyword)
        }
    }

    func loadRequests(force: Bool = false, using client: APIClient?) async {
        guard let client else { return }
        isLoadingRequests = true
        defer { isLoadingRequests = false }
        await requestsLoader.load(force: force) { try await client.requests(limit: 200) }
    }

    func loadLogs(force: Bool = false, using client: APIClient?) async {
        guard let client else { return }
        isLoadingLogs = true
        defer { isLoadingLogs = false }
        await logsLoader.load(force: force) { try await client.logs(limit: 300) }
    }
}

/// 运行日志页：请求记录（指标 + 事件）与进程日志两个通道。
struct LogsView: View {
    @EnvironmentObject private var session: SessionStore
    @StateObject private var model = LogsModel()

    var body: some View {

        VStack(spacing: 0) {
            Picker("通道", selection: $model.channel) {
                ForEach(LogChannel.allCases) { channel in
                    Text(channel.rawValue).tag(channel)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, Metrics.m)
            .padding(.vertical, Metrics.s)

            if model.channel == .requests {
                requestsView
            } else {
                processLogsView
            }
        }
        .navigationTitle("运行日志")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    Task { await reloadAll(force: true) }
                } label: {
                    if model.isLoadingRequests || model.isLoadingLogs {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("刷新", systemImage: "arrow.clockwise")
                    }
                }
                .labelStyle(.iconOnly)
                .accessibilityLabel("刷新日志")
            }
        }
        .task { await reloadAll(force: false) }
    }

    private func reloadAll(force: Bool) async {
        await model.loadRequests(force: force, using: session.client())
        await model.loadLogs(force: force, using: session.client())
    }

    // MARK: 请求记录

    @ViewBuilder
    private var requestsView: some View {

        ScrollView {
            LazyVStack(alignment: .leading, spacing: Metrics.m) {
                if let error = model.requestError {
                    ErrorBanner(message: error) {
                        Task { await model.loadRequests(force: true, using: session.client()) }
                    }
                }

                if let metrics = model.metrics {
                    metricsGrid(metrics)
                }

                Toggle("只看失败", isOn: $model.onlyFailures)
                    .font(.footnote)
                    .padding(.horizontal, Metrics.m)

                let events = model.filteredEvents
                if events.isEmpty {
                    GCContentUnavailableView {
                        Label("没有请求记录", systemImage: "text.alignleft")
                    } description: {
                        Text("有请求经过网关后，这里会出现记录。")
                    }
                } else {
                    VStack(spacing: Metrics.s) {
                        ForEach(events) { event in
                            eventRow(event)
                        }
                    }
                    .padding(.horizontal, Metrics.m)
                }
            }
            .padding(.top, Metrics.s)
            .padding(.bottom, Metrics.xl)
        }
        .scrollIndicators(.hidden)
        .searchable(
            text: $model.query,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "搜索模型 / 账号 / IP / 错误"
        )
        .refreshable { await model.loadRequests(force: true, using: session.client()) }
    }

    private func metricsGrid(_ metrics: RequestMetrics) -> some View {
        LazyVGrid(
            columns: [GridItem(.flexible(), spacing: Metrics.s), GridItem(.flexible(), spacing: Metrics.s)],
            spacing: Metrics.s
        ) {
            StatTile(title: "请求", value: "\(metrics.total)", caption: "成功 \(metrics.success) / 失败 \(metrics.failure)")
            StatTile(title: "成功率", value: metrics.successRate.map { String(format: "%.1f%%", $0) } ?? "—")
            StatTile(title: "在途", value: "\(metrics.inFlight)", caption: "RPM \(Fmt.rpm(metrics.rpm))")
            StatTile(title: "tokens", value: Fmt.tokens(metrics.tokensTotal), caption: "未记账 \(metrics.unmetered)")
            StatTile(title: "缓存命中率", value: Fmt.rate(metrics.cacheHitRate))
            StatTile(title: "延迟 P50 / P95", value: "\(Fmt.latency(metrics.latencyP50Ms)) / \(Fmt.latency(metrics.latencyP95Ms))", caption: "均值 \(Fmt.latency(metrics.latencyAvgMs))")
        }
        .padding(.horizontal, Metrics.m)
    }

    private func eventRow(_ event: RequestEvent) -> some View {
        let failed = event.status >= 400 || !(event.errorKind ?? "").isEmpty
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(event.method) \(event.path)")
                    .font(.caption.monospaced())
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: Metrics.s)
                Text("\(event.status)")
                    .font(.caption.monospacedDigit().bold())
                    .foregroundStyle(failed ? .red : .green)
            }
            HStack(spacing: Metrics.s) {
                Text(Fmt.clock(event.time))
                if let model = event.model, !model.isEmpty { Text(model) }
                Text(Fmt.latency(event.durationMs))
                if let total = event.totalTokens, total > 0 { Text("\(Fmt.tokens(total)) tok") }
                if let rate = cacheRate(event) { Text("缓存 \(rate)") }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            if let account = event.account, !account.isEmpty {
                Text("账号 \(account)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            if !(event.clientIp ?? "").isEmpty || !(event.egressIp ?? "").isEmpty {
                Text("入口 \(event.clientIp ?? "?") → 出口 \(event.egressIp ?? "?")")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.tertiary)
            }
            if let error = event.error, !error.isEmpty {
                Text(error)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.red)
                    .lineLimit(4)
                    .textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: Metrics.m, cornerRadius: Metrics.radiusM)
    }

    private func cacheRate(_ event: RequestEvent) -> String? {
        let hit = event.cacheHitTokens ?? 0
        let miss = event.cacheMissTokens ?? 0
        guard hit + miss > 0 else { return nil }
        return String(format: "%.1f%%", Double(hit) / Double(hit + miss) * 100)
    }

    // MARK: 进程日志

    @ViewBuilder
    private var processLogsView: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                if let error = model.logError {
                    ErrorBanner(message: error) {
                        Task { await model.loadLogs(force: true, using: session.client()) }
                    }
                }
                if model.lines.isEmpty {
                    GCContentUnavailableView {
                        Label("暂无日志", systemImage: "text.alignleft")
                    }
                } else {
                    ForEach(Array(model.lines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                }
            }
            .padding(Metrics.m)
        }
        .scrollIndicators(.hidden)
        .refreshable { await model.loadLogs(force: true, using: session.client()) }
    }
}

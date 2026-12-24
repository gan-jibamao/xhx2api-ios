import SwiftUI
import Combine

/// 用量页的数据与重置操作。
@MainActor
final class UsageModel: ObservableObject {
    private let loader = Loader<UsageSnapshot>()
    private var cancellables: Set<AnyCancellable> = []

    @Published var toast: Toast?
    @Published private(set) var isResetting = false

    init() {
        loader.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    var snapshot: UsageSnapshot? { loader.value }
    var error: String? { loader.error }
    var isLoading: Bool { loader.isLoading }
    var lastUpdated: Date? { loader.lastUpdated }

    func load(force: Bool = false, using client: APIClient?) async {
        guard let client else { return }
        await loader.load(force: force) { try await client.usage() }
    }

    func reset(using client: APIClient?) async {
        guard let client else { return }
        isResetting = true
        defer { isResetting = false }
        do {
            _ = try await client.resetUsage()
            toast = Toast(kind: .success, text: "用量与请求统计已重置")
            await load(force: true, using: client)
        } catch {
            toast = Toast(kind: .failure, text: "重置失败：\(error.humanMessage)")
        }
    }
}

/// 用量 Tab：KPI + 按账号 / 按日 / 按模型明细。
struct UsageView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var model = UsageModel()
    @State private var confirmReset = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Metrics.m) {
                    if let error = model.error {
                        ErrorBanner(message: error) {
                            Task { await model.load(force: true, using: session.client()) }
                        }
                    }

                    if model.snapshot == nil && model.isLoading {
                        LoadingSkeleton(rows: 4)
                    }

                    if let snapshot = model.snapshot {
                        kpiGrid(snapshot.lifetime)
                        accountsSection(snapshot.accountList)
                        daysSection(snapshot.dayList)
                        modelsSection(snapshot.modelList)
                    }
                }
                .padding(.horizontal, Metrics.m)
                .padding(.top, Metrics.s)
                .padding(.bottom, Metrics.xl)
            }
            .scrollIndicators(.hidden)
            .navigationTitle("用量")
            .refreshable { await model.load(force: true, using: session.client()) }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        confirmReset = true
                    } label: {
                        if model.isResetting {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("重置", systemImage: "arrow.counterclockwise")
                        }
                    }
                    .labelStyle(.iconOnly)
                    .disabled(model.isResetting)
                    .accessibilityLabel("重置用量统计")
                }
            }
            .confirmationDialog("重置用量统计？", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("重置用量与请求指标", role: .destructive) {
                    Task { await model.reset(using: session.client()) }
                }
            } message: {
                Text("清空进程内累计的用量与请求指标（请求归档仍保留，重启后从归档恢复最近 500 条）。")
            }
            .toast($model.toast)
            .task {
                if model.snapshot == nil {
                    await model.load(using: session.client())
                }
            }
            .onChange(of: scenePhase) { phase in
                guard phase == .active else { return }
                Task { await model.load(using: session.client()) }
            }
        }
    }

    // MARK: KPI

    private func kpiGrid(_ stat: UsageStat) -> some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: Metrics.s),
                GridItem(.flexible(), spacing: Metrics.s)
            ],
            spacing: Metrics.s
        ) {
            StatTile(title: "总请求", value: Fmt.compact(stat.requests))
            StatTile(title: "失败", value: Fmt.compact(stat.failures), tint: stat.failures > 0 ? .orange : .secondary)
            StatTile(title: "输入 tokens", value: Fmt.tokens(stat.promptTokens))
            StatTile(title: "输出 tokens", value: Fmt.tokens(stat.completionTokens))
            StatTile(title: "总 tokens", value: Fmt.tokens(stat.totalTokens), tint: Accent.primary)
            StatTile(title: "缓存命中率", value: Fmt.rate(stat.cacheHitRate), caption: "命中 \(Fmt.tokens(stat.cacheHitTokens)) / 未命中 \(Fmt.tokens(stat.cacheMissTokens))")
        }
    }

    // MARK: 按账号

    private func accountsSection(_ rows: [UsageStat]) -> some View {
        VStack(alignment: .leading, spacing: Metrics.s) {
            SectionHeader(title: "按账号", subtitle: "\(rows.count) 个账号")
            if rows.isEmpty {
                Text("暂无数据")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    usageRow(
                        title: row.account?.isEmpty == false ? row.account! : (row.uid ?? "—"),
                        subtitle: "缓存 \(Fmt.rate(row.cacheHitRate))",
                        requests: row.requests,
                        failures: row.failures,
                        tokens: row.totalTokens
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: Metrics.m, cornerRadius: Metrics.radiusM)
    }

    // MARK: 按日

    private func daysSection(_ rows: [DayBucket]) -> some View {
        VStack(alignment: .leading, spacing: Metrics.s) {
            SectionHeader(title: "按日", subtitle: "最近 \(rows.count) 天")
            if rows.isEmpty {
                Text("暂无数据")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(rows.sorted(by: { $0.date > $1.date }).prefix(14)) { row in
                    usageRow(
                        title: row.date,
                        subtitle: "缓存 \(Fmt.rate(row.cacheHitRate))",
                        requests: row.requests,
                        failures: row.failures,
                        tokens: row.totalTokens
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: Metrics.m, cornerRadius: Metrics.radiusM)
    }

    // MARK: 按模型

    private func modelsSection(_ rows: [ModelStat]) -> some View {
        VStack(alignment: .leading, spacing: Metrics.s) {
            SectionHeader(title: "按模型", subtitle: "\(rows.count) 个模型")
            if rows.isEmpty {
                Text("暂无数据")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(rows, id: \.model) { row in
                    usageRow(
                        title: row.model,
                        subtitle: "缓存 \(Fmt.rate(row.cacheHitRate))",
                        requests: row.requests,
                        failures: row.failures,
                        tokens: row.totalTokens
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: Metrics.m, cornerRadius: Metrics.radiusM)
    }

    private func usageRow(title: String, subtitle: String, requests: Int64, failures: Int64, tokens: Int64) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.footnote.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: Metrics.s)
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(Fmt.compact(requests)) 次 · \(Fmt.tokens(tokens)) tok")
                    .font(.caption.monospacedDigit())
                if failures > 0 {
                    Text("失败 \(failures)")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            }
        }
    }
}

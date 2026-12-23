import SwiftUI

/// 账号池 Tab：统计条 + 批量操作 + 调度器结果 + 账号列表。
struct AccountsView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = AccountsModel()
    @State private var path = NavigationPath()

    var body: some View {
        @Bindable var model = model

        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Metrics.m) {
                    if let error = model.error {
                        ErrorBanner(message: error) {
                            Task { await model.load(using: session.client(), force: true) }
                        }
                    }

                    if model.overview == nil && model.isLoading {
                        LoadingSkeleton(rows: 5)
                    }

                    if let counts = model.counts {
                        countsStrip(counts)
                    }

                    if model.overview != nil {
                        batchRow
                    }

                    if let manual = model.scheduler?.manualClaim, !manual.isEmpty {
                        manualCard(manual)
                    }

                    if let scheduler = model.scheduler, !scheduler.resultList.isEmpty {
                        schedulerCard(scheduler)
                    }

                    accountList

                    if let overview = model.overview {
                        footer(overview)
                    }
                }
                .padding(.horizontal, Metrics.m)
                .padding(.top, Metrics.s)
                .padding(.bottom, Metrics.xl)
            }
            .scrollIndicators(.hidden)
            .navigationTitle("账号池")
            .searchable(
                text: $model.query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "搜索昵称 / UID / 手机号"
            )
            .refreshable {
                await model.load(using: session.client(), force: true)
            }
            .navigationDestination(for: Account.self) { account in
                AccountDetailView(account: account)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        AddAccountView()
                    } label: {
                        Label("添加账号", systemImage: "person.badge.plus")
                    }
                    .labelStyle(.iconOnly)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    filterMenu
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await model.load(using: session.client(), force: true) }
                    } label: {
                        if model.isLoading || model.isReloading {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("刷新", systemImage: "arrow.clockwise")
                        }
                    }
                    .labelStyle(.iconOnly)
                    .accessibilityLabel("刷新账号状态")
                }
            }
            .animation(Motion.snappy, value: model.filter)
            .toast($model.toast)
            .task { await poll() }
            .onAppear {
                Task { await model.refreshIfStale(after: 3, using: session.client()) }
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                Task { await model.refreshIfStale(after: 3, using: session.client()) }
            }
        }
    }

    // MARK: 统计条

    private func countsStrip(_ counts: Counts) -> some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: Metrics.s),
                GridItem(.flexible(), spacing: Metrics.s),
                GridItem(.flexible(), spacing: Metrics.s)
            ],
            spacing: Metrics.s
        ) {
            StatTile(title: "总数", value: "\(counts.total)")
            StatTile(title: "可用", value: "\(counts.available)", tint: .green)
            StatTile(title: "健康", value: "\(counts.healthy)", tint: .green)
            StatTile(title: "冷却", value: "\(counts.cooling)", tint: .orange)
            StatTile(title: "禁用", value: "\(counts.disabled)", tint: .secondary)
            StatTile(title: "在途", value: "\(counts.inFlight)", tint: Accent.primary)
        }
    }

    // MARK: 批量操作

    private var batchRow: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Metrics.s) {
                ForEach(BatchAction.allCases) { action in
                    Button {
                        Task { await model.run(action, using: session.client()) }
                    } label: {
                        HStack(spacing: Metrics.xs) {
                            if model.runningBatch == action {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: action.systemImage)
                            }
                            Text(action.title)
                                .font(.footnote.weight(.medium))
                        }
                        .padding(.horizontal, Metrics.m)
                        .padding(.vertical, Metrics.s)
                    }
                    .buttonStyle(.plain)
                    .glassInteractive(cornerRadius: Metrics.radiusM)
                    .disabled(model.runningBatch != nil)
                    .opacity(model.runningBatch != nil && model.runningBatch != action ? 0.45 : 1)
                }
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: 需手动验证

    private func manualCard(_ manual: [String: String]) -> some View {
        VStack(alignment: .leading, spacing: Metrics.s) {
            Label("需手动过验证", systemImage: "exclamationmark.shield")
                .font(.footnote.bold())
                .foregroundStyle(.orange)
            ForEach(manual.sorted(by: { $0.key < $1.key }), id: \.key) { uid, note in
                VStack(alignment: .leading, spacing: 2) {
                    Text(shortUID(uid))
                        .font(.footnote.monospaced())
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Text("每日 300 的滑块验证要在网页面板的内嵌浏览器里亲手拖一次。")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: Metrics.m, cornerRadius: Metrics.radiusM)
    }

    // MARK: 调度器结果

    private func schedulerCard(_ scheduler: SchedulerSnapshot) -> some View {
        VStack(alignment: .leading, spacing: Metrics.s) {
            Label("调度器最近结果", systemImage: "clock.arrow.2.circlepath")
                .font(.footnote.bold())
                .foregroundStyle(.secondary)
            ForEach(scheduler.resultList, id: \.job) { job in
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(job.job)
                            .font(.footnote.weight(.medium))
                        Text(Fmt.datetime(job.endedAt))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    Spacer(minLength: Metrics.s)
                    Text(job.summary)
                        .font(.caption)
                        .foregroundStyle(job.failed > 0 ? .orange : .secondary)
                        .multilineTextAlignment(.trailing)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: Metrics.m, cornerRadius: Metrics.radiusM)
    }

    // MARK: 账号列表

    @ViewBuilder
    private var accountList: some View {
        let list = model.filtered
        if list.isEmpty && model.overview != nil {
            ContentUnavailableView {
                Label(model.emptyTitle, systemImage: "person.2.slash")
            } description: {
                Text(model.emptyMessage)
            }
            .padding(.vertical, Metrics.l)
        } else {
            ForEach(Array(list.enumerated()), id: \.element.uid) { index, account in
                NavigationLink(value: account) {
                    AccountRowView(account: account, isBusy: model.busyUIDs.contains(account.uid))
                }
                .buttonStyle(.plain)
                .glassCard(padding: Metrics.m, cornerRadius: Metrics.radiusM)
                .staggeredAppear(index: min(index, 8))
            }
        }
    }

    private func footer(_ overview: OverviewResponse) -> some View {
        VStack(alignment: .leading, spacing: Metrics.xs) {
            Text("v\(overview.version) · 已运行 \(Fmt.uptime(overview.uptimeS))")
            if let last = model.lastUpdated {
                Text("更新于 \(Fmt.clock(ISO8601DateFormatter().string(from: last)))")
            }
        }
        .font(.caption2)
        .foregroundStyle(.tertiary)
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.top, Metrics.s)
    }

    private func shortUID(_ uid: String) -> String {
        uid.count > 16 ? String(uid.prefix(16)) + "…" : uid
    }

    // MARK: 筛选

    private var filterMenu: some View {
        Menu {
            ForEach(AccountFilter.allCases) { option in
                Button {
                    model.filter = option
                } label: {
                    Label(
                        "\(option.title)（\(model.count(for: option))）",
                        systemImage: option == model.filter ? "checkmark" : option.symbol
                    )
                }
            }
            if model.filter != .all {
                Divider()
                Button("显示全部", systemImage: "arrow.uturn.backward") {
                    model.filter = .all
                }
            }
        } label: {
            Label(
                "筛选",
                systemImage: model.filter == .all
                    ? "line.3.horizontal.decrease.circle"
                    : "line.3.horizontal.decrease.circle.fill"
            )
        }
        .labelStyle(.iconOnly)
        .accessibilityLabel("筛选账号")
    }

    // MARK: 轮询

    private func poll() async {
        while !Task.isCancelled {
            do {
                try await Task.sleep(for: .seconds(20))
            } catch {
                return
            }
            guard path.isEmpty else { continue }
            await model.refreshIfStale(after: 10, using: session.client())
        }
    }
}

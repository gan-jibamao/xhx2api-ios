import SwiftUI

/// 账号详情：快照 + 单号操作 + 密码/优先级 + 积分流水。
struct AccountDetailView: View {
    @EnvironmentObject private var session: SessionStore

    private let account: Account
    @State private var current: Account
    @State private var busy = false
    @State private var toast: Toast?
    @State private var bills: [BillRow] = []
    @State private var billsError: String?
    @State private var loadingBills = false
    @State private var billsLoaded = false
    @State private var priorityText = "0"
    @State private var password = ""
    @State private var confirmRemove = false
    @State private var confirmDisable = false
    @State private var actionInFlight: String?

    init(account: Account) {
        self.account = account
        _current = State(initialValue: account)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Metrics.m) {
                headerCard
                statsGrid
                infoCard
                actionsCard
                settingsCard
                billsCard
            }
            .padding(.horizontal, Metrics.m)
            .padding(.top, Metrics.s)
            .padding(.bottom, Metrics.xl)
        }
        .scrollIndicators(.hidden)
        .navigationTitle(current.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    Task {
                        await reload()
                        await loadBills()
                    }
                } label: {
                    if busy || loadingBills {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("刷新", systemImage: "arrow.clockwise")
                    }
                }
                .labelStyle(.iconOnly)
                .accessibilityLabel("刷新账号")
            }
        }
        .toast($toast)
        .task {
            await reload()
            await loadBills()
        }
        .confirmationDialog("禁用账号？", isPresented: $confirmDisable, titleVisibility: .visible) {
            Button("禁用 \(current.displayName)", role: .destructive) {
                Task { await mutation("disable", title: "禁用") }
            }
        } message: {
            Text("禁用后不参与选号；保号任务仍可对其执行。")
        }
        .confirmationDialog("移除账号？", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("移除 \(current.displayName)", role: .destructive) {
                Task { await mutation("remove", title: "移除") }
            }
        } message: {
            Text("凭证会备份到 auths/removed/，账号从池中删除。")
        }
    }

    // MARK: 头部

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: Metrics.s) {
            HStack(spacing: Metrics.m) {
                Circle()
                    .fill(Accent.gradient)
                    .frame(width: 52, height: 52)
                    .overlay {
                        Text(String(current.displayName.prefix(1)))
                            .font(.title3.bold())
                            .foregroundStyle(.white)
                    }
                VStack(alignment: .leading, spacing: 2) {
                    Text(current.displayName)
                        .font(.headline)
                    Text(current.uid)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    if let phone = current.phone, !phone.isEmpty {
                        Text(phone)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            HStack(spacing: Metrics.s) {
                StatusTag(
                    text: Fmt.accountState(current),
                    systemImage: "circle.fill",
                    tint: stateColor
                )
                if current.deviceBound == "bound" {
                    StatusTag(text: "已绑设备", systemImage: "iphone")
                } else {
                    StatusTag(text: "未绑设备", systemImage: "iphone.slash", tint: .orange)
                }
                if current.paid {
                    StatusTag(text: "付费", systemImage: "crown.fill", tint: Accent.primary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    private var stateColor: Color {
        if current.disabled || current.paused || current.sessionDead > 0 { return .secondary }
        if current.cooldownUntil > 0 { return .orange }
        return .green
    }

    // MARK: 统计

    private var statsGrid: some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: Metrics.s),
                GridItem(.flexible(), spacing: Metrics.s),
                GridItem(.flexible(), spacing: Metrics.s)
            ],
            spacing: Metrics.s
        ) {
            StatTile(title: "积分", value: Fmt.credits(current.credits), tint: Accent.primary)
            StatTile(title: "总请求", value: Fmt.compact(current.total))
            StatTile(title: "成功率", value: successRate)
            StatTile(title: "平均延迟", value: Fmt.latency(current.avgLatencyMs))
            StatTile(title: "今日请求", value: Fmt.compact(current.dailyRequests ?? 0))
            StatTile(title: "今日 tokens", value: Fmt.tokens(current.dailyTokens ?? 0))
        }
    }

    private var successRate: String {
        guard current.total > 0 else { return "—" }
        let rate = Double(current.success) / Double(current.total) * 100
        return String(format: "%.1f%%", rate)
    }

    // MARK: 信息

    private var infoCard: some View {
        VStack(alignment: .leading, spacing: Metrics.s) {
            SectionHeader(title: "状态")
            InfoRow(title: "token 到期", value: expiryText)
            InfoRow(title: "最近签到", value: current.checkedIn.isEmpty ? "—" : Fmt.datetime(current.checkedIn))
            InfoRow(title: "最近成功", value: Fmt.ago(unix: current.lastSuccess))
            InfoRow(title: "最近使用", value: Fmt.ago(unix: current.lastUsed))
            InfoRow(title: "续期方式", value: current.hasRefresh ? "refresh_token" : (current.hasPassword ? "密码重登" : "不可续期"))
            InfoRow(title: "失败计数", value: "\(current.failCount)")
            InfoRow(title: "权重", value: String(format: "%.2f", current.weight))
            InfoRow(title: "导入时间", value: current.importedAt.map { Fmt.datetime($0) } ?? "—")
            if let kind = current.cooldownKind, !kind.isEmpty {
                InfoRow(title: "冷却类型", value: kind + (current.cooldownNote.map { " · \($0)" } ?? ""))
            }
            if let error = current.lastError, !error.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("最后错误")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(error)
                        .font(.caption.monospaced())
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: Metrics.m, cornerRadius: Metrics.radiusM)
    }

    private var expiryText: String {
        guard current.expiresAt > 0 else { return "—" }
        var text = Fmt.date(unix: current.expiresAt)
        if let days = Fmt.expiryDays(current.expiresAt) {
            text += days >= 0 ? " · 剩 \(days) 天" : " · 已过期"
        }
        return text
    }

    // MARK: 操作

    private var actionsCard: some View {
        VStack(alignment: .leading, spacing: Metrics.s) {
            SectionHeader(title: "操作")
            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: Metrics.s),
                    GridItem(.flexible(), spacing: Metrics.s),
                    GridItem(.flexible(), spacing: Metrics.s)
                ],
                spacing: Metrics.s
            ) {
                actionButton("签到", systemImage: "checkmark.circle", key: "checkin") {
                    Task { await runCheckin() }
                }
                actionButton("刷新余额", systemImage: "arrow.clockwise.circle", key: "balance") {
                    Task { await runBalance() }
                }
                actionButton("补绑设备", systemImage: "iphone.badge.plus", key: "bind-device") {
                    Task { await runBindDevice() }
                }
                if current.paused {
                    actionButton("恢复", systemImage: "play.circle", key: "resume") {
                        Task { await mutation("resume", title: "恢复") }
                    }
                } else {
                    actionButton("暂停", systemImage: "pause.circle", key: "pause") {
                        Task { await mutation("pause", title: "暂停") }
                    }
                }
                if current.disabled {
                    actionButton("启用", systemImage: "checkmark.seal", key: "enable") {
                        Task { await mutation("enable", title: "启用") }
                    }
                } else {
                    actionButton("禁用", systemImage: "nosign", key: "disable") {
                        confirmDisable = true
                    }
                }
                actionButton("复活", systemImage: "heart.circle", key: "revive") {
                    Task { await mutation("revive", title: "复活") }
                }
                actionButton("补领积分", systemImage: "sparkles", key: "claim") {
                    Task { await runClaim() }
                }
                actionButton("移除", systemImage: "trash", key: "remove", tint: .red) {
                    confirmRemove = true
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: Metrics.m, cornerRadius: Metrics.radiusM)
    }

    private func actionButton(
        _ title: String,
        systemImage: String,
        key: String,
        tint: Color = .primary,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: Metrics.xs) {
                if actionInFlight == key {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: systemImage)
                        .font(.body)
                }
                Text(title)
                    .font(.caption)
                    .lineLimit(1)
            }
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Metrics.s)
        }
        .buttonStyle(.plain)
        .glassInteractive(cornerRadius: Metrics.radiusM)
        .disabled(actionInFlight != nil || busy)
    }

    // MARK: 优先级 / 密码

    private var settingsCard: some View {
        VStack(alignment: .leading, spacing: Metrics.s) {
            SectionHeader(title: "优先级与密码")
            HStack(spacing: Metrics.s) {
                Text("优先级")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                TextField("0", text: $priorityText)
                    .keyboardType(.numbersAndPunctuation)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 80)
                Button("保存优先级") {
                    Task { await savePriority() }
                }
                .font(.footnote)
                .buttonStyle(.gcGlass)
            }
            HStack(spacing: Metrics.s) {
                SecureField("新登录密码", text: $password)
                    .textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("设密码") {
                    Task { await setPassword() }
                }
                .font(.footnote)
                .buttonStyle(.gcGlass)
                .disabled(password.isEmpty)
            }
            Text("优先级只对 pool.strategy = priority 生效；设密码后可用手机号+密码重登续期。")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: Metrics.m, cornerRadius: Metrics.radiusM)
    }

    // MARK: 流水

    private var billsCard: some View {
        VStack(alignment: .leading, spacing: Metrics.s) {
            HStack {
                SectionHeader(title: "积分流水", subtitle: billsLoaded ? "最近 \(bills.count) 条" : "打开页面时自动加载")
                Spacer()
                Button {
                    Task { await loadBills() }
                } label: {
                    if loadingBills {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("刷新流水", systemImage: "arrow.clockwise")
                            .labelStyle(.iconOnly)
                    }
                }
                .accessibilityLabel("刷新流水")
            }

            if let billsError {
                Text(billsError)
                    .font(.caption)
                    .foregroundStyle(.red)
            } else if billsLoaded && bills.isEmpty {
                Text("暂无流水")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(bills.prefix(30).enumerated()), id: \.offset) { _, bill in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(bill.title ?? "流水")
                                .font(.footnote)
                                .lineLimit(1)
                            Text(bill.time.map { Fmt.datetime($0) } ?? "—")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        Spacer(minLength: Metrics.s)
                        if let amount = bill.amount {
                            Text(amount > 0 ? "+\(amount)" : "\(amount)")
                                .font(.footnote.monospacedDigit().bold())
                                .foregroundStyle(amount > 0 ? .green : .secondary)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: Metrics.m, cornerRadius: Metrics.radiusM)
    }

    // MARK: 动作实现

    private func runCheckin() async {
        guard actionInFlight == nil, let client = session.client() else { return }
        actionInFlight = "checkin"
        defer { actionInFlight = nil }
        do {
            let outcome = try await client.checkin(uid: current.uid)
            toast = Toast(kind: outcome.isOK ? .success : .info, text: outcome.message.isEmpty ? outcome.status : outcome.message)
            await reload()
        } catch {
            toast = Toast(kind: .failure, text: "签到失败：\(error.humanMessage)")
        }
    }

    private func runBalance() async {
        guard actionInFlight == nil, let client = session.client() else { return }
        actionInFlight = "balance"
        defer { actionInFlight = nil }
        do {
            let value = try await client.refreshBalance(uid: current.uid)
            let outcome = ActionOutcome(value)
            let remain = value.objectValue?["remain"]?.intValue
            toast = Toast(kind: .success, text: remain.map { "余额 \($0)" } ?? outcome.message ?? "余额已刷新")
            await reload()
        } catch {
            toast = Toast(kind: .failure, text: "刷新余额失败：\(error.humanMessage)")
        }
    }

    private func runBindDevice() async {
        guard actionInFlight == nil, let client = session.client() else { return }
        actionInFlight = "bind-device"
        defer { actionInFlight = nil }
        do {
            let value = try await client.bindDevice(uid: current.uid)
            let outcome = ActionOutcome(value)
            toast = Toast(kind: outcome.ok ? .success : .failure, text: outcome.message ?? "设备已绑定")
            await reload()
        } catch {
            toast = Toast(kind: .failure, text: "补绑设备失败：\(error.humanMessage)")
        }
    }

    private func runClaim() async {
        guard actionInFlight == nil, let client = session.client() else { return }
        actionInFlight = "claim"
        defer { actionInFlight = nil }
        do {
            let result = try await client.claimPoints(uid: current.uid)
            toast = Toast(kind: .success, text: result.summary)
            await reload()
        } catch {
            toast = Toast(kind: .failure, text: "补领失败：\(error.humanMessage)")
        }
    }

    private func mutation(_ action: String, title: String) async {
        guard actionInFlight == nil, let client = session.client() else { return }
        actionInFlight = action
        defer { actionInFlight = nil }
        do {
            let value = try await client.accountAction(current.uid, action)
            let outcome = ActionOutcome(value)
            toast = Toast(kind: outcome.ok ? .success : .failure, text: outcome.message ?? "\(title)已提交")
            await reload()
        } catch {
            toast = Toast(kind: .failure, text: "\(title)失败：\(error.humanMessage)")
        }
    }

    private func savePriority() async {
        guard let client = session.client() else { return }
        guard let value = Int(priorityText.trimmingCharacters(in: .whitespaces)) else {
            toast = Toast(kind: .failure, text: "优先级必须是整数")
            return
        }
        busy = true
        defer { busy = false }
        do {
            _ = try await client.setPriority(uid: current.uid, priority: value)
            toast = Toast(kind: .success, text: "优先级已设为 \(value)")
            await reload()
        } catch {
            toast = Toast(kind: .failure, text: "设优先级失败：\(error.humanMessage)")
        }
    }

    private func setPassword() async {
        guard let client = session.client() else { return }
        let pw = password
        guard !pw.isEmpty else { return }
        busy = true
        defer { busy = false }
        do {
            _ = try await client.setPassword(uid: current.uid, password: pw)
            password = ""
            toast = Toast(kind: .success, text: "已设置密码")
            await reload()
        } catch {
            toast = Toast(kind: .failure, text: "设密码失败：\(error.humanMessage)")
        }
    }

    // MARK: 数据

    private func reload() async {
        guard let client = session.client() else { return }
        do {
            let overview = try await client.overview()
            if let found = overview.accountList.first(where: { $0.uid == account.uid }) {
                current = found
            }
        } catch {
            // 静默：详情页保留旧快照，下次刷新再试
        }
    }

    private func loadBills() async {
        guard let client = session.client() else { return }
        loadingBills = true
        defer { loadingBills = false }
        do {
            let response = try await client.bills(uid: current.uid)
            bills = response.rows
            billsError = nil
            billsLoaded = true
        } catch {
            billsError = error.humanMessage
        }
    }
}

/// 键值行。
struct InfoRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer(minLength: Metrics.s)
            Text(value)
                .font(.footnote)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }
}

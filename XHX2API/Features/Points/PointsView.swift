import SwiftUI
import Combine

@MainActor
final class PointsModel: ObservableObject {
    private let loader = Loader<PointsResponse>()
    private var cancellables: Set<AnyCancellable> = []

    @Published var toast: Toast?
    @Published private(set) var claiming: Set<String> = []

    init() {
        loader.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    var response: PointsResponse? { loader.value }
    var rows: [PointsRow] { loader.value?.rows ?? [] }
    var error: String? { loader.error }
    var isLoading: Bool { loader.isLoading }
    var lastUpdated: Date? { loader.lastUpdated }

    func load(force: Bool = false, using client: APIClient?) async {
        guard let client else { return }
        await loader.load(force: force) { try await client.points() }
    }

    func claim(_ row: PointsRow, using client: APIClient?) async {
        guard let client else { return }
        guard !claiming.contains(row.uid) else { return }
        claiming.insert(row.uid)
        defer { _ = claiming.remove(row.uid) }
        do {
            let result = try await client.claimPoints(uid: row.uid)
            toast = Toast(kind: .success, text: "\(row.nickname.isEmpty ? row.uid : row.nickname) · \(result.summary)")
            await load(force: true, using: client)
        } catch {
            toast = Toast(kind: .failure, text: "补领失败：\(error.humanMessage)")
        }
    }
}

/// 积分 Tab：逐号积分体检 + 任务面板 + 补领。
struct PointsView: View {
    @EnvironmentObject private var session: SessionStore
    @StateObject private var model = PointsModel()

    var body: some View {

        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Metrics.m) {
                    if let error = model.error {
                        ErrorBanner(message: error) {
                            Task { await model.load(force: true, using: session.client()) }
                        }
                    }

                    noteCard

                    if model.response == nil && model.isLoading {
                        LoadingSkeleton(rows: 3)
                    } else if model.rows.isEmpty && model.response != nil {
                        GCContentUnavailableView {
                            Label("还没有账号", systemImage: "sparkles")
                        } description: {
                            Text("先在账号池里导入账号，再回来看积分体检。")
                        }
                    }

                    ForEach(model.rows) { row in
                        pointsCard(row)
                    }
                }
                .padding(.horizontal, Metrics.m)
                .padding(.top, Metrics.s)
                .padding(.bottom, Metrics.xl)
            }
            .scrollIndicators(.hidden)
            .navigationTitle("积分")
            .refreshable { await model.load(force: true, using: session.client()) }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        Task { await model.load(force: true, using: session.client()) }
                    } label: {
                        if model.isLoading {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("刷新", systemImage: "arrow.clockwise")
                        }
                    }
                    .labelStyle(.iconOnly)
                    .accessibilityLabel("刷新积分体检")
                }
            }
            .toast($model.toast)
            .task {
                if model.response == nil {
                    await model.load(using: session.client())
                }
            }
        }
    }

    private var noteCard: some View {
        Label(
            "每日 300 由网关调度器自动用无头浏览器代领；需要手动过滑块时请到网页面板的内嵌浏览器里拖一次。",
            systemImage: "info.circle"
        )
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: Metrics.m, cornerRadius: Metrics.radiusM)
    }

    @ViewBuilder
    private func pointsCard(_ row: PointsRow) -> some View {
        VStack(alignment: .leading, spacing: Metrics.s) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.nickname.isEmpty ? String(row.uid.prefix(12)) : row.nickname)
                        .font(.headline)
                        .lineLimit(1)
                    Text(row.uid)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: Metrics.s)
                Button {
                    Task { await model.claim(row, using: session.client()) }
                } label: {
                    if model.claiming.contains(row.uid) {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("补领")
                            .font(.footnote.weight(.medium))
                    }
                }
                .buttonStyle(.gcGlass)
                .disabled(model.claiming.contains(row.uid))
            }

            if let error = row.error, !error.isEmpty {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }

            if let audit = row.audit {
                auditBody(audit)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: Metrics.m, cornerRadius: Metrics.radiusM)
    }

    @ViewBuilder
    private func auditBody(_ audit: PointAudit) -> some View {
        HStack(spacing: Metrics.s) {
            StatTile(title: "余额", value: Fmt.credits(audit.remain), tint: Accent.primary)
            StatTile(title: "今日消耗", value: Fmt.credits(audit.spentToday))
            StatTile(title: "近 7 天", value: Fmt.credits(audit.spent7D))
        }

        if !audit.note.isEmpty {
            Text(audit.note)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }

        if let claim = audit.dailyClaim {
            HStack(spacing: Metrics.s) {
                StatusTag(
                    text: claim.status == "claimed" ? "每日 \(claim.points) 已领" : (claim.status == "claimable" ? "每日 \(claim.points) 待领" : "每日 \(claim.points) · \(claim.status)"),
                    systemImage: claim.status == "claimed" ? "checkmark.circle" : "gift",
                    tint: claim.status == "claimed" ? .green : .orange
                )
            }
        }

        if let tasks = audit.tasks {
            taskSection("新手任务", tasks.newUserList)
            taskSection("受邀任务", tasks.inviteeList)
            if let invite = tasks.invite {
                VStack(alignment: .leading, spacing: 2) {
                    Text("邀请码")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(invite.inviteCode)
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                    Text("注册奖励 \(invite.registerRewardPoints) · 已得 \(invite.grantedPoints)" + (invite.registeredInviteeCount.map { " · 已邀 \($0)" } ?? ""))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        } else if let taskError = audit.tasksError, !taskError.isEmpty {
            Text("任务面板：\(taskError)")
                .font(.caption)
                .foregroundStyle(.orange)
        }

        if !audit.sourceList.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("来源")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ForEach(audit.sourceList) { source in
                    HStack {
                        Text(source.name)
                            .font(.caption)
                        Spacer()
                        Text("\(source.points)")
                            .font(.caption.monospacedDigit())
                        Image(systemName: source.claimed ? "checkmark.circle.fill" : "circle")
                            .font(.caption2)
                            .foregroundStyle(source.claimed ? .green : .secondary)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func taskSection(_ title: String, _ tasks: [TaskState]) -> some View {
        if !tasks.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ForEach(tasks) { task in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(task.name?.isEmpty == false ? task.name! : task.key)
                                .font(.caption)
                                .lineLimit(1)
                            Text(task.statusLabel)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        Spacer(minLength: Metrics.s)
                        if let points = task.points, points > 0 {
                            Text("+\(points)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
}

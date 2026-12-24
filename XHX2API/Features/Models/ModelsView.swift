import SwiftUI
import Combine

struct RedirectRow: Identifiable, Equatable {
    let id: UUID
    var alias: String
    var target: String

    init(id: UUID = UUID(), alias: String, target: String) {
        self.id = id
        self.alias = alias
        self.target = target
    }
}

@MainActor
final class ModelsModel: ObservableObject {
    private let loader = Loader<ModelsResponse>()
    private var cancellables: Set<AnyCancellable> = []

    @Published var toast: Toast?
    @Published var filter = ""
    @Published var redirectRows: [RedirectRow] = []
    @Published private(set) var refreshing = false
    @Published private(set) var savingRedirects = false
    @Published private(set) var redirectsLoaded = false
    private var originalRedirects: [String: String] = [:]

    init() {
        loader.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    var response: ModelsResponse? { loader.value }
    var models: [ModelInfo] { loader.value?.modelList ?? [] }
    var error: String? { loader.error }
    var isLoading: Bool { loader.isLoading }

    var filtered: [ModelInfo] {
        let keyword = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return models }
        return models.filter {
            $0.id.localizedCaseInsensitiveContains(keyword)
                || $0.name.localizedCaseInsensitiveContains(keyword)
                || $0.aliases.contains { $0.localizedCaseInsensitiveContains(keyword) }
        }
    }

    func redirectsChanged() -> Bool {
        currentRedirectMap() != originalRedirects
    }

    func currentRedirectMap() -> [String: String] {
        var map: [String: String] = [:]
        for row in redirectRows {
            let key = row.alias.trimmingCharacters(in: .whitespacesAndNewlines)
            let value = row.target.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, !value.isEmpty else { continue }
            map[key] = value
        }
        return map
    }

    func load(force: Bool = false, using client: APIClient?) async {
        guard let client else { return }
        await loader.load(force: force) { try await client.models() }
        await loadRedirects(using: client)
    }

    func loadRedirects(using client: APIClient?) async {
        guard let client else { return }
        do {
            let envelope = try await client.config()
            let redirects = envelope.config.objectValue?["models"]?.objectValue?["redirect"]?.objectValue ?? [:]
            var map: [String: String] = [:]
            for (key, value) in redirects {
                if let text = value.stringValue { map[key] = text }
            }
            originalRedirects = map
            redirectRows = map.keys.sorted().map { RedirectRow(alias: $0, target: map[$0] ?? "") }
            redirectsLoaded = true
        } catch {
            // 配置读不到不影响模型目录；重定向编辑器保持不可用状态
        }
    }

    func addRow() {
        redirectRows.append(RedirectRow(alias: "", target: response?.defaultModel ?? ""))
    }

    func removeRow(_ row: RedirectRow) {
        redirectRows.removeAll { $0.id == row.id }
    }

    func refresh(using client: APIClient?) async {
        guard let client else { return }
        refreshing = true
        defer { refreshing = false }
        do {
            let value = try await client.refreshModels()
            let outcome = ActionOutcome(value)
            toast = Toast(kind: .success, text: outcome.message ?? "模型目录已刷新")
            await loader.load(force: true) { try await client.models() }
        } catch {
            toast = Toast(kind: .failure, text: "刷新失败：\(error.humanMessage)")
        }
    }

    func saveRedirects(using client: APIClient?) async {
        guard let client else { return }
        savingRedirects = true
        defer { savingRedirects = false }
        let map = currentRedirectMap()
        let body: JSONValue = .object([
            "models": .object([
                "redirect": .object(map.mapValues { .string($0) })
            ])
        ])
        do {
            let result = try await client.saveConfig(body)
            originalRedirects = map
            toast = Toast(kind: .success, text: result.summary)
            await loader.load(force: true) { try await client.models() }
        } catch {
            toast = Toast(kind: .failure, text: "保存失败：\(error.humanMessage)")
        }
    }
}

/// 模型 Tab：目录 + 刷新 + 模型重定向编辑器。
struct ModelsView: View {
    @EnvironmentObject private var session: SessionStore
    @StateObject private var model = ModelsModel()

    var body: some View {

        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Metrics.m) {
                    if let error = model.error {
                        ErrorBanner(message: error) {
                            Task { await model.load(force: true, using: session.client()) }
                        }
                    }

                    if model.response == nil && model.isLoading {
                        LoadingSkeleton(rows: 4)
                    }

                    if let response = model.response {
                        headerCard(response)
                    }

                    if model.redirectsLoaded {
                        redirectEditor
                    }

                    catalogList
                }
                .padding(.horizontal, Metrics.m)
                .padding(.top, Metrics.s)
                .padding(.bottom, Metrics.xl)
            }
            .scrollIndicators(.hidden)
            .navigationTitle("模型")
            .searchable(text: $model.filter, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索模型 id / 名称 / 别名")
            .refreshable { await model.load(force: true, using: session.client()) }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        Task { await model.refresh(using: session.client()) }
                    } label: {
                        if model.refreshing {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("从上游刷新", systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                    .labelStyle(.iconOnly)
                    .disabled(model.refreshing)
                    .accessibilityLabel("从上游刷新模型目录")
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

    // MARK: 头部

    private func headerCard(_ response: ModelsResponse) -> some View {
        VStack(alignment: .leading, spacing: Metrics.s) {
            SectionHeader(title: "模型目录", subtitle: "\(response.count) 个模型 · 刷于 \(Fmt.datetime(response.refreshedAt))")
            InfoRow(title: "默认模型", value: response.defaultModel)
            if !response.imageList.isEmpty {
                InfoRow(title: "生图通道", value: response.imageList.joined(separator: "、"))
            }
            if !response.orphanList.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("目录外别名")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ForEach(response.orphanList) { orphan in
                        Text("\(orphan.alias) → \(orphan.target)")
                            .font(.caption.monospaced())
                            .foregroundStyle(.orange)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: Metrics.m, cornerRadius: Metrics.radiusM)
    }

    // MARK: 重定向

    private var redirectEditor: some View {
        return VStack(alignment: .leading, spacing: Metrics.s) {
            HStack {
                SectionHeader(title: "模型重定向", subtitle: "请求名 → 上游 id")
                Spacer()
                Button {
                    model.addRow()
                } label: {
                    Label("加一行", systemImage: "plus")
                        .labelStyle(.iconOnly)
                }
                .accessibilityLabel("添加重定向")
            }

            if model.redirectRows.isEmpty {
                Text("暂无重定向")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            ForEach($model.redirectRows) { $row in
                HStack(spacing: Metrics.s) {
                    TextField("请求名", text: $row.alias)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.footnote.monospaced())
                        .textFieldStyle(.roundedBorder)
                    Image(systemName: "arrow.right")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    TextField("上游 id", text: $row.target)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.footnote.monospaced())
                        .textFieldStyle(.roundedBorder)
                    Button {
                        model.removeRow(row)
                    } label: {
                        Image(systemName: "trash")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("删除这一行")
                }
            }

            HStack {
                Spacer()
                Button {
                    Task { await model.saveRedirects(using: session.client()) }
                } label: {
                    if model.savingRedirects {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("保存重定向")
                            .font(.footnote.weight(.medium))
                    }
                }
                .buttonStyle(.gcGlassProminent)
                .disabled(model.savingRedirects || !model.redirectsChanged())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: Metrics.m, cornerRadius: Metrics.radiusM)
    }

    // MARK: 目录

    @ViewBuilder
    private var catalogList: some View {
        let list = model.filtered
        if list.isEmpty && model.response != nil {
            GCContentUnavailableView {
                Label("没有匹配的模型", systemImage: "square.stack.3d.up.slash")
            } description: {
                Text("换个关键词，或清空搜索。")
            }
        } else {
            ForEach(list) { info in
                modelCard(info)
            }
        }
    }

    private func modelCard(_ info: ModelInfo) -> some View {
        VStack(alignment: .leading, spacing: Metrics.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(info.name.isEmpty ? info.id : info.name)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: Metrics.s)
                if info.isDefault {
                    StatusTag(text: "默认", systemImage: "star.fill", tint: Accent.primary)
                }
                if info.hidden {
                    StatusTag(text: "已拉黑", systemImage: "nosign", tint: .red)
                }
            }
            Text(info.id)
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
            HStack(spacing: Metrics.s) {
                Text(info.category.isEmpty ? "—" : info.category)
                Text("上下文 \(Fmt.tokens(Int64(info.contextLength)))")
                Text("输出 \(Fmt.tokens(Int64(info.maxOutputTokens)))")
            }
            .font(.caption2)
            .foregroundStyle(.tertiary)
            HStack(spacing: Metrics.s) {
                Text("倍率 \(info.credits.isEmpty ? "—" : info.credits)")
                if info.reasoning { Text("推理") }
                if info.vision { Text("视觉") }
                if info.unlisted { Text("目录外").foregroundStyle(.orange) }
                if info.recentMs > 0 { Text("中位 \(info.recentMs)ms") }
                if info.recentFailures > 0 { Text("失败 \(info.recentFailures)").foregroundStyle(.orange) }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            if !info.aliases.isEmpty {
                Text(info.aliases.joined(separator: " · "))
                    .font(.caption2.monospaced())
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
            }
            if !info.billingStatus.isEmpty && info.billingStatus != "normal" {
                Text("计费：\(info.billingStatus)" + (info.freeNote.isEmpty ? "" : " · \(info.freeNote)"))
                    .font(.caption2)
                    .foregroundStyle(.green)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: Metrics.m, cornerRadius: Metrics.radiusM)
    }
}

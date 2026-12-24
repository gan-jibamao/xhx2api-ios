import SwiftUI
import Combine

@MainActor
final class ErrorsModel: ObservableObject {
    private let loader = Loader<ErrorSnapshot>()
    private var cancellables: Set<AnyCancellable> = []

    init() {
        loader.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    var snapshot: ErrorSnapshot? { loader.value }
    var error: String? { loader.error }
    var isLoading: Bool { loader.isLoading }

    func load(force: Bool = false, using client: APIClient?) async {
        guard let client else { return }
        await loader.load(force: force) { try await client.errors(top: 50) }
    }
}

/// 错误分布：失败总数 / 模板数 / 类型占比 / 高频错误模板。
struct ErrorsView: View {
    @EnvironmentObject private var session: SessionStore
    @StateObject private var model = ErrorsModel()

    var body: some View {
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
                    kpiGrid(snapshot)
                    if !snapshot.kindList.isEmpty {
                        kindCard(snapshot.kindList)
                    }
                    bucketsCard(snapshot.bucketList)
                }
            }
            .padding(.horizontal, Metrics.m)
            .padding(.top, Metrics.s)
            .padding(.bottom, Metrics.xl)
        }
        .scrollIndicators(.hidden)
        .navigationTitle("错误分布")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.load(force: true, using: session.client()) }
        .task {
            if model.snapshot == nil {
                await model.load(using: session.client())
            }
        }
    }

    private func kpiGrid(_ snapshot: ErrorSnapshot) -> some View {
        let topKind = snapshot.kindList.first
        return LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: Metrics.s),
                GridItem(.flexible(), spacing: Metrics.s)
            ],
            spacing: Metrics.s
        ) {
            StatTile(title: "失败总数", value: Fmt.compact(snapshot.totalFailures), tint: snapshot.totalFailures > 0 ? .orange : .secondary)
            StatTile(title: "错误模板", value: "\(snapshot.distinct)")
            StatTile(title: "主要类型", value: topKind?.key ?? "—", caption: topKind.map { "\($0.value) 次" })
            StatTile(title: "5xx 占比", value: serverErrorShare(snapshot), tint: .red)
        }
    }

    private func serverErrorShare(_ snapshot: ErrorSnapshot) -> String {
        let statuses = snapshot.byStatus ?? [:]
        let total = statuses.values.reduce(0, +)
        guard total > 0 else { return "—" }
        let serverErrors = statuses.reduce(into: Int64(0)) { sum, item in
            if let code = Int(item.key), code >= 500 { sum += item.value }
        }
        return String(format: "%.1f%%", Double(serverErrors) / Double(total) * 100)
    }

    private func kindCard(_ kinds: [(key: String, value: Int64)]) -> some View {
        let maxValue = kinds.first?.value ?? 1
        return VStack(alignment: .leading, spacing: Metrics.s) {
            SectionHeader(title: "按类型")
            ForEach(kinds, id: \.key) { item in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(item.key)
                            .font(.footnote.weight(.medium))
                        Spacer()
                        Text("\(item.value)")
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    GeometryReader { geo in
                        let ratio = maxValue > 0 ? CGFloat(item.value) / CGFloat(maxValue) : 0
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Accent.primary.opacity(0.65))
                            .frame(width: max(4, geo.size.width * ratio), height: 6)
                    }
                    .frame(height: 6)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: Metrics.m, cornerRadius: Metrics.radiusM)
    }

    private func bucketsCard(_ buckets: [ErrorBucket]) -> some View {
        VStack(alignment: .leading, spacing: Metrics.m) {
            SectionHeader(title: "高频错误模板", subtitle: "\(buckets.count) 条")
            if buckets.isEmpty {
                Text("还没有失败记录")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(buckets) { bucket in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(bucket.kind)
                                .font(.caption.bold())
                                .foregroundStyle(.orange)
                            Spacer()
                            Text("\(bucket.count) 次")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Text(bucket.template)
                            .font(.footnote)
                            .lineLimit(3)
                            .textSelection(.enabled)
                        if let models = bucket.models, !models.isEmpty {
                            Text(models.map { "\($0.model) ×\($0.count)" }.joined(separator: " · "))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        if let sample = bucket.sample, !sample.isEmpty {
                            Text(sample)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.tertiary)
                                .lineLimit(3)
                                .textSelection(.enabled)
                        }
                        Text("最近 \(Fmt.datetime(bucket.lastSeen))")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    if bucket.id != buckets.last?.id {
                        Divider()
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: Metrics.m, cornerRadius: Metrics.radiusM)
    }
}

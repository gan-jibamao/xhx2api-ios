import SwiftUI

/// 「更多」页的二级导航目标。
enum MoreDestination: Hashable {
    case errors
    case logs
    case config
    case addAccount
    case settings
    case about
}

/// 「更多」Tab：全部二级功能入口。
struct MoreView: View {
    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: Metrics.m) {
                        BrandMark(size: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("XHX2API")
                                .font(.headline)
                            Text("小浣熊多账号网关 · 管理端")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, Metrics.xs)
                }

                Section("观测") {
                    NavigationLink(value: MoreDestination.errors) {
                        MoreEntryRow(title: "错误分布", subtitle: "失败类型与高频错误模板", systemImage: "exclamationmark.triangle")
                    }
                    NavigationLink(value: MoreDestination.logs) {
                        MoreEntryRow(title: "运行日志", subtitle: "请求记录与进程日志", systemImage: "text.alignleft")
                    }
                }

                Section("配置") {
                    NavigationLink(value: MoreDestination.config) {
                        MoreEntryRow(title: "配置", subtitle: "面板全字段配置（热生效）", systemImage: "slider.horizontal.3")
                    }
                }

                Section("账号") {
                    NavigationLink(value: MoreDestination.addAccount) {
                        MoreEntryRow(title: "添加账号", subtitle: "粘贴凭证 / 扫码 / 客户端目录", systemImage: "person.badge.plus")
                    }
                }

                Section("系统") {
                    NavigationLink(value: MoreDestination.settings) {
                        MoreEntryRow(title: "设置", subtitle: "服务器、密钥与测试连接", systemImage: "gearshape")
                    }
                    NavigationLink(value: MoreDestination.about) {
                        MoreEntryRow(title: "关于", subtitle: "版本与仓库", systemImage: "info.circle")
                    }
                }
            }
            .navigationTitle("更多")
            .navigationDestination(for: MoreDestination.self) { destination in
                switch destination {
                case .errors: ErrorsView()
                case .logs: LogsView()
                case .config: ConfigView()
                case .addAccount: AddAccountView()
                case .settings: SettingsView()
                case .about: AboutView()
                }
            }
        }
    }
}

/// 「更多」页的单行入口。
struct MoreEntryRow: View {
    let title: String
    let subtitle: String
    let systemImage: String

    var body: some View {
        HStack(spacing: Metrics.m) {
            Image(systemName: systemImage)
                .foregroundStyle(Accent.primary)
                .frame(width: Metrics.l)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, Metrics.xs)
        .frame(minHeight: Metrics.minTap)
    }
}

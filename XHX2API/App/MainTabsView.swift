import SwiftUI

enum AppTab: Hashable {
    case accounts, usage, points, models, more
}

/// iOS 16 兼容：用 `.tabItem` + `.tag`（iOS 18 的 `Tab(...)` 构造器不可用）。
struct MainTabsView: View {
    @State private var selection: AppTab = .accounts

    var body: some View {
        TabView(selection: $selection) {
            AccountsView()
                .tabItem { Label("账号池", systemImage: "person.2.fill") }
                .tag(AppTab.accounts)
            UsageView()
                .tabItem { Label("用量", systemImage: "chart.bar.xaxis") }
                .tag(AppTab.usage)
            PointsView()
                .tabItem { Label("积分", systemImage: "sparkles") }
                .tag(AppTab.points)
            ModelsView()
                .tabItem { Label("模型", systemImage: "square.stack.3d.up") }
                .tag(AppTab.models)
            MoreView()
                .tabItem { Label("更多", systemImage: "ellipsis") }
                .tag(AppTab.more)
        }
        .tint(Accent.primary)
    }
}

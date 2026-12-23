import SwiftUI

enum AppTab: Hashable {
    case accounts, usage, points, models, more
}

struct MainTabsView: View {
    @State private var selection: AppTab = .accounts

    var body: some View {
        TabView(selection: $selection) {
            Tab("账号池", systemImage: "person.2.fill", value: AppTab.accounts) {
                AccountsView()
            }
            Tab("用量", systemImage: "chart.bar.xaxis", value: AppTab.usage) {
                UsageView()
            }
            Tab("积分", systemImage: "sparkles", value: AppTab.points) {
                PointsView()
            }
            Tab("模型", systemImage: "square.stack.3d.up", value: AppTab.models) {
                ModelsView()
            }
            Tab("更多", systemImage: "ellipsis", value: AppTab.more) {
                MoreView()
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tint(Accent.primary)
    }
}

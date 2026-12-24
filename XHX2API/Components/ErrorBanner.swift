import SwiftUI

/// 错误条：图标 + 已清洗的短消息 + 重试。
struct ErrorBanner: View {
    let message: String
    var retry: () -> Void

    var body: some View {
        HStack(spacing: Metrics.s) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
                .gcSymbolEffect(.wiggle, value: message)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.primary)
                .lineLimit(3)
            Spacer(minLength: 0)
            Button("重试", action: retry)
                .font(.footnote.bold())
                .buttonStyle(.gcGlass)
        }
        .padding(Metrics.m)
        .glassSurface(cornerRadius: Metrics.radiusM, tint: .red.opacity(0.12), interactive: false, shape: .rect)
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}

struct SectionHeader: View {
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.title3.bold())
            if let subtitle {
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

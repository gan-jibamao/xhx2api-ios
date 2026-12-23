import SwiftUI

/// 品牌字标：浣熊橙色圆角徽章 + 单字。
struct BrandMark: View {
    var size: CGFloat = 22

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(Accent.gradient)
            .frame(width: size, height: size)
            .overlay {
                Text("浣")
                    .font(.system(size: size * 0.52, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
            }
            .accessibilityHidden(true)
    }
}

/// 骨架屏：占位 + 呼吸动画（Reduce Motion 下静止）。
struct LoadingSkeleton: View {
    var rows: Int = 4
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulsing = false

    var body: some View {
        VStack(spacing: Metrics.s) {
            ForEach(0..<rows, id: \.self) { _ in
                RoundedRectangle(cornerRadius: Metrics.radiusM)
                    .fill(.quaternary)
                    .frame(height: 64)
            }
        }
        .redacted(reason: .placeholder)
        .opacity(pulsing ? 0.55 : 1)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: pulsing)
        .onAppear { pulsing = true }
        .accessibilityLabel("加载中")
    }
}

import SwiftUI

/// 动效 token。硬规则：所有动画必须带 `value:`；Reduce Motion 下退化为 opacity。
enum Motion {
    static let spring = Animation.snappy(duration: 0.28)
    static let snappy = spring
    static let emphasized = Animation.bouncy(duration: 0.45)
    static let numeric = Animation.smooth(duration: 0.35)
    static let gentle = Animation.easeOut(duration: 0.22)

    /// 错峰入场延迟（索引 × 40ms，封顶 240ms）
    static func stagger(_ index: Int) -> Double {
        min(Double(index) * 0.04, 0.24)
    }
}

extension View {
    /// 统一的状态变化动画：Reduce Motion 时只做淡入淡出。
    func motion<V: Equatable>(_ animation: Animation = Motion.spring, value: V) -> some View {
        modifier(MotionModifier(animation: animation, value: value))
    }
}

private struct MotionModifier<V: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let animation: Animation
    let value: V

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? Motion.gentle : animation, value: value)
    }
}

/// 卡片入场：淡入 + 轻微上移，带错峰。
struct StaggeredAppear: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let index: Int
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: reduceMotion ? 0 : (shown ? 0 : 10))
            .onAppear {
                withAnimation(Motion.gentle.delay(Motion.stagger(index))) { shown = true }
            }
    }
}

extension View {
    func staggeredAppear(index: Int) -> some View {
        modifier(StaggeredAppear(index: index))
    }
}

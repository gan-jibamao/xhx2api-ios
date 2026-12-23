import SwiftUI

/// 账号行：头像 + 昵称/状态 + 积分。
struct AccountRowView: View {
    let account: Account
    var isBusy: Bool = false

    var body: some View {
        HStack(spacing: Metrics.s + Metrics.xs) {
            avatar

            VStack(alignment: .leading, spacing: 2) {
                Text(account.displayName)
                    .font(.body)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text(statusLine)
                    .font(.footnote)
                    .foregroundStyle(statusColor)
                    .lineLimit(1)
            }

            Spacer(minLength: Metrics.s)

            if isBusy {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("正在执行操作")
            } else {
                VStack(alignment: .trailing, spacing: Metrics.xs) {
                    Text(Fmt.credits(account.credits))
                        .font(.metricSmall())
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)

                    Text(account.paid ? "付费号" : "普号")
                        .font(.caption2)
                        .foregroundStyle(account.paid ? Accent.primary : .secondary)
                }
            }
        }
        .frame(minHeight: Metrics.minTap)
        .contentShape(Rectangle())
        .motion(Motion.numeric, value: account.credits)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(account.displayName)，\(Fmt.accountState(account))，积分 \(account.credits)")
    }

    private var avatar: some View {
        Circle()
            .fill(Accent.gradient)
            .frame(width: 42, height: 42)
            .overlay {
                Text(String(account.displayName.prefix(1)))
                    .font(.headline)
                    .foregroundStyle(.white)
            }
            .opacity(account.disabled ? 0.45 : 1)
    }

    private var statusLine: String {
        var parts = [Fmt.accountState(account)]
        if account.deviceBound != "bound" { parts.append("未绑设备") }
        parts.append(account.checkedIn.isEmpty ? "未签到" : "已签到")
        return parts.joined(separator: " · ")
    }

    private var statusColor: Color {
        if account.disabled || account.paused || account.sessionDead > 0 { return .secondary }
        if account.cooldownUntil > 0 { return .orange }
        if account.deviceBound != "bound" { return .orange }
        return .secondary
    }
}

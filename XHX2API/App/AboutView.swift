import SwiftUI

/// 关于：版本与仓库信息。
struct AboutView: View {
    private let repoURL = URL(string: "https://github.com/gan-jibamao/xhx2api-ios")!
    private let panelURL = URL(string: "https://github.com/xingluoyuankong/xhx2api")!

    var body: some View {
        List {
            Section {
                HStack(spacing: Metrics.m) {
                    BrandMark(size: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("XHX2API")
                            .font(.title3.bold())
                        Text("版本 \(version)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, Metrics.xs)
            }

            Section("说明") {
                Text("xhx2api 面板的原生 iOS 客户端。所有读写都经面板的 /panel/api/* 完成，使用面板的 api_key 鉴权；App 不直接访问上游服务。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("链接") {
                Link(destination: repoURL) {
                    Label("GitHub 仓库", systemImage: "chevron.left.forwardslash.chevron.right")
                }
                Link(destination: panelURL) {
                    Label("xhx2api 服务端", systemImage: "server.rack")
                }
            }

            Section("未覆盖的网页流程") {
                Text("手机号短信验证码与内嵌远程浏览器（滑块验证）依赖网页控件，App 不提供；需要时请用浏览器打开面板 /panel/ 操作。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("关于")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var version: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }
}

import SwiftUI

/// 设置：改服务器地址与密钥、测试连接、退出登录。
struct SettingsView: View {
    @EnvironmentObject private var session: SessionStore
    @State private var address = ""
    @State private var key = ""
    @State private var testing = false
    @State private var toast: Toast?
    @State private var loaded = false

    var body: some View {
        Form {
            Section("服务器") {
                TextField("http://127.0.0.1:7867", text: $address)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
            }

            Section("api_key") {
                SecureField("api_key", text: $key)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Text("与 /v1/* 共用同一把钥匙，存本机 Keychain。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section {
                Button("保存") { save() }
                    .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty)
                Button {
                    Task { await test() }
                } label: {
                    if testing {
                        HStack {
                            ProgressView().controlSize(.small)
                            Text("测试中…")
                        }
                    } else {
                        Text("测试连接")
                    }
                }
                .disabled(testing || address.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            Section {
                Button("断开并清除密钥", role: .destructive) {
                    session.signOut()
                    toast = Toast(kind: .info, text: "已清除密钥")
                }
            } footer: {
                Text("清除后回到首启页；服务器地址保留。")
            }
        }
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        .toast($toast)
        .onAppear {
            guard !loaded else { return }
            address = session.baseURLString
            key = session.apiKey
            loaded = true
        }
    }

    private func save() {
        session.baseURLString = address.trimmingCharacters(in: .whitespacesAndNewlines)
        session.update(apiKey: key)
        toast = Toast(kind: .success, text: "已保存")
    }

    private func test() async {
        testing = true
        defer { testing = false }
        session.baseURLString = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let base = session.baseURL else {
            toast = Toast(kind: .failure, text: "服务器地址无效")
            return
        }
        let probe = APIClient(baseURL: base, apiKey: key)
        do {
            let overview = try await probe.overview()
            toast = Toast(kind: .success, text: "连接成功 · v\(overview.version) · \(overview.counts.total) 个账号")
        } catch {
            toast = Toast(kind: .failure, text: error.humanMessage)
        }
    }
}

import SwiftUI
import UIKit
import Combine

@MainActor
final class AddAccountModel: ObservableObject {
    @Published var toast: Toast?

    // 粘贴导入
    @Published var content = ""
    @Published private(set) var importing = false

    // 扫码
    @Published private(set) var qrID: String?
    @Published private(set) var qrImage: Data?
    @Published private(set) var qrStatus = ""
    @Published private(set) var qrDone = false
    @Published private(set) var startingQR = false
    private var qrTask: Task<Void, Never>?

    // 手机号密码
    @Published var phone = ""
    @Published var password = ""
    @Published private(set) var loggingIn = false
    @Published private(set) var autoAuthorizing = false

    // 客户端目录
    @Published private(set) var scan: ScanResponse?
    @Published private(set) var scanning = false
    @Published var selectedPaths: Set<String> = []
    @Published private(set) var importingScan = false

    func importContent(using client: APIClient?) async {
        guard let client else { return }
        let text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            toast = Toast(kind: .failure, text: "先粘贴凭证内容")
            return
        }
        importing = true
        defer { importing = false }
        do {
            let value = try await client.importAccount(text)
            let outcome = ActionOutcome(value)
            if outcome.ok {
                toast = Toast(kind: .success, text: outcome.message ?? "已导入")
                content = ""
            } else {
                toast = Toast(kind: .failure, text: outcome.message ?? "导入被拒绝")
            }
        } catch {
            toast = Toast(kind: .failure, text: "导入失败：\(error.humanMessage)")
        }
    }

    // MARK: 扫码

    func startQR(using client: APIClient?) async {
        guard let client else { return }
        stopQR()
        startingQR = true
        defer { startingQR = false }
        do {
            let start = try await client.startQR()
            qrID = start.id
            qrStatus = start.status
            qrDone = false
            qrImage = try? await client.qrPNG(id: start.id)
            qrTask = Task { [weak self] in
                await self?.pollQR(id: start.id, using: client)
            }
        } catch {
            toast = Toast(kind: .failure, text: "发起扫码失败：\(error.humanMessage)")
        }
    }

    func stopQR() {
        qrTask?.cancel()
        qrTask = nil
    }

    private func pollQR(id: String, using client: APIClient) async {
        while !Task.isCancelled {
            do {
                try await Task.sleep(for: .seconds(2))
            } catch {
                return
            }
            do {
                let res = try await client.pollQR(id: id)
                qrStatus = res.status
                if res.done {
                    qrDone = true
                    let name = res.nickname?.isEmpty == false ? res.nickname! : (res.uid ?? "")
                    toast = Toast(kind: .success, text: "已入池：\(name)")
                    return
                }
            } catch {
                if error.isCancellation { return }
                qrStatus = "轮询失败：\(error.humanMessage)"
                return
            }
        }
    }

    // MARK: 手机号密码

    func passwordLogin(using client: APIClient?) async {
        guard let client else { return }
        let p = phone.trimmingCharacters(in: .whitespaces)
        guard !p.isEmpty, !password.isEmpty else {
            toast = Toast(kind: .failure, text: "填手机号和密码")
            return
        }
        loggingIn = true
        defer { loggingIn = false }
        do {
            let value = try await client.passwordLogin(phone: p, password: password)
            let outcome = ActionOutcome(value)
            toast = Toast(kind: outcome.ok ? .success : .failure, text: outcome.message ?? "已导入")
            password = ""
        } catch {
            toast = Toast(kind: .failure, text: "密码登录失败：\(error.humanMessage)")
        }
    }

    func deviceAuto(using client: APIClient?) async {
        guard let client else { return }
        let p = phone.trimmingCharacters(in: .whitespaces)
        guard !p.isEmpty, !password.isEmpty else {
            toast = Toast(kind: .failure, text: "填手机号和密码")
            return
        }
        autoAuthorizing = true
        defer { autoAuthorizing = false }
        do {
            let res = try await client.deviceAuto(phone: p, password: password)
            if res.ok {
                let name = res.nickname?.isEmpty == false ? res.nickname! : (res.uid ?? "")
                toast = Toast(kind: .success, text: "自动授权成功：\(name)")
                password = ""
            } else if res.manual == true {
                toast = Toast(kind: .info, text: res.error ?? "自动授权未成功，请到网页面板手动完成（需内嵌浏览器）")
            } else {
                toast = Toast(kind: .failure, text: res.error ?? "自动授权未成功")
            }
        } catch {
            toast = Toast(kind: .failure, text: "自动授权失败：\(error.humanMessage)")
        }
    }

    // MARK: 客户端目录

    func scanClient(using client: APIClient?) async {
        guard let client else { return }
        scanning = true
        defer { scanning = false }
        do {
            scan = try await client.scanClient()
            selectedPaths = []
        } catch {
            toast = Toast(kind: .failure, text: "扫描失败：\(error.humanMessage)")
        }
    }

    func toggle(_ path: String) {
        if selectedPaths.contains(path) {
            selectedPaths.remove(path)
        } else {
            selectedPaths.insert(path)
        }
    }

    func importScanned(using client: APIClient?) async {
        guard let client else { return }
        guard !selectedPaths.isEmpty else {
            toast = Toast(kind: .failure, text: "先勾选要导入的凭证")
            return
        }
        importingScan = true
        defer { importingScan = false }
        do {
            let value = try await client.importScanned(paths: Array(selectedPaths))
            let outcome = ActionOutcome(value)
            toast = Toast(kind: outcome.ok ? .success : .failure, text: outcome.message ?? "已导入")
            await scanClient(using: client)
        } catch {
            toast = Toast(kind: .failure, text: "导入失败：\(error.humanMessage)")
        }
    }
}

/// 添加账号：粘贴凭证 / 扫码 / 手机号密码 / 客户端目录扫描。
struct AddAccountView: View {
    @EnvironmentObject private var session: SessionStore
    @StateObject private var model = AddAccountModel()

    var body: some View {

        Form {
            pasteSection
            qrSection
            passwordSection
            scanSection

            Section {
                Text("手机号短信验证码依赖阿里云滑块控件，App 不提供；需要时请用浏览器打开面板 /panel/ 的「添加账号 → 手机号验证码」。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("添加账号")
        .navigationBarTitleDisplayMode(.inline)
        .toast($model.toast)
        .onDisappear { model.stopQR() }
    }

    // MARK: 粘贴

    private var pasteSection: some View {
        return Section {
            TextEditor(text: $model.content)
                .font(.system(.footnote, design: .monospaced))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .frame(minHeight: 120)
            Button {
                Task { await model.importContent(using: session.client()) }
            } label: {
                if model.importing {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text("导入中…")
                    }
                } else {
                    Text("导入")
                }
            }
            .disabled(model.importing)
        } header: {
            Text("粘贴凭证")
        } footer: {
            Text("支持账号 JSON、裸 access_token、office-raccoon:// 授权回调链接。导入时后端会校验凭证并自动入池。")
        }
    }

    // MARK: 扫码

    private var qrSection: some View {
        Section {
            Button {
                Task { await model.startQR(using: session.client()) }
            } label: {
                if model.startingQR {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text("获取二维码…")
                    }
                } else {
                    Label("扫码登录", systemImage: "qrcode")
                }
            }
            .disabled(model.startingQR)

            if let data = model.qrImage, let image = UIImage(data: data) {
                VStack(spacing: Metrics.s) {
                    Image(uiImage: image)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 220, height: 220)
                    Text(model.qrStatus.isEmpty ? "等待扫码" : model.qrStatus)
                        .font(.footnote)
                        .foregroundStyle(model.qrDone ? .green : .secondary)
                    if !model.qrDone {
                        Button("停止轮询") { model.stopQR() }
                            .font(.footnote)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        } header: {
            Text("扫码登录")
        } footer: {
            Text("用手机微信扫一扫；成功后凭证直接入池，页面每 2 秒轮询一次。")
        }
    }

    // MARK: 手机号密码

    private var passwordSection: some View {
        Section {
            TextField("手机号", text: $model.phone)
                .keyboardType(.phonePad)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField("密码", text: $model.password)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button {
                Task { await model.passwordLogin(using: session.client()) }
            } label: {
                if model.loggingIn {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text("登录中…")
                    }
                } else {
                    Text("密码登录")
                }
            }
            .disabled(model.loggingIn || model.autoAuthorizing)
            Button {
                Task { await model.deviceAuto(using: session.client()) }
            } label: {
                if model.autoAuthorizing {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text("自动授权中…（约 10–40 秒）")
                    }
                } else {
                    Text("密码 + 自动授权")
                }
            }
            .disabled(model.loggingIn || model.autoAuthorizing)
        } header: {
            Text("手机号登录")
        } footer: {
            Text("密码登录只换 IAM 票；「自动授权」会让服务端用无头浏览器打开授权页过滑块拿 refresh_token（最多 200 秒），失败会提示改用网页面板。")
        }
    }

    // MARK: 客户端目录

    private var scanSection: some View {
        Section {
            Button {
                Task { await model.scanClient(using: session.client()) }
            } label: {
                if model.scanning {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text("扫描中…")
                    }
                } else {
                    Label("扫描网关本机客户端目录", systemImage: "folder.badge.questionmark")
                }
            }
            .disabled(model.scanning)

            if let scan = model.scan {
                if let locations = scan.locations, !locations.isEmpty {
                    ForEach(locations) { loc in
                        HStack {
                            Text(loc.path)
                                .font(.caption2.monospaced())
                                .lineLimit(2)
                            Spacer()
                            Image(systemName: loc.exists ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(loc.exists ? .green : .secondary)
                        }
                    }
                }

                let candidates = scan.candidates ?? []
                if candidates.isEmpty {
                    Text("没有扫到凭证")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(candidates) { cand in
                        Button {
                            model.toggle(cand.path)
                        } label: {
                            HStack(alignment: .top, spacing: Metrics.s) {
                                Image(systemName: model.selectedPaths.contains(cand.path) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(model.selectedPaths.contains(cand.path) ? Accent.primary : .secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(cand.nickname?.isEmpty == false ? cand.nickname! : (cand.uid ?? "未知账号"))
                                        .font(.footnote)
                                    Text(cand.path)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                    if cand.alreadyImported == true {
                                        Text("已导入")
                                            .font(.caption2)
                                            .foregroundStyle(.green)
                                    } else if let verifyError = cand.verifyError, !verifyError.isEmpty {
                                        Text(verifyError)
                                            .font(.caption2)
                                            .foregroundStyle(.red)
                                    }
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        Task { await model.importScanned(using: session.client()) }
                    } label: {
                        if model.importingScan {
                            HStack {
                                ProgressView().controlSize(.small)
                                Text("导入中…")
                            }
                        } else {
                            Text("导入选中（\(model.selectedPaths.count)）")
                        }
                    }
                    .disabled(model.importingScan || model.selectedPaths.isEmpty)
                }
            }
        } header: {
            Text("客户端目录")
        } footer: {
            Text("扫描跑网关的那台机器上的小浣熊桌面端/网页端凭证目录（只读）；勾选你要导入的那几条。")
        }
    }
}

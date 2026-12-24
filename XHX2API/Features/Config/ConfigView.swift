import SwiftUI
import Combine

@MainActor
final class ConfigModel: ObservableObject {
    private let loader = Loader<ConfigEnvelope>()
    private var cancellables: Set<AnyCancellable> = []

    @Published var text = ""
    @Published private(set) var originalText = ""
    @Published var toast: Toast?
    @Published var replaceMode = false
    @Published private(set) var saving = false
    @Published private(set) var restartKeys: [String] = []

    init() {
        loader.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    var envelope: ConfigEnvelope? { loader.value }
    var path: String { loader.value?.path ?? "—" }
    var error: String? { loader.error }
    var isLoading: Bool { loader.isLoading }
    var isDirty: Bool { text != originalText }

    var parsed: JSONValue? { Self.parse(text) }
    var isValid: Bool { parsed?.objectValue != nil }

    static func parse(_ raw: String) -> JSONValue? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return nil }
        guard (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])) != nil else {
            return nil
        }
        return try? JSONDecoder().decode(JSONValue.self, from: data)
    }

    func load(force: Bool = false, using client: APIClient?) async {
        guard let client else { return }
        await loader.load(force: force) { try await client.config() }
        if let envelope = loader.value {
            text = envelope.config.prettyText
            originalText = text
        }
    }

    func format() {
        guard let parsed else { return }
        text = parsed.prettyText
    }

    func save(using client: APIClient?) async {
        guard let client else { return }
        guard let body = parsed, body.objectValue != nil else {
            toast = Toast(kind: .failure, text: "JSON 语法错误或顶层不是对象")
            return
        }
        saving = true
        defer { saving = false }
        do {
            let result = try await client.saveConfig(body, replace: replaceMode)
            restartKeys = result.restartRequired ?? []
            toast = Toast(kind: .success, text: result.summary)
            await load(force: true, using: client)
        } catch {
            toast = Toast(kind: .failure, text: "保存失败：\(error.humanMessage)")
        }
    }
}

/// 配置页：整份 config.json 的 JSON 编辑 + 合并/替换保存。
struct ConfigView: View {
    @EnvironmentObject private var session: SessionStore
    @StateObject private var model = ConfigModel()

    var body: some View {

        Form {
            if let error = model.error {
                Section {
                    ErrorBanner(message: error) {
                        Task { await model.load(force: true, using: session.client()) }
                    }
                }
            }

            Section {
                LabeledContent("配置文件", value: model.path)
                Text("保存走 POST /panel/api/config：默认合并语义（只提交的键被覆盖）；打开全量替换则是 mode=replace。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text("概览")
            }

            if model.envelope == nil && model.isLoading {
                Section {
                    LoadingSkeleton(rows: 4)
                }
            } else {
                Section {
                    TextEditor(text: $model.text)
                        .font(.system(.footnote, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.asciiCapable)
                        .frame(minHeight: 360)
                        .scrollContentBackground(.hidden)
                        .overlay(alignment: .bottomTrailing) {
                            if !model.isValid {
                                Label("JSON 语法错误", systemImage: "exclamationmark.triangle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.red)
                                    .padding(Metrics.s)
                            }
                        }
                } header: {
                    Text("JSON")
                } footer: {
                    Text("格式化只重排文本；保存前必须通过语法校验。")
                }

                Section {
                    Toggle("全量替换模式（mode=replace）", isOn: $model.replaceMode)
                    Button("格式化") { model.format() }
                        .disabled(!model.isValid)
                    Button {
                        Task { await model.save(using: session.client()) }
                    } label: {
                        if model.saving {
                            HStack {
                                ProgressView().controlSize(.small)
                                Text("保存中…")
                            }
                        } else {
                            Text("保存")
                        }
                    }
                    .disabled(model.saving || !model.isValid || !model.isDirty)
                } footer: {
                    if model.restartKeys.isEmpty {
                        Text(model.isDirty ? "有未保存改动。" : "保存后热生效；需要重启的键会列在这里。")
                    } else {
                        Text("需重启生效：\(model.restartKeys.joined(separator: "、"))")
                            .foregroundStyle(.orange)
                    }
                }
            }
        }
        .navigationTitle("配置")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.load(force: true, using: session.client()) }
        .toast($model.toast)
        .task {
            if model.envelope == nil {
                await model.load(using: session.client())
            }
        }
    }
}

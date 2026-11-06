import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct ScriptEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var title: String
    @State private var content: String
    @State private var isExporting = false
    @State private var autosaveTask: Task<Void, Never>?
    @State private var didCommit = false

    private let script: Script?
    private let draftKey: String

    init(script: Script?) {
        self.script = script
        let key = "editor.draft.\(script?.id.uuidString ?? "new")"
        draftKey = key
        let storedDraft = EditorDraft.load(from: key)
        let draft: EditorDraft?
        if let script, let storedDraft, storedDraft.savedAt < script.updatedAt {
            draft = nil
        } else {
            draft = storedDraft
        }
        _title = State(initialValue: draft?.title ?? script?.title ?? "")
        _content = State(initialValue: draft?.content ?? script?.content ?? "")
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.echoInk.ignoresSafeArea()
                VStack(spacing: 0) {
                    TextField("稿件标题", text: $title)
                        .font(.title2.weight(.bold))
                        .textInputAutocapitalization(.never)
                        .padding(.horizontal, 20)
                        .padding(.top, 18)

                    HStack {
                        Label("草稿自动保存在此设备", systemImage: "lock.fill")
                        Spacer()
                        Text("\(characterCount) 字 · 约 \(estimatedMinutes) 分钟")
                    }
                    .font(.caption2)
                    .foregroundStyle(Color.echoMuted)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)

                    Divider().overlay(Color.white.opacity(0.08))

                    TextEditor(text: $content)
                        .font(.system(size: 20, weight: .regular, design: .rounded))
                        .lineSpacing(10)
                        .scrollContentBackground(.hidden)
                        .padding(14)
                        .overlay(alignment: .topLeading) {
                            if content.isEmpty {
                                Text("在这里粘贴或输入你的稿件……")
                                    .foregroundStyle(Color.white.opacity(0.25))
                                    .padding(.horizontal, 20)
                                    .padding(.vertical, 23)
                                    .allowsHitTesting(false)
                            }
                        }

                    HStack(spacing: 10) {
                        Button {
                            isExporting = true
                        } label: {
                            Label("导出备份", systemImage: "square.and.arrow.up")
                        }
                        .disabled(content.isEmpty)

                        Spacer()

                        Text("短句和自然停顿会让跟随更准确")
                            .font(.caption2)
                            .foregroundStyle(Color.echoMuted)
                    }
                    .font(.caption.weight(.medium))
                    .padding(16)
                    .background(Color.echoPanel)
                }
            }
            .navigationTitle(script == nil ? "新建稿件" : "编辑稿件")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("返回") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save)
                        .fontWeight(.semibold)
                        .disabled(content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .fileExporter(
                isPresented: $isExporting,
                document: ScriptTextDocument(text: content),
                contentType: .plainText,
                defaultFilename: safeFilename
            ) { _ in }
            .onChange(of: title) { _, _ in scheduleAutosave() }
            .onChange(of: content) { _, _ in scheduleAutosave() }
            .onDisappear {
                autosaveTask?.cancel()
                if !didCommit { persistDraft() }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var characterCount: Int {
        content.filter { !$0.isWhitespace && !$0.isPunctuation }.count
    }

    private var estimatedMinutes: Int {
        max(1, Int(ceil(Double(characterCount) / 220.0)))
    }

    private var safeFilename: String {
        let value = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "未命名稿件" : value
    }

    private func save() {
        let finalContent = content.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)

        if let script {
            script.title = finalTitle.isEmpty ? "未命名稿件" : finalTitle
            script.content = finalContent
            script.updatedAt = .now
        } else {
            modelContext.insert(
                Script(
                    title: finalTitle.isEmpty ? "未命名稿件" : finalTitle,
                    content: finalContent
                )
            )
        }
        try? modelContext.save()
        didCommit = true
        UserDefaults.standard.removeObject(forKey: draftKey)
        DiagnosticsLogger.shared.log("script_saved")
        dismiss()
    }

    private func scheduleAutosave() {
        autosaveTask?.cancel()
        autosaveTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            persistDraft()
        }
    }

    private func persistDraft() {
        let draft = EditorDraft(title: title, content: content, savedAt: .now)
        guard let data = try? JSONEncoder().encode(draft) else { return }
        UserDefaults.standard.set(data, forKey: draftKey)
    }
}

private struct EditorDraft: Codable {
    let title: String
    let content: String
    let savedAt: Date

    static func load(from key: String) -> EditorDraft? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(EditorDraft.self, from: data)
    }
}

private struct ScriptTextDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }
    var text: String

    init(text: String) {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents,
              let text = String(data: data, encoding: .utf8)
        else { throw CocoaError(.fileReadCorruptFile) }
        self.text = text
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

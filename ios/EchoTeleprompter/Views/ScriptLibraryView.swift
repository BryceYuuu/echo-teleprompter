import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct ScriptLibraryView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Script.updatedAt, order: .reverse) private var scripts: [Script]
    @State private var isCreatingScript = false
    @State private var editingScript: Script?
    @State private var isImportingScript = false
    @State private var isExportingAllScripts = false
    @State private var importMessage: String?
    @State private var screenshotScript: Script?

    var body: some View {
        NavigationStack {
            ZStack {
                Color.echoInk.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        header

                        if scripts.isEmpty {
                            emptyState
                        } else {
                            LazyVStack(spacing: 14) {
                                ForEach(scripts) { script in
                                    ScriptCard(script: script) {
                                        editingScript = script
                                    }
                                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                        Button(role: .destructive) {
                                            modelContext.delete(script)
                                        } label: {
                                            Label("删除", systemImage: "trash")
                                        }
                                    }
                                }
                            }
                        }

                        privacyCard
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    .padding(.bottom, 40)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .task {
                if scripts.isEmpty {
                    modelContext.insert(Script.sample)
                    try? modelContext.save()
                }
                if ScreenshotRoute.current != nil {
                    screenshotScript = scripts.first
                        ?? (try? modelContext.fetch(FetchDescriptor<Script>()))?.first
                }
            }
            .navigationDestination(item: $screenshotScript) { script in
                TeleprompterView(script: script)
            }
            .sheet(isPresented: $isCreatingScript) {
                ScriptEditorView(script: nil)
            }
            .sheet(item: $editingScript) { script in
                ScriptEditorView(script: script)
            }
            .fileImporter(
                isPresented: $isImportingScript,
                allowedContentTypes: [.plainText, .json],
                allowsMultipleSelection: false,
                onCompletion: importScript
            )
            .fileExporter(
                isPresented: $isExportingAllScripts,
                document: ScriptBackupDocument(scripts: scripts),
                contentType: .json,
                defaultFilename: "回声稿件备份"
            ) { result in
                if case let .failure(error) = result {
                    importMessage = "无法导出备份：\(error.localizedDescription)"
                }
            }
            .alert("导入稿件", isPresented: Binding(
                get: { importMessage != nil },
                set: { if !$0 { importMessage = nil } }
            )) {
                Button("好", role: .cancel) {}
            } message: {
                Text(importMessage ?? "")
            }
        }
        .tint(Color.echoLime)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                HStack(spacing: 11) {
                    EchoLogo()
                    VStack(alignment: .leading, spacing: 1) {
                        Text("回声")
                            .font(.headline.weight(.bold))
                        Text("AI 跟随提词器")
                            .font(.caption2)
                            .foregroundStyle(Color.echoMuted)
                    }
                }
                Spacer()
                OfflineBadge()
            }

            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("我的稿件")
                        .font(.system(size: 36, weight: .bold, design: .rounded))
                    Text("选一篇稿件，开始自然表达。")
                        .font(.subheadline)
                        .foregroundStyle(Color.echoMuted)
                }
                Spacer()
                HStack(spacing: 10) {
                    Button {
                        isImportingScript = true
                    } label: {
                        Image(systemName: "tray.and.arrow.down")
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 46, height: 46)
                            .background(Color.white.opacity(0.08), in: Circle())
                    }
                    .accessibilityLabel("导入稿件备份")

                    Button {
                        isExportingAllScripts = true
                    } label: {
                        Image(systemName: "externaldrive.badge.plus")
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 46, height: 46)
                            .background(Color.white.opacity(0.08), in: Circle())
                    }
                    .disabled(scripts.isEmpty)
                    .accessibilityLabel("导出全部稿件备份")

                    Button {
                        isCreatingScript = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(Color.echoInk)
                            .frame(width: 48, height: 48)
                            .background(Color.echoLime, in: Circle())
                    }
                    .accessibilityLabel("新建稿件")
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "text.badge.plus")
                .font(.system(size: 35, weight: .light))
                .foregroundStyle(Color.echoLime)
            Text("还没有稿件")
                .font(.headline)
            Text("粘贴一段文案，几分钟后就能开始拍摄。")
                .font(.caption)
                .foregroundStyle(Color.echoMuted)
            Button("创建第一篇稿件") { isCreatingScript = true }
                .buttonStyle(.borderedProminent)
                .tint(Color.echoLime)
                .foregroundStyle(Color.echoInk)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 54)
        .background(Color.echoPanel, in: RoundedRectangle(cornerRadius: 24))
    }

    private var privacyCard: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "iphone.gen3.radiowaves.left.and.right")
                .foregroundStyle(Color.echoLime)
                .frame(width: 34, height: 34)
                .background(Color.echoLime.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 5) {
                Text("稿件、声音与视频均不上传")
                    .font(.footnote.weight(.semibold))
                Text("没有账号、没有云端数据库。卸载 App 会删除本地稿件，重要内容请使用导出功能备份。")
                    .font(.caption2)
                    .foregroundStyle(Color.echoMuted)
                    .lineSpacing(3)
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.06)))
    }

    private func importScript(_ result: Result<[URL], Error>) {
        do {
            guard let url = try result.get().first else { return }
            let accessGranted = url.startAccessingSecurityScopedResource()
            defer { if accessGranted { url.stopAccessingSecurityScopedResource() } }
            if url.pathExtension.lowercased() == "json" {
                let data = try Data(contentsOf: url)
                let document = try JSONDecoder().decode(ScriptBackupPayload.self, from: data)
                for record in document.scripts {
                    if let existing = scripts.first(where: { $0.id == record.id }) {
                        existing.title = record.title
                        existing.content = record.content
                        existing.updatedAt = record.updatedAt
                    } else {
                        modelContext.insert(
                            Script(
                                id: record.id,
                                title: record.title,
                                content: record.content,
                                createdAt: record.createdAt,
                                updatedAt: record.updatedAt
                            )
                        )
                    }
                }
                try modelContext.save()
                importMessage = "已从本地备份恢复 \(document.scripts.count) 篇稿件。"
                DiagnosticsLogger.shared.log(
                    "scripts_backup_restored",
                    metadata: ["count": "\(document.scripts.count)"]
                )
                return
            }

            let text = try String(contentsOf: url, encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                importMessage = "这个文本文件没有可导入的内容。"
                return
            }
            let title = url.deletingPathExtension().lastPathComponent
            modelContext.insert(Script(title: title, content: text))
            try modelContext.save()
            importMessage = "“\(title)”已保存到本机稿件库。"
            DiagnosticsLogger.shared.log("script_text_imported")
        } catch {
            importMessage = "无法导入这个文件：\(error.localizedDescription)"
        }
    }
}

private struct ScriptBackupRecord: Codable {
    let id: UUID
    let title: String
    let content: String
    let createdAt: Date
    let updatedAt: Date
}

private struct ScriptBackupPayload: Codable {
    let formatVersion: Int
    let exportedAt: Date
    let scripts: [ScriptBackupRecord]
}

private struct ScriptBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let payload: ScriptBackupPayload

    init(scripts: [Script]) {
        payload = ScriptBackupPayload(
            formatVersion: 1,
            exportedAt: .now,
            scripts: scripts.map {
                ScriptBackupRecord(
                    id: $0.id,
                    title: $0.title,
                    content: $0.content,
                    createdAt: $0.createdAt,
                    updatedAt: $0.updatedAt
                )
            }
        )
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        payload = try JSONDecoder().decode(ScriptBackupPayload.self, from: data)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return FileWrapper(regularFileWithContents: try encoder.encode(payload))
    }
}

private struct ScriptCard: View {
    let script: Script
    let onEdit: () -> Void

    var body: some View {
        NavigationLink {
            TeleprompterView(script: script)
        } label: {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text(script.updatedAt, format: .dateTime.month().day())
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Color.echoMuted)
                    Spacer()
                    Button(action: onEdit) {
                        Image(systemName: "square.and.pencil")
                            .foregroundStyle(Color.white.opacity(0.6))
                            .padding(8)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("编辑\(script.title)")
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text(script.title)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(script.content.replacingOccurrences(of: "\n", with: " "))
                        .font(.subheadline)
                        .foregroundStyle(Color.echoMuted)
                        .lineLimit(2)
                        .lineSpacing(4)
                }

                HStack {
                    Text("\(script.characterCount) 字 · 约 \(script.estimatedMinutes) 分钟")
                        .font(.caption2)
                        .foregroundStyle(Color.echoMuted)
                    Spacer()
                    Label("开始拍摄", systemImage: "arrow.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.echoLime)
                }
            }
            .padding(19)
            .background(
                LinearGradient(
                    colors: [Color.echoPanel, Color(red: 0.095, green: 0.102, blue: 0.086)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 22)
            )
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.white.opacity(0.07)))
        }
        .buttonStyle(.plain)
    }
}

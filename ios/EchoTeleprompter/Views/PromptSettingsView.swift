import SwiftUI

struct PromptSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings
    @State private var diagnosticsURL: URL?

    var body: some View {
        @Bindable var settings = settings

        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        settingHeader("文字大小", value: "\(Int(settings.fontSize)) pt")
                        Slider(value: $settings.fontSize, in: 24...48, step: 1)
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        settingHeader("浮层深度", value: "\(Int(settings.overlayOpacity * 100))%")
                        Slider(value: $settings.overlayOpacity, in: 0.25...0.82, step: 0.01)
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        settingHeader("行间距", value: "\(Int(settings.lineSpacing))")
                        Slider(value: $settings.lineSpacing, in: 4...26, step: 1)
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        settingHeader("提词位置", value: positionDescription)
                        Slider(value: $settings.verticalOffset, in: -180...80, step: 5)
                    }
                } header: {
                    Text("阅读体验")
                }

                Section {
                    Button {
                        diagnosticsURL = DiagnosticsLogger.shared.makeExportCopy()
                    } label: {
                        Label("生成本地诊断报告", systemImage: "waveform.path.ecg.rectangle")
                    }

                    if let diagnosticsURL {
                        ShareLink(item: diagnosticsURL) {
                            Label("导出诊断报告", systemImage: "square.and.arrow.up")
                        }
                    }

                    Button("清除诊断记录", role: .destructive) {
                        DiagnosticsLogger.shared.clear()
                        diagnosticsURL = nil
                    }
                } header: {
                    Text("诊断")
                } footer: {
                    Text("报告只记录设备内的状态、时长和匹配得分，不记录稿件或识别原文；只有你主动导出时才会离开设备。")
                }

                Section {
                    Picker("跟随方式", selection: $settings.followMode) {
                        ForEach(FollowMode.allCases) { mode in
                            Label(mode.title, systemImage: mode.systemImage).tag(mode)
                        }
                    }

                    if settings.followMode == .voice {
                        Picker("识别语言", selection: $settings.speechLanguage) {
                            ForEach(SpeechLanguage.allCases) { language in
                                Text(language.title).tag(language)
                            }
                        }
                    }

                    if settings.followMode == .timed {
                        VStack(alignment: .leading, spacing: 10) {
                            settingHeader("滚动速度", value: "\(Int(settings.scrollSpeed)) 字/分")
                            Slider(value: $settings.scrollSpeed, in: AppSettings.scrollSpeedRange, step: 10)
                        }
                    }

                    Toggle("镜像提词", isOn: $settings.isMirrored)
                } header: {
                    Text("跟随")
                } footer: {
                    Text(followFooter)
                }

                Section {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "lock.shield.fill")
                            .foregroundStyle(Color.echoLime)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("设备端处理")
                                .font(.subheadline.weight(.semibold))
                            Text("稿件保存在 SwiftData，设置保存在本机偏好，语音强制使用设备端识别。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section {
                    Button("恢复默认设置", role: .destructive) {
                        settings.reset()
                    }
                }
            }
            .tint(Color.echoLime)
            .navigationTitle("提词设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var followFooter: String {
        switch settings.followMode {
        case .voice:
            return "AI 听你朗读并自动定位，临场发挥时会等待你回到稿件。语音只在设备上识别。镜像只影响屏幕上的提词文字，不会翻转录制视频。"
        case .timed:
            return "按设定语速逐段前进，常速口播约 200–260 字/分。镜像只影响屏幕上的提词文字，不会翻转录制视频。"
        case .manual:
            return "点击任意一句跳转，或使用上一句 / 下一句。镜像只影响屏幕上的提词文字，不会翻转录制视频。"
        }
    }

    private var positionDescription: String {
        switch settings.verticalOffset {
        case ..<(-80): return "靠近镜头"
        case 20...: return "偏下"
        default: return "居中"
        }
    }

    private func settingHeader(_ title: String, value: String) -> some View {
        HStack {
            Text(title).font(.subheadline.weight(.medium))
            Spacer()
            Text(value)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
        }
    }
}

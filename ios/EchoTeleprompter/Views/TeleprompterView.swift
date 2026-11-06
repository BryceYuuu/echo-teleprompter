import Foundation
import SwiftUI
import UIKit

struct TeleprompterView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(AppSettings.self) private var settings

    let script: Script

    @StateObject private var camera = CameraService()
    @StateObject private var speech = SpeechEngine()
    @StateObject private var scrollController = ScrollController()
    @State private var matcher: TextMatcher
    @State private var countdown: Int?
    @State private var showSettings = false
    @State private var showScriptMap = false
    @State private var startTask: Task<Void, Never>?
    @State private var isRehearsing = false
    @State private var advancer = TimedAdvancer()

    private static let tickInterval: TimeInterval = 0.1
    private let ticker = Timer.publish(every: TeleprompterView.tickInterval, on: .main, in: .common).autoconnect()

    init(script: Script) {
        self.script = script
        _matcher = State(initialValue: TextMatcher(script: script.content))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if ScreenshotRoute.current == nil {
                CameraPreview(session: camera.session) { point in
                    camera.focus(at: point)
                }
                .ignoresSafeArea()
            } else {
                LinearGradient(
                    colors: [Color(red: 0.28, green: 0.25, blue: 0.22), Color(red: 0.1, green: 0.11, blue: 0.1)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
            }

            LinearGradient(
                colors: [.black.opacity(0.68), .clear, .clear, .black.opacity(0.9)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                topBar
                Spacer()
                promptArea
                Spacer()
                speechStatus
                controls
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)

            if let countdown {
                countdownOverlay(countdown)
            }

            if let message = camera.state.message {
                permissionOverlay(message)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .statusBarHidden()
        .task {
            scrollController.configure(segmentCount: matcher.segments.count)
            speech.setLanguage(settings.speechLanguage)
            if let route = ScreenshotRoute.current {
                manuallyMove(to: 1)
                showSettings = route == .settings
                return
            }
            await camera.prepare()
        }
        .onDisappear {
            startTask?.cancel()
            isRehearsing = false
            if camera.isRecording { camera.stopRecording() }
            endFollowing()
            camera.stopSession()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: camera.recordingPhase) { _, phase in
            UIApplication.shared.isIdleTimerDisabled = phase == .recording || isRehearsing
            switch phase {
            case .recording:
                beginFollowing()
            case .stopping, .reviewing, .failed, .idle:
                if !isRehearsing { endFollowing() }
            case .preparing, .saving:
                break
            }
        }
        .onChange(of: isRehearsing) { _, rehearsing in
            UIApplication.shared.isIdleTimerDisabled = rehearsing || camera.recordingPhase == .recording
        }
        .onChange(of: settings.followMode) { _, _ in
            guard isPrompting else { return }
            beginFollowing()
        }
        .onChange(of: settings.speechLanguage) { _, language in
            speech.setLanguage(language)
            if isPrompting { beginFollowing() }
        }
        .onReceive(ticker) { _ in
            advanceTimedScroll()
        }
        .sheet(isPresented: $showSettings) {
            PromptSettingsView()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showScriptMap) {
            ScriptMapView(
                segments: matcher.segments,
                currentIndex: scrollController.currentSegmentIndex
            ) { index in
                manuallyMove(to: index)
                showScriptMap = false
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $camera.recordedClip) { clip in
            RecordingReviewView(clip: clip, camera: camera)
                .interactiveDismissDisabled()
        }
        .alert("拍摄提示", isPresented: Binding(
            get: { camera.noticeMessage != nil },
            set: { if !$0 { camera.dismissNotice() } }
        )) {
            Button("知道了") { camera.dismissNotice() }
        } message: {
            Text(camera.noticeMessage ?? "")
        }
    }

    private var topBar: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .frame(width: 42, height: 42)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .disabled(camera.recordingPhase.locksControls || countdown != nil)
            .accessibilityLabel("返回稿件库")

            Spacer()

            HStack(spacing: 7) {
                Circle()
                    .fill(camera.isRecording ? Color.red : Color.white.opacity(0.5))
                    .frame(width: 7, height: 7)
                Text(recordingStatusText)
                    .font(.system(.caption, design: .monospaced).weight(.medium))
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 9)
            .background(.ultraThinMaterial, in: Capsule())

            Spacer()

            HStack(spacing: 9) {
                Button {
                    camera.switchCamera()
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath.camera")
                        .frame(width: 42, height: 42)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .disabled(camera.recordingPhase.locksControls)
                .accessibilityLabel("切换摄像头")

                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "textformat.size")
                        .frame(width: 42, height: 42)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .accessibilityLabel("提词设置")
            }
        }
        .foregroundStyle(.white)
    }

    private var promptArea: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: settings.lineSpacing) {
                    Color.clear.frame(height: 92)
                    ForEach(matcher.segments) { segment in
                        let isCurrent = segment.id == scrollController.currentSegmentIndex
                        Text(segment.text)
                            .font(.system(size: settings.fontSize, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(isCurrent ? 1 : 0.2))
                            .multilineTextAlignment(.center)
                            .lineSpacing(7)
                            .fixedSize(horizontal: false, vertical: true)
                            .scaleEffect(isCurrent ? 1 : 0.96)
                            .padding(.vertical, 8)
                            .id(segment.id)
                            .contentShape(Rectangle())
                            .onTapGesture { manuallyMove(to: segment.id) }
                            .accessibilityLabel(segment.text)
                            .accessibilityAddTraits(isCurrent ? .isSelected : [])
                    }
                    Color.clear.frame(height: 92)
                }
                .padding(.horizontal, 18)
                .scaleEffect(x: settings.isMirrored ? -1 : 1, y: 1)
            }
            .frame(height: 265)
            .background(Color.black.opacity(settings.overlayOpacity))
            .clipShape(RoundedRectangle(cornerRadius: 24))
            .overlay(alignment: .leading) {
                HStack(spacing: 0) {
                    Circle()
                        .fill(Color.echoLime)
                        .frame(width: 8, height: 8)
                    Rectangle()
                        .fill(Color.echoLime)
                        .frame(width: 12, height: 2)
                }
                .shadow(color: Color.echoLime.opacity(0.6), radius: 8)
                .offset(x: -4)
            }
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black, location: 0.17),
                        .init(color: .black, location: 0.83),
                        .init(color: .clear, location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .offset(y: settings.verticalOffset)
            .onChange(of: scrollController.currentSegmentIndex) { _, index in
                withAnimation(.easeInOut(duration: 0.42)) {
                    proxy.scrollTo(index, anchor: .center)
                }
            }
            .onAppear {
                proxy.scrollTo(scrollController.currentSegmentIndex, anchor: .center)
            }
        }
    }

    private var speechStatus: some View {
        HStack(spacing: 11) {
            Menu {
                Picker("跟随方式", selection: followModeBinding) {
                    ForEach(FollowMode.allCases) { mode in
                        Label(mode.title, systemImage: mode.systemImage).tag(mode)
                    }
                }
            } label: {
                HStack(spacing: 11) {
                    Image(systemName: settings.followMode.systemImage)
                        .font(.headline)
                        .foregroundStyle(settings.followMode == .manual ? Color.white.opacity(0.45) : Color.echoLime)
                        .frame(width: 24)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            Text(trackingTitle)
                                .font(.caption.weight(.semibold))
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(Color.white.opacity(0.45))
                        }
                        Text(speechSubtitle)
                            .font(.caption2)
                            .foregroundStyle(Color.white.opacity(0.5))
                            .lineLimit(1)
                    }
                }
                .contentShape(Rectangle())
            }
            .disabled(countdown != nil)
            .accessibilityLabel("跟随方式：\(settings.followMode.title)")

            Spacer(minLength: 6)

            if isPrompting && settings.followMode == .voice {
                HStack(spacing: 2) {
                    ForEach(0..<4, id: \.self) { index in
                        Capsule()
                            .fill(Color.echoLime)
                            .frame(
                                width: 2,
                                height: max(
                                    4,
                                    CGFloat(5 + index * 3) * CGFloat(0.25 + speech.audioLevel)
                                )
                            )
                    }
                }
                .animation(.linear(duration: 0.1), value: speech.audioLevel)
                .accessibilityHidden(true)
            }

            if !camera.recordingPhase.locksControls && settings.followMode != .manual {
                Button(action: toggleRehearsal) {
                    Label(isRehearsing ? "停止" : "试读", systemImage: isRehearsing ? "stop.fill" : "play.fill")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(
                            isRehearsing ? Color.white.opacity(0.16) : Color.echoLime,
                            in: Capsule()
                        )
                        .foregroundStyle(isRehearsing ? Color.white : Color.echoInk)
                }
                .disabled(countdown != nil || camera.recordingPhase == .reviewing)
                .accessibilityLabel(isRehearsing ? "停止试读" : "不录像，先试读")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 17))
        .foregroundStyle(.white)
    }

    private var controls: some View {
        HStack {
            Button {
                showScriptMap = true
            } label: {
                controlLabel(icon: "list.bullet.rectangle", title: "稿件")
            }

            Spacer()

            Button(action: toggleRecording) {
                ZStack {
                    Circle()
                        .stroke(.white, lineWidth: 3)
                        .frame(width: 76, height: 76)
                    RoundedRectangle(cornerRadius: camera.isRecording ? 8 : 31)
                        .fill(Color.red)
                        .frame(
                            width: camera.isRecording ? 29 : 60,
                            height: camera.isRecording ? 29 : 60
                        )
                        .animation(.easeInOut(duration: 0.2), value: camera.isRecording)
                }
            }
            .disabled(isRecordButtonDisabled)
            .accessibilityLabel(camera.isRecording ? "停止录制" : "开始录制")

            Spacer()

            HStack(spacing: 13) {
                Button {
                    manuallyMove(to: scrollController.currentSegmentIndex - 1)
                } label: {
                    controlLabel(icon: "chevron.up", title: "上一句")
                }
                Button {
                    manuallyMove(to: scrollController.currentSegmentIndex + 1)
                } label: {
                    controlLabel(icon: "chevron.down", title: "下一句")
                }
            }
        }
        .padding(.top, 14)
        .foregroundStyle(.white)
    }

    private func controlLabel(icon: String, title: String) -> some View {
        VStack(spacing: 5) {
            Image(systemName: icon)
                .frame(width: 38, height: 38)
                .background(.ultraThinMaterial, in: Circle())
            Text(title)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.7))
        }
    }

    private var isPrompting: Bool {
        camera.isRecording || isRehearsing
    }

    private var followModeBinding: Binding<FollowMode> {
        Binding(get: { settings.followMode }, set: { settings.followMode = $0 })
    }

    private var speechSubtitle: String {
        switch settings.followMode {
        case .voice:
            if case let .unavailable(message) = speech.state { return message }
            if isPrompting, !speech.latestTranscript.isEmpty {
                return "刚刚听到：\(speech.latestTranscript.suffix(18))"
            }
            return isPrompting ? "停顿或临场发挥时会耐心等待" : "点“试读”先练一遍，或直接开始录制"
        case .timed:
            return isPrompting ? "读完一段自动前进，可随时手动纠偏" : "点“试读”或开始录制后自动滚动"
        case .manual:
            return "点击文字，或用上一句 / 下一句翻页"
        }
    }

    private var trackingTitle: String {
        switch settings.followMode {
        case .manual:
            return FollowMode.manual.title
        case .timed:
            return "匀速滚动 · \(Int(settings.scrollSpeed)) 字/分"
        case .voice:
            guard isPrompting else { return speech.state.title }
            if case .unavailable = speech.state { return speech.state.title }
            switch scrollController.trackingState {
            case .idle: return speech.state.title
            case .following: return "AI 正在稳定跟随"
            case .waiting: return "正在等你继续"
            case .recovering: return "正在重新定位"
            }
        }
    }

    private var recordingStatusText: String {
        switch camera.recordingPhase {
        case .recording: return formatDuration(camera.recordingDuration)
        case .preparing: return "正在准备"
        case .stopping: return "正在结束"
        case .saving: return "正在保存"
        default: return "准备拍摄"
        }
    }

    private var isRecordButtonDisabled: Bool {
        guard camera.state == .ready, countdown == nil else { return true }
        switch camera.recordingPhase {
        case .preparing, .stopping, .saving, .reviewing: return true
        default: return false
        }
    }

    private func toggleRecording() {
        if camera.isRecording {
            camera.stopRecording()
            endFollowing()
            return
        }

        if isRehearsing {
            isRehearsing = false
            endFollowing()
        }
        rewindIfFinished()

        startTask?.cancel()
        startTask = Task { @MainActor in
            if settings.followMode == .voice {
                _ = await speech.requestAuthorization()
            }
            for value in [3, 2, 1] {
                guard !Task.isCancelled else { return }
                countdown = value
                try? await Task.sleep(nanoseconds: 700_000_000)
            }
            countdown = nil
            camera.startRecording()
        }
    }

    private func toggleRehearsal() {
        if isRehearsing {
            isRehearsing = false
            endFollowing()
        } else {
            rewindIfFinished()
            isRehearsing = true
            beginFollowing()
        }
        DiagnosticsLogger.shared.log("rehearsal_toggled", metadata: ["active": "\(isRehearsing)"])
    }

    /// 根据当前跟随方式启动（或重新启动）跟随。
    private func beginFollowing() {
        advancer.reset()
        speech.stop()
        guard settings.followMode == .voice else { return }
        Task { @MainActor in
            guard await speech.requestAuthorization(), isPrompting, settings.followMode == .voice else { return }
            startSpeechFollowing()
        }
    }

    private func endFollowing() {
        speech.stop()
        advancer.reset()
    }

    private func rewindIfFinished() {
        guard matcher.segments.count > 1,
              scrollController.currentSegmentIndex >= matcher.segments.count - 1
        else { return }
        manuallyMove(to: 0)
    }

    private func advanceTimedScroll() {
        guard isPrompting, settings.followMode == .timed, countdown == nil else { return }
        let index = scrollController.currentSegmentIndex
        guard matcher.segments.indices.contains(index + 1) else { return }
        let finished = advancer.tick(
            elapsed: Self.tickInterval,
            charactersPerMinute: settings.scrollSpeed,
            segmentText: matcher.segments[index].text
        )
        guard finished else { return }
        matcher.move(toSegment: index + 1)
        scrollController.move(to: index + 1)
        scrollController.updateTrackingState(.following)
    }

    private func startSpeechFollowing() {
        speech.start { transcript in
            let match = matcher.locate(transcript: transcript)
            scrollController.updateTrackingState(matcher.trackingState)
            if let match {
                scrollController.apply(match)
                DiagnosticsLogger.shared.log(
                    "prompt_match",
                    metadata: [
                        "score": String(format: "%.2f", match.score),
                        "segment": "\(match.segmentIndex)",
                    ]
                )
            } else {
                DiagnosticsLogger.shared.log(
                    "prompt_match_missed",
                    metadata: ["consecutive_misses": "\(matcher.consecutiveMisses)"]
                )
            }
        }
    }

    private func manuallyMove(to index: Int) {
        let safeIndex = min(max(0, index), max(0, matcher.segments.count - 1))
        matcher.move(toSegment: safeIndex)
        scrollController.move(to: safeIndex)
        advancer.reset()
        DiagnosticsLogger.shared.log("prompt_position_adjusted", metadata: ["segment": "\(safeIndex)"])
    }

    private func countdownOverlay(_ value: Int) -> some View {
        ZStack {
            Color.black.opacity(0.25).ignoresSafeArea()
            VStack(spacing: 8) {
                Text("\(value)")
                    .font(.system(size: 112, weight: .bold, design: .rounded))
                Text("看向镜头")
                    .font(.caption.weight(.bold))
                    .tracking(5)
                    .foregroundStyle(Color.echoLime)
            }
            .foregroundStyle(.white)
        }
        .transition(.opacity)
        .accessibilityLabel("\(value) 秒后开始录制")
    }

    private func permissionOverlay(_ message: String) -> some View {
        VStack(spacing: 18) {
            Image(systemName: "camera.fill")
                .font(.system(size: 34))
                .foregroundStyle(Color.echoLime)
            Text("需要摄像头与麦克风")
                .font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Color.echoMuted)
                .multilineTextAlignment(.center)
            Button("打开系统设置") {
                guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                openURL(url)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.echoLime)
            .foregroundStyle(Color.echoInk)
        }
        .padding(28)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26))
        .padding(24)
    }

    private func formatDuration(_ duration: TimeInterval) -> String {
        let total = Int(duration)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

private struct ScriptMapView: View {
    let segments: [PromptSegment]
    let currentIndex: Int
    let onSelect: (Int) -> Void

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List(segments) { segment in
                    Button {
                        onSelect(segment.id)
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Text(String(format: "%02d", segment.id + 1))
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundStyle(segment.id == currentIndex ? Color.echoLime : Color.secondary)
                            Text(segment.text)
                                .font(.subheadline)
                                .foregroundStyle(segment.id == currentIndex ? Color.primary : Color.secondary)
                        }
                        .padding(.vertical, 5)
                    }
                    .id(segment.id)
                }
                .onAppear { proxy.scrollTo(currentIndex, anchor: .center) }
            }
            .navigationTitle("定位稿件")
            .navigationBarTitleDisplayMode(.inline)
        }
        .preferredColorScheme(.dark)
    }
}

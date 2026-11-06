import AVFoundation
import Photos
import SwiftUI
import UIKit

struct RecordedClip: Identifiable, Equatable {
    let id = UUID()
    let url: URL
}

enum CameraState: Equatable {
    case idle
    case requestingPermission
    case ready
    case denied
    case failed(String)

    var message: String? {
        switch self {
        case .denied:
            return "请在系统设置中允许摄像头和麦克风权限。"
        case let .failed(message):
            return message
        default:
            return nil
        }
    }
}

enum RecordingPhase: Equatable {
    case idle
    case preparing
    case recording
    case stopping
    case reviewing
    case saving
    case failed(String)

    var locksControls: Bool {
        switch self {
        case .preparing, .recording, .stopping, .saving: return true
        default: return false
        }
    }
}

final class CameraService: NSObject, ObservableObject {
    let session = AVCaptureSession()

    @Published private(set) var state: CameraState = .idle
    @Published private(set) var recordingPhase: RecordingPhase = .idle
    @Published private(set) var isSessionRunning = false
    @Published private(set) var recordingDuration: TimeInterval = 0
    @Published var recordedClip: RecordedClip?
    @Published private(set) var saveMessage: String?
    @Published private(set) var noticeMessage: String?

    private let sessionQueue = DispatchQueue(label: "com.bryceyuuu.echo.camera.session")
    private let movieOutput = AVCaptureMovieFileOutput()
    private var currentVideoInput: AVCaptureDeviceInput?
    private var recordingTimer: Timer?
    private var configured = false
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private let minimumFreeBytes: Int64 = 500 * 1_024 * 1_024

    var isRecording: Bool {
        recordingPhase == .recording || recordingPhase == .stopping
    }

    var canStartRecording: Bool {
        state == .ready && (recordingPhase == .idle || isFailurePhase)
    }

    var cameraPosition: AVCaptureDevice.Position {
        currentVideoInput?.device.position ?? .front
    }

    override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAudioInterruption),
            name: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance()
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAudioRouteChange),
            name: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance()
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleMediaServicesReset),
            name: AVAudioSession.mediaServicesWereResetNotification,
            object: AVAudioSession.sharedInstance()
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAppDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @MainActor
    func prepare() async {
        cleanupAbandonedRecordings()
        guard state == .idle || state == .denied else {
            if state == .ready { startSession() }
            return
        }

        state = .requestingPermission
        let cameraAllowed = await requestAccess(for: .video)
        let microphoneAllowed = await requestAccess(for: .audio)
        guard cameraAllowed, microphoneAllowed else {
            state = .denied
            return
        }

        do {
            try configureAudioSession()
            try await configureCaptureSession()
            state = .ready
            startSession()
            DiagnosticsLogger.shared.log("camera_ready")
        } catch {
            state = .failed(error.localizedDescription)
            DiagnosticsLogger.shared.log("camera_configuration_failed", metadata: ["reason": error.localizedDescription])
        }
    }

    func startSession() {
        guard configured else { return }
        sessionQueue.async { [weak self] in
            guard let self, !self.session.isRunning else { return }
            self.session.startRunning()
            DispatchQueue.main.async { self.isSessionRunning = true }
        }
    }

    func stopSession() {
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning, !self.movieOutput.isRecording else { return }
            self.session.stopRunning()
            DispatchQueue.main.async { self.isSessionRunning = false }
        }
    }

    func switchCamera() {
        guard configured, !recordingPhase.locksControls else { return }
        sessionQueue.async { [weak self] in
            guard let self, let currentInput = self.currentVideoInput else { return }
            let nextPosition: AVCaptureDevice.Position = currentInput.device.position == .front ? .back : .front
            guard
                let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: nextPosition),
                let nextInput = try? AVCaptureDeviceInput(device: device)
            else { return }

            self.session.beginConfiguration()
            self.session.removeInput(currentInput)
            if self.session.canAddInput(nextInput) {
                self.session.addInput(nextInput)
                self.currentVideoInput = nextInput
            } else {
                self.session.addInput(currentInput)
            }
            self.session.commitConfiguration()
            DispatchQueue.main.async {
                self.objectWillChange.send()
                DiagnosticsLogger.shared.log("camera_switched", metadata: ["position": nextPosition == .front ? "front" : "back"])
            }
        }
    }

    func focus(at devicePoint: CGPoint) {
        sessionQueue.async { [weak self] in
            guard let device = self?.currentVideoInput?.device else { return }
            do {
                try device.lockForConfiguration()
                if device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.continuousAutoFocus) {
                    device.focusPointOfInterest = devicePoint
                    device.focusMode = .continuousAutoFocus
                }
                if device.isExposurePointOfInterestSupported, device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposurePointOfInterest = devicePoint
                    device.exposureMode = .continuousAutoExposure
                }
                device.unlockForConfiguration()
                DiagnosticsLogger.shared.log("camera_focus_changed")
            } catch {
                DiagnosticsLogger.shared.log("camera_focus_failed")
            }
        }
    }

    func startRecording() {
        guard canStartRecording else { return }
        guard hasSufficientStorage else {
            let message = "可用存储空间不足 500 MB，请清理空间后重试。"
            recordingPhase = .failed(message)
            noticeMessage = message
            DiagnosticsLogger.shared.log("recording_blocked_low_storage")
            return
        }

        recordingPhase = .preparing
        saveMessage = nil
        noticeMessage = nil
        recordedClip = nil
        recordingDuration = 0

        let directory = recordingsDirectory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("echo-\(UUID().uuidString).mov")

        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.session.isRunning {
                self.session.startRunning()
            }
            if let connection = self.movieOutput.connection(with: .video), connection.isVideoOrientationSupported {
                connection.videoOrientation = .portrait
            }
            self.movieOutput.startRecording(to: url, recordingDelegate: self)
            DispatchQueue.main.async {
                self.isSessionRunning = true
                self.recordingPhase = .recording
                self.startRecordingTimer()
                DiagnosticsLogger.shared.log("recording_started")
            }
        }
    }

    func stopRecording(reason: String? = nil) {
        guard recordingPhase == .recording else { return }
        recordingPhase = .stopping
        if let reason {
            noticeMessage = reason
            DiagnosticsLogger.shared.log("recording_interrupted", metadata: ["reason": reason])
        } else {
            DiagnosticsLogger.shared.log("recording_stopping")
        }
        sessionQueue.async { [weak self] in
            guard let self, self.movieOutput.isRecording else {
                DispatchQueue.main.async {
                    self?.recordingPhase = .idle
                    self?.endBackgroundCompletionTask()
                }
                return
            }
            self.movieOutput.stopRecording()
        }
    }

    @MainActor
    func saveToPhotos(_ clip: RecordedClip) async -> Bool {
        guard recordingPhase == .reviewing else { return false }
        recordingPhase = .saving
        saveMessage = nil
        let status = await requestPhotoAccess()
        guard status == .authorized || status == .limited else {
            recordingPhase = .reviewing
            saveMessage = "请在系统设置中允许回声添加照片。"
            return false
        }

        do {
            try await withCheckedThrowingContinuation { continuation in
                PHPhotoLibrary.shared().performChanges {
                    PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: clip.url)
                } completionHandler: { success, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else if success {
                        continuation.resume(returning: ())
                    } else {
                        continuation.resume(throwing: CameraError.photoSaveFailed)
                    }
                }
            }
            saveMessage = "视频已保存到系统相册"
            try? FileManager.default.removeItem(at: clip.url)
            recordedClip = nil
            recordingPhase = .idle
            DiagnosticsLogger.shared.log("video_saved_to_photos")
            return true
        } catch {
            recordingPhase = .reviewing
            saveMessage = "保存失败：\(error.localizedDescription)"
            DiagnosticsLogger.shared.log("video_save_failed", metadata: ["reason": error.localizedDescription])
            return false
        }
    }

    @MainActor
    func discard(_ clip: RecordedClip) {
        try? FileManager.default.removeItem(at: clip.url)
        if recordedClip == clip { recordedClip = nil }
        recordingPhase = .idle
        saveMessage = nil
        DiagnosticsLogger.shared.log("recording_discarded")
    }

    func dismissNotice() {
        noticeMessage = nil
        if isFailurePhase { recordingPhase = .idle }
    }

    private var isFailurePhase: Bool {
        if case .failed = recordingPhase { return true }
        return false
    }

    private var recordingsDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("EchoRecordings", isDirectory: true)
    }

    private var hasSufficientStorage: Bool {
        let values = try? FileManager.default.temporaryDirectory.resourceValues(
            forKeys: [.volumeAvailableCapacityForImportantUsageKey]
        )
        guard let capacity = values?.volumeAvailableCapacityForImportantUsage else { return true }
        return capacity >= minimumFreeBytes
    }

    private func configureCaptureSession() async throws {
        try await withCheckedThrowingContinuation { continuation in
            sessionQueue.async { [weak self] in
                guard let self else {
                    continuation.resume(throwing: CameraError.configurationFailed)
                    return
                }
                guard !self.configured else {
                    continuation.resume(returning: ())
                    return
                }

                do {
                    self.session.beginConfiguration()
                    self.session.sessionPreset = .high
                    self.session.automaticallyConfiguresApplicationAudioSession = false

                    guard let videoDevice = AVCaptureDevice.default(
                        .builtInWideAngleCamera,
                        for: .video,
                        position: .front
                    ) else { throw CameraError.cameraUnavailable }

                    let videoInput = try AVCaptureDeviceInput(device: videoDevice)
                    guard self.session.canAddInput(videoInput) else { throw CameraError.configurationFailed }
                    self.session.addInput(videoInput)
                    self.currentVideoInput = videoInput

                    guard let audioDevice = AVCaptureDevice.default(for: .audio) else {
                        throw CameraError.microphoneUnavailable
                    }
                    let audioInput = try AVCaptureDeviceInput(device: audioDevice)
                    guard self.session.canAddInput(audioInput) else { throw CameraError.configurationFailed }
                    self.session.addInput(audioInput)

                    guard self.session.canAddOutput(self.movieOutput) else {
                        throw CameraError.configurationFailed
                    }
                    self.session.addOutput(self.movieOutput)
                    self.movieOutput.movieFragmentInterval = CMTime(seconds: 2, preferredTimescale: 600)
                    self.session.commitConfiguration()
                    self.configured = true
                    continuation.resume(returning: ())
                } catch {
                    self.session.commitConfiguration()
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func configureAudioSession() throws {
        let audioSession = AVAudioSession.sharedInstance()
        try audioSession.setCategory(
            .playAndRecord,
            mode: .videoRecording,
            options: [.defaultToSpeaker, .allowBluetooth]
        )
        try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
    }

    private func requestAccess(for mediaType: AVMediaType) async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: mediaType) {
        case .authorized:
            return true
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                AVCaptureDevice.requestAccess(for: mediaType) { allowed in
                    continuation.resume(returning: allowed)
                }
            }
        default:
            return false
        }
    }

    private func requestPhotoAccess() async -> PHAuthorizationStatus {
        await withCheckedContinuation { continuation in
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
                continuation.resume(returning: status)
            }
        }
    }

    private func startRecordingTimer() {
        recordingTimer?.invalidate()
        recordingTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.recordingDuration = self.movieOutput.recordedDuration.seconds
        }
    }

    private func stopRecordingTimer() {
        recordingTimer?.invalidate()
        recordingTimer = nil
    }

    private func cleanupAbandonedRecordings() {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: recordingsDirectory,
            includingPropertiesForKeys: [.contentModificationDateKey]
        ) else { return }
        let cutoff = Date().addingTimeInterval(-86_400)
        for file in files {
            let modifiedAt = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            if modifiedAt.map({ $0 < cutoff }) ?? true {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    @objc private func handleAudioInterruption(_ notification: Notification) {
        guard
            let rawValue = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
            let type = AVAudioSession.InterruptionType(rawValue: rawValue)
        else { return }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            switch type {
            case .began:
                if self.recordingPhase == .recording {
                    self.stopRecording(reason: "系统音频被中断，已安全结束本段录像。")
                }
            case .ended:
                try? self.configureAudioSession()
                if self.configured { self.startSession() }
            @unknown default:
                break
            }
        }
    }

    @objc private func handleAudioRouteChange(_ notification: Notification) {
        guard
            let rawValue = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
            let reason = AVAudioSession.RouteChangeReason(rawValue: rawValue)
        else { return }
        DiagnosticsLogger.shared.log("audio_route_changed", metadata: ["reason": "\(reason.rawValue)"])
    }

    @objc private func handleMediaServicesReset(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.recordingPhase == .recording {
                self.stopRecording(reason: "系统媒体服务已重启，当前录像已安全结束。")
            }
            self.state = .failed("系统媒体服务已重启，请返回稿件库后重新进入拍摄。")
            DiagnosticsLogger.shared.log("media_services_reset")
        }
    }

    @objc private func handleAppDidEnterBackground(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.recordingPhase == .recording else { return }
            self.beginBackgroundCompletionTask()
            self.stopRecording(reason: "App 进入后台，已安全结束并保留当前录像。")
        }
    }

    private func beginBackgroundCompletionTask() {
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "FinishEchoRecording") { [weak self] in
            self?.endBackgroundCompletionTask()
        }
    }

    private func endBackgroundCompletionTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}

extension CameraService: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(
        _ output: AVCaptureFileOutput,
        didFinishRecordingTo outputFileURL: URL,
        from connections: [AVCaptureConnection],
        error: Error?
    ) {
        let successfullyFinished = error == nil
            || ((error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool == true)

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.stopRecordingTimer()
            self.endBackgroundCompletionTask()
            if successfullyFinished {
                self.recordingPhase = .reviewing
                self.recordedClip = RecordedClip(url: outputFileURL)
                DiagnosticsLogger.shared.log(
                    "recording_finished",
                    metadata: ["duration_seconds": "\(Int(self.recordingDuration))"]
                )
            } else {
                let message = error?.localizedDescription ?? "视频录制失败，请重试。"
                self.recordingPhase = .failed(message)
                self.noticeMessage = message
                try? FileManager.default.removeItem(at: outputFileURL)
                DiagnosticsLogger.shared.log("recording_failed", metadata: ["reason": message])
            }
        }
    }
}

private enum CameraError: LocalizedError {
    case cameraUnavailable
    case microphoneUnavailable
    case configurationFailed
    case photoSaveFailed

    var errorDescription: String? {
        switch self {
        case .cameraUnavailable: return "当前设备没有可用摄像头。"
        case .microphoneUnavailable: return "当前设备没有可用麦克风。"
        case .configurationFailed: return "无法启动摄像头，请重新打开 App。"
        case .photoSaveFailed: return "系统相册未能保存视频。"
        }
    }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    let onFocus: (CGPoint) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onFocus: onFocus)
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.focus(_:)))
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {
        uiView.previewLayer.session = session
        context.coordinator.onFocus = onFocus
    }

    final class Coordinator: NSObject {
        var onFocus: (CGPoint) -> Void

        init(onFocus: @escaping (CGPoint) -> Void) {
            self.onFocus = onFocus
        }

        @objc func focus(_ recognizer: UITapGestureRecognizer) {
            guard let view = recognizer.view as? PreviewView else { return }
            let layerPoint = recognizer.location(in: view)
            let devicePoint = view.previewLayer.captureDevicePointConverted(fromLayerPoint: layerPoint)
            view.showFocusIndicator(at: layerPoint)
            onFocus(devicePoint)
        }
    }
}

final class PreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

    func showFocusIndicator(at point: CGPoint) {
        let indicator = UIView(frame: CGRect(x: 0, y: 0, width: 68, height: 68))
        indicator.center = point
        indicator.layer.borderWidth = 1.5
        indicator.layer.borderColor = UIColor(red: 0.875, green: 1, blue: 0.435, alpha: 1).cgColor
        indicator.layer.cornerRadius = 10
        indicator.alpha = 0
        addSubview(indicator)

        indicator.transform = CGAffineTransform(scaleX: 1.25, y: 1.25)
        UIView.animate(withDuration: 0.18, animations: {
            indicator.alpha = 1
            indicator.transform = .identity
        }) { _ in
            UIView.animate(withDuration: 0.28, delay: 0.55, options: [], animations: {
                indicator.alpha = 0
            }) { _ in
                indicator.removeFromSuperview()
            }
        }
    }
}

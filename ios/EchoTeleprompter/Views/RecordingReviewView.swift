import AVKit
import SwiftUI

struct RecordingReviewView: View {
    @Environment(\.dismiss) private var dismiss
    let clip: RecordedClip
    @ObservedObject var camera: CameraService

    @State private var player: AVPlayer
    @State private var isSaving = false
    @State private var showDiscardConfirmation = false

    init(clip: RecordedClip, camera: CameraService) {
        self.clip = clip
        self.camera = camera
        _player = State(initialValue: AVPlayer(url: clip.url))
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                VStack(spacing: 20) {
                    VideoPlayer(player: player)
                        .clipShape(RoundedRectangle(cornerRadius: 20))
                        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.1)))

                    VStack(spacing: 8) {
                        Label("画面中不包含提词文字", systemImage: "checkmark.shield.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.echoLime)
                        Text(camera.saveMessage ?? "确认后保存到系统相册，也可以删除并重新拍摄。")
                            .font(.caption)
                            .foregroundStyle(Color.echoMuted)
                            .multilineTextAlignment(.center)
                    }

                    HStack(spacing: 12) {
                        Button(role: .destructive) {
                            showDiscardConfirmation = true
                        } label: {
                            Label("删除重拍", systemImage: "trash")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.bordered)

                        Button {
                            save()
                        } label: {
                            Group {
                                if isSaving {
                                    ProgressView().tint(Color.echoInk)
                                } else {
                                    Label("保存到相册", systemImage: "square.and.arrow.down")
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color.echoLime)
                        .foregroundStyle(Color.echoInk)
                        .disabled(isSaving)
                    }
                }
                .padding(18)
            }
            .navigationTitle("检查成片")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { player.play() }
            .onDisappear { player.pause() }
            .alert("删除这段视频？", isPresented: $showDiscardConfirmation) {
                Button("取消", role: .cancel) {}
                Button("删除", role: .destructive) {
                    player.pause()
                    camera.discard(clip)
                    dismiss()
                }
            } message: {
                Text("这段视频尚未保存到相册，删除后无法恢复。")
            }
        }
        .preferredColorScheme(.dark)
    }

    private func save() {
        isSaving = true
        player.pause()
        Task { @MainActor in
            let success = await camera.saveToPhotos(clip)
            isSaving = false
            if success { dismiss() }
        }
    }
}

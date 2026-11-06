import SwiftUI

extension Color {
    static let echoInk = Color(red: 0.075, green: 0.082, blue: 0.067)
    static let echoPanel = Color(red: 0.115, green: 0.125, blue: 0.102)
    static let echoLime = Color(red: 0.875, green: 1.0, blue: 0.435)
    static let echoMuted = Color.white.opacity(0.48)
}

struct OfflineBadge: View {
    var body: some View {
        Label("完全本地", systemImage: "lock.shield.fill")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(Color.echoLime)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(Color.echoLime.opacity(0.1), in: Capsule())
            .accessibilityLabel("完全本地运行")
    }
}

struct EchoLogo: View {
    var size: CGFloat = 42

    var body: some View {
        HStack(alignment: .bottom, spacing: size * 0.09) {
            Capsule().frame(width: size * 0.08, height: size * 0.22)
            Capsule().frame(width: size * 0.08, height: size * 0.42)
            Capsule().frame(width: size * 0.08, height: size * 0.3)
        }
        .foregroundStyle(Color.echoLime)
        .frame(width: size, height: size)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: size * 0.3))
        .accessibilityHidden(true)
    }
}


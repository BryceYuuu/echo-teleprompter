import Foundation
import Observation

enum FollowMode: String, CaseIterable, Identifiable {
    case voice
    case timed
    case manual

    var id: String { rawValue }

    var title: String {
        switch self {
        case .voice: return "AI 语音跟随"
        case .timed: return "匀速滚动"
        case .manual: return "手动翻页"
        }
    }

    var systemImage: String {
        switch self {
        case .voice: return "waveform.badge.microphone"
        case .timed: return "gauge.with.dots.needle.33percent"
        case .manual: return "hand.tap"
        }
    }
}

enum SpeechLanguage: String, CaseIterable, Identifiable {
    case mandarin = "zh-CN"
    case traditional = "zh-TW"
    case english = "en-US"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mandarin: return "普通话（简体）"
        case .traditional: return "國語（繁體）"
        case .english: return "English"
        }
    }

    static var deviceDefault: SpeechLanguage {
        let preferred = Locale.preferredLanguages.first?.lowercased() ?? ""
        if preferred.hasPrefix("en") { return .english }
        if preferred.hasPrefix("zh-hant") || preferred.hasPrefix("zh-tw") || preferred.hasPrefix("zh-hk") {
            return .traditional
        }
        return .mandarin
    }
}

@Observable
final class AppSettings {
    private enum Key {
        static let fontSize = "prompt.fontSize"
        static let overlayOpacity = "prompt.overlayOpacity"
        static let lineSpacing = "prompt.lineSpacing"
        static let verticalOffset = "prompt.verticalOffset"
        static let mirrored = "prompt.mirrored"
        static let aiFollow = "prompt.aiFollow"
        static let followMode = "prompt.followMode"
        static let scrollSpeed = "prompt.scrollSpeed"
        static let speechLanguage = "prompt.speechLanguage"
    }

    static let scrollSpeedRange: ClosedRange<Double> = 100...400

    var fontSize: Double {
        didSet { defaults.set(fontSize, forKey: Key.fontSize) }
    }
    var overlayOpacity: Double {
        didSet { defaults.set(overlayOpacity, forKey: Key.overlayOpacity) }
    }
    var lineSpacing: Double {
        didSet { defaults.set(lineSpacing, forKey: Key.lineSpacing) }
    }
    var verticalOffset: Double {
        didSet { defaults.set(verticalOffset, forKey: Key.verticalOffset) }
    }
    var isMirrored: Bool {
        didSet { defaults.set(isMirrored, forKey: Key.mirrored) }
    }
    var followMode: FollowMode {
        didSet { defaults.set(followMode.rawValue, forKey: Key.followMode) }
    }
    /// 匀速滚动的速度，单位为每分钟字数（英文按字母数折算）。
    var scrollSpeed: Double {
        didSet { defaults.set(scrollSpeed, forKey: Key.scrollSpeed) }
    }
    var speechLanguage: SpeechLanguage {
        didSet { defaults.set(speechLanguage.rawValue, forKey: Key.speechLanguage) }
    }

    var isAIFollowEnabled: Bool { followMode == .voice }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        fontSize = defaults.object(forKey: Key.fontSize) as? Double ?? 34
        overlayOpacity = defaults.object(forKey: Key.overlayOpacity) as? Double ?? 0.58
        lineSpacing = defaults.object(forKey: Key.lineSpacing) as? Double ?? 12
        verticalOffset = defaults.object(forKey: Key.verticalOffset) as? Double ?? -40
        isMirrored = defaults.object(forKey: Key.mirrored) as? Bool ?? false
        if let raw = defaults.string(forKey: Key.followMode), let mode = FollowMode(rawValue: raw) {
            followMode = mode
        } else if defaults.object(forKey: Key.aiFollow) as? Bool == false {
            followMode = .manual
        } else {
            followMode = .voice
        }
        scrollSpeed = defaults.object(forKey: Key.scrollSpeed) as? Double ?? 220
        speechLanguage = defaults.string(forKey: Key.speechLanguage).flatMap(SpeechLanguage.init(rawValue:))
            ?? .deviceDefault
    }

    func reset() {
        fontSize = 34
        overlayOpacity = 0.58
        lineSpacing = 12
        verticalOffset = -40
        isMirrored = false
        followMode = .voice
        scrollSpeed = 220
        speechLanguage = .deviceDefault
    }
}

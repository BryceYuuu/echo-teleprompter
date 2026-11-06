import Foundation

/// 匀速滚动：按设定语速累计“已读字数”，读完当前分段后前进一段。
struct TimedAdvancer {
    private(set) var progress: Double = 0

    /// 推进 `elapsed` 秒；返回 true 表示当前分段已读完，应前进到下一段。
    mutating func tick(elapsed: TimeInterval, charactersPerMinute: Double, segmentText: String) -> Bool {
        guard elapsed > 0, charactersPerMinute > 0 else { return false }
        progress += charactersPerMinute / 60 * elapsed
        guard progress >= Self.readingWeight(of: segmentText) else { return false }
        progress = 0
        return true
    }

    mutating func reset() {
        progress = 0
    }

    /// 中文按字计；英文按字母数 / 2.5 折算，使同一速度下中英文朗读节奏接近。
    static func readingWeight(of text: String) -> Double {
        var weight = 0.0
        for character in text where !character.isWhitespace && !character.isPunctuation {
            weight += character.isASCII ? 0.4 : 1
        }
        return max(2, weight)
    }
}

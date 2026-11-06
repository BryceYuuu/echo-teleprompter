import XCTest
@testable import EchoTeleprompter

final class TextMatcherTests: XCTestCase {
    private let script = """
    大家好，今天想和你分享一个创作的小发现。
    好的表达并不来自完美的准备，而是来自真实的情绪。
    慢一点，呼吸一下，把镜头当作认真倾听的朋友。
    现在，专注于你真正想说的话。
    """

    func testExactSpeechAdvancesToMatchingSegment() {
        let matcher = TextMatcher(script: script)

        let result = matcher.locate(transcript: "好的表达并不来自完美的准备而是来自真实的情绪")

        XCTAssertNotNil(result)
        let matchedText = result.map { matcher.segments[$0.segmentIndex].text }
        XCTAssertTrue(matchedText?.contains("真实的情绪") == true)
        XCTAssertGreaterThanOrEqual(result?.score ?? 0, 0.55)
    }

    func testUnrelatedSpeechDoesNotMovePrompt() {
        let matcher = TextMatcher(script: script)

        let result = matcher.locate(transcript: "明天我们一起去公园散步吃饭")

        XCTAssertNil(result)
        XCTAssertEqual(matcher.currentTokenIndex, 0)
    }

    func testManualAnchorLetsRecognitionResumeLater() {
        let matcher = TextMatcher(script: script)
        let manualIndex = matcher.segments.firstIndex { $0.text.contains("慢一点") } ?? 0
        matcher.move(toSegment: manualIndex)

        let result = matcher.locate(transcript: "慢一点呼吸一下把镜头当作认真倾听的朋友")

        let matchedText = result.map { matcher.segments[$0.segmentIndex].text }
        XCTAssertTrue(matchedText?.contains("朋友") == true)
    }

    func testMatcherNeverJumpsBackward() {
        let matcher = TextMatcher(script: script)
        let manualIndex = matcher.segments.firstIndex { $0.text.contains("慢一点") } ?? 0
        matcher.move(toSegment: manualIndex)
        let startingToken = matcher.currentTokenIndex

        _ = matcher.locate(transcript: "大家好今天想和你分享一个创作的小发现")

        XCTAssertGreaterThanOrEqual(matcher.currentTokenIndex, startingToken)
    }

    func testRepeatedMissesEnterRecoveryMode() {
        let matcher = TextMatcher(script: script)

        for _ in 0..<4 {
            _ = matcher.locate(transcript: "明天我们一起去公园散步吃饭")
        }

        XCTAssertEqual(matcher.trackingState, .recovering)
        XCTAssertEqual(matcher.consecutiveMisses, 4)
    }

    func testLargeJumpRequiresTwoConfirmations() {
        let longScript = [
            "第一段介绍清晨出发时看到的城市街道。",
            "第二段讨论如何准备一次重要的公开分享。",
            "第三段记录雨天在咖啡店里发生的小故事。",
            "第四段解释为什么真实表达比完美台词更重要。",
            "第五段谈论创作者如何面对镜头保持自然。",
            "第六段分享长期练习带来的细微变化。",
            "第七段提醒大家在说话之前先慢慢呼吸。",
            "最后一段请专注于真正想说的话然后自然结束。",
        ].joined(separator: "\n")
        let matcher = TextMatcher(script: longScript)
        let transcript = "最后一段请专注于真正想说的话然后自然结束"

        for _ in 0..<4 {
            _ = matcher.locate(transcript: "临时发挥的内容暂时无法匹配原始稿件")
        }

        let firstResult = matcher.locate(transcript: transcript)
        let secondResult = matcher.locate(transcript: transcript)

        XCTAssertNil(firstResult)
        XCTAssertNotNil(secondResult)
        XCTAssertEqual(matcher.trackingState, .following)
    }

    func testDisplaySegmentsStayReadable() {
        let matcher = TextMatcher(
            script: "这是一段特别长的中文口播稿件，它需要在合适的标点附近分段，避免用户在手机屏幕上一次阅读太多内容。"
        )

        XCTAssertTrue(matcher.segments.allSatisfy { $0.text.count <= 28 })
        XCTAssertGreaterThan(matcher.segments.count, 1)
    }

    func testEnglishScriptSegmentsAtWordBoundaries() {
        let matcher = TextMatcher(
            script: "Today I want to share a small discovery that changed how I think about creative work and honest expression on camera."
        )

        XCTAssertGreaterThan(matcher.segments.count, 1)
        XCTAssertTrue(matcher.segments.allSatisfy { !$0.text.hasPrefix("-") && $0.text.count <= 80 })
        XCTAssertTrue(TextMatcher.isMostlyLatin(matcher.segments[0].text))
    }

    func testEnglishSpeechAdvancesToMatchingSegment() {
        let matcher = TextMatcher(script: """
        Good morning everyone and welcome to the show.
        Today we are talking about how to speak naturally on camera.
        Thanks for watching and see you next time.
        """)

        let result = matcher.locate(transcript: "today we are talking about how to speak naturally")

        let matchedText = result.map { matcher.segments[$0.segmentIndex].text }
        XCTAssertTrue(matchedText?.contains("naturally") == true)
    }
}

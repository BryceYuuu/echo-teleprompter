import XCTest
@testable import EchoTeleprompter

final class FollowModeTests: XCTestCase {
    func testTimedAdvancerFinishesSegmentAtConfiguredSpeed() {
        var advancer = TimedAdvancer()
        let segment = "一二三四五六七八九十" // 10 字
        var ticks = 0
        // 每分钟 300 字 = 每秒 5 字，10 字约 2 秒，即 20 个 0.1 秒刻度。
        while !advancer.tick(elapsed: 0.1, charactersPerMinute: 300, segmentText: segment) {
            ticks += 1
            XCTAssertLessThan(ticks, 100)
        }
        XCTAssertEqual(ticks + 1, 20, accuracy: 1)
        XCTAssertEqual(advancer.progress, 0)
    }

    func testTimedAdvancerIgnoresPunctuationAndWeighsLatinLetters() {
        XCTAssertEqual(TimedAdvancer.readingWeight(of: "你好，世界！"), 4)
        XCTAssertEqual(TimedAdvancer.readingWeight(of: "hello world"), 4, accuracy: 0.001)
    }

    func testTimedAdvancerResetClearsProgress() {
        var advancer = TimedAdvancer()
        _ = advancer.tick(elapsed: 1, charactersPerMinute: 120, segmentText: "这是一段比较长的测试文字")
        XCTAssertGreaterThan(advancer.progress, 0)
        advancer.reset()
        XCTAssertEqual(advancer.progress, 0)
    }

    func testLegacyAIFollowFlagMigratesToManualMode() throws {
        let suiteName = "FollowModeTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(false, forKey: "prompt.aiFollow")

        let settings = AppSettings(defaults: defaults)

        XCTAssertEqual(settings.followMode, .manual)
        XCTAssertFalse(settings.isAIFollowEnabled)
    }

    func testFollowModeAndSpeedPersist() throws {
        let suiteName = "FollowModeTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        settings.followMode = .timed
        settings.scrollSpeed = 260
        settings.speechLanguage = .english

        let reloaded = AppSettings(defaults: defaults)
        XCTAssertEqual(reloaded.followMode, .timed)
        XCTAssertEqual(reloaded.scrollSpeed, 260)
        XCTAssertEqual(reloaded.speechLanguage, .english)
    }
}

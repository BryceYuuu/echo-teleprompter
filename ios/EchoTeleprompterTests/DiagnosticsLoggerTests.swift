import XCTest
@testable import EchoTeleprompter

final class DiagnosticsLoggerTests: XCTestCase {
    func testExportCreatesLocalReportWithoutTranscriptContent() throws {
        DiagnosticsLogger.shared.clear()
        DiagnosticsLogger.shared.log(
            "prompt_match",
            metadata: ["score": "0.82", "segment": "4"]
        )

        let url = try XCTUnwrap(DiagnosticsLogger.shared.makeExportCopy())
        let report = try String(contentsOf: url, encoding: .utf8)

        XCTAssertTrue(report.contains("prompt_match"))
        XCTAssertTrue(report.contains("0.82"))
        XCTAssertFalse(report.contains("transcript"))
    }

    func testRecordingPhaseLocksDestructiveControls() {
        XCTAssertTrue(RecordingPhase.preparing.locksControls)
        XCTAssertTrue(RecordingPhase.recording.locksControls)
        XCTAssertTrue(RecordingPhase.stopping.locksControls)
        XCTAssertFalse(RecordingPhase.idle.locksControls)
        XCTAssertFalse(RecordingPhase.reviewing.locksControls)
    }
}

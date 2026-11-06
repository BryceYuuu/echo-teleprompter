import Combine
import Foundation

@MainActor
final class ScrollController: ObservableObject {
    @Published private(set) var currentSegmentIndex = 0
    @Published private(set) var lastMatchScore = 0.0
    @Published private(set) var trackingState: TextTrackingState = .idle
    private var segmentCount = 0

    func configure(segmentCount: Int) {
        self.segmentCount = segmentCount
        currentSegmentIndex = min(currentSegmentIndex, max(0, segmentCount - 1))
    }

    func apply(_ match: TextMatch) {
        guard match.segmentIndex >= currentSegmentIndex else { return }
        currentSegmentIndex = min(match.segmentIndex, max(0, segmentCount - 1))
        lastMatchScore = match.score
        trackingState = .following
    }

    func updateTrackingState(_ state: TextTrackingState) {
        trackingState = state
    }

    func move(to index: Int) {
        currentSegmentIndex = min(max(0, index), max(0, segmentCount - 1))
        trackingState = .waiting
    }

    func move(by offset: Int) {
        move(to: currentSegmentIndex + offset)
    }

    func reset() {
        currentSegmentIndex = 0
        lastMatchScore = 0
        trackingState = .idle
    }
}

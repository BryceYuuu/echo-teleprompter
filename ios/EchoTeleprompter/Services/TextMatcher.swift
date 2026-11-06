import Foundation
import NaturalLanguage

struct PromptSegment: Identifiable, Equatable {
    let id: Int
    let text: String
    let tokenRange: Range<Int>
}

struct TextMatch: Equatable {
    let tokenIndex: Int
    let segmentIndex: Int
    let score: Double
}

enum TextTrackingState: Equatable {
    case idle
    case following
    case waiting
    case recovering
}

final class TextMatcher {
    private(set) var tokens: [String] = []
    private(set) var segments: [PromptSegment] = []
    private(set) var currentTokenIndex = 0
    private(set) var trackingState: TextTrackingState = .idle
    private(set) var consecutiveMisses = 0

    private let normalLookAhead = 40
    private let recoveryLookAhead = 140
    private var pendingJump: PendingJump?

    init(script: String) {
        prepare(script: script)
    }

    func prepare(script: String) {
        tokens = Self.tokenize(script)
        segments = Self.makeSegments(script)
        currentTokenIndex = 0
        consecutiveMisses = 0
        pendingJump = nil
        trackingState = .idle
    }

    func move(toSegment index: Int) {
        guard segments.indices.contains(index) else { return }
        currentTokenIndex = segments[index].tokenRange.lowerBound
        consecutiveMisses = 0
        pendingJump = nil
        trackingState = .waiting
    }

    func locate(transcript: String) -> TextMatch? {
        let normalizedCharacterCount = transcript.filter {
            !$0.isWhitespace && !$0.isPunctuation
        }.count
        guard normalizedCharacterCount >= 4 else {
            registerMiss()
            return nil
        }

        let probe = Array(Self.tokenize(transcript).suffix(8))
        guard !probe.isEmpty, !tokens.isEmpty else {
            registerMiss()
            return nil
        }

        let lookAhead = consecutiveMisses >= 4 ? recoveryLookAhead : normalLookAhead
        let searchEnd = min(tokens.count, currentTokenIndex + lookAhead)
        guard currentTokenIndex < searchEnd else {
            registerMiss()
            return nil
        }

        var bestScore = 0.0
        var bestEndIndex = currentTokenIndex

        for candidateStart in currentTokenIndex..<searchEnd {
            for lengthDelta in -1...2 {
                let length = max(1, probe.count + lengthDelta)
                let candidateEnd = min(tokens.count, candidateStart + length)
                guard candidateEnd > candidateStart else { continue }
                let candidate = Array(tokens[candidateStart..<candidateEnd])
                let score = Self.similarity(probe, candidate)
                if score > bestScore {
                    bestScore = score
                    bestEndIndex = candidateEnd - 1
                }
            }
        }

        let threshold = Self.dynamicThreshold(
            probeCount: probe.count,
            characterCount: normalizedCharacterCount,
            isRecovering: consecutiveMisses >= 4
        )
        guard bestScore >= threshold, bestEndIndex >= currentTokenIndex else {
            registerMiss()
            return nil
        }

        let segmentIndex = segmentIndexForToken(bestEndIndex)
        let currentSegment = segmentIndexForToken(currentTokenIndex)
        let isLargeJump = bestEndIndex - currentTokenIndex > 60 || segmentIndex - currentSegment > 2

        if isLargeJump {
            if var pendingJump, abs(pendingJump.tokenIndex - bestEndIndex) <= 5 {
                pendingJump.confirmations += 1
                pendingJump.score = max(pendingJump.score, bestScore)
                self.pendingJump = pendingJump
                guard pendingJump.confirmations >= 2 else {
                    trackingState = .recovering
                    return nil
                }
            } else {
                pendingJump = PendingJump(tokenIndex: bestEndIndex, score: bestScore, confirmations: 1)
                trackingState = .recovering
                return nil
            }
        }

        currentTokenIndex = bestEndIndex
        consecutiveMisses = 0
        pendingJump = nil
        trackingState = .following
        return TextMatch(tokenIndex: bestEndIndex, segmentIndex: segmentIndex, score: bestScore)
    }

    static func tokenize(_ text: String) -> [String] {
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        var result: [String] = []
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let token = String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !token.isEmpty, token.rangeOfCharacter(from: .alphanumerics) != nil {
                result.append(token.lowercased())
            }
            return true
        }
        return result
    }

    private func registerMiss() {
        consecutiveMisses += 1
        pendingJump = nil
        trackingState = consecutiveMisses >= 4 ? .recovering : .waiting
    }

    private func segmentIndexForToken(_ tokenIndex: Int) -> Int {
        segments.firstIndex { $0.tokenRange.contains(tokenIndex) }
            ?? max(0, segments.count - 1)
    }

    private static func makeSegments(_ text: String) -> [PromptSegment] {
        let chunks = displayChunks(text)
        var result: [PromptSegment] = []
        var tokenCursor = 0

        for chunk in chunks {
            let count = tokenize(chunk).count
            guard count > 0 else { continue }
            result.append(
                PromptSegment(
                    id: result.count,
                    text: chunk,
                    tokenRange: tokenCursor..<(tokenCursor + count)
                )
            )
            tokenCursor += count
        }

        if result.isEmpty, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            result.append(PromptSegment(id: 0, text: text, tokenRange: 0..<max(1, tokenize(text).count)))
        }
        return result
    }

    private static func displayChunks(_ text: String) -> [String] {
        let strongStops = CharacterSet(charactersIn: "。！？!?；;\n")
        let softStops = CharacterSet(charactersIn: "，、：,:“”")
        // 英文单词更长，按字母数分段时放宽长度，并且只在空格处硬断行。
        let isLatin = isMostlyLatin(text)
        let minimumForStrongStop = isLatin ? 18 : 8
        let minimumForSoftStop = isLatin ? 32 : 14
        let maximumLength = isLatin ? 64 : 28
        var chunks: [String] = []
        var buffer = ""

        func shouldBreak(after character: Character, count: Int) -> Bool {
            guard let scalar = character.unicodeScalars.first else { return false }
            if count >= minimumForStrongStop, strongStops.contains(scalar) { return true }
            if count >= minimumForSoftStop, softStops.contains(scalar) { return true }
            if isLatin { return count >= maximumLength && character == " " }
            return count >= maximumLength
        }

        func flush() {
            let value = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { chunks.append(value) }
            buffer = ""
        }

        for character in text {
            if character.isNewline {
                flush()
                continue
            }
            buffer.append(character)
            if shouldBreak(after: character, count: buffer.count) { flush() }
        }
        flush()
        return chunks
    }

    static func isMostlyLatin(_ text: String) -> Bool {
        var latin = 0
        var other = 0
        for character in text where character.isLetter {
            if character.isASCII { latin += 1 } else { other += 1 }
        }
        return latin > other * 2
    }

    private static func dynamicThreshold(
        probeCount: Int,
        characterCount: Int,
        isRecovering: Bool
    ) -> Double {
        let base: Double
        if characterCount < 7 || probeCount <= 2 {
            base = 0.7
        } else if probeCount <= 4 {
            base = 0.6
        } else {
            base = 0.52
        }
        return isRecovering ? min(0.74, base + 0.04) : base
    }

    private static func similarity(_ lhs: [String], _ rhs: [String]) -> Double {
        let lhsSet = Set(lhs)
        let rhsSet = Set(rhs)
        let unionCount = lhsSet.union(rhsSet).count
        let tokenOverlap = unionCount == 0 ? 0 : Double(lhsSet.intersection(rhsSet).count) / Double(unionCount)

        let lhsText = lhs.joined()
        let rhsText = rhs.joined()
        let characterOverlap = bigramOverlap(lhsText, rhsText)
        let orderedOverlap = Double(longestCommonSubsequence(lhs, rhs)) / Double(max(1, lhs.count))

        return characterOverlap * 0.5 + tokenOverlap * 0.3 + orderedOverlap * 0.2
    }

    private static func bigramOverlap(_ lhs: String, _ rhs: String) -> Double {
        func bigrams(_ value: String) -> Set<String> {
            let characters = Array(value)
            if characters.count < 2 { return Set([value]) }
            return Set((0..<(characters.count - 1)).map { String(characters[$0...($0 + 1)]) })
        }

        let left = bigrams(lhs)
        let right = bigrams(rhs)
        let unionCount = left.union(right).count
        guard unionCount > 0 else { return 0 }
        return Double(left.intersection(right).count) / Double(unionCount)
    }

    private static func longestCommonSubsequence(_ lhs: [String], _ rhs: [String]) -> Int {
        var table = Array(repeating: Array(repeating: 0, count: rhs.count + 1), count: lhs.count + 1)
        for leftIndex in 1...lhs.count {
            for rightIndex in 1...rhs.count {
                if lhs[leftIndex - 1] == rhs[rightIndex - 1] {
                    table[leftIndex][rightIndex] = table[leftIndex - 1][rightIndex - 1] + 1
                } else {
                    table[leftIndex][rightIndex] = max(
                        table[leftIndex - 1][rightIndex],
                        table[leftIndex][rightIndex - 1]
                    )
                }
            }
        }
        return table[lhs.count][rhs.count]
    }
}

private struct PendingJump {
    let tokenIndex: Int
    var score: Double
    var confirmations: Int
}

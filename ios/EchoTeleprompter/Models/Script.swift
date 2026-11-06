import Foundation
import SwiftData

@Model
final class Script: Identifiable {
    @Attribute(.unique) var id: UUID
    var title: String
    var content: String
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        title: String,
        content: String,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.title = title
        self.content = content
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    var characterCount: Int {
        content.filter { !$0.isWhitespace && !$0.isPunctuation }.count
    }

    var estimatedMinutes: Int {
        max(1, Int(ceil(Double(characterCount) / 220.0)))
    }

    static var sample: Script {
        Script(
            title: "让表达自然发生",
            content: """
            大家好，今天想和你分享一个让我重新理解创作的小发现。

            我们总以为，好的表达来自完美的准备。但真正打动人的，往往是你看着镜头时，那一刻真实的情绪。

            所以，不必急着把每一个字都说对。慢一点，呼吸一下，把镜头当作一个正在认真听你说话的朋友。

            当工具不再打断思路，表达就会自然发生。这也是我们设计这款提词器的原因：它听见你的声音，也跟得上你的节奏。

            现在，专注于你真正想说的话。剩下的，交给它。
            """
        )
    }
}

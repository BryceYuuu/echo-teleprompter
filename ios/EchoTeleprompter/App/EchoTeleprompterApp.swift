import SwiftData
import SwiftUI

@main
struct EchoTeleprompterApp: App {
    @State private var settings = AppSettings()

    private let modelContainer: ModelContainer = {
        do {
            let configuration = ModelConfiguration(isStoredInMemoryOnly: false)
            return try ModelContainer(for: Script.self, configurations: configuration)
        } catch {
            fatalError("无法初始化本地稿件数据库：\(error.localizedDescription)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            ScriptLibraryView()
                .environment(settings)
                .preferredColorScheme(.dark)
        }
        .modelContainer(modelContainer)
    }
}


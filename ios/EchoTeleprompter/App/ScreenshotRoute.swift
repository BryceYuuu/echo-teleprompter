import Foundation

/// 仅调试构建可用：CI 通过启动参数 `-EchoScreenshotRoute <route>` 直接打开指定页面截图，
/// 并用渐变背景代替摄像头（模拟器没有摄像头）。
enum ScreenshotRoute: String {
    case teleprompter
    case settings

    static let current: ScreenshotRoute? = {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "EchoScreenshotRoute").flatMap(ScreenshotRoute.init(rawValue:))
        #else
        return nil
        #endif
    }()
}

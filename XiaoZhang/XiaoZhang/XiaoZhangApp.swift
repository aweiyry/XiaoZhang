import SwiftUI
import SwiftData

@main
struct XiaoZhangApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .tint(Theme.green)
        }
        // 用 AppStore 的共享容器，快捷指令在后台记账时才能跟界面写到同一个库
        .modelContainer(AppStore.container)
    }
}

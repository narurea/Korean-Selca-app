import SwiftUI

@main
struct SelcaApp: App {
    init() {
        #if DEBUG
        // 画面のテストが、前のテストで残った設定に左右されないようにする。
        if CommandLine.arguments.contains("-resetSettings"), let id = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: id)
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .tint(Theme.accent)
                .preferredColorScheme(.light)
        }
    }
}

import SwiftUI

@main
struct SelcaApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .tint(Theme.accent)
                .preferredColorScheme(.light)
        }
    }
}

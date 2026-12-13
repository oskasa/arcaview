import SwiftUI

@main
struct ArcaViewApp: App {
    @StateObject private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(store)
                .preferredColorScheme(store.colorScheme)
        }
    }
}

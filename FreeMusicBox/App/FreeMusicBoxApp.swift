import SwiftUI

@main
struct FreeMusicBoxApp: App {
    init() {
        Task { @MainActor in
            PlayerManager.shared.configureSession()
            LibraryStore.shared.load()
            Api.warmUp()
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(PlayerManager.shared)
                .environmentObject(LibraryStore.shared)
                .preferredColorScheme(.dark)
        }
    }
}

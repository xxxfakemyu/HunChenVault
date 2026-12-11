import SwiftUI

@main
struct HunChenVaultApp: App {
    @StateObject private var store = VaultStore()
    @StateObject private var player = AudioEngine()
    @StateObject private var lan = LANServer()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(player)
                .environmentObject(lan)
                .preferredColorScheme(.dark)
                .tint(Palette.accent)
        }
    }
}
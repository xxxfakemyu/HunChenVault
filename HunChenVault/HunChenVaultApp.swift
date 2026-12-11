import SwiftUI

@main
struct HunChenVaultApp: App {
    @StateObject private var store = VaultStore()
    @StateObject private var player = AudioEngine()
    @StateObject private var lan = LANServer()
    @StateObject private var settings = UISettings()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(player)
                .environmentObject(lan)
                .environmentObject(settings)
                .preferredColorScheme(.dark)
                .tint(Palette.accent)
        }
    }
}
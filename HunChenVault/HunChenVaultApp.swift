import SwiftUI
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        // 后台下载下完时系统会把 App 拉起来，这里把收尾回调存住
        DownloadCenter.backgroundCompletion = completionHandler
    }
}

@main
struct HunChenVaultApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = VaultStore()
    @StateObject private var player = AudioEngine()
    @StateObject private var lan = LANServer()
    @StateObject private var settings = UISettings()
    @StateObject private var downloads = DownloadCenter()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(player)
                .environmentObject(lan)
                .environmentObject(settings)
                .environmentObject(downloads)
                .preferredColorScheme(.dark)
                .tint(Palette.accent)
        }
    }
}
import SwiftUI
import UIKit

@main
struct LettoreApp: App {
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var phase
    @State private var bgTask: UIBackgroundTaskIdentifier = .invalid

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .onAppear { UIApplication.shared.isIdleTimerDisabled = true }   // non interrompe i caricamenti
        }
        .onChange(of: phase) { p in
            // se l'app va in secondo piano durante un caricamento, chiede a iOS qualche minuto in piu'
            if p == .background, bgTask == .invalid {
                bgTask = UIApplication.shared.beginBackgroundTask(withName: "caricamento") {
                    UIApplication.shared.endBackgroundTask(bgTask); bgTask = .invalid
                }
            } else if p == .active, bgTask != .invalid {
                UIApplication.shared.endBackgroundTask(bgTask); bgTask = .invalid
            }
        }
    }
}

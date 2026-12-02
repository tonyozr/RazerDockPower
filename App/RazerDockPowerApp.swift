import SwiftUI

@main
struct RazerDockPowerApp: App {
    var body: some Scene {
        WindowGroup("Razer Dock Power") {
            ContentView()
                .frame(minWidth: 560, minHeight: 420)
        }
        .windowResizability(.contentSize)
    }
}

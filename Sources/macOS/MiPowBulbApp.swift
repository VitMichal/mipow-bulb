import SwiftUI

@main
struct MiPowBulbApp: App {
    @StateObject private var manager = BulbManager()

    var body: some Scene {
        WindowGroup("MiPow Bulb") {
            ContentView()
                .environmentObject(manager)
                .frame(minWidth: 640, minHeight: 460)
        }
        .windowResizability(.contentMinSize)
    }
}

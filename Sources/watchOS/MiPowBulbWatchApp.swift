import SwiftUI

@main
struct MiPowBulbWatchApp: App {
    @StateObject private var manager = BulbManager()
    @StateObject private var light = LightSettings()

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environmentObject(manager)
                .environmentObject(light)
        }
    }
}

struct WatchRootView: View {
    @EnvironmentObject private var manager: BulbManager

    var body: some View {
        NavigationStack {
            if manager.connectionState == .connected {
                WatchControlView()
            } else {
                WatchDeviceListView()
            }
        }
    }
}

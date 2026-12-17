import SwiftUI
import WatchKit

@main
struct MiPowBulbWatchApp: App {
    @StateObject private var manager = BulbManager()
    @StateObject private var light = LightSettings()

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environmentObject(manager)
                .environmentObject(light)
                .onAppear {
                    light.onFadeActiveChanged = { active in
                        if active { BackgroundRuntime.shared.start() } else { BackgroundRuntime.shared.stop() }
                    }
                }
        }
    }
}

/// watchOS suspends an app soon after the wrist goes down, which would freeze a 5-minute fade-out.
/// An extended runtime session (mindfulness type, up to 1 hour) keeps the app and its Bluetooth
/// connection running until the fade finishes.
@MainActor
final class BackgroundRuntime: NSObject, WKExtendedRuntimeSessionDelegate {
    static let shared = BackgroundRuntime()
    private var session: WKExtendedRuntimeSession?

    func start() {
        guard session == nil || session?.state == .invalid else { return }
        let s = WKExtendedRuntimeSession()
        s.delegate = self
        s.start()
        session = s
    }

    func stop() {
        if let s = session, s.state == .running || s.state == .scheduled { s.invalidate() }
        session = nil
    }

    nonisolated func extendedRuntimeSessionDidStart(_ extendedRuntimeSession: WKExtendedRuntimeSession) {}
    nonisolated func extendedRuntimeSessionWillExpire(_ extendedRuntimeSession: WKExtendedRuntimeSession) {}
    nonisolated func extendedRuntimeSession(_ extendedRuntimeSession: WKExtendedRuntimeSession,
                                            didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason,
                                            error: Error?) {
        MainActor.assumeIsolated {
            if session === extendedRuntimeSession { session = nil }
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

import SwiftUI

@main
struct RemotoApp: App {
    @StateObject private var session = RemoteSession()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(session)
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var session: RemoteSession
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if session.state == .connected {
                RemoteView()
            } else {
                ConnectView()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { session.resume() }
        }
    }
}

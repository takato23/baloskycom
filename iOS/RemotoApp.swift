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
            switch phase {
            case .active: session.resume()
            case .background: session.setPaused(true)   // el Mac deja de mandar video
            default: break
            }
        }
    }
}

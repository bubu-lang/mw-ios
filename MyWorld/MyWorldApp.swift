import SwiftUI

@main
@MainActor
struct MyWorldApp: App {
    @State private var session = SessionController()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .tint(Color.ocean)
                .task { await session.restore() }
        }
    }
}

@MainActor
private struct RootView: View {
    @Environment(SessionController.self) private var session

    var body: some View {
        if session.checking {
            ProgressView("正在解锁")
        } else if let store = session.world {
            if store.ready {
                WorldTabs()
                    .environment(store)
                    .id(store.client.id)
            } else if let failure = store.failure {
                ContentUnavailableView {
                    Label("暂时无法打开", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(failure.message)
                } actions: {
                    Button("重试") { Task { await store.refresh() } }
                        .buttonStyle(.borderedProminent)
                    Button("更换令牌") { session.disconnect() }
                }
            } else {
                ProgressView("正在整理作品")
            }
        } else {
            LoginView()
        }
    }
}

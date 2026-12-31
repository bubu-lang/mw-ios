import SwiftUI

enum Route: Hashable {
    case account(Int)
    case post(String)
    case playback(String, Int)
    case chat(Int)
    case contacts(ContactFilter)
    case collection(CollectionFilter)
    case notices
    case search
}

enum ContactFilter: String, Hashable {
    case following = "我的关注", all = "全部账号", compose = "选择私信账号"
}

enum CollectionFilter: String, Hashable {
    case likes = "点赞", history = "播放历史", comments = "我的评论"
}

private enum MainTab: Hashable { case home, timeline, discover, messages, me }

@MainActor
struct WorldTabs: View {
    @Environment(WorldStore.self) private var store
    @State private var tab: MainTab = .home
    @State private var comments = CommentPresentation()

    var body: some View {
        @Bindable var store = store
        ZStack {
            TabView(selection: $tab) {
                TabStack(immersive: true) { HomeView(selected: tab == .home) }
                    .tabItem { Label("首页", systemImage: "house.fill") }.tag(MainTab.home)
                TabStack { TimelineViewPage(selected: tab == .timeline) }
                    .tabItem { Label("动态", systemImage: "text.bubble.fill") }.tag(MainTab.timeline)
                TabStack { DiscoverView() }
                    .tabItem { Label("发现", systemImage: "safari.fill") }.tag(MainTab.discover)
                TabStack { MessagesView() }
                    .tabItem { Label("消息", systemImage: "message.fill") }
                    .badge(UnreadBadge.label(for: store.unread)).tag(MainTab.messages)
                TabStack { ProfileView(topicID: 0) }
                    .tabItem { Label("我的", systemImage: "person.fill") }.tag(MainTab.me)
            }
            .tint(tab == .home ? .white : .ocean)
            // Keep the current page and its player mounted at their original size.
            // Only the comments overlay follows the keyboard's safe area.
            .allowsHitTesting(comments.target == nil)
            .accessibilityHidden(comments.target != nil)
            .ignoresSafeArea(.keyboard, edges: comments.target == nil ? [] : .bottom)
            if let target = comments.target {
                CommentsView(target: target)
            }
        }
        .environment(comments)
        .alert("本机更改尚未保存", isPresented: $store.saveFailed) {
            Button("重试") { store.persist() }
            Button("稍后", role: .cancel) {}
        } message: {
            Text(ServiceFailure.storage.message)
        }
    }
}

@MainActor
private struct TabStack<Content: View>: View {
    @Environment(WorldStore.self) private var store
    var immersive = false
    @ViewBuilder var content: () -> Content

    var body: some View {
        NavigationStack {
            content()
                .navigationDestination(for: Route.self) { Destination(route: $0) }
                .toolbarBackground(immersive ? .hidden : .visible, for: .tabBar)
                .toolbarColorScheme(immersive ? .dark : nil, for: .tabBar)
        }
        .tint(.ocean)
        .safeAreaInset(edge: .top, spacing: 0) {
            if let failure = store.failure {
                HStack {
                    Image(systemName: "exclamationmark.triangle")
                    Text(failure.message).font(.footnote)
                    Spacer()
                    Button("重试") { Task { await store.refresh() } }
                }
                .padding(10)
                .background(.regularMaterial)
            }
        }
    }
}

@MainActor
struct Destination: View {
    let route: Route

    var body: some View {
        Group {
            switch route {
            case .account(let id): ProfileView(topicID: id)
            case .post(let key): PostDetailView(groupKey: key)
            case .playback(let key, let id): PostDetailView(groupKey: key, initialMessageID: id)
            case .chat(let id): ChatView(topicID: id)
            case .contacts(let filter): ContactsView(filter: filter)
            case .collection(let filter): CollectionView(filter: filter)
            case .notices: NotificationsView()
            case .search: SearchView()
            }
        }
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .navigationBarTitleDisplayMode(.inline)
    }
}

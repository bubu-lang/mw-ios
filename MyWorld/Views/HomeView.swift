import SwiftUI

@MainActor
struct HomeView: View {
    @Environment(WorldStore.self) private var store
    let selected: Bool
    @State private var following = false
    @State private var position: String?
    @State private var comments: Post?
    @State private var visible = false

    var body: some View {
        let ids = following ? Set(store.social.follows.keys) : nil
        PagedFeed(query: FeedQuery(topics: ids)) { posts, trigger in
            ZStack(alignment: .top) {
                if !posts.isEmpty { Color.black }
                ScrollView(.vertical) {
                    LazyVStack(spacing: 0) {
                        if posts.isEmpty {
                            empty.containerRelativeFrame([.horizontal, .vertical])
                        }
                        ForEach(posts) { post in
                            let focused = post.id == (position ?? posts.first?.id)
                            HomeCard(post: post, active: selected && visible && focused,
                                     allowPlayback: comments == nil) {
                                comments = post
                            }
                            .containerRelativeFrame([.horizontal, .vertical])
                            .id(post.id)
                            .onAppear { trigger.appeared(post.id) }
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: $position, anchor: .center)
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.always)
                .refreshable { await store.refresh() }
                .onChange(of: posts.map(\.id)) { _, keys in
                    if let position, !keys.contains(position) { self.position = keys.first }
                }
                sourcePicker(overMedia: !posts.isEmpty)
            }
        }
        .id(following)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { visible = true }
        .onDisappear { visible = false }
        .sheet(item: $comments) { post in
            CommentsSheet(groupKey: post.id)
        }
    }

    private func sourcePicker(overMedia: Bool) -> some View {
        let ink = overMedia ? Color.white : Color.primary
        return HStack(spacing: 26) {
            ForEach([false, true], id: \.self) { value in
                Button {
                    guard following != value else { return }
                    position = nil
                    following = value
                } label: {
                    VStack(spacing: 6) {
                        Text(value ? "关注" : "推荐")
                            .font(.headline)
                            .foregroundStyle(ink.opacity(following == value ? 1 : 0.7))
                        Capsule().fill(ink).frame(width: 20, height: 3)
                            .opacity(following == value ? 1 : 0)
                    }
                    .frame(minWidth: 48, minHeight: 48)
                }
                .accessibilityAddTraits(following == value ? .isSelected : [])
            }
        }
        .shadow(radius: overMedia ? 4 : 0)
        .frame(maxWidth: .infinity)
        .padding(.bottom, 18)
        .background {
            if overMedia {
                LinearGradient(colors: [.black.opacity(0.6), .clear], startPoint: .top, endPoint: .bottom)
                    .allowsHitTesting(false)
            }
        }
    }

    private var empty: some View {
        VStack(spacing: 16) {
            Image(systemName: following ? "person.2" : "film.stack").font(.largeTitle)
            Text(following ? "关注的账号还没有作品" : "作品库为空").font(.headline)
            if following {
                NavigationLink("去关注账号", value: Route.contacts(.all)).buttonStyle(.bordered)
            } else {
                Text("下拉刷新试试").font(.callout)
            }
        }
    }
}

@MainActor
private struct HomeCard: View {
    @Environment(WorldStore.self) private var store
    let post: Post
    let active: Bool
    let allowPlayback: Bool
    let comment: () -> Void
    @State private var burst = 0

    var body: some View {
        ZStack(alignment: .bottom) {
            MediaGallery(post: post, active: active, allowPlayback: allowPlayback, doubleTap: like)
            LinearGradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .black.opacity(0.68), location: 0.85),
                .init(color: .clear, location: 1)
            ], startPoint: .top, endPoint: .bottom)
                .frame(height: 220).padding(.bottom, 8).allowsHitTesting(false)
            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    NavigationLink(value: Route.account(post.topicID)) {
                        Text("@\(post.author.name)").font(.headline).lineLimit(1)
                    }
                    NavigationLink(value: Route.post(post.id)) {
                        Text(post.title.nonEmpty ?? "查看作品详情")
                            .font(.subheadline).multilineTextAlignment(.leading).lineLimit(3)
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
                .shadow(radius: 3)
                Spacer(minLength: 0)
                PostActions(post: post, vertical: true, comment: comment).shadow(radius: 4)
            }
            .padding(.leading, 18).padding(.trailing, 12).padding(.bottom, 44)
        }
        .overlay {
            if burst > 0 {
                Image(systemName: "heart.fill").font(.system(size: 96))
                    .foregroundStyle(.pink.gradient)
                    .rotationEffect(.degrees(-12))
                    .id(burst)
                    .transition(.scale.combined(with: .opacity))
                    .allowsHitTesting(false)
                    .task(id: burst) {
                        try? await Task.sleep(for: .milliseconds(520))
                        if !Task.isCancelled { withAnimation { burst = 0 } }
                    }
            }
        }
    }

    private func like() {
        if store.social.likes[post.messageID] == nil {
            store.change { $0.toggleLike(post.messageID) }
        }
        withAnimation(.spring(duration: 0.23)) { burst += 1 }
    }
}

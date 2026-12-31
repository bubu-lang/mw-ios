import SwiftUI

@MainActor
struct HomeView: View {
    @Environment(WorldStore.self) private var store
    let selected: Bool
    @State private var following = false
    @State private var position: String?
    @State private var visible = false

    var body: some View {
        let ids = following ? store.catalog.relations(for: Me.localID, social: store.social).outgoing : nil
        GeometryReader { safe in
            // Capture the status and tab bar clearances before expanding the
            // paging viewport. Only the controls need to respect those bars.
            let insets = HomeInsets(top: safe.safeAreaInsets.top, bottom: safe.safeAreaInsets.bottom,
                                    leading: safe.safeAreaInsets.leading, trailing: safe.safeAreaInsets.trailing)
            PagedFeed(query: FeedQuery(topics: ids)) { posts, trigger in
                GeometryReader { viewport in
                    pages(posts, trigger: trigger, size: viewport.size, insets: insets)
                }
            }
            .id(following)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.black)
            .environment(\.colorScheme, .dark)
            .ignoresSafeArea(.container, edges: .all)
        }
        // Outside the expanded viewport, the system already positions this
        // overlay below the notch and any connection-error banner.
        .overlay(alignment: .top) { sourcePicker }
        .toolbar(.hidden, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .onAppear { visible = true }
        .onDisappear { visible = false }
    }

    private func pages(_ posts: [Post], trigger: PageTrigger, size: CGSize, insets: HomeInsets) -> some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 0) {
                if posts.isEmpty {
                    empty.frame(width: size.width, height: size.height)
                }
                ForEach(posts) { post in
                    let focused = post.id == (position ?? posts.first?.id)
                    HomeCard(post: post, insets: insets, active: selected && visible && focused)
                    .frame(width: size.width, height: size.height)
                    .id(post.id)
                    .onAppear { trigger.appeared(post.id) }
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.all, 0, for: .scrollContent)
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $position, anchor: .center)
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.always)
        .refreshable { await store.refresh() }
        .onChange(of: posts.map(\.id)) { _, keys in
            if let position, !keys.contains(position) { self.position = keys.first }
        }
    }

    private var sourcePicker: some View {
        HStack(spacing: 22) {
            ForEach([false, true], id: \.self) { value in
                Button {
                    guard following != value else { return }
                    position = nil
                    following = value
                } label: {
                    VStack(spacing: 6) {
                        Text(value ? "关注" : "推荐")
                            .font(.headline)
                            .foregroundStyle(.white.opacity(following == value ? 1 : 0.75))
                        Capsule().fill(.white).frame(width: 22, height: 3)
                            .opacity(following == value ? 1 : 0)
                    }
                    .frame(minWidth: 48, minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(following == value ? .isSelected : [])
            }
        }
        .frame(maxWidth: .infinity)
        .overlay(alignment: .trailing) {
            NavigationLink(value: Route.search) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 23, weight: .semibold))
                    .frame(width: 48, height: 48)
                    .foregroundStyle(.white)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("搜索账号和内容")
            .padding(.trailing, 8)
        }
        .shadow(color: .black.opacity(0.55), radius: 3, y: 1)
        .padding(.bottom, 30)
        .background {
            LinearGradient(colors: [.black.opacity(0.62), .clear], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(.container, edges: .top)
                .allowsHitTesting(false)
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
        .foregroundStyle(.white).tint(.white)
    }
}

@MainActor
private struct HomeCard: View {
    @Environment(WorldStore.self) private var store
    @Environment(CommentPresentation.self) private var comments
    let post: Post
    let insets: HomeInsets
    let active: Bool
    @State private var video = VideoSource()
    @State private var selectedID: Int?
    @State private var burst = 0

    var body: some View {
        ZStack(alignment: .bottom) {
            MediaGallery(post: post, active: active, video: video, selectedID: $selectedID,
                         homeInsets: insets, doubleTap: like)
            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    NavigationLink(value: Route.account(post.topicID)) {
                        Text("@\(post.author.name)").font(.headline).lineLimit(1)
                    }
                    NavigationLink(value: Route.playback(post.id, post.media(withID: selectedID).id)) {
                        Text(post.title.nonEmpty ?? "查看作品详情")
                            .font(.subheadline).multilineTextAlignment(.leading).lineLimit(3)
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
                .shadow(radius: 3)
                Spacer(minLength: 0)
                PostActions(post: post, vertical: true) {
                    comments.show(post, selectedID: selectedID, video: video)
                }
                    .fixedSize(horizontal: true, vertical: false)
                    .shadow(radius: 4)
            }
            .padding(.leading, insets.leading + 18).padding(.trailing, insets.trailing + 12)
            .padding(.bottom, insets.bottom + 42)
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

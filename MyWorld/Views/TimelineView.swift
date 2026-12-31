import SwiftUI

// One owner per feed. A previous row can disappear after a new one starts.
struct InlinePlayback {
    private(set) var mediaID: Int?

    mutating func play(_ media: Media) {
        guard media.kind == .video else { return }
        mediaID = media.id
    }

    mutating func stop(ifPlaying id: Int? = nil) {
        guard id == nil || id == mediaID else { return }
        mediaID = nil
    }
}

@MainActor
struct TimelineViewPage: View {
    @Environment(WorldStore.self) private var store
    let selected: Bool
    @State private var comments: Post?
    @State private var playback = InlinePlayback()

    var body: some View {
        PagedFeed(query: FeedQuery()) { posts, trigger in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    recommendations
                    if posts.isEmpty { NoResults() }
                    ForEach(posts) { post in
                        TimelineRow(post: post, playback: $playback,
                                    playbackAllowed: selected && comments == nil) { comments = post }
                            .onAppear { trigger.appeared(post.id) }
                    }
                }
            }
            .contentMargins(.horizontal, 0, for: .scrollContent)
            .refreshable { await store.refresh() }
        }
        .navigationTitle("动态")
        .navigationBarTitleDisplayMode(.inline)
        .commentsSheet($comments)
        .onChange(of: selected) { _, active in
            if !active { playback.stop() }
        }
        .onDisappear { playback.stop() }
    }

    @ViewBuilder
    private var recommendations: some View {
        let users = store.catalog.accounts(social: store.social)
        if !users.isEmpty {
            HStack {
                Text("推荐账号").font(.headline)
                Spacer()
                NavigationLink("全部", value: Route.contacts(.all)).font(.subheadline)
            }.padding(.horizontal).padding(.top, 14)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 10) {
                    ForEach(users.prefix(14)) { user in
                        VStack(spacing: 8) {
                            NavigationLink(value: Route.account(user.id)) {
                                VStack(spacing: 6) {
                                    Avatar(topicID: user.id, size: 54)
                                    Text(user.name).lineLimit(1).font(.subheadline.bold())
                                }
                            }.buttonStyle(.plain)
                            FollowButton(topicID: user.id)
                        }
                        .frame(width: 104).padding(.vertical, 12)
                        .background(.background, in: RoundedRectangle(cornerRadius: 14))
                        .overlay {
                            RoundedRectangle(cornerRadius: 14).stroke(.quaternary).allowsHitTesting(false)
                        }
                    }
                }.padding(16)
            }.scrollIndicators(.hidden)
            Divider()
        }
    }
}

@MainActor
struct TimelineRow: View {
    let post: Post
    var linksToAccount = true
    @Binding var playback: InlinePlayback
    let playbackAllowed: Bool
    let comment: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                if linksToAccount {
                    NavigationLink(value: Route.account(post.topicID)) { author }
                        .buttonStyle(.plain)
                } else {
                    author
                }
                Spacer(minLength: 4)
                NavigationLink(value: Route.post(post.id)) {
                    Image(systemName: "arrow.up.right.square")
                        .font(.title3).frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("查看作品详情")
            }
            .padding(.leading, 14).padding(.trailing, 6).padding(.vertical, 6)

            TimelineMedia(post: post, playback: $playback, playbackAllowed: playbackAllowed)
                .containerRelativeFrame(.horizontal)

            VStack(alignment: .leading, spacing: 6) {
                PostActions(post: post, comment: comment)
                if !post.title.isEmpty {
                    NavigationLink(value: Route.post(post.id)) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(post.title)
                                .font(.subheadline.weight(post.customTitle == nil ? .regular : .semibold))
                                .lineLimit(4)
                            if post.customTitle != nil, !post.caption.isEmpty, post.caption != post.title {
                                Text(post.caption).font(.subheadline).lineLimit(3)
                            }
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }
                if post.commentCount > 0 {
                    Button("查看全部 \(post.commentCount) 条评论", action: comment)
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Timestamp(seconds: post.date).padding(.top, 2)
            }
            .padding(.horizontal, 14).padding(.bottom, 16)
            Divider()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var author: some View {
        HStack(spacing: 10) {
            Avatar(topicID: post.topicID, size: 36)
            Text(post.author.name).font(.subheadline.bold()).lineLimit(1)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

struct TimelinePreview {
    let ratio: CGFloat
    let cropped: Bool

    // Prefer the archive dimensions. For older rows without dimensions use
    // the decoded image rather than assuming the original was square.
    init(media: Media, imageSize: CGSize? = nil) {
        let natural: CGFloat
        if (media.width <= 0 || media.height <= 0),
           let imageSize, imageSize.width > 0, imageSize.height > 0 {
            natural = imageSize.width / imageSize.height
        } else {
            natural = media.ratio
        }
        ratio = max(CGFloat(2) / 3, natural)
        cropped = natural < ratio
    }
}

@MainActor
private struct TimelineMedia: View {
    @Environment(WorldStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    let post: Post
    @Binding var playback: InlinePlayback
    let playbackAllowed: Bool
    @State private var selectedID: Int
    @State private var preview: Media?
    @State private var imageSizes: [Int: CGSize] = [:]

    init(post: Post, playback: Binding<InlinePlayback>, playbackAllowed: Bool) {
        self.post = post
        _playback = playback
        self.playbackAllowed = playbackAllowed
        _selectedID = State(initialValue: post.messageID)
    }

    var body: some View {
        let index = post.items.firstIndex { $0.id == selectedID } ?? 0
        let current = post.items[index]
        Color.surface
            .aspectRatio(layout(for: current).ratio, contentMode: .fit)
            .overlay {
                if post.count == 1 {
                    slide(current)
                } else {
                    TabView(selection: $selectedID) {
                        ForEach(post.items) { item in
                            slide(item).tag(item.id)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .overlay(alignment: .topTrailing) {
                        Text("\(index + 1) / \(post.count)")
                            .font(.caption.bold().monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(.black.opacity(0.55), in: Capsule())
                            .padding(12).allowsHitTesting(false)
                    }
                }
            }
            .clipped()
            .onChange(of: post.items.map(\.id)) { _, ids in
                if !ids.contains(selectedID) { selectedID = post.messageID }
            }
            .onChange(of: selectedID) { oldID, _ in playback.stop(ifPlaying: oldID) }
            .onDisappear { playback.stop(ifPlaying: selectedID) }
            .fullScreenCover(item: $preview) { item in
                PhotoPreview(media: item)
            }
    }

    private func layout(for item: Media) -> TimelinePreview {
        TimelinePreview(media: item, imageSize: imageSizes[item.id])
    }

    private func cover(_ item: Media) -> some View {
        CoverImage(media: item, width: .large, mode: .fill) { size in
            if item.width <= 0 || item.height <= 0 {
                imageSizes[item.id] = size
            }
        }
    }

    @ViewBuilder
    private func slide(_ item: Media) -> some View {
        if item.kind == .image {
            Button {
                playback.stop()
                preview = item
            } label: {
                cover(item)
                    .overlay(alignment: .bottomTrailing) {
                        if layout(for: item).cropped {
                            Label("查看全图", systemImage: "arrow.up.left.and.arrow.down.right")
                                .font(.caption.bold()).foregroundStyle(.white)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(.black.opacity(0.58), in: Capsule()).padding(12)
                        }
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("查看原图，可缩放")
        } else if item.kind == .video {
            if playback.mediaID == item.id && selectedID == item.id {
                PlayerView(media: item, mayPlay: playbackAllowed && scenePhase == .active) {
                    if store.social.likes[post.messageID] == nil {
                        store.change { $0.toggleLike(post.messageID) }
                    }
                }
                .id(item.id)
                .background(.black)
                .clipped()
            } else {
                Button { playback.play(item) } label: { playCover(item) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("在动态中播放视频")
            }
        } else {
            NavigationLink(value: Route.playback(post.id, item.id)) {
                playCover(item)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("播放\(item.kind.label)")
        }
    }

    private func playCover(_ item: Media) -> some View {
        ZStack {
            if item.hasThumb { cover(item) } else { MediaBackdrop(media: item) }
            Image(systemName: item.kind == .video ? "play.fill" : "waveform")
                .font(.title2).foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .background(.black.opacity(0.56), in: Circle())
        }
        .contentShape(Rectangle())
    }
}

@MainActor
private struct PhotoPreview: View {
    @Environment(\.dismiss) private var dismiss
    let media: Media

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            RemoteImage(source: .photo(media.id), zoomable: true)
        }
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.headline).foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.black.opacity(0.6), in: Circle())
            }
            .accessibilityLabel("关闭原图")
            .padding(12)
        }
    }
}

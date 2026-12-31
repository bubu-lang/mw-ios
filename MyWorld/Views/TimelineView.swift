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
    @State private var playback = InlinePlayback()

    var body: some View {
        PagedFeed(query: FeedQuery()) { posts, trigger in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    recommendations
                    TimelinePosts(posts: posts, trigger: trigger, playback: $playback,
                                  playbackAllowed: selected)
                }
            }
            .contentMargins(.horizontal, 0, for: .scrollContent)
            .refreshable { await store.refresh() }
        }
        .navigationTitle("动态")
        .navigationBarTitleDisplayMode(.inline)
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

// The timeline and both profile variants share pagination, rows and media behavior.
@MainActor
struct TimelinePosts: View {
    let posts: [Post]
    let trigger: PageTrigger
    @Binding var playback: InlinePlayback
    let playbackAllowed: Bool
    var linksToAccount = true

    var body: some View {
        if posts.isEmpty { NoResults() }
        ForEach(posts) { post in
            TimelineRow(post: post, linksToAccount: linksToAccount,
                        playback: $playback, playbackAllowed: playbackAllowed)
                .onAppear { trigger.appeared(post.id) }
        }
    }
}

@MainActor
private struct TimelineRow: View {
    @Environment(CommentPresentation.self) private var comments
    let post: Post
    let linksToAccount: Bool
    @Binding var playback: InlinePlayback
    let playbackAllowed: Bool
    @State private var video = VideoSource()

    private func comment() {
        if playback.mediaID != post.messageID { playback.stop() }
        comments.show(post, video: video, previewWidth: post.count == 1 ? .large : .medium)
    }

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

            if post.count > 1 {
                AlbumGrid(post: post)
            } else {
                SingleMedia(post: post, playback: $playback, playbackAllowed: playbackAllowed, video: video)
                    .containerRelativeFrame(.horizontal)
            }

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

struct AlbumTile: Identifiable {
    let media: Media
    let route: Route
    let extra: Int
    var id: Int { media.id }

    static func tiles(for post: Post) -> [AlbumTile] {
        let layout = AlbumGridLayout(count: post.count)
        return (0..<layout.rowCount).flatMap { row in
            layout.indices(inRow: row).map { index in
                let media = post.items[index]
                return AlbumTile(media: media, route: .playback(post.id, media.id),
                                 extra: layout.extraCount(at: index))
            }
        }
    }
}

@MainActor
private struct AlbumGrid: View {
    let post: Post

    var body: some View {
        SquareGrid {
            ForEach(AlbumTile.tiles(for: post)) { tile in
                cell(tile)
            }
        }
    }

    private func cell(_ tile: AlbumTile) -> some View {
        let item = tile.media
        return NavigationLink(value: tile.route) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay { CoverImage(media: item, mode: .fill) }
                .overlay {
                    if tile.extra > 0 {
                        Color.black.opacity(0.48)
                        Text("+\(tile.extra)").font(.title2.bold()).foregroundStyle(.white)
                            .lineLimit(1).minimumScaleFactor(0.6)
                    }
                }
                .overlay(alignment: .topTrailing) { MediaBadge(item: item).padding(5) }
                .clipped()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(item.kind.label)，\(item.title)")
        .accessibilityValue(tile.extra > 0 ? "另有 \(tile.extra) 项" : "")
    }
}

@MainActor
private struct SingleMedia: View {
    @Environment(WorldStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    let post: Post
    @Binding var playback: InlinePlayback
    let playbackAllowed: Bool
    let video: VideoSource
    @State private var preview: Media?
    @State private var imageSize: CGSize?

    var body: some View {
        let item = post.cover
        Color.surface
            .aspectRatio(MediaLayout.previewRatio(for: item, imageSize: video.displaySize ?? imageSize),
                         contentMode: .fit)
            .overlay { content(item) }
            .clipped()
            .onDisappear { playback.stop(ifPlaying: item.id) }
            .fullScreenCover(item: $preview) { PhotoPreview(media: $0) }
    }

    private func cover(_ item: Media) -> some View {
        CoverImage(media: item, width: .large, mode: .fit) { size in
            if item.width <= 0 || item.height <= 0 { imageSize = size }
        }
    }

    @ViewBuilder
    private func content(_ item: Media) -> some View {
        if item.kind == .image {
            Button {
                playback.stop()
                preview = item
            } label: {
                cover(item).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("查看原图，可缩放")
        } else if item.kind == .video {
            if playback.mediaID == item.id {
                PlayerView(media: item, mayPlay: playbackAllowed && scenePhase == .active, video: video) {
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
        .overlay(alignment: .bottomTrailing) {
            if item.duration > 0 {
                Text(item.duration.playbackTime).font(.caption.bold()).foregroundStyle(.white)
                    .padding(5).background(.black.opacity(0.58), in: RoundedRectangle(cornerRadius: 6))
                    .padding(8)
            }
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

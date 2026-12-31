import SwiftUI

@MainActor
struct TimelineViewPage: View {
    @Environment(WorldStore.self) private var store
    @State private var comments: Post?

    var body: some View {
        PagedFeed(query: FeedQuery()) { posts, trigger in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    recommendations
                    if posts.isEmpty { NoResults() }
                    ForEach(posts) { post in
                        TimelineRow(post: post) { comments = post }
                            .onAppear { trigger.appeared(post.id) }
                        Divider()
                    }
                }
            }
            .refreshable { await store.refresh() }
        }
        .navigationTitle("动态")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $comments) { post in CommentsSheet(groupKey: post.id) }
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
private struct TimelineRow: View {
    let post: Post
    let comment: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            AvatarLink(topicID: post.topicID, size: 42)
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    NavigationLink(post.author.name, value: Route.account(post.topicID))
                        .font(.headline).lineLimit(1).foregroundStyle(.primary)
                    Spacer()
                    Timestamp(seconds: post.date)
                }
                if !post.title.isEmpty {
                    NavigationLink(value: Route.post(post.id)) {
                        Text(post.title).multilineTextAlignment(.leading)
                            .lineLimit(6).frame(maxWidth: .infinity, alignment: .leading)
                    }.buttonStyle(.plain)
                }
                TimelineMediaGrid(post: post)
                PostActions(post: post, comment: comment)
            }
        }
        .padding(.horizontal, 15).padding(.top, 16).padding(.bottom, 5)
    }
}

@MainActor
private struct TimelineMediaGrid: View {
    let post: Post

    var body: some View {
        let columns = post.count == 1 ? 1 : (post.count <= 4 ? 2 : 3)
        let shape = Array(repeating: GridItem(.flexible(), spacing: 3), count: columns)
        LazyVGrid(columns: shape, spacing: 3) {
            ForEach(Array(post.items.prefix(9).enumerated()), id: \.element.id) { index, media in
                NavigationLink(value: Route.playback(post.id, media.id)) {
                    Color.surface
                        .aspectRatio(post.count == 1 ? max(0.72, min(2, media.ratio)) : 1, contentMode: .fit)
                        .overlay {
                            MediaBackdrop(media: media)
                            if media.kind == .image || media.hasThumb {
                                RemoteImage(source: .thumbnail(media.id, columns == 1 ? .large : .medium))
                            }
                        }
                        .overlay {
                            if index == 8 && post.count > 9 {
                                Color.black.opacity(0.5)
                                Text("+\(post.count - 9)").font(.title2.bold()).foregroundStyle(.white)
                            } else if media.kind != .image {
                                Image(systemName: media.kind == .video ? "play.circle.fill" : "waveform.circle.fill")
                                    .font(.title).foregroundStyle(.white).shadow(radius: 4)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("查看第 \(index + 1) 项，\(media.kind.label)")
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

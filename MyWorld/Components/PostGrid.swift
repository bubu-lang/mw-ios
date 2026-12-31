import SwiftUI

enum GridStyle { case discover, works, activity }

// Append in feed order to the shortest column. Express height in units of
// column width so the arrangement survives a size change without cropping.
enum Waterfall {
    static func columns(_ posts: [Post], count: Int, extraHeight: CGFloat = 0) -> [[Post]] {
        guard count > 0 else { return [] }
        var output = Array(repeating: [Post](), count: count)
        var heights = Array(repeating: CGFloat.zero, count: count)
        for post in posts {
            let column = heights.indices.min { heights[$0] < heights[$1] } ?? 0
            output[column].append(post)
            heights[column] += 1 / post.cover.ratio + extraHeight
        }
        return output
    }
}

@MainActor
struct PostGrid: View {
    let posts: [Post]
    var style: GridStyle = .discover
    var trigger = PageTrigger()

    var body: some View {
        let spacing: CGFloat = style == .discover ? 3 : 8
        let columns = Waterfall.columns(posts, count: style == .discover ? 3 : 2,
                                        extraHeight: style == .activity ? 0.52 : 0)
        HStack(alignment: .top, spacing: spacing) {
            ForEach(columns.indices, id: \.self) { index in
                LazyVStack(spacing: spacing) {
                    ForEach(columns[index]) { post in
                        NavigationLink(value: Route.post(post.id)) {
                            tile(post)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(post.author.name)，\(post.title)，\(post.count) 个媒体")
                        .onAppear { trigger.appeared(post.id) }
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func tile(_ post: Post) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.surface
                .aspectRatio(post.cover.ratio, contentMode: .fit)
                .overlay { CoverImage(media: post.cover) }
                .overlay(alignment: .topTrailing) { MediaBadge(post: post).padding(5) }
                .overlay(alignment: .bottomLeading) {
                    if style == .works {
                        Label(String(post.likeCount), systemImage: "heart")
                            .font(.caption.bold()).foregroundStyle(.white)
                            .shadow(radius: 2).padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(LinearGradient(colors: [.clear, .black.opacity(0.65)],
                                                       startPoint: .top, endPoint: .bottom))
                    }
                }
                .clipped()
            if style == .activity {
                VStack(alignment: .leading, spacing: 6) {
                    Text(post.title.nonEmpty ?? post.topicTitle)
                        .font(.subheadline.weight(.medium)).lineLimit(2, reservesSpace: true)
                    HStack {
                        Timestamp(seconds: post.date)
                        Spacer(minLength: 2)
                        Label(String(post.commentCount), systemImage: "bubble.right")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }.padding(10)
            }
        }
        .background(Color.surface)
        .clipShape(RoundedRectangle(cornerRadius: style == .discover ? 0 : 10))
    }
}

struct MediaBadge: View {
    let post: Post

    var body: some View {
        if post.count > 1 || post.kind != .image {
            HStack(spacing: 4) {
                if post.count > 1 {
                    Image(systemName: "square.on.square.fill")
                    Text(String(post.count))
                } else {
                    Image(systemName: post.kind == .video ? "play.fill" : "waveform")
                    if post.duration > 0 { Text(post.duration.playbackTime) }
                }
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.white).padding(5)
            .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 6))
        }
    }
}

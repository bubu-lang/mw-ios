import SwiftUI

// Track heights in units of column width so the order survives resizing.
enum Waterfall {
    static func columns(_ posts: [Post], count: Int) -> [[Post]] {
        guard count > 0 else { return [] }
        var output = Array(repeating: [Post](), count: count)
        var heights = Array(repeating: CGFloat.zero, count: count)
        for post in posts {
            let column = heights.indices.min { heights[$0] < heights[$1] } ?? 0
            output[column].append(post)
            heights[column] += 1 / post.cover.ratio
        }
        return output
    }
}

@MainActor
struct PostGrid: View {
    let posts: [Post]
    let trigger: PageTrigger

    var body: some View {
        let columns = Waterfall.columns(posts, count: 3)
        HStack(alignment: .top, spacing: 2) {
            ForEach(columns.indices, id: \.self) { index in
                LazyVStack(spacing: 2) {
                    ForEach(columns[index]) { post in
                        PostTile(post: post, square: false)
                            .onAppear { trigger.appeared(post.id) }
                    }
                }
                .frame(minWidth: 0, maxWidth: .infinity)
            }
        }
    }
}

@MainActor
struct WorksGrid: View {
    let posts: [Post]
    let trigger: PageTrigger
    private let columns = Array(repeating: GridItem(.flexible(minimum: 0), spacing: 2), count: 3)

    var body: some View {
        LazyVGrid(columns: columns, spacing: 2) {
            ForEach(posts) { post in
                PostTile(post: post, square: true)
                    .onAppear { trigger.appeared(post.id) }
            }
        }
    }
}

@MainActor
private struct PostTile: View {
    let post: Post
    let square: Bool

    var body: some View {
        NavigationLink(value: Route.post(post.id)) {
            Color.surface
                .aspectRatio(square ? 1 : post.cover.ratio, contentMode: .fit)
                .overlay {
                    CoverImage(media: post.cover, mode: square ? .fill : .fit)
                }
                .overlay(alignment: .topTrailing) { MediaBadge(post: post).padding(5) }
                .clipped()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(post.author.name)，\(post.title)，\(post.count) 个媒体")
    }
}

struct MediaBadge: View {
    let post: Post

    var body: some View {
        if post.count > 1 || post.kind != .image {
            HStack(spacing: 4) {
                if post.kinds.contains(.video) {
                    Image(systemName: "play.fill")
                } else if post.kind == .audio {
                    Image(systemName: "waveform")
                }
                if post.count > 1 {
                    Image(systemName: "square.on.square.fill")
                    Text(String(post.count))
                } else if post.duration > 0 {
                    Text(post.duration.playbackTime)
                }
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.white).padding(5)
            .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 6))
        }
    }
}

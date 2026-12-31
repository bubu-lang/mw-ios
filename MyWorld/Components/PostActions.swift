import SwiftUI

@MainActor
struct PostActions: View {
    @Environment(WorldStore.self) private var store
    let post: Post
    var vertical = false
    let comment: () -> Void

    var body: some View {
        let stack = vertical ? AnyLayout(VStackLayout(spacing: 14)) : AnyLayout(HStackLayout(spacing: 30))
        stack {
            if vertical {
                AvatarLink(topicID: post.topicID, size: 46)
                    .overlay { Circle().stroke(.white, lineWidth: 2).allowsHitTesting(false) }
                    .padding(.bottom, 8)
            }
            action(icon: post.liked || vertical ? "heart.fill" : "heart",
                   label: post.liked ? "取消点赞" : "点赞", count: post.likeCount,
                   color: post.liked ? .pink : nil) {
                store.change { $0.toggleLike(post.messageID) }
            }
            action(icon: vertical ? "bubble.right.fill" : "bubble.right", label: "评论",
                   count: post.commentCount, action: comment)
            action(icon: post.fav || vertical ? "bookmark.fill" : "bookmark",
                   label: post.fav ? "取消收藏" : "收藏", count: post.fav ? 1 : 0,
                   color: post.fav ? .orange : nil) {
                store.change { $0.toggleFavorite(post.messageID) }
            }
        }
        .sensoryFeedback(.selection, trigger: post.liked)
        .sensoryFeedback(.selection, trigger: post.fav)
    }

    private func action(icon: String, label: String, count: Int, color: Color? = nil,
                        action: @escaping () -> Void) -> some View {
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 5))
        return Button(action: action) {
            layout {
                Image(systemName: icon)
                    .font(.system(size: vertical ? 29 : 18, weight: .medium))
                    .foregroundStyle(color ?? (vertical ? Color.white : Color.secondary))
                Text(String(count)).font(.caption.weight(.semibold))
                    .foregroundStyle(vertical ? Color.white : Color.secondary)
                    .contentTransition(.numericText())
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(String(count))
    }
}

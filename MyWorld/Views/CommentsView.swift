import SwiftUI

@MainActor
struct CommentsSheet: View {
    @Environment(WorldStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let groupKey: String
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                CommentsView(groupKey: groupKey).padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                Composer(placeholder: "写下评论…", focus: $focused) { text in
                    store.change { $0.addComment(text, to: groupKey) }
                    focused = false
                }
            }
            .navigationTitle("评论")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .navigationDestination(for: Route.self) { Destination(route: $0) }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

@MainActor
struct CommentsView: View {
    @Environment(WorldStore.self) private var store
    let groupKey: String
    @State private var order = CommentOrder.newest
    @State private var pending: Comment?

    var body: some View {
        let list = store.social.comments(for: groupKey, order: order)
        LazyVStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("评论 \(list.count)").font(.headline)
                Spacer()
                Picker("排序", selection: $order) {
                    ForEach(CommentOrder.allCases, id: \.self) { option in
                        Text(option.rawValue).tag(option)
                    }
                }.pickerStyle(.segmented).frame(maxWidth: 190)
            }
            if list.isEmpty {
                NoResults(title: "还没有评论", symbol: "bubble.left", hint: "留下一句想说的话吧。")
            }
            ForEach(list) { comment in
                HStack(alignment: .top, spacing: 10) {
                    AvatarLink(topicID: 0, size: 36)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(store.social.profile.name).font(.subheadline.bold())
                            Timestamp(seconds: comment.created)
                        }
                        Text(comment.text).font(.body).textSelection(.enabled)
                        Button("删除", role: .destructive) { pending = comment }
                            .font(.caption)
                    }
                    Spacer(minLength: 0)
                    let liked = store.social.likedComments.contains(comment.id)
                    Button {
                        store.change { $0.toggleCommentLike(comment.id) }
                    } label: {
                        Image(systemName: liked ? "heart.fill" : "heart")
                            .foregroundStyle(liked ? Color.pink : Color.secondary)
                            .frame(width: 40, height: 40)
                    }.accessibilityLabel(liked ? "取消赞同评论" : "赞同评论")
                }
            }
        }
        .confirmationDialog("删除这条评论？", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        ), titleVisibility: .visible, presenting: pending) { comment in
            Button("删除", role: .destructive) { store.change { $0.deleteComment(comment) } }
        }
    }
}

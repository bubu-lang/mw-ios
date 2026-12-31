import SwiftUI

extension View {
    @MainActor
    func commentsSheet(_ selection: Binding<Post?>) -> some View {
        sheet(item: selection) { post in
            CommentsSheet(groupKey: post.id).id(post.id)
        }
    }
}

@MainActor
private struct CommentsSheet: View {
    @Environment(WorldStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let groupKey: String
    @FocusState private var focused: Bool
    @State private var order = CommentOrder.newest
    @State private var pending: Comment?
    @State private var draft = ""
    @State private var expanded = false

    var body: some View {
        let list = store.social.comments(for: groupKey, order: order)
        NavigationStack {
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        if list.isEmpty {
                            ContentUnavailableView("还没有评论", systemImage: "bubble.left",
                                                   description: Text("留下一句想说的话吧。"))
                        }
                        ForEach(list) { comment in
                            row(comment).id(comment.id)
                        }
                    }
                    .padding(16)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: list.first?.id) { _, id in
                    if let id { withAnimation { reader.scrollTo(id, anchor: .top) } }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    Composer(placeholder: "写下评论…", text: $draft, focus: $focused) { text in
                        order = .newest
                        store.change { $0.addComment(text, to: groupKey) }
                        focused = false
                    }
                    .overlay(alignment: .top) { Divider() }
                }
            }
            .navigationTitle("评论")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Picker("排序", selection: $order) {
                            ForEach(CommentOrder.allCases, id: \.self) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(order.rawValue).font(.subheadline.weight(.medium))
                            Image(systemName: "chevron.down").font(.caption2.bold())
                        }
                    }
                    .accessibilityLabel("评论排序，\(order.rawValue)")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        focused = false
                        dismiss()
                    } label: {
                        Image(systemName: "xmark").font(.headline)
                            .foregroundStyle(.primary).frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("关闭评论")
                }
            }
        }
        .tint(.ocean)
        .presentationDetents([.medium, .large], selection: Binding(
            get: { expanded ? .large : .medium },
            set: { expanded = $0 == .large }
        ))
        .presentationDragIndicator(.visible)
        .presentationContentInteraction(.resizes)
        .presentationCornerRadius(22)
        .onChange(of: focused) { _, editing in
            if editing { expanded = true }
        }
        .onDisappear {
            focused = false
            draft = ""
            pending = nil
            order = .newest
            expanded = false
        }
        .confirmationDialog("删除这条评论？", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        ), titleVisibility: .visible, presenting: pending) { comment in
            Button("删除", role: .destructive) { store.change { $0.deleteComment(comment) } }
        }
    }

    private func row(_ comment: Comment) -> some View {
        let liked = store.social.likedComments.contains(comment.id)
        return HStack(alignment: .top, spacing: 10) {
            Avatar(topicID: 0, size: 36)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(store.social.profile.name).font(.subheadline.bold())
                    Timestamp(seconds: comment.created)
                }
                Text(comment.text).font(.body).textSelection(.enabled)
                Button("删除", role: .destructive) { pending = comment }
                    .font(.caption)
            }
            Spacer(minLength: 0)
            Button {
                store.change { $0.toggleCommentLike(comment.id) }
            } label: {
                Image(systemName: liked ? "heart.fill" : "heart")
                    .foregroundStyle(liked ? Color.pink : Color.secondary)
                    .frame(width: 44, height: 44)
            }.accessibilityLabel(liked ? "取消赞同评论" : "赞同评论")
        }
    }
}

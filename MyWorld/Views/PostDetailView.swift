import SwiftUI

@MainActor
struct PostDetailView: View {
    @Environment(WorldStore.self) private var store
    let groupKey: String
    @State private var editing = false
    @State private var visible = false
    @Environment(CommentPresentation.self) private var comments
    @State private var video = VideoSource()
    @State private var selectedID: Int?

    init(groupKey: String, initialMessageID: Int? = nil) {
        self.groupKey = groupKey
        _selectedID = State(initialValue: initialMessageID)
    }

    var body: some View {
        Group {
            if let post = store.post(groupKey) {
                detail(post)
            } else {
                NoResults(title: "找不到这条作品", symbol: "photo.badge.exclamationmark",
                          hint: "它可能已经从索引中删除。")
            }
        }
        .navigationTitle("作品详情")
        .onAppear { visible = true }
        .onDisappear { visible = false }
    }

    private func detail(_ post: Post) -> some View {
        let current = post.media(withID: selectedID)
        return GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    MediaGallery(post: post, active: visible, video: video, selectedID: $selectedID,
                                 allowPlayback: !editing, zoomable: true) {
                        if store.social.likes[post.messageID] == nil {
                            store.change { $0.toggleLike(post.messageID) }
                        }
                    }
                    .frame(height: max(250, min(proxy.size.height * 0.77,
                                                proxy.size.width / current.ratio)))
                    HStack {
                        AvatarLink(topicID: post.topicID)
                        NavigationLink(value: Route.account(post.topicID)) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(post.topicTitle).font(.headline)
                                Timestamp(seconds: post.date)
                            }
                        }.buttonStyle(.plain)
                        Spacer()
                        FollowButton(topicID: post.topicID)
                    }.padding(.horizontal)
                    if !post.title.isEmpty {
                        Text(post.title).font(.body.weight(.medium))
                            .textSelection(.enabled).padding(.horizontal)
                    }
                    if post.customTitle != nil && !post.caption.isEmpty && post.caption != post.title {
                        Text(post.caption).font(.callout).foregroundStyle(.secondary)
                            .textSelection(.enabled).padding(.horizontal)
                    }
                    if let caption = current.caption.nonEmpty, caption != post.caption, caption != post.title {
                        Text(caption).font(.callout).textSelection(.enabled).padding(.horizontal)
                    }
                    PostActions(post: post) { comments.show(post, selectedID: current.id, video: video) }
                        .padding(.horizontal)
                }
                .padding(.bottom)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { editing = true } label: { Image(systemName: "pencil") }
                    .accessibilityLabel("自定义标题")
            }
        }
        .sheet(isPresented: $editing) {
            TitleEditor(title: post.customTitle ?? "", groupKey: groupKey)
        }
    }
}

@MainActor
private struct TitleEditor: View {
    @Environment(WorldStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var title: String
    let groupKey: String

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("输入新标题", text: $title, axis: .vertical).lineLimit(1...5)
                } footer: {
                    Text("清空后保存可恢复作品原有说明。")
                }
            }
            .navigationTitle("自定义标题")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        store.change { $0.setTitle(title, for: groupKey) }
                        dismiss()
                    }
                }
            }
        }.presentationDetents([.medium, .large])
    }
}

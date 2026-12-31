import Observation
import SwiftUI

struct CommentTarget {
    let post: Post
    let media: Media
    let video: VideoSource?
    let previewWidth: ImageSource.Width?

    init(post: Post, selectedID: Int? = nil, video: VideoSource? = nil,
         previewWidth: ImageSource.Width? = nil) {
        self.post = post
        media = post.media(withID: selectedID)
        self.video = video
        self.previewWidth = previewWidth
    }

    var imageSource: ImageSource {
        // Match the visible image's cache key, even when the grid uses a smaller preview.
        if let previewWidth { return .thumbnail(media.id, previewWidth) }
        return .photo(media.id)
    }
}

@MainActor
@Observable
final class CommentPresentation {
    private(set) var target: CommentTarget?

    func show(_ post: Post, selectedID: Int? = nil, video: VideoSource? = nil,
              previewWidth: ImageSource.Width? = nil) {
        target = CommentTarget(post: post, selectedID: selectedID, video: video, previewWidth: previewWidth)
    }

    func dismiss() { target = nil }
}

@MainActor
struct CommentsView: View {
    @Environment(WorldStore.self) private var store
    @Environment(CommentPresentation.self) private var comments
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let target: CommentTarget
    @FocusState private var focused: Bool
    @State private var draft = CommentDraft()
    @State private var pending: Comment?
    @State private var presented = false
    @State private var imageSize: CGSize?
    @GestureState private var drag: CGFloat = 0
    private let panelColor = Color(white: 0.105)

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let ratio = cardRatio
            let layout = CommentLayout(available: size, ratio: ratio, editing: focused)
            let showingCard = presented || reduceMotion
            ZStack(alignment: .top) {
                Color.black.ignoresSafeArea()
                mediaCard
                    .frame(width: showingCard ? layout.card.width : size.width,
                           height: showingCard ? layout.card.height : size.height)
                    .clipShape(RoundedRectangle(cornerRadius: showingCard ? 15 : 0, style: .continuous))
                    .frame(width: size.width, height: showingCard ? layout.panelTop : size.height)
                    .contentShape(Rectangle())
                    .onTapGesture { dismiss() }
                    .gesture(dismissDrag)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("关闭评论")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { dismiss() }

                VStack(spacing: 0) {
                    if !layout.compact { header }
                    commentList(compact: layout.compact)
                    Divider()
                    composer(compact: layout.compact).layoutPriority(1)
                }
                .frame(width: size.width, height: layout.panelHeight, alignment: .bottom)
                .background {
                    UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22)
                        .fill(panelColor)
                        .ignoresSafeArea(.container, edges: .bottom)
                }
                .padding(.top, layout.panelTop)
                .offset(y: presented ? drag : size.height)
            }
        }
        .environment(\.colorScheme, .dark)
        .tint(.white)
        .accessibilityAction(.escape) { dismiss() }
        .onAppear {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { presented = true }
        }
        .confirmationDialog("删除这条评论？", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        ), titleVisibility: .visible, presenting: pending) { comment in
            Button("删除", role: .destructive) {
                if draft.replyTo?.id == comment.id { draft.replyTo = nil }
                store.change { $0.deleteComment(comment) }
            }
        }
    }

    private var cardRatio: CGFloat {
        // The decoded dimensions include orientation, which can differ from the index.
        let currentVideo = target.video?.display(for: target.media.id) != nil
        if let size = currentVideo ? target.video?.displaySize : imageSize, size.width > 0, size.height > 0 {
            return size.width / size.height
        }
        return target.media.ratio
    }

    @ViewBuilder
    private var mediaCard: some View {
        let item = target.media
        if item.kind == .video, let display = target.video?.display(for: item.id) {
            VideoSurface(display: display, isCard: true)
        } else if item.kind == .image {
            RemoteImage(source: target.imageSource, mode: .fit, onImageSize: { imageSize = $0 })
        } else {
            CoverImage(media: item, width: target.previewWidth ?? .large, onImageSize: { imageSize = $0 })
        }
    }

    private var dismissDrag: some Gesture {
        DragGesture(minimumDistance: 8)
            .updating($drag) { value, offset, _ in
                offset = max(0, value.translation.height)
            }
            .onEnded { value in
                if value.translation.height > 64 || value.predictedEndTranslation.height > 160 {
                    dismiss()
                }
            }
    }

    private func dismiss() {
        guard presented else { return }
        focused = false
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
            presented = false
        } completion: {
            comments.dismiss()
        }
    }

    private var header: some View {
        HStack {
            Button {
                draft.order = draft.order.toggled
            } label: {
                HStack(spacing: 4) {
                    Text(draft.order.rawValue).font(.caption.weight(.medium))
                    Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
                }
                .foregroundStyle(.secondary)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("评论排序，\(draft.order.rawValue)")
            .accessibilityHint("切换到\(draft.order.toggled.rawValue)")
            Spacer()
            if let parent = draft.replyTo {
                Text("回复 · \(parent.text)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Button("取消") { draft.replyTo = nil }
                    .font(.caption).fixedSize().frame(minHeight: 44)
            }
        }
        .padding(.horizontal, 16).padding(.top, 6)
        .overlay(alignment: .top) {
            Capsule().fill(.white.opacity(0.28)).frame(width: 34, height: 4)
                .padding(.top, 8).allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .simultaneousGesture(dismissDrag)
    }

    private func commentList(compact: Bool) -> some View {
        let list = store.social.comments(for: target.post.id, order: draft.order)
        return ScrollViewReader { reader in
            ScrollView {
                VStack(spacing: 0) {
                    if compact { header }
                    LazyVStack(alignment: .leading, spacing: 16) {
                        if list.isEmpty {
                            Text("还没有评论，来聊聊吧")
                                .font(.footnote).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity).padding(.vertical, 16)
                        }
                        ForEach(list) { comment in
                            row(comment, in: list).id(comment.id)
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 6)
                }
                .background {
                    GeometryReader { content in
                        Color.clear
                            .onChange(of: content.frame(in: .named("comments")).minY) { _, y in
                                if y > 64 { dismiss() }
                            }
                    }
                }
            }
            .coordinateSpace(name: "comments")
            .scrollBounceBehavior(.always)
            .scrollDismissesKeyboard(.interactively)
            .task(id: draft.sentID) {
                guard let id = draft.sentID else { return }
                // Let the new row and the keyboard's new safe area enter layout together.
                await Task.yield()
                guard !Task.isCancelled, draft.sentID == id else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                    reader.scrollTo(id, anchor: .top)
                }
            }
        }
    }

    private func row(_ comment: Comment, in list: [Comment]) -> some View {
        let liked = store.social.likedComments.contains(comment.id)
        return HStack(alignment: .top, spacing: 10) {
            Avatar(topicID: Me.localID, size: 32)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(store.social.profile.name).font(.footnote.bold()).lineLimit(1)
                    if comment.created > 0 {
                        Text(Date(timeIntervalSince1970: Double(comment.created)), style: .relative)
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                if let parentID = comment.replyToID {
                    let quote = list.first { $0.id == parentID }?.text ?? "原评论已删除"
                    Text("回复 · \(quote)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Text(comment.text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                Button("回复") {
                    draft.replyTo = comment
                    focused = true
                }
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                .padding(.vertical, 3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .contextMenu {
                Button("删除", systemImage: "trash", role: .destructive) { pending = comment }
            }
            .accessibilityAction(named: "删除") { pending = comment }
            Button {
                store.change { $0.toggleCommentLike(comment.id) }
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: liked ? "heart.fill" : "heart").font(.subheadline)
                    Text(liked ? "1" : "0").font(.caption2.monospacedDigit())
                }
                .foregroundStyle(liked ? Color.pink : Color.secondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(liked ? "取消点赞评论" : "点赞评论")
            .accessibilityValue(liked ? "1" : "0")
        }
        .buttonStyle(.plain)
    }

    private func composer(compact: Bool) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 0) {
                ForEach(CommentDraft.reactions, id: \.self) { emoji in
                    Button { send(reaction: emoji) } label: {
                        Text(emoji).font(.system(size: 25))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("发送\(emoji)")
                }
            }
            HStack(spacing: 10) {
                Avatar(topicID: Me.localID, size: 34)
                HStack(spacing: 6) {
                    TextField("为\(target.post.author.name)添加评论", text: $draft.text, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.subheadline)
                        .lineLimit(1...(compact ? 1 : 2))
                        .focused($focused)
                        .padding(.vertical, compact ? 6 : 10)
                    if draft.canSend {
                        Button("发送") { send() }
                            .font(.subheadline.bold()).foregroundStyle(.blue)
                            .fixedSize().frame(minHeight: 40)
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 2)
                .frame(minHeight: 44)
                .overlay {
                    RoundedRectangle(cornerRadius: 22)
                        .strokeBorder(.white.opacity(0.26), lineWidth: 1)
                        .allowsHitTesting(false)
                }
            }
            .padding(.horizontal, 6)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10).padding(.bottom, 8)
    }

    private func send(reaction: String? = nil) {
        store.change { social in
            draft.send(to: target.post.id, reaction: reaction, in: &social)
        }
        focused = false
    }
}

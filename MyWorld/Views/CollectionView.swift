import SwiftUI

@MainActor
struct CollectionView: View {
    @Environment(WorldStore.self) private var store
    let filter: CollectionFilter
    @State private var clearHistory = false
    @State private var comments: Post?

    private struct Entry: Identifiable {
        let id: String
        let post: Post
        let created: Int
        let messageID: Int
        var note: String?
    }

    var body: some View {
        let records = entries
        ScrollView {
            LazyVStack(spacing: 14) {
                if records.isEmpty {
                    NoResults(title: "暂无记录", symbol: "tray", hint: "与作品互动后会出现在这里。")
                }
                ForEach(records) { entry in
                    if filter == .comments {
                        HStack(spacing: 4) {
                            Button { comments = entry.post } label: { row(entry) }
                                .accessibilityHint("查看这条作品的评论")
                            NavigationLink(value: Route.post(entry.post.id)) {
                                Image(systemName: "arrow.up.right.square")
                                    .font(.title3).frame(width: 44, height: 44)
                            }.accessibilityLabel("查看作品详情")
                        }
                        .buttonStyle(.plain)
                    } else {
                        NavigationLink(value: Route.playback(entry.post.id, entry.messageID)) {
                            row(entry)
                        }.buttonStyle(.plain)
                    }
                }
            }.padding()
        }
        .navigationTitle(filter.rawValue)
        .commentsSheet($comments)
        .toolbar {
            if filter == .history && !store.social.history.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("清空", role: .destructive) { clearHistory = true }
                }
            }
        }
        .confirmationDialog("清空全部播放历史？", isPresented: $clearHistory, titleVisibility: .visible) {
            Button("清空历史", role: .destructive) { store.change { $0.history.removeAll() } }
        }
        .refreshable { await store.refresh() }
    }

    private func row(_ entry: Entry) -> some View {
        let item = entry.post.items.first { $0.id == entry.messageID } ?? entry.post.cover
        return HStack(spacing: 12) {
            CoverImage(media: item, width: .small, mode: .fill)
                .frame(width: 80, height: 94)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.post.author.name).font(.subheadline.bold()).lineLimit(1)
                Text(entry.note ?? entry.post.title.nonEmpty ?? item.kind.label).lineLimit(2)
                HStack {
                    Timestamp(seconds: entry.created)
                    if filter == .history, let record = store.social.history[entry.messageID] {
                        Text("播放 \(record.count) 次").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 0)
            if filter != .comments {
                Image(systemName: "chevron.right").foregroundStyle(.secondary).font(.caption)
            }
        }.contentShape(Rectangle())
    }

    private var entries: [Entry] {
        var result: [Entry] = []
        switch filter {
        case .comments:
            for (key, comments) in store.social.comments {
                guard let post = store.post(key) else { continue }
                for comment in comments {
                    result.append(Entry(id: comment.id, post: post, created: comment.created,
                                        messageID: post.messageID, note: comment.text))
                }
            }
        case .likes, .history:
            let times = filter == .history ? store.social.history.mapValues(\.playedAt) : store.social.likes
            for (id, time) in times {
                guard let key = store.catalog.keysByMessage[id], let post = store.post(key) else { continue }
                result.append(Entry(id: String(id), post: post, created: time, messageID: id))
            }
        }
        return result.sorted { $0.created == $1.created ? $0.id > $1.id : $0.created > $1.created }
    }
}

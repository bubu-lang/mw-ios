import SwiftUI

// The preview and the destination must refer to the same album item.
struct SearchHit {
    let post: Post
    let match: Media?

    init(post: Post, query: String) {
        self.post = post
        match = post.matchingMedia(query)
    }

    var route: Route {
        if let match { return .playback(post.id, match.id) }
        return .post(post.id)
    }
}

@MainActor
struct SearchView: View {
    @Environment(WorldStore.self) private var store
    @State private var text = ""
    @State private var term = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            searchField
            Divider()
            if text.trimmed.isEmpty {
                NoResults(title: "搜索账号和内容", symbol: "magnifyingglass",
                          hint: "输入账号名、标题或说明中的关键词。")
            } else if term != text.trimmed {
                ProgressView().padding(.top, 40)
            } else {
                results
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .navigationTitle("搜索")
        .onAppear { if text.isEmpty { focused = true } }
        .onDisappear { focused = false }
        .task(id: text.trimmed) {
            let query = text.trimmed
            if !query.isEmpty {
                do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
            }
            guard !Task.isCancelled, query == text.trimmed else { return }
            term = query
        }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("搜索账号、标题或说明", text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($focused)
                .onSubmit {
                    term = text.trimmed
                    focused = false
                }
            if !text.isEmpty {
                Button {
                    text = ""
                    term = ""
                    focused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary).frame(width: 36, height: 44)
                }.accessibilityLabel("清空搜索")
            }
        }
        .padding(.leading, 14).padding(.trailing, 6)
        .frame(minHeight: 44)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 16).padding(.vertical, 10)
    }

    private var results: some View {
        let users = store.catalog.searchUsers(term, social: store.social)
        return PagedFeed(query: FeedQuery(q: term)) { posts, trigger in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if !users.isEmpty {
                        Text("账号").font(.headline)
                        ForEach(users) { user in AccountRow(user: user) }
                    }
                    if !posts.isEmpty {
                        if !users.isEmpty { Divider().padding(.vertical, 6) }
                        Text("内容").font(.headline)
                        ForEach(posts) { post in
                            let hit = SearchHit(post: post, query: term)
                            NavigationLink(value: hit.route) {
                                resultRow(hit)
                            }
                            .buttonStyle(.plain)
                            .onAppear { trigger.appeared(post.id) }
                        }
                    }
                    if users.isEmpty && posts.isEmpty {
                        NoResults(title: "没有找到相关结果", symbol: "magnifyingglass",
                                  hint: "请试试其他关键词。")
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await store.refresh() }
        }
        .id(term)
    }

    private func resultRow(_ hit: SearchHit) -> some View {
        let post = hit.post
        let media = hit.match ?? post.cover
        let title = post.title.nonEmpty ?? media.title.nonEmpty ?? media.kind.label
        return HStack(spacing: 12) {
            CoverImage(media: media, width: .small, mode: .fill)
                .frame(width: 72, height: 84).clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 5) {
                Text(post.author.name).font(.subheadline.bold()).lineLimit(1)
                Text(title)
                    .lineLimit(2).multilineTextAlignment(.leading)
                if let match = hit.match {
                    let snippet = match.caption.localizedCaseInsensitiveContains(term) ? match.caption : match.title
                    if snippet != title {
                        Text(snippet).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Timestamp(seconds: post.date)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
    }
}

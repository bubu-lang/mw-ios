import SwiftUI

@MainActor
struct DiscoverView: View {
    @Environment(WorldStore.self) private var store
    @State private var search = ""
    @State private var type: MediaKind?

    var body: some View {
        let query = FeedQuery(type: type, q: search.trimmed)
        PagedFeed(query: query) { posts, trigger in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if !query.q.isEmpty {
                        let users = store.catalog.searchUsers(query.q, social: store.social)
                        Text("账号").font(.headline).padding(.horizontal)
                        if users.isEmpty {
                            Text("没有匹配的账号").font(.callout).foregroundStyle(.secondary)
                                .padding(.horizontal)
                        }
                        ForEach(users) { user in AccountRow(user: user).padding(.horizontal) }
                        Divider()
                        Text("作品").font(.headline).padding(.horizontal)
                    }
                    Picker("媒体类型", selection: $type) {
                        Text("全部").tag(nil as MediaKind?)
                        ForEach(MediaKind.allCases, id: \.self) { item in
                            Text(item.label).tag(Optional(item))
                        }
                    }
                    .pickerStyle(.segmented).padding(.horizontal)
                    if posts.isEmpty && query.q.isEmpty && type == nil {
                        NoResults()
                    } else if posts.isEmpty {
                        NoResults(title: "没有匹配的作品", symbol: "magnifyingglass",
                                  hint: "试试其他关键词或媒体类型。")
                    } else {
                        PostGrid(posts: posts, trigger: trigger)
                    }
                }.padding(.top, 8)
            }
            .id(query)
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await store.refresh() }
        }
        .navigationTitle("发现")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "搜索账号、标题或说明")
    }
}

import SwiftUI

@MainActor
struct ContactsView: View {
    @Environment(WorldStore.self) private var store
    let filter: ContactFilter
    @State private var search = ""

    var body: some View {
        let users = store.catalog.accounts(matching: search, social: store.social)
            .filter { filter != .following || $0.following }
        ScrollView {
            LazyVStack(spacing: 4) {
                if users.isEmpty {
                    NoResults(title: "暂无账号", symbol: "person.2",
                              hint: search.trimmed.isEmpty ? "去发现页看看吧。" : "试试其他关键词。")
                }
                ForEach(users) { user in
                    AccountRow(user: user, chat: filter == .compose)
                }
            }.padding(.horizontal)
        }
        .navigationTitle(filter.rawValue)
        .searchable(text: $search, prompt: "搜索账号")
        .refreshable { await store.refresh() }
    }
}

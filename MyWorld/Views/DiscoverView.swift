import SwiftUI

@MainActor
struct DiscoverView: View {
    @Environment(WorldStore.self) private var store

    var body: some View {
        PagedFeed(query: FeedQuery()) { posts, trigger in
            ScrollView {
                if posts.isEmpty {
                    NoResults()
                } else {
                    PostGrid(posts: posts, trigger: trigger)
                }
            }
            .refreshable { await store.refresh() }
        }
        .navigationTitle("发现")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: Route.search) {
                    Image(systemName: "magnifyingglass")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("搜索账号和内容")
            }
        }
    }
}
